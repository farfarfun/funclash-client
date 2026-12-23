import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { setImmediate as flush } from 'node:timers/promises';
import { runInNewContext } from 'node:vm';

const source = readFileSync(new URL('local/FunClashVpn.ets', import.meta.url), 'utf8')
  .replace(/^import .*;$/gm, '').replace('export default class', 'class');
const script = stripTypeScriptTypes(source) + ';new FunClashVpn()';
for (const mode of ['stop', 'failed', 'starting', 'exit', 'invalid', 'creating', 'rejected', 'superseded']) {
  const events = [];
  let failure;
  let current = true;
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
    async callSettings(_, args) {
      if (args.action === 'currentAttempt') return current;
      if (args.action === 'reportFailure') failure = args;
      return { network: { mtu: 1350 }, vpn: { mtu: 1350, trustedApplications: ['org.app'] } };
    },
    vpnExtension: { createVpnConnection: () => connection },
    async startLocal(path, fd, net) {
      assert.equal(JSON.parse(net).mtu, config.mtu);
      events.push(fd);
      if (mode === 'failed') throw Error();
      if (mode === 'starting') await pending;
      return 'local-session';
    },
    connection: { createNetConnection: () => network },
    host: { alive: () => !['exit', 'superseded'].includes(mode), networkChanged() { changes++; } },
    setTimeout(callback) { timers.set(callback, callback); return callback; },
    clearTimeout(id) { timers.delete(id); },
    setInterval(callback) { tick = callback; return 3; },
    clearInterval() {},
    async stopLocal(link) { events.push(link === 'local-session' ? 'close' : 'wrong session'); },
    async stopVpn() { events.push('stop'); },
  });
  vpn.onCreate({parameters:{session:'345'}});
  await flush();
  if (['rejected', 'failed', 'invalid'].includes(mode)) {
    assert.equal(failure.session, '345');
    assert.equal(failure.reason, mode === 'failed' ? 'core' : 'tunnel');
  }
  assert.equal(config.mtu, 1350);
  assert.deepEqual(config.trustedApplications, ['org.app']);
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
  if (mode === 'superseded') current = false;
  if (['exit', 'superseded'].includes(mode)) tick();
  else vpn.onDestroy();
  resume();
  await flush();
  vpn.onDestroy();
  await flush();
  if (mode === 'exit') registered();
  assert.equal(unregistered, ['stop', 'exit', 'superseded'].includes(mode) ? 1 : 0);
  const expected = ['destroy'];
  if (!['invalid', 'creating', 'rejected'].includes(mode)) expected.push(9);
  if (['stop', 'starting', 'exit', 'superseded'].includes(mode)) expected.push('close');
  if (['failed', 'invalid', 'exit', 'rejected'].includes(mode)) expected.push('stop');
  assert.deepEqual(events.sort(), expected.sort(), mode);
}

const page = readFileSync(new URL('entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8')
  .split('  build()')[0].replace(/^import .*;$/gm, '')
  .replace('@Entry\n@Component\nstruct Index', 'class Index').replaceAll('@State ', '') + '}';
const session = 'http://127.0.0.1:7899/#token=' + 'x'.repeat(43);
let pendingRead, next, starts = 0, stops = 0;
let current = session;
let ownsAttempt = true, denied = false, reads = 0;
const home = runInNewContext(stripTypeScriptTypes(page) + ';new Index()', {
  hasLocalHost: true,
  async callSettings(_, args) {
    if (args.action === 'currentAttempt') return ownsAttempt;
    if (args.action === 'failure') {
      assert.equal(args.session, '123');
      return {reason:'key'};
    }
    assert.equal(args.action, 'preflight');
    return {session:'123'};
  },
  hasProfileStore: () => false,
  webview: { WebviewController: class {} },
  localOrigin: link => link === session ? 'http://127.0.0.1:7899' : '',
  vpnPanel() { reads++; return pendingRead ?? current; },
  async requestVpn(_, id) { assert.equal(id, '123'); starts++; if (denied) throw Error('denied'); },
  async stopVpn() { stops++; current = ''; },
  setTimeout(fn) { next = fn; return 1; },
  clearTimeout() { next = undefined; },
});
home.directory = () => '/sandbox/service';
home.getUIContext = () => ({ getHostContext: () => ({ filesDir: "/sandbox" }) });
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

home.active = false;
current = '';
const failure = home.openVpn();
await flush();
await next();
await failure;
assert.equal(home.startError, 'key');
assert.equal(home.vpnFailed, true);

const beforeCancel = stops;
denied = true;
await home.openVpn();
assert.equal(home.startError, 'permission');
assert.equal(home.vpnFailed, true);
assert.equal(stops, beforeCancel);
denied = false;
for (ownsAttempt of [false, true]) {
  const opening = home.openVpn();
  await flush();
  home.onBackPress();
  await next();
  await opening;
  assert.equal(home.vpnFailed, false);
  assert.equal(stops, beforeCancel + Number(ownsAttempt));
}

const background = home.openVpn();
await flush();
const delayed = next;
home.onPageHide();
const hiddenReads = reads;
await delayed();
await flush();
assert.equal(reads, hiddenReads);
assert.equal(next, undefined);
current = session;
home.onPageShow();
await background;
assert.equal(home.vpn, true);
assert.equal(home.active, true);
await home.disconnect();
const leaving = home.openVpn();
await flush();
const delayedExit = next;
home.aboutToDisappear();
const finalReads = reads;
await delayedExit();
await leaving;
assert.equal(reads, finalReads);
assert.equal(next, undefined);
assert.equal(home.vpnFailed, false);
