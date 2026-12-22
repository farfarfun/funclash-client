import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { runInNewContext } from 'node:vm';
const ownBundle = "com.farfarfun.funclash";
import { catalog, matching } from './entry/src/main/ets/pages/AppCatalog.ts';

const rows = catalog(['org.private', 'org.private', 'com.tencent.wechat']);
assert.equal(rows.length, 25);
assert.equal(matching(rows, '微信', [], false)[0].id, 'com.tencent.wechat');
assert.equal(matching(rows, ' WeChaT ', [], false).length, 1);
assert.equal(matching(rows, 'org.', [], true).length, 0);

const source = readFileSync(new URL('entry/src/main/ets/pages/AppPicker.ets', import.meta.url), 'utf8')
  .split('  @Builder')[0].replace(/^import .*;$/gm, '')
  .replace('@Component\nexport struct AppPicker', 'class AppPicker')
  .replace(/@(State|Link) /g, '') + '}';
let written;
const picker = runInNewContext(stripTypeScriptTypes(source) + ';new AppPicker()', {
  catalog, matching,
  async callSettings(dir, request) {
    if (request.action === 'read') return { mode:'only', allow:['org.private'], bypass:[], limit:64 };
    if (request.action === 'savePolicy') {
      if (!request.policy.allow) throw Error();
      written = request.policy;
      return {};
    }
    if (request.input.includes(ownBundle)) throw Error();
    return { names: request.add ? [request.input.split('\n')[0]] : [] };
  },
});
picker.getUIContext = () => ({ getHostContext: () => ({ filesDir: '/sandbox' }) });
await picker.load();
assert.equal(picker.rows.length, 25);
picker.changeMode('bypass');
picker.input = 'org.other\n' + ownBundle;
await picker.addInput();
assert.equal(picker.error, true);
assert.equal(picker.bypassed.length, 0);
picker.input = 'org.other\norg.other';
await picker.addInput();
assert.equal(picker.rows.length, 1);
assert.equal(picker.rows[0].id, 'org.other');
picker.changeMode('only');
await picker.change(['org.private'], false);
await picker.save();
assert.equal(written, undefined);
await picker.change(['org.new'], true);
await picker.save();
assert.deepEqual(written.allow, 'org.new');
assert.deepEqual(written.bypass, 'org.other');
