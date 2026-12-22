import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { runInNewContext } from 'node:vm';
import { AppPolicy, bundles, ownBundle } from './entry/src/main/ets/pages/AppPolicy.ts';
import { catalog, matching, updateSelection } from './entry/src/main/ets/pages/AppCatalog.ts';

const rows = catalog(['org.private', 'org.private', 'com.tencent.wechat']);
assert.equal(rows.length, 25);
assert.equal(bundles(rows.map(row => row.id).join('\n'), 64).length, rows.length);
assert.equal(matching(rows, '微信', [], false)[0].id, 'com.tencent.wechat');
assert.equal(matching(rows, ' WeChaT ', [], false).length, 1);
assert.equal(matching(rows, 'org.', [], true).length, 0);
assert.deepEqual(updateSelection(['org.a', 'org.b'], ['org.a'], false, 2), ['org.b']);
assert.throws(() => updateSelection(['org.a'], ['org.b', 'org.c'], true, 2));

const source = readFileSync(new URL('entry/src/main/ets/pages/AppPicker.ets', import.meta.url), 'utf8')
  .split('  @Builder')[0].replace(/^import .*;$/gm, '')
  .replace('@Component\nexport struct AppPicker', 'class AppPicker')
  .replace(/@(State|Link) /g, '') + '}';
let written;
const picker = runInNewContext(stripTypeScriptTypes(source) + ';new AppPicker()', {
  AppPolicy, bundles, catalog, matching, updateSelection, appLimit: 64,
  readPolicy: () => AppPolicy.decode('only\norg.private', 64),
  writePolicy: (_, policy) => { written = policy; },
});
picker.getUIContext = () => ({ getHostContext: () => ({ filesDir: '/sandbox' }) });
picker.aboutToAppear();
assert.equal(picker.rows.length, 25);
picker.changeMode('bypass');
picker.input = 'org.other\n' + ownBundle;
picker.addInput();
assert.equal(picker.error, true);
assert.equal(picker.bypassed.length, 0);
picker.input = 'org.other\norg.other';
picker.addInput();
assert.equal(picker.rows.length, 1);
assert.equal(picker.rows[0].id, 'org.other');
picker.changeMode('only');
picker.change(['org.private'], false);
picker.save();
assert.equal(written, undefined);
picker.change(['org.new'], true);
picker.save();
assert.deepEqual(written.allow, ['org.new']);
assert.deepEqual(written.bypass, ['org.other']);
