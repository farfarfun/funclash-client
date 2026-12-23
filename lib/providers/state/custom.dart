part of '../state.dart';

@riverpod
Set<String> appProviderNames(Ref ref, ProviderKind kind) {
  return switch (kind) {
    ProviderKind.proxy =>
      ref
          .watch(
            profileProvidersProvider.select(
              (state) => SelectValue(state.keys.toSet()),
            ),
          )
          .value,
    ProviderKind.rule =>
      ref
          .watch(
            clashProvidersProvider.select(
              (state) => SelectValue({
                for (final provider in state.value ?? const <ClashProvider>[])
                  provider.label,
              }),
            ),
          )
          .value,
  };
}

/// Null until every source loads, so no check reads a loading one as empty.
@riverpod
CustomProfileData? customProfileData(Ref ref, int profileId) {
  final groups = ref
      .watch(
        proxyGroupsProvider(profileId).select((state) {
          return SelectValue(state.value);
        }),
      )
      .value;
  final appProxies = ref.watch(customProxiesProvider).value;
  final profileDialers = ref.watch(proxyDialersProvider(profileId)).value;
  final ruleProvidersLoaded = ref.watch(
    clashProvidersProvider.select((state) => state.hasValue),
  );
  final proxyProviders = ref.watch(
    appProviderNamesProvider(ProviderKind.proxy),
  );
  final ruleProviders = ref.watch(appProviderNamesProvider(ProviderKind.rule));
  if (groups == null ||
      appProxies == null ||
      profileDialers == null ||
      !ruleProvidersLoaded) {
    return null;
  }
  return CustomProfileData(
    proxyProviders: proxyProviders,
    ruleProviders: ruleProviders,
    proxyGroups: groups,
    ruleTargets: {
      ...RuleTarget.baseTargets,
      ...groups.map((item) => item.name),
    },
    proxies: {for (final proxy in appProxies) proxy.name},
    dialers: {
      for (final proxy in appProxies) proxy.name: ?profileDialers[proxy.id],
    },
  );
}

@riverpod
bool customProfileTargetIsValid(Ref ref, int profileId, String? target) {
  return ref.watch(
    customProfileDataProvider(
      profileId,
    ).select((state) => state == null || state.validTargets.contains(target)),
  );
}

@riverpod
bool customProfileProxyProviderIsValid(
  Ref ref,
  int profileId,
  String? providerName,
) {
  return ref.watch(
    customProfileDataProvider(
      profileId,
    ).select((state) => state?.proxyProviders.contains(providerName) ?? true),
  );
}

@riverpod
bool customProfileRuleProviderIsValid(
  Ref ref,
  int profileId,
  String? providerName,
) {
  return ref.watch(
    customProfileDataProvider(
      profileId,
    ).select((state) => state?.ruleProviders.contains(providerName) ?? true),
  );
}

/// Names the core registers before any proxy is parsed, so neither a proxy nor
/// a group can take one.
const reservedProxyNames = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'COMPATIBLE',
  'PASS',
  'PASS-RULE',
};

/// A group may take GLOBAL to stand in for the core's own selector, while a
/// proxy of that name is shadowed by the selector.
const reservedCustomProxyNames = {...reservedProxyNames, 'GLOBAL'};

Duration? _noRetry(int retryCount, Object error) => null;

const _definitionEquality = DeepCollectionEquality();

/// Lives with the list, as a verdict can rest on a file such as an ssh key.
@riverpod
Map<Map<String, dynamic>, String> customProxyVerdicts(Ref ref) => LinkedHashMap(
  equals: _definitionEquality.equals,
  hashCode: _definitionEquality.hash,
);

@Riverpod(retry: _noRetry)
Future<Map<int, String>> customProxyCoreErrors(Ref ref) async {
  final proxies = ref
      .watch(
        customProxiesProvider.select(
          (state) => SelectValue(state.value ?? const <CustomProxy>[]),
        ),
      )
      .value;
  final verdicts = ref.watch(customProxyVerdictsProvider);
  if (proxies.isEmpty) {
    return const {};
  }
  final unchecked = [
    for (final proxy in proxies)
      if (!verdicts.containsKey(proxy.definition)) proxy.definition,
  ];
  if (unchecked.isNotEmpty) {
    final results = await ref
        .read(coreHandlerProvider)
        .validateProxies(unchecked);
    for (final (index, message) in results.indexed) {
      verdicts[unchecked[index]] = message;
    }
  }
  return {
    for (final proxy in proxies)
      if (verdicts[proxy.definition] case final message?
          when message.isNotEmpty)
        proxy.id: message,
  };
}

@riverpod
Map<int, List<CustomIssue>> customProxyListIssues(Ref ref) {
  final proxies =
      ref.watch(customProxiesProvider).value ?? const <CustomProxy>[];
  final coreErrors =
      ref.watch(customProxyCoreErrorsProvider).value ?? const <int, String>{};
  final groupNames =
      ref.watch(customGroupNamesProvider).value ?? const <String>{};
  if (proxies.isEmpty) return const {};
  return _proxyIssues(proxies, groupNames, coreErrors);
}

Object? _links(String action, Map<String, Object?> input) =>
    jsonDecode(profileDecision(request: jsonEncode({
      'op': 'links',
      'action': action,
      ...input,
    })));

Map<int, List<CustomIssue>> _proxyIssues(
  Iterable<CustomProxy> proxies,
  Set<String> groups,
  Map<int, String> errors,
) => _indexedIssues(_links('issues', {
  'proxies': [for (final p in proxies) [p.id, p.name, errors[p.id]]],
  'reserved': reservedCustomProxyNames.toList(),
  'groups': groups.toList(),
}) as Map<String, dynamic>);

List<CustomIssue> customProxyIssues(
  CustomProxy proxy, {
  required Iterable<CustomProxy> proxies,
  required Set<String> groupNames,
  String? coreError,
}) => _proxyIssues(
  [for (final item in proxies) if (item.id != proxy.id) item, proxy],
  groupNames,
  {proxy.id: ?coreError},
)[proxy.id] ?? const [];

List<CustomProxy> importedCustomProxies(
  List<Map<String, dynamic>> definitions, {
  required Iterable<CustomProxy> existing,
  required Set<String> groupNames,
}) {
  final rows = _links('import', {
    'definitions': definitions,
    'reserved': [
      ...reservedCustomProxyNames,
      ...groupNames,
      for (final proxy in existing) proxy.name,
    ],
  }) as List;
  return [for (final row in rows) CustomProxy.fromDefinition(row)];
}

typedef ShareLinkLine = ({int line, String link});

Map<String, dynamic> withUnlinkedFields(
  Map<String, dynamic> next, {
  required Map<String, dynamic> previous,
  required Map<String, dynamic>? linked,
}) => _links('preserve', {
  'next': next, 'previous': previous, 'linked': linked,
}) as Map<String, dynamic>;

class ShareLinkEdit {
  final List<CustomProxy> previous;
  final List<String> links;
  final List<dynamic> _lines;
  final Map<int, String> droppedLinks;

  const ShareLinkEdit._(this.previous, this.links, this._lines, this.droppedLinks);

  factory ShareLinkEdit.read(
    String text, {
    required List<CustomProxy> previous,
    required List<String> links,
  }) {
    final plan = _links('read', {'text': text, 'links': links}) as Map;
    return ShareLinkEdit._(previous, links, plan['lines'], {
      for (final i in plan['dropped']) previous[i].id: links[i],
    });
  }

  static String textOf(List<String> links) =>
      links.where((link) => link.isNotEmpty).join('\n');

  List<ShareLinkLine> get pending => [
    for (final row in _lines)
      if (row[2] == null) (line: row[0] as int, link: row[1] as String),
  ];

  List<CustomProxy> apply(
    Map<int, List<Map<String, dynamic>>> decoded, {
    required Set<String> groupNames,
    Map<int, Map<String, dynamic>> linked = const {},
  }) {
    final rows = _links('apply', {
      'previous': [for (final p in previous) p.definition],
      'links': links,
      'lines': _lines,
      'reserved': [...reservedCustomProxyNames, ...groupNames],
      'decoded': {for (final e in decoded.entries) e.key.toString(): e.value},
      'linked': {
        for (final (i, p) in previous.indexed) i.toString(): ?linked[p.id],
      },
    }) as List;
    return [
      for (final row in rows)
        if (row is int) previous[row] else _edited(row),
    ];
  }

  CustomProxy _edited(Map<String, dynamic> row) {
    final index = row['index'] as int?;
    final kept = index == null ? null : previous[index];
    final proxy = CustomProxy.fromDefinition(row['definition'], id: kept?.id);
    if (kept == null) return proxy;
    return proxy.copyWith(emptyOptions: {
      for (final field in kept.emptyOptions)
        if (kept.valueOf(field) == null) field,
    });
  }
}

String copiedProxyName(String name, Set<String> taken) {
  final copy = _links('copy', {'name': name, 'reserved': taken.toList()}) as String;
  taken.add(copy);
  return copy;
}

Object? _graph(Map<String, Object?> input) => jsonDecode(
  profileDecision(request: jsonEncode({'op': 'graph', ...input})),
);

Map<String, Object?> _graphData(CustomProfileData data) => {
  'groups': data.proxyGroups,
  'dialers': data.dialers,
  'targets': data.ruleTargets.toList(),
  'proxies': data.proxies.toList(),
  'providers': data.proxyProviders.toList(),
  'ruleProviders': data.ruleProviders.toList(),
  'reserved': reservedProxyNames.toList(),
};

Set<String> dialerLoop(
  String target,
  Iterable<ProxyGroup> groups, {
  required String proxy,
  Map<String, String> dialers = const {},
}) => blockedDialers(groups, proxy: proxy, dialers: dialers, target: target);

Set<String> blockedDialers(
  Iterable<ProxyGroup> groups, {
  required String proxy,
  required Map<String, String> dialers,
  String? target,
}) => (_graph({
  'groups': groups.toList(),
  'dialers': dialers,
  'proxy': proxy,
  'target': target,
  'probe': true,
}) as List).cast<String>().toSet();

List<Map<String, dynamic>> appProxiesPayload(
  Iterable<CustomProxy> proxies, {
  required Map<int, String> dialers,
  required List<ProxyGroup> groups,
}) => (_graph({
  'definitions': [for (final proxy in proxies) proxy.definition],
  'dialers': {
    for (final proxy in proxies) proxy.name: ?dialers[proxy.id],
  },
  'groups': groups,
}) as List).cast<Map<String, dynamic>>();

List<CustomIssue> _issues(Object? rows) => [
  for (final row in rows as List? ?? const [])
    switch (row[0]) {
      'coreRejected' => CustomIssue.coreRejected(row[1]),
      'emptyName' => const CustomIssue.emptyName(),
      'reservedName' => CustomIssue.reservedName(row[1]),
      'duplicateName' => CustomIssue.duplicateName(row[1]),
      'noProxySource' => const CustomIssue.noProxySource(),
      'missingProxies' => CustomIssue.missingProxies((row[1] as List).cast<String>()),
      'missingProviders' => CustomIssue.missingProviders((row[1] as List).cast<String>()),
      'groupLoop' => CustomIssue.groupLoop((row[1] as List).cast<String>()),
      'invalidEmptyFallback' => CustomIssue.invalidEmptyFallback(row[1]),
      'invalidPayload' => CustomIssue.invalidPayload(RulePayloadError.values.byName(row[1])),
      'missingRuleSet' => CustomIssue.missingRuleSet(row[1]),
      'missingSubRule' => CustomIssue.missingSubRule(row[1]),
      'missingTarget' => CustomIssue.missingTarget(row[1]),
      'missingDialer' => CustomIssue.missingDialer(row[1]),
      'dialerLoop' => CustomIssue.dialerLoop(row[1], row[2]),
      _ => throw const FormatException('Unknown profile issue'),
    },
];

Map<int, List<CustomIssue>> _indexedIssues(Map<String, dynamic> items) =>
    items.map((key, value) => MapEntry(int.parse(key), _issues(value)));

List<CustomIssue> proxyDialerIssues(
  CustomProxy proxy,
  String? target,
  CustomProfileData data,
) => target == null ? const [] : _issues(_graph({
  ..._graphData(data),
  'proxy': proxy.name,
  'target': target,
}));

List<CustomIssue> proxyGroupIssues(ProxyGroup group, CustomProfileData data) {
  final result = _graph({..._graphData(data), 'group': group}) as Map;
  return _issues(result['groups'][group.id.toString()]);
}

List<CustomIssue> customRuleIssues(Rule rule, CustomProfileData data) =>
    _ruleIssues([rule], data)[rule.id] ?? const [];

Map<int, List<CustomIssue>> _ruleIssues(List<Rule> rules, CustomProfileData data) {
  final result = _graph({
    ..._graphData(data),
    'rules': rules,
    'rulesOnly': true,
  }) as Map;
  return _indexedIssues(result['rules']);
}

@riverpod
Map<int, List<CustomIssue>> profileRuleIssues(Ref ref, int profileId) {
  final data = ref.watch(customProfileDataProvider(profileId));
  final rules = ref.watch(profileRulesProvider(profileId)).value;
  if (data == null || rules == null || rules.isEmpty) return const {};
  return _ruleIssues(rules, data);
}

@riverpod
CustomProfileIssues customProfileIssues(Ref ref, int profileId) {
  final data = ref.watch(customProfileDataProvider(profileId));
  final appProxies =
      ref.watch(customProxiesProvider).value ?? const <CustomProxy>[];
  final overrides = ref.watch(
    profileProvider(
      profileId,
    ).select((profile) => profile?.overrides ?? const ProfileOverrides()),
  );
  if (data == null) {
    return const CustomProfileIssues();
  }
  final result = _graph({
    ..._graphData(data),
    if (overrides.customDnsEnabled) 'dns': overrides.dnsProxies.toList(),
    if (overrides.customNtpEnabled) 'ntp': overrides.ntpProxy,
  }) as Map;
  final dialers = result['dialers'] as Map;
  return CustomProfileIssues(
    proxyGroups: _indexedIssues(result['groups']),
    rules: ref.watch(profileRuleIssuesProvider(profileId)),
    dialers: {
      for (final proxy in appProxies)
        if (dialers[proxy.name] case final issues?) proxy.id: _issues(issues),
    },
    dns: _issues(result['dns']),
    ntp: _issues(result['ntp']),
  );
}

@Riverpod(name: 'proxyGroupProvider')
class ProxyGroupProvider extends _$ProxyGroupProvider
    with AutoDisposeNotifierMixin {
  @override
  ProxyGroup build() {
    throw StateError('proxyGroupProvider must be overridden before it is read');
  }
}

@Riverpod(name: 'customProxyProvider')
class CustomProxyProvider extends _$CustomProxyProvider
    with AutoDisposeNotifierMixin {
  @override
  CustomProxy build() {
    throw StateError(
      'customProxyProvider must be overridden before it is read',
    );
  }
}

@Riverpod(name: 'proxyProviderOptionsProvider')
class ProxyProviderOptionsProvider extends _$ProxyProviderOptionsProvider
    with AutoDisposeNotifierMixin {
  @override
  ProxyProviderOptions build() {
    throw StateError(
      'proxyProviderOptionsProvider must be overridden before it is read',
    );
  }
}

@Riverpod(name: 'ruleProvider')
class RuleProvider extends _$RuleProvider with AutoDisposeNotifierMixin {
  @override
  Rule build() {
    throw StateError('ruleProvider must be overridden before it is read');
  }
}
