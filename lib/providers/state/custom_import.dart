part of '../state.dart';

/// An empty [url] is a local provider, saved with [content].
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

/// What a config brings to a custom profile, its names moved off the app's:
/// a provider whose source the app has is used under the app's label, a proxy
/// the app holds unchanged under the app's name, one keeping an app proxy's
/// name, server and credentials as that proxy, and any other name the app
/// already uses takes a free one, with every reference to it following.
/// A name the config repeats keeps its references on its first holder.
///
/// Groups and rules carry id 0, since snowflake ids made on another isolate
/// can repeat the UI isolate's.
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
      'reserved': reservedCustomProxyNames.toList(),
      'actions': [for (final action in RuleAction.values) action.value],
      'overrides': {
        'dns': [for (final key in DnsOverrideKey.values) key.path],
        'ntp': [for (final key in NtpOverrideKey.values) key.path],
        'sniffer': [for (final key in SnifferOverrideKey.values) key.path],
        'tun': [for (final key in TunOverrideKey.values) key.path],
      },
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
