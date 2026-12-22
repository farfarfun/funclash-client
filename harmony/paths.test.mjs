import assert from 'node:assert/strict';
import { isPairingLink, localOrigin, panelPath } from './entry/src/main/ets/pages/Panel.ts';

const host = 'https://panel.example:8818';
assert.ok(isPairingLink(host + '/#token=abc-_123'));
assert.ok(isPairingLink('https://[::1]#token=a'));
for (const link of ['http://a/#token=a', 'https://a@b/#token=a', host + '?token=a',
  host + '/#token=', host + '/#token=a&sha256=123', host + '/foo#token=a']) {
  assert.equal(isPairingLink(link), false);
}
assert.equal(panelPath(host, host + '/#token=abc'), 'index.html');
assert.equal(panelPath(host, host + '/assets/a%20b.ttf?v=2'), 'assets/a b.ttf');
for (const path of ['0/other', '@evil/', '/%2e%2e/file', '/%2Ftmp', '/%5Cfile', '/%00', '/%zz']) {
  assert.equal(panelPath(host, host + path), '');
}

const local = 'http://127.0.0.1:39473';
const session = local + '/#token=' + 'a'.repeat(43);
assert.equal(localOrigin(session), local);
assert.equal(isPairingLink(session), false);
for (const invalid of [session.replace('39473', '65536'), session.replace('127.0.0.1', 'localhost'),
  session.replace('127.0.0.1', '127.0.0.1@example.com'), session.slice(0, -1), session + '&x=1']) {
  assert.equal(localOrigin(invalid), '');
}
