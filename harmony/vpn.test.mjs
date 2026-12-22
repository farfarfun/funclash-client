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
  assert.throws(() => AppPolicy.decode(bad, 64));
}
assert.equal(AppPolicy.decode('only\n' + names, 64).allow.length, 64);
assert.equal(AppPolicy.decode('bypass\n' + names, 256).bypass.length, 64);
assert.equal(AppPolicy.decode('only\n org.app \norg.app', 64).allow.join(''), 'org.app');
for (const mode of ['all', 'only', 'bypass']) {
  const policy = new AppPolicy(mode, 'org.allowed', 'org.direct', 64);
  assert.deepEqual(AppPolicy.decode(policy.encode(), 64), policy);
}
assert.throws(() => AppPolicy.decode('{"mode":"all"}', 64));
for (const mode of ['stop', 'failed', 'starting', 'exit', 'invalid', 'creating', 'rejected']) {
  const events = [];
  let tick, resume, config, registered;
  const listeners = {};
  const timers = new Map();
  let changes = 0;
  let unregistered = 0;
  const network = {
    on(event, callback) { listeners[event] = callback; },
    register(callback) {
      registered = callback;
      if (mode !== 'exit') callback();
    },
    unregister() { unregistered++; },
  };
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
    readPolicy: () => new AppPolicy(mode === 'stop' ? 'only' : mode === 'exit' ? 'bypass' : 'all',
      'org.app', 'org.direct', 64),
    vpnExtension: { createVpnConnection: () => connection },
    async startLocal(path, fd) {
      events.push(fd);
      if (mode === 'failed') throw Error();
      if (mode === 'starting') await pending;
    },
    connection: { createNetConnection: () => network },
    host: { alive: () => mode !== 'exit', networkChanged() { changes++; } },
    setTimeout(callback) { timers.set(callback, callback); return callback; },
    clearTimeout(id) { timers.delete(id); },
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
    assert.deepEqual(Array.from(config.blockedApplications), mode === 'exit' ? [bundleName, 'org.direct'] : [bundleName]);
  }
  assert.deepEqual(Array.from(config.routes, r => r.destination.address.address), ['0.0.0.0', '::']);
  assert.ok(config.routes.every(r => r.destination.prefixLength === 0 && r.isDefaultRoute));
  assert.equal(config.dnsAddresses[0], '198.18.0.2');
  if (mode === 'stop') {
    const available = netId => listeners.netAvailable({ netId });
    const lost = netId => listeners.netLost({ netId });
    available(1);
    available(1);
    assert.equal(timers.size, 0);
    lost(1);
    available(2);
    available(3);
    lost(2);
    assert.equal(timers.size, 1);
    for (const callback of timers.values()) callback();
    assert.equal(changes, 1);
    lost(3);
    assert.equal(timers.size, 0);
    available(3);
    assert.equal(timers.size, 1);
    for (const callback of timers.values()) callback();
    assert.equal(changes, 2);
    available(4);
    vpn.onDestroy();
    available(5);
    assert.equal(timers.size, 0);
  }
  if (mode === 'exit') tick();
  else vpn.onDestroy();
  resume();
  await flush();
  vpn.onDestroy();
  await flush();
  if (mode === 'exit') registered();
  assert.equal(unregistered, ['stop', 'exit'].includes(mode) ? 1 : 0);
  const expected = ['destroy'];
  if (!['invalid', 'creating', 'rejected'].includes(mode)) expected.push(9);
  if (['stop', 'starting', 'exit'].includes(mode)) expected.push('close');
  if (['failed', 'invalid', 'exit', 'rejected'].includes(mode)) expected.push('stop');
  assert.deepEqual(events.sort(), expected.sort(), mode);
}

const page = readFileSync(new URL('entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8')
  .split('  build()')[0].replace(/^import .*;$/gm, '')
  .replace('@Entry\n@Component\nstruct Index', 'class Index').replaceAll('@State ', '') + '}';
const session = 'http://127.0.0.1:7899/#token=' + 'x'.repeat(43);
let pendingRead, next, starts = 0, stops = 0;
let current = session;
const home = runInNewContext(stripTypeScriptTypes(page) + ';new Index()', {
  hasLocalHost: true,
  hasProfileStore: () => false,
  webview: { WebviewController: class {} },
  localOrigin: link => link === session ? 'http://127.0.0.1:7899' : '',
  vpnPanel: () => pendingRead ?? current,
  async requestVpn() { starts++; },
  async stopVpn() { stops++; current = ''; },
  setTimeout(fn) { next = fn; return 1; },
  clearTimeout() { next = undefined; },
});
home.directory = () => '/sandbox/service';
home.onPageShow();
await next();
assert.equal(home.active, true);
await home.openVpn();
assert.equal(home.vpn, true);
let resolveRead;
pendingRead = new Promise(resolve => { resolveRead = resolve; });
const stale = next();
home.onPageHide();
assert.equal(next, undefined);
home.onPageShow();
pendingRead = undefined;
await next();
const scheduled = next;
resolveRead('');
await stale;
assert.equal(next, scheduled);
current = '';
await next();
await next();
assert.equal(home.vpn, true);
await next();
assert.equal(home.vpn, false);
assert.equal(home.interrupted, true);
assert.equal(starts, 0);
assert.equal(stops, 0);
current = session;
await next();
assert.equal(home.interrupted, false);
current = '';
await home.openVpn();
assert.equal(starts, 0);
current = session;
await next();
await home.disconnect(true);
await next();
assert.equal(home.active, false);
assert.equal(home.interrupted, false);
assert.equal(stops, 1);

home.local = true;
home.origin = 'http://127.0.0.1:7899';
await home.openVpn();
assert.equal(home.missingProfile, true);
assert.equal(home.local, true);
assert.equal(starts, 0);

home.local = false;
home.origin = '';
home.editing = true;
assert.ok(home.onBackPress());
assert.equal(home.editing, true);
assert.equal(home.cancelPolicy, true);
assert.ok(home.onBackPress());
assert.equal(home.cancelPolicy, false);

home.editing = false;
home.local = false;
home.origin = '';
home.active = true;
current = session;
await home.openVpn(true);
assert.equal(stops, 1);
home.policySaved = true;
const cancelled = home.openVpn(true);
await flush();
assert.equal(stops, 2);
home.onBackPress();
await next();
await cancelled;
assert.equal(starts, 0);
assert.equal(home.policySaved, true);
home.active = true;
current = session;
const restarted = home.openVpn(true);
await flush();
assert.equal(stops, 3);
await next();
await flush();
assert.equal(starts, 1);
current = session;
await next();
await restarted;
assert.equal(home.vpn, true);
assert.equal(home.policySaved, false);
home.onBackPress();
home.remoteExpanded = true;
home.link = 'https://panel.example/#token=abc';
home.onBackPress();
assert.equal(home.link, '');
assert.equal(home.remoteExpanded, false);
