import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:funclash/common/common.dart';
import 'package:funclash/common/rust_runtime.dart' show initRustRuntime, isRustRuntimeReady;
import 'package:rust_api/rust_api.dart' show planProxyImport;
import 'package:funclash/core/controller.dart';
import 'package:funclash/core/interface.dart';
import 'package:funclash/database/database.dart' as db;
import 'package:funclash/enum/enum.dart';
import 'package:funclash/l10n/l10n.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/action.dart';
import 'package:funclash/providers/core.dart';
import 'package:funclash/providers/database.dart';
import 'package:funclash/providers/state.dart';
import 'package:funclash/state.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';
import 'package:yaml/yaml.dart';

import '../plugins/code_forge/support.dart' show initEditorNative;

Future<CustomProfileImport> _nativeImport(
  ({Uint8List bytes, CustomImportApp app}) input,
) async {
  await initEditorNative();
  return readCustomProfileImport(input);
}

class _MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

CustomImportApp _app({
  Map<String, String> profiles = const {},
  Map<ProviderSource, String> keyedProfiles = const {},
  Set<String> profileLabels = const {},
  Map<String, String> ruleProviders = const {},
  Set<String> ruleProviderLabels = const {},
  List<Map<String, dynamic>> proxies = const [],
  Set<String> groupNames = const {},
}) => (
  profileLabels: {
    ...profileLabels,
    ...profiles.values,
    ...keyedProfiles.values,
  },
  profileSources: {
    for (final MapEntry(:key, :value) in profiles.entries)
      (url: key, ageSecretKey: ''): value,
    ...keyedProfiles,
  },
  ruleProviderLabels: {...ruleProviderLabels, ...ruleProviders.values},
  ruleProviderSources: {
    for (final MapEntry(:key, :value) in ruleProviders.entries)
      (url: key, ageSecretKey: ''): value,
  },
  proxies: proxies,
  groupNames: groupNames,
);

Future<CustomProfileImport> _read(String config, [CustomImportApp? app]) =>
    readCustomProfileImport((
      bytes: utf8.encode(config),
      app: app ?? _app(),
    ));

Matcher _issue(CustomImportIssue issue, {String? item}) =>
    isA<CustomImportException>()
        .having((error) => error.issue, 'issue', issue)
        .having((error) => error.item, 'item', item ?? anything);

void main() {
  setUpAll(initEditorNative);
  group('proxy providers', () {
    test('uses a provider the app already has under its label', () async {
      final config = await _read('''
proxy-providers:
  sub:
    type: http
    url: https://example.com/sub
proxy-groups:
  - {name: Proxy, type: select, use: [sub]}
''', _app(profiles: {'https://example.com/sub': 'My sub'}));

      expect(config.proxyProviders, isEmpty);
      expect(config.proxyGroups.single.use, ['My sub']);
    });

    test('places a renamed provider where use-position puts it', () async {
      final config = await _read('''
proxy-providers:
  sub:
    type: http
    url: https://example.com/sub
proxy-groups:
  - name: Proxy
    type: select
    proxies: [DIRECT, REJECT]
    use: [sub, other]
    use-position: {sub: 1, other: 2}
''', _app(profiles: {'https://example.com/sub': 'My sub'}));

      final group = config.proxyGroups.single;
      expect(group.use, ['My sub', 'other']);
      expect(group.usePosition, {'My sub': 1});
    });

    test('moves a new provider off a label the app uses', () async {
      final config = await _read('''
proxy-providers:
  sub:
    type: http
    url: https://example.com/new
    health-check: {enable: true, url: https://cp.example.com, interval: 300}
    override: {additional-prefix: '[sub] '}
proxy-groups:
  - {name: Proxy, type: select, use: [sub, other]}
''', _app(profileLabels: {'sub'}));

      expect(config.proxyProviders, [
        (
          label: 'sub(1)',
          url: 'https://example.com/new',
          ageSecretKey: '',
          content: '',
        ),
      ]);
      expect(config.proxyGroups.single.use, ['sub(1)', 'other']);
      expect(config.overrides.proxyProviders, {
        'sub(1)': const ProxyProviderOptions(
          healthCheck: ProviderHealthCheck(
            url: 'https://cp.example.com',
            interval: 300,
          ),
          proxyOverride: ProviderOverride(additionalPrefix: '[sub] '),
        ),
      });
    });

    test('adds file providers empty and inline ones with their proxies', () async {
      final config = await _read('''
proxy-providers:
  local: {type: file, path: ./local.yaml}
  inline:
    type: inline
    payload:
      - {name: A, type: ss, server: a.example.com}
''');

      expect(config.proxyProviders.first, (
        label: 'local',
        url: '',
        ageSecretKey: '',
        content: '',
      ));
      final inline = config.proxyProviders.last;
      expect(inline.label, 'inline');
      expect(inline.url, isEmpty);
      expect(loadYaml(inline.content), {
        'proxies': [
          {'name': 'A', 'type': 'ss', 'server': 'a.example.com'},
        ],
      });
    });

    test('matches a provider without a key by its url alone', () async {
      final config = await _read(
        '''
proxy-providers:
  sub: {type: http, url: https://example.com/sub}
proxy-groups:
  - {name: Proxy, type: select, use: [sub]}
''',
        _app(
          keyedProfiles: {
            (url: 'https://example.com/sub', ageSecretKey: 'AGE-SECRET-KEY-1A'):
                'Keyed',
          },
        ),
      );

      expect(config.proxyProviders, isEmpty);
      expect(config.proxyGroups.single.use, ['Keyed']);
    });

    test('matches a provider with a key by its url and key', () async {
      final config = await _read(
        '''
proxy-providers:
  same:
    type: http
    url: https://example.com/sub
    age-secret-key: AGE-SECRET-KEY-1A
  other:
    type: http
    url: https://example.com/sub
    age-secret-key: AGE-SECRET-KEY-1B
proxy-groups:
  - {name: Proxy, type: select, use: [same, other]}
''',
        _app(
          profiles: {'https://example.com/sub': 'Plain'},
          keyedProfiles: {
            (url: 'https://example.com/sub', ageSecretKey: 'AGE-SECRET-KEY-1A'):
                'Keyed',
          },
        ),
      );

      expect(config.proxyProviders, [
        (
          label: 'other',
          url: 'https://example.com/sub',
          ageSecretKey: 'AGE-SECRET-KEY-1B',
          content: '',
        ),
      ]);
      expect(config.proxyGroups.single.use, ['Keyed', 'other']);
    });

    test('adds one provider for two names sharing a url', () async {
      final config = await _read('''
proxy-providers:
  a: {type: http, url: https://example.com/sub}
  b: {type: http, url: https://example.com/sub}
proxy-groups:
  - {name: Proxy, type: select, use: [a, b]}
''');

      expect(config.proxyProviders.single.label, 'a');
      expect(config.proxyGroups.single.use, ['a']);
    });

    test('applies merge keys', () async {
      final config = await _read('''
p: &p
  type: http
  interval: 3600
proxy-providers:
  sub:
    <<: *p
    url: https://example.com/sub
''');

      expect(config.proxyProviders.single.url, 'https://example.com/sub');
    });
  });

  group('rule providers', () {
    test('renames every reference to a moved rule set', () async {
      final config = await _read(
        '''
rule-providers:
  ads: {type: http, url: https://example.com/ads.yaml, behavior: domain}
  cn: {type: http, url: https://example.com/cn.yaml, behavior: domain}
rules:
  - RULE-SET,ads,REJECT
  - AND,((RULE-SET,ads),(NETWORK,UDP)),REJECT
  - RULE-SET,cn,DIRECT
  - MATCH,DIRECT
dns:
  nameserver-policy:
    rule-set:ads,cn: https://dns.example.com/dns-query
  fake-ip-filter: ['rule-set:ads', '+.lan']
sniffer:
  skip-domain: ['rule-set:cn']
''',
        _app(
          ruleProviders: {'https://example.com/cn.yaml': 'China'},
          ruleProviderLabels: {'ads'},
        ),
      );

      expect(config.ruleProviders, [
        (
          label: 'ads(1)',
          url: 'https://example.com/ads.yaml',
          ageSecretKey: '',
          content: '',
        ),
      ]);
      expect(
        [for (final rule in config.rules) rule.rawValue],
        [
          'RULE-SET,ads(1),REJECT',
          'AND,((RULE-SET,ads(1)),(NETWORK,UDP)),REJECT',
          'RULE-SET,China,DIRECT',
          'MATCH,DIRECT',
        ],
      );
      expect(config.overrides.dns.nameserverPolicy.keys, [
        'rule-set:ads(1),China',
      ]);
      expect(config.overrides.dns.fakeIpFilter, ['rule-set:ads(1)', '+.lan']);
      expect(config.overrides.sniffer.skipDomain, ['rule-set:China']);
      expect(config.overrides.ruleSets, {'ads(1)', 'China'});
    });

    test('adds an inline set with its payload', () async {
      final config = await _read('''
rule-providers:
  local: {type: file, path: ./local.yaml, behavior: classical}
  inline: {type: inline, behavior: domain, payload: [+.example.com]}
''');

      expect(config.ruleProviders.first.content, isEmpty);
      expect(loadYaml(config.ruleProviders.last.content), {
        'payload': ['+.example.com'],
      });
    });
  });

  group('proxies and groups', () {
    test('keeps a proxy the app holds as it is under the app name', () async {
      final config = await _read(
        '''
proxies:
  - {name: Hong Kong, type: ss, server: hk.example.com, port: 443}
proxy-groups:
  - {name: Proxy, type: select, proxies: [Hong Kong, DIRECT]}
rules:
  - MATCH,Proxy
''',
        _app(
          proxies: [
            {
              'name': 'HK',
              'type': 'ss',
              'server': 'hk.example.com',
              'port': 443,
            },
          ],
        ),
      );

      expect(config.proxies, isEmpty);
      expect(config.proxyGroups.single.proxies, ['HK', 'DIRECT']);
    });

    test('reads the port a share link writes as text as a number', () async {
      final config = await _read(
        '''
proxies:
  - {name: Hong Kong, type: ss, server: hk.example.com, port: 443}
''',
        _app(
          proxies: [
            {
              'name': 'HK',
              'type': 'ss',
              'server': 'hk.example.com',
              'port': '443',
            },
          ],
        ),
      );

      expect(config.proxies, isEmpty);
    });

    test('takes a proxy keeping an app proxy name, server and credentials '
        'as that proxy, whatever else a share link changed', () async {
      final config = await _read(
        '''
proxies:
  - name: HK
    type: trojan
    server: hk.example.com
    port: 443
    password: secret
    sni: hk.example.com
  - {name: SG, type: trojan, server: sg.example.com, port: 443, password: new}
proxy-groups:
  - {name: Proxy, type: select, proxies: [HK, SG]}
''',
        _app(
          proxies: [
            {
              'name': 'HK',
              'type': 'trojan',
              'server': 'hk.example.com',
              'port': '443',
              'password': 'secret',
              'udp': true,
              'skip-cert-verify': false,
            },
            {
              'name': 'SG',
              'type': 'trojan',
              'server': 'sg.example.com',
              'port': '443',
              'password': 'old',
            },
          ],
        ),
      );

      expect([for (final proxy in config.proxies) proxy['name']], ['SG-01']);
      expect(config.proxyGroups.single.proxies, ['HK', 'SG-01']);
    });

    test('gives the dialers proxies carry to the profile', () async {
      final config = await _read(
        '''
proxies:
  - {name: Hong Kong, type: ss, server: hk.example.com, dialer-proxy: Relay}
  - {name: Relay, type: ss, server: relay.example.com, dialer-proxy: Chain}
proxy-groups:
  - {name: Chain, type: select, proxies: [DIRECT]}
''',
        _app(
          proxies: [
            {
              'name': 'HK',
              'type': 'ss',
              'server': 'hk.example.com',
              'dialer-proxy': 'Old',
            },
          ],
        ),
      );

      expect(config.proxies, [
        {'name': 'Relay', 'type': 'ss', 'server': 'relay.example.com'},
      ]);
      expect(config.dialers, {'HK': 'Relay', 'Relay': 'Chain'});
    });

    test('moves a proxy and a group off the names of app proxies', () async {
      final config = await _read(
        '''
proxies:
  - {name: HK, type: ss, server: new.example.com, port: 443}
  - {name: SG, type: ss, server: sg.example.com, dialer-proxy: Auto}
proxy-groups:
  - {name: Auto, type: url-test, proxies: [HK]}
  - {name: Proxy, type: select, proxies: [Auto, SG]}
rules:
  - DOMAIN,example.com,Auto
ntp: {enable: true, dialer-proxy: Auto}
''',
        _app(
          proxies: [
            {'name': 'HK', 'type': 'ss', 'server': 'old.example.com'},
            {'name': 'Auto', 'type': 'ss', 'server': 'auto.example.com'},
          ],
        ),
      );

      expect(
        [for (final proxy in config.proxies) proxy['name']],
        ['HK-01', 'SG'],
      );
      expect(config.proxies.last, isNot(contains('dialer-proxy')));
      expect(config.dialers, {'SG': 'Auto-01'});
      expect(
        [for (final group in config.proxyGroups) group.name],
        ['Auto-01', 'Proxy'],
      );
      expect(
        [for (final group in config.proxyGroups) group.proxies],
        [
          ['HK-01'],
          ['Auto-01', 'SG'],
        ],
      );
      expect(config.rules.single.ruleTarget, 'Auto-01');
      expect(config.overrides.ntp.dialerProxy, 'Auto-01');
    });

    test('moves a proxy, not a group, off another profile\'s groups', () async {
      final config = await _read('''
proxies:
  - {name: Auto, type: ss, server: new.example.com}
proxy-groups:
  - {name: Proxy, type: select, proxies: [Auto]}
rules:
  - MATCH,Proxy
''', _app(groupNames: {'Auto', 'Proxy'}));

      expect([for (final proxy in config.proxies) proxy['name']], ['Auto-01']);
      expect(config.proxyGroups.single.name, 'Proxy');
      expect(config.proxyGroups.single.proxies, ['Auto-01']);
    });

    test('worker and main isolate agree on linked sections', () async {
      const source = '''
proxies:
  - {name: B, type: trojan, server: a.test, port: '443', password: first}
  - {name: A, type: trojan, server: a.test, port: 443, password: second, dialer-proxy: G}
  - {name: A-01, type: ss, server: other.test}
proxy-groups:
  - {name: G, type: select, proxies: [A, B], default-selected: A}
rules:
  - MATCH,G
dns:
  nameserver: [https://dns.test/query#G]
ntp: {dialer-proxy: G}
''';
      final app = _app(proxies: [
        {
          'name': 'A',
          'type': 'trojan',
          'server': 'a.test',
          'port': 443,
          'password': 'first',
        },
        {'name': 'G', 'type': 'ss', 'server': 'existing.test'},
      ]);
      final expected = await _read(source, app);
      final actual = await compute(_nativeImport, (
        bytes: utf8.encode(source),
        app: app,
      ));
      expect(actual.proxies, expected.proxies);
      expect(actual.proxies.first['name'], 'A-02');
      expect(actual.dialers, {'A-02': 'G-01'});
      expect(actual.proxyGroups, expected.proxyGroups);
      expect(actual.rules, expected.rules);
      expect(actual.overrides, expected.overrides);
      expect(actual.overrides.dns.nameserver, ['https://dns.test/query#G-01']);
    });

    test('batch renaming keeps references and survives reimport', () async {
      final bytes = utf8.encode([
        'proxies:',
        for (var i = 0; i < 1000; i++)
          '  - {name: HK, type: ss, server: node$i.test, dialer-proxy: G}',
        '  - {name: HK-01, type: ss, server: reserved.test}',
        'proxy-groups:',
        '  - {name: G, type: select, proxies: [HK, HK-01]}',
        'rules:',
        '  - MATCH,G',
      ].join('\n'));
      final app = _app(proxies: [
        {'name': 'G', 'type': 'ss', 'server': 'existing.test'},
      ]);
      final imported = await compute(_nativeImport, (
        bytes: bytes,
        app: app,
      ));
      expect(imported.proxies.first['name'], 'HK');
      expect(imported.proxies[1]['name'], 'HK-02');
      expect(imported.proxies[999]['name'], 'HK-1000');
      expect(imported.proxyGroups.single.proxies, ['HK', 'HK-01']);
      expect(imported.dialers['HK-1000'], 'G-01');
      expect(imported.rules.single.ruleTarget, 'G-01');
      final again = await compute(_nativeImport, (
        bytes: bytes,
        app: _app(proxies: [...app.proxies, ...imported.proxies]),
      ));
      expect(again.proxies, isEmpty);
      expect(again.dialers, imported.dialers);
    });

    test('moves a name the file repeats off its first holder', () async {
      final config = await _read('''
proxies:
  - {name: A, type: ss, server: a.example.com, dialer-proxy: G}
  - {name: A, type: ss, server: b.example.com}
proxy-groups:
  - {name: G, type: select, proxies: [A]}
  - {name: G, type: select, proxies: [DIRECT]}
rules:
  - MATCH,G
''');

      expect(
        [for (final proxy in config.proxies) proxy['name']],
        ['A', 'A-01'],
      );
      expect(
        [for (final group in config.proxyGroups) group.name],
        ['G', 'G-01'],
      );
      expect(config.proxyGroups.first.proxies, ['A']);
      expect(config.dialers, {'A': 'G'});
      expect(config.rules.single.ruleTarget, 'G');
    });

    test('moves a proxy off a name the Core keeps, but not a group', () async {
      final config = await _read('''
proxies:
  - {name: GLOBAL, type: ss, server: a.example.com}
proxy-groups:
  - {name: GLOBAL, type: select, proxies: [DIRECT]}
''');

      expect(
        [for (final proxy in config.proxies) proxy['name']],
        ['GLOBAL-01'],
      );
      expect(config.proxyGroups.single.name, 'GLOBAL');
    });

    test(
      'drops include-all-providers and keeps the proxies of include-all',
      () async {
        final config = await _read('''
proxy-groups:
  - {name: All, type: select, include-all: true}
  - {name: Providers, type: select, include-all-providers: true}
''');

        final [all, providers] = config.proxyGroups;
        expect(all.includeAll, isNull);
        expect(all.includeAllProxies, isTrue);
        expect(all.includeAllProviders, isNull);
        expect(providers.includeAllProviders, isNull);
        expect(providers.includeAllProxies, isNull);
      },
    );

    test('renames the proxies DNS servers dial through', () async {
      final config = await _read(
        '''
proxies:
  - {name: Auto, type: ss, server: new.example.com}
  - {name: TS, type: tailscale}
dns:
  nameserver:
    - https://dns.example.com/dns-query#Auto
    - tls://1.1.1.1#Auto&h3=true
    - ts://TS
    - https://dns.example.com/dns-query#DIRECT
  nameserver-policy:
    '+.example.com': https://dns.example.com/dns-query#Auto
''',
        _app(
          proxies: [
            {'name': 'Auto', 'type': 'ss', 'server': 'old.example.com'},
            {'name': 'TS', 'type': 'ss', 'server': 'ts.example.com'},
          ],
        ),
      );
      final dns = config.overrides.dns;

      expect(dns.nameserver, [
        'https://dns.example.com/dns-query#Auto-01',
        'tls://1.1.1.1#Auto-01&h3=true',
        'ts://TS-01',
        'https://dns.example.com/dns-query#DIRECT',
      ]);
      expect(dns.nameserverPolicy, {
        '+.example.com': 'https://dns.example.com/dns-query#Auto-01',
      });
    });

    test('leaves ids for the caller to assign', () async {
      final config = await _read('''
proxy-groups:
  - {name: Proxy, type: select, proxies: [DIRECT]}
rules:
  - MATCH,Proxy
''');

      expect(config.proxyGroups.single.id, 0);
      expect(config.rules.single.id, 0);
    });
  });

  group('overrides', () {
    test('takes the sections the profile can hold', () async {
      final config = await _read('''
dns:
  enable: true
  enhanced-mode: fake-ip
  nameserver: [https://dns.example.com/dns-query]
  unknown-key: 1
sniffer:
  enable: true
  sniff:
    tls: {ports: [443]}
tun:
  enable: true
  exclude-interface: [docker0]
''');
      final overrides = config.overrides;

      expect(overrides.dnsOverrideKeys, {
        DnsOverrideKey.enable,
        DnsOverrideKey.enhancedMode,
        DnsOverrideKey.nameserver,
      });
      expect(overrides.dns.nameserver, ['https://dns.example.com/dns-query']);
      expect(overrides.snifferOverrideKeys, {
        SnifferOverrideKey.enable,
        SnifferOverrideKey.sniffTls,
      });
      expect(overrides.sniffer.sniff['TLS']?.ports, ['443']);
      expect(overrides.tunOverrideKeys, {TunOverrideKey.excludeInterface});
      expect(overrides.tun.excludeInterface, ['docker0']);
      expect(overrides.ntpOverrideKeys, isEmpty);
    });
  });

  group('refuses', () {
    test('a file that is not a config', () async {
      await expectLater(_read('- a\n- b\n'), throwsA(_issue(.unreadable)));
      await expectLater(_read('name: value\n'), throwsA(_issue(.unreadable)));
      await expectLater(_read('proxies: [\n'), throwsA(_issue(.unreadable)));
    });

    test('a rule of a type the app does not know', () async {
      await expectLater(
        _read('rules:\n  - UNKNOWN,a,DIRECT\n'),
        throwsA(_issue(.ruleType, item: 'UNKNOWN,a,DIRECT')),
      );
    });

    test('keeps Smart groups and names an unsupported group', () async {
      final config = await _read('proxy-groups:\n  - {name: Smart, type: smart, proxies: [DIRECT]}\n');
      expect(config.proxyGroups.single.type, GroupType.Smart);
      await expectLater(
        _read('proxy-groups:\n  - {name: Unknown, type: unsupported}\n'),
        throwsA(_issue(.entry, item: 'Unknown')),
      );
    });
  });

  group('importing into a custom profile', () {
    const profileId = 1;
    const custom = Profile(
      id: profileId,
      label: 'Custom',
      type: ProfileType.custom,
      autoUpdateDuration: Duration.zero,
    );
    const hongKong = CustomProxy(
      id: 5,
      definition: {'name': 'HK', 'type': 'ss', 'server': 'hk.example.com'},
    );

    late Directory home;
    late db.Database testDatabase;
    late ProviderContainer container;
    late List<String> compiledUrls;

    setUp(() async {
      await AppLocalizations.load(const Locale('en'));
      home = Directory.systemTemp.createTempSync('funclash-custom-import-');
      AppPath.supportDirectory = () async => home.path;
      AppPath.temporaryDirectory = () async => home.path;
      AppPath.cacheDirectory = () async => home.path;
      AppPath.downloadDirectory = () async => home.path;
      testDatabase = db.Database('${home.path}/database.sqlite');
      db.database = testDatabase;
      await testDatabase.profilesDao.put(custom);
      await testDatabase.customProxiesDao.put(hongKong.copyWith(order: 'a0'));
      await testDatabase.proxyGroupsDao.put(
        const ProxyGroup(
          id: 7,
          name: 'Old',
          type: GroupType.Selector,
          proxies: ['HK'],
          order: 'a0',
        ).copyWith(profileId: profileId),
      );
      await testDatabase.rulesDao.putRule(
        const Rule(id: 8, ruleAction: RuleAction.MATCH, ruleTarget: 'Old'),
        profileId: profileId,
      );
      await testDatabase.proxyDialersDao.put(
        const ProxyDialer(
          profileId: profileId,
          proxyId: 5,
          target: 'Old',
        ),
      );
      compiledUrls = [];
      final core = _MockCoreHandlerInterface();
      when(() => core.validateConfig(any())).thenAnswer((_) async => '');
      when(() => core.compileRuleSet(any(), url: any(named: 'url'))).thenAnswer(
        (invocation) async {
          compiledUrls.add(invocation.namedArguments[#url] as String);
          return (
            behavior: RuleProviderBehavior.classical,
            format: RuleProviderFormat.text,
          );
        },
      );
      container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        ],
      );
      globalState.container = container;
      container
        ..listen(profilesProvider, (_, _) {})
        ..listen(customProxiesProvider, (_, _) {})
        ..listen(clashProvidersProvider, (_, _) {})
        ..listen(proxyGroupsProvider(profileId), (_, _) {})
        ..listen(profileRulesProvider(profileId), (_, _) {})
        ..listen(proxyDialersProvider(profileId), (_, _) {});
      await container.read(profilesStreamProvider.future);
      await pumpEventQueue();
    });

    tearDown(() async {
      container.dispose();
      await testDatabase.close();
      home.deleteSync(recursive: true);
    });

    test('replaces the profile and adds what it brings to the app', () async {
      final action = container.read(profilesActionProvider.notifier);
      final config = await action.readCustomImport(
        profileId,
        utf8.encode('''
proxy-providers:
  local: {type: file, path: ./local.yaml}
rule-providers:
  ads: {type: http, url: https://example.com/ads.txt}
proxies:
  - {name: SG, type: ss, server: sg.example.com, dialer-proxy: HK}
proxy-groups:
  - {name: Proxy, type: select, proxies: [SG, HK], use: [local]}
rules:
  - RULE-SET,ads,REJECT
  - MATCH,Proxy
dns:
  enable: true
'''),
      );

      await action.importCustomProfile(profileId, config);
      await pumpEventQueue();

      final local = container
          .read(profilesProvider)
          .singleWhere((profile) => profile.label == 'local');
      expect(local.type, ProfileType.file);
      expect(local.lastUpdateDate, isNotNull);
      expect(await readPathAsStringOrEmpty(await local.path), isEmpty);
      expect(
        [
          for (final provider
              in await testDatabase.clashProvidersDao.query().get())
            (provider.label, provider.url),
        ],
        [('ads', 'https://example.com/ads.txt')],
      );
      expect(compiledUrls, ['https://example.com/ads.txt']);
      final proxies = await testDatabase.customProxiesDao.query().get();
      expect([for (final proxy in proxies) proxy.name], ['HK', 'SG']);
      final groups = await testDatabase.proxyGroupsDao.query(profileId).get();
      expect([for (final group in groups) group.name], ['Proxy']);
      expect(groups.single.proxies, ['SG', 'HK']);
      expect(groups.single.use, ['local']);
      expect(
        [
          for (final rule
              in await testDatabase.rulesDao.queryProfileRules(profileId).get())
            rule.rawValue,
        ],
        ['RULE-SET,ads,REJECT', 'MATCH,Proxy'],
      );
      expect(await testDatabase.proxyDialersDao.query(profileId).get(), [
        ProxyDialer(
          profileId: profileId,
          proxyId: proxies.last.id,
          target: 'HK',
        ),
      ]);
      expect(
        container.read(profileProvider(profileId))?.overrides.dnsOverrideKeys,
        {DnsOverrideKey.enable},
      );
    });

    test('takes an app proxy carrying a dialer for the same proxy and gives '
        'the dialer to the profile', () async {
      await testDatabase.customProxiesDao.put(
        hongKong
            .copyWith(
              definition: {...hongKong.definition, 'dialer-proxy': 'Old'},
            )
            .copyWith(order: 'a0'),
      );
      await pumpEventQueue();
      final action = container.read(profilesActionProvider.notifier);
      final config = await action.readCustomImport(
        profileId,
        utf8.encode('''
proxies:
  - {name: Hong Kong, type: ss, server: hk.example.com, dialer-proxy: Relay}
proxy-groups:
  - {name: Relay, type: select, proxies: [DIRECT]}
  - {name: Proxy, type: select, proxies: [Hong Kong]}
'''),
      );

      await action.importCustomProfile(profileId, config);
      await pumpEventQueue();

      expect(
        [
          for (final proxy in await testDatabase.customProxiesDao.query().get())
            proxy.id,
        ],
        [hongKong.id],
      );
      expect(await testDatabase.proxyDialersDao.query(profileId).get(), [
        ProxyDialer(
          profileId: profileId,
          proxyId: hongKong.id,
          target: 'Relay',
        ),
      ]);
    });

    test('rejects loops before replacing the existing profile', () async {
      final action = container.read(profilesActionProvider.notifier);
      await expectLater(
        action.readCustomImport(profileId, utf8.encode(
          'proxy-groups: [{name: A, type: select, proxies: [A]}]',
        )),
        throwsA(isA<MessageException>()),
      );
      expect((await testDatabase.proxyGroupsDao.query(profileId).get()).single.name, 'Old');
    });

    test('reports what it cannot read in the app language', () async {
      final action = container.read(profilesActionProvider.notifier);

      await expectLater(
        action.readCustomImport(
          profileId,
          utf8.encode('rules:\n  - UNKNOWN,a,DIRECT\n'),
        ),
        throwsA(
          isA<MessageException>().having(
            (error) => error.message,
            'message',
            currentAppLocalizations.failedItem(
              'UNKNOWN,a,DIRECT',
              currentAppLocalizations.ruleTextInvalid,
            ),
          ),
        ),
      );
      await expectLater(
        action.readCustomImport(profileId, utf8.encode('name: value\n')),
        throwsA(
          isA<MessageException>().having(
            (error) => error.message,
            'message',
            currentAppLocalizations.importConfigInvalid,
          ),
        ),
      );
    });
  });
}

typedef ImportedProvider = ({
  String label,
  String url,
  String ageSecretKey,
  String content,
});

typedef ProviderSource = ({String url, String ageSecretKey});

typedef CustomImportApp = ({
  Set<String> profileLabels,
  Map<ProviderSource, String> profileSources,
  Set<String> ruleProviderLabels,
  Map<ProviderSource, String> ruleProviderSources,
  List<Map<String, dynamic>> proxies,
  Set<String> groupNames,
});

enum CustomImportIssue { unreadable, ruleType, entry }

final class CustomImportException implements Exception {
  final CustomImportIssue issue;
  final String item;
  final String detail;

  const CustomImportException(this.issue, {this.item = '', this.detail = ''});

  @override
  String toString() => 'CustomImportException(${issue.name}, $item, $detail)';
}

class CustomProfileImport {
  final List<ImportedProvider> proxyProviders;
  final List<ImportedProvider> ruleProviders;
  final List<Map<String, dynamic>> proxies;
  final Map<String, String> dialers;
  final List<ProxyGroup> proxyGroups;
  final List<Rule> rules;
  final ProfileOverrides overrides;

  const CustomProfileImport({
    required this.proxyProviders,
    required this.ruleProviders,
    required this.proxies,
    required this.dialers,
    required this.proxyGroups,
    required this.rules,
    required this.overrides,
  });
}

Future<CustomProfileImport> readCustomProfileImport(
  ({Uint8List bytes, CustomImportApp app}) input,
) async {
  if (!isRustRuntimeReady) await initRustRuntime();
  final app = input.app;
  final response = await planProxyImport(
    bytes: input.bytes,
    request: jsonEncode({
      'profiles': _directory(app.profileLabels, app.profileSources),
      'ruleProviders': _directory(
        app.ruleProviderLabels,
        app.ruleProviderSources,
      ),
      'proxies': app.proxies,
      'groupNames': app.groupNames.toList(),
      ...customImportCapabilities(),
    }),
  );
  if (response == null) {
    throw const CustomImportException(CustomImportIssue.unreadable);
  }
  final result = jsonDecode(response) as Map<String, dynamic>;
  if (result['invalidRule'] case final String line) {
    throw CustomImportException(CustomImportIssue.ruleType, item: line);
  }
  return CustomProfileImport(
    proxyProviders: _providers(result['proxyProviders'] as List),
    ruleProviders: _providers(result['ruleProviders'] as List),
    proxies: List<Map<String, dynamic>>.from(result['proxies'] as List),
    dialers: Map<String, String>.from(result['dialers'] as Map),
    proxyGroups: [
      for (final group in (result['groups'] as List).cast<Map<String, dynamic>>())
        _decodeEntry(group['name'] as String, () => ProxyGroup.fromJson(group)),
    ],
    rules: [
      for (final rule in (result['rules'] as List).cast<Map<String, dynamic>>())
        Rule.fromJson(rule),
    ],
    overrides: _overrides(result['overrides'] as Map<String, dynamic>),
  );
}

Map<String, Object> _directory(
  Set<String> labels,
  Map<ProviderSource, String> sources,
) => {
  'labels': labels.toList(),
  'sources': [
    for (final MapEntry(:key, :value) in sources.entries)
      [key.url, key.ageSecretKey, value],
  ],
};

List<ImportedProvider> _providers(List<dynamic> entries) => [
  for (final item in entries)
    (
      label: item['label'] as String,
      url: item['url'] as String,
      ageSecretKey: item['ageSecretKey'] as String,
      content: item['content'] as String,
    ),
];

ProfileOverrides _overrides(Map<String, dynamic> parts) {
  final keys = ProfileOverrides.fromJson({
    for (final entry in parts.entries)
      if (entry.key.endsWith('-override-keys')) entry.key: entry.value,
  });
  return keys.copyWith(
    dns: _decodeEntry('DNS', () => Dns.fromJson(parts['dns'] ?? {})),
    ntp: _decodeEntry('NTP', () => Ntp.fromJson(parts['ntp'] ?? {})),
    sniffer: _decodeEntry(
      'Sniffer',
      () => Sniffer.fromJson(parts['sniffer'] ?? {}),
    ),
    tun: _decodeEntry('TUN', () => ProfileTun.fromJson(parts['tun'] ?? {})),
    proxyProviders: {
      for (final entry in (parts['proxy-providers'] as Map<String, dynamic>).entries)
        entry.key: _decodeEntry(
          entry.key,
          () => ProxyProviderOptions.fromJson(entry.value),
        ),
    },
  );
}

T _decodeEntry<T>(String item, T Function() decode) {
  try {
    return decode();
  } catch (error) {
    throw CustomImportException(
      CustomImportIssue.entry,
      item: item,
      detail: compactError(error),
    );
  }
}
