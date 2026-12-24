import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/models/models.dart';
import 'package:yaml/yaml.dart';

import '../plugins/code_forge/support.dart' show initEditorNative;

void main() {
  setUpAll(initEditorNative);

  const input = MakeRealProfileState(
    profilesPath: '/profiles',
    profileId: 9,
    subscription: true,
    rawConfig: {
      'rules': false,
      'listeners': [{'port': 9001}],
      'dns': {'listen': '0.0.0.0:53'},
    },
    realPatchConfig: PatchClashConfig(),
    defaultUA: 'test',
    appendSystemDns: false,
    proxyGroups: [],
    rules: [],
    addedRules: [],
  );

  test('script runs before inbound filtering and rules are previewed last', () async {
    final profile = await makeRealProfileTask(input.copyWith(
      scriptSource: '''
        function main(c) {
          if (c.listeners[0].port !== 9001 || !c['proxy-providers']) throw Error();
          c.listeners.push({port: 9002});
          c.rules = ['MATCH,DIRECT'];
          return c;
        }
      ''',
    ));
    final parsed = loadYaml(profile.yaml) as YamlMap;
    expect(parsed['listeners'], isEmpty);
    expect(parsed['dns']['listen'], '');
    expect(parsed.keys.last, 'rules');
    expect(parsed['rules'], ['MATCH,DIRECT']);
  });

  test('large script results retain Unicode node names', () async {
    final profile = await makeRealProfileTask(input.copyWith(
      scriptSource: '''
        function main(c) {
          return {proxies: Array.from({length:6000}, (_, i) => ({name:'节点-'+i}))};
        }
      ''',
    ));
    expect(profile.yaml, contains('节点-5999'));
  });

  test('failed scripts and non-object results are rejected without secrets', () async {
    for (final body in ["throw Error('private')", 'return [1, 2]']) {
      await expectLater(
        makeRealProfileTask(input.copyWith(scriptSource: 'function main(c){$body}')),
        throwsA(predicate<Object>((e) =>
            e.toString().contains('script') && !e.toString().contains('private'))),
      );
    }
  });
}
