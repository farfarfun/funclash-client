import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/state.dart';
import 'package:yaml/yaml.dart';

import '../helpers/yaml_writer.dart';
import '../plugins/code_forge/support.dart' show initEditorNative;

void main() {
  test('native preview, stored bytes and digest agree', () async {
    const profile = MakeRealProfileState(
      profilesPath: '/profiles',
      profileId: 42,
      rawConfig: {
        'dns': {
          'enable': true,
          'nameserver': ['https://example.org/dns-query'],
        },
        'proxy-groups': [
          {'name': 'FIRST', 'type': 'select', 'proxies': ['DIRECT']},
          {'name': '香港', 'type': 'select', 'proxies': ['DIRECT']},
          {'name': '🌐 "Example"', 'type': 'select', 'proxies': ['DIRECT']},
        ],
        'sub-rules': {'secure': [], 'MATCH': []},
        'rules': [
          'SUB-RULE,(AND,((NETWORK,TCP),(DST-PORT,443))),secure',
          'MATCH,FIRST',
          ' match , 香港 ',
        ],
        'proxies': [
          {'name': '01', 'type': 'ss', 'port': 443, 'udp': true},
        ],
        'certificate': 'first\nsecond\n',
      },
      realPatchConfig: PatchClashConfig(),
      defaultUA: 'test',
      appendSystemDns: true,
      proxyGroups: [],
      rules: [],
      addedRules: [
        Rule(
          ruleAction: RuleAction.IP_CIDR,
          content: '10.0.0.0/8',
          ruleTarget: 'match',
          src: true,
          noResolve: true,
        ),
        Rule(content: 'MATCH', ruleTarget: 'DIRECT'),
        Rule(
          ruleAction: RuleAction.DOMAIN_REGEX,
          content: r'^a{1,3}$',
          ruleTarget: 'MATCH',
        ),
        Rule(
          ruleAction: RuleAction.SUB_RULE,
          content: '(NETWORK,TCP)',
          subRule: 'MATCH',
        ),
        Rule(
          ruleAction: RuleAction.AND,
          content: '((NETWORK,TCP),(DOMAIN,MATCH))',
          ruleTarget: 'MATCH',
        ),
      ],
      safeMode: true,
    );
    expect(isRustRuntimeReady, isFalse);
    await initEditorNative();
    expect(isRustRuntimeReady, isTrue);
    final names = ['DIRECT', 'JP', 'JP-01', 'JP', '香港', '香港', 'GLOBAL'];
    final taken = {...reservedCustomProxyNames};
    expect(await allocateProxyNames(names: names, reserved: taken.toList()), [
      'DIRECT-01', 'JP', 'JP-01', 'JP-02', '香港', '香港-01', 'GLOBAL-01',
    ]);
    final result = await makeRealProfileTask(profile);
    expect(result.yaml, writeYaml(loadYaml(result.yaml)));
    final preview = await traceProfileTask(profile);
    expect(preview.yaml, result.yaml);
    expect(preview.trace['rules'], ['local', 'prepend']);
    expect(preview.trace['dns.nameserver'], ['local', 'system']);
    expect(preview.trace['listeners'], ['safe']);
    expect(preview.trace.toString(), isNot(contains('example.org')));
    expect(result.md5, result.yaml.toMd5());
    final rules = (loadYaml(result.yaml) as YamlMap)['rules'] as YamlList;
    expect(rules.first, 'IP-CIDR,10.0.0.0/8,香港,src,no-resolve');
    expect(rules[1], 'DOMAIN,MATCH,DIRECT');
    expect(rules[2], r'DOMAIN-REGEX,^a{1,3}$,香港');
    expect(rules[3], 'SUB-RULE,(NETWORK,TCP),MATCH');
    expect(rules[4], 'AND,((NETWORK,TCP),(DOMAIN,MATCH)),香港');
    final custom = await makeRealProfileTask(
      profile.copyWith(
        rules: const [Rule(ruleAction: RuleAction.MATCH, ruleTarget: 'DIRECT')],
      ),
    );
    expect((loadYaml(custom.yaml) as YamlMap)['rules'], ['MATCH,DIRECT']);

    final dir = Directory.systemTemp.createTempSync('profile_output');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/config.yaml.pending');
    for (final input in [
      profile,
      profile.copyWith(matchTarget: '  🌐 "Example"  '),
      profile.copyWith(rawConfig: const {'proxies': []}, addedRules: const []),
      profile.copyWith(
        addedRules: const [],
        rawConfig: const {
          'before': true,
          'rules': ['MATCH,DIRECT'],
          'after': 2,
        },
      ),
      profile.copyWith(
        rules: const [Rule(ruleAction: RuleAction.MATCH, ruleTarget: 'DIRECT')],
      ),
    ]) {
      final expected = await makeRealProfileTask(input);
      final output = await prepareProfileFileTask(input);
      try {
        expect(output.dispose, isNotNull);
        expect(output.md5, expected.md5);
        await output.write(file.path);
        expect(file.readAsStringSync(), expected.yaml);
      } finally {
        output.dispose?.call();
      }
    }
    final invalid = profile.copyWith(rawConfig: const {'rules': ['MATCH, ']});
    await expectLater(prepareProfileFileTask(invalid), throwsA(anything));
    await expectLater(traceProfileTask(invalid), throwsFormatException);
    final multiline = profile.copyWith(
      rawConfig: const {
        'sub-rules': {'MATCH': []},
        'proxy-groups': [
          {'name': 'Proxy', 'type': 'select', 'proxies': ['DIRECT']},
        ],
        'rules': ['DOMAIN,one\nline,DIRECT', 'MATCH,Proxy'],
      },
    );
    final output = await prepareProfileFileTask(multiline);
    addTearDown(output.dispose!);
    await output.write(file.path);
    expect(output.md5, file.readAsStringSync().toMd5());
    final stored = (loadYaml(file.readAsStringSync()) as YamlMap)['rules']
        as YamlList;
    expect(stored.first, 'IP-CIDR,10.0.0.0/8,Proxy,src,no-resolve');
    expect(stored.skip(multiline.addedRules.length), multiline.rawConfig['rules']);
    expect(
      file.readAsStringSync(),
      (await makeRealProfileTask(multiline)).yaml,
    );
  });

  test('log summary batches keep order without sharing payloads or counts', () async {
    await initEditorNative();
    final csv = await summarizeLogRows([
      for (var i = 0; i < 1025; i++) ('2026-12-22T11:00', 'warning'),
      ('invalid-private-value', 'error'),
      ('2026-12-22T10:59', 'info'),
      ('2026-12-22T11:00', 'warning'),
    ]);
    expect(
      csv,
      'minute,level,count\n2026-12-22T11:00,warning,1026\n'
      '-,error,1\n2026-12-22T10:59,info,1',
    );
    expect(await summarizeLogRows([]), 'minute,level,count');
  });
}
