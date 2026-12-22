import { AppPolicy, ownBundle } from './entry/src/main/ets/pages/AppPolicy.ts';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { setImmediate as flush } from 'node:timers/promises';
import { runInNewContext } from 'node:vm';

const source = readFileSync(new URL('local/FunClashVpn.ets', import.meta.url), 'utf8')
  .replace(/^import .*;$/gm, '').replace('export default class', 'class');
const script = stripTypeScriptTypes(source) + ';new FunClashVpn()';
const bundleName = ownBundle;
const names = Array.from({ length: 64 }, (_, i) => 'org.app' + i).join('\n');
for (const bad of ['only\n', 'only\n' + ownBundle, 'bypass\n' + names, 'bypass\n*', 'other', 'only\norg..app']) {
  assert.throws(() => new AppPolicy(bad, 64));
}
assert.equal(new AppPolicy('only\n' + names, 64).names.length, 64);
assert.equal(new AppPolicy('bypass\n' + names, 256).names.length, 64);
assert.equal(new AppPolicy('only\n org.app \norg.app', 64).encode(), 'only\norg.app');
for (const mode of ['stop', 'failed', 'starting', 'exit', 'invalid', 'creating', 'rejected']) {
  const events = [];
  let tick, resume, config;
  const pending = new Promise(resolve => { resume = resolve; });
  const connection = {
    async create(options) {
      config = options;
      if (mode === 'rejected') throw Error();
      if (mode === 'creating') await pending;
      return mode === 'invalid' ? -1 : 9;
    },
    async destroy() { events.push('destroy'); },
  };
  const vpn = runInNewContext(script, {
    VpnExtensionAbility: class { context = { filesDir: '/sandbox' }; },
    vpnWant: { bundleName },
    readPolicy: () => new AppPolicy(mode === 'stop' ? 'only\norg.app' :
      mode === 'exit' ? 'bypass\norg.app' : 'bypass\n', 64),
    vpnExtension: { createVpnConnection: () => connection },
    async startLocal(path, fd) {
      events.push(fd);
      if (mode === 'failed') throw Error();
      if (mode === 'starting') await pending;
    },
    host: { alive: () => mode !== 'exit' },
    setInterval(callback) { tick = callback; return 3; },
    clearInterval() {},
    async stopLocal() { events.push('close'); },
    async stopVpn() { events.push('stop'); },
  });
  vpn.onCreate({});
  await flush();
  if (mode === 'stop') {
    assert.equal(config.blockedApplications, undefined);
    assert.deepEqual(Array.from(config.trustedApplications), ['org.app']);
  } else {
    assert.equal(config.trustedApplications, undefined);
    assert.deepEqual(Array.from(config.blockedApplications), mode === 'exit' ? [bundleName, 'org.app'] : [bundleName]);
  }
  assert.deepEqual(Array.from(config.routes, r => r.destination.address.address), ['0.0.0.0', '::']);
  assert.ok(config.routes.every(r => r.destination.prefixLength === 0 && r.isDefaultRoute));
  assert.equal(config.dnsAddresses[0], '198.18.0.2');
  if (mode === 'exit') tick();
  else vpn.onDestroy();
  resume();
  await flush();
  vpn.onDestroy();
  await flush();
  const expected = ['destroy'];
  if (!['invalid', 'creating', 'rejected'].includes(mode)) expected.push(9);
  if (['stop', 'starting', 'exit'].includes(mode)) expected.push('close');
  if (['failed', 'invalid', 'exit', 'rejected'].includes(mode)) expected.push('stop');
  assert.deepEqual(events.sort(), expected.sort(), mode);
}
