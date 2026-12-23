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
  final byName = <String, List<CustomProxy>>{};
  for (final proxy in proxies) {
    byName.putIfAbsent(proxy.name, () => []).add(proxy);
  }
  return {
    for (final proxy in proxies)
      if (customProxyIssues(
            proxy,
            proxies: byName[proxy.name]!,
            groupNames: groupNames,
            coreError: coreErrors[proxy.id],
          )
          case final issues when issues.isNotEmpty)
        proxy.id: issues,
  };
}

/// [groupNames] are every custom profile's: a proxy and a group of one name
/// would stand for each other in the profiles naming the proxy.
List<CustomIssue> customProxyIssues(
  CustomProxy proxy, {
  required Iterable<CustomProxy> proxies,
  required Set<String> groupNames,
  String? coreError,
}) {
  final name = proxy.name;
  return [
    if (name.isEmpty)
      const CustomIssue.emptyName()
    else if (reservedCustomProxyNames.contains(name))
      CustomIssue.reservedName(name)
    else if (groupNames.contains(name) ||
        proxies.any((item) => item.id != proxy.id && item.name == name))
      CustomIssue.duplicateName(name),
    if (coreError != null) CustomIssue.coreRejected(coreError),
  ];
}

List<CustomProxy> importedCustomProxies(
  List<Map<String, dynamic>> definitions, {
  required Iterable<CustomProxy> existing,
  required Set<String> groupNames,
}) {
  final taken = {
    ...reservedCustomProxyNames,
    ...groupNames,
    ...existing.map((proxy) => proxy.name),
  };
  return [
    for (final definition in definitions)
      CustomProxy.fromDefinition({
        ...definition,
        'name': freeProxyName(linkProxyName(definition), taken),
      }),
  ];
}

typedef ShareLinkLine = ({int line, String link, CustomProxy? kept});

/// [next], read from an edited link, plus what [previous] holds that its own
/// link, read back as [linked], cannot carry, which the user could not remove.
Map<String, dynamic> withUnlinkedFields(
  Map<String, dynamic> next, {
  required Map<String, dynamic> previous,
  required Map<String, dynamic>? linked,
}) {
  if (linked == null || next['type'] != previous['type']) {
    return next;
  }
  return _withUnlinked(next, previous, linked);
}

Map<String, dynamic> _withUnlinked(
  Map<String, dynamic> next,
  Map<dynamic, dynamic> previous,
  Map<dynamic, dynamic> linked,
) {
  final result = {...next};
  for (final MapEntry(:key, :value) in previous.entries) {
    final carried = linked[key];
    final edited = result[key];
    if (!linked.containsKey(key)) {
      result.putIfAbsent(key.toString(), () => value);
    } else if (value is Map && carried is Map && edited is Map) {
      result[key.toString()] = _withUnlinked(
        Map<String, dynamic>.from(edited),
        value,
        carried,
      );
    }
  }
  return result;
}

/// A line that repeats a proxy's own link keeps that proxy as it is, since a
/// link carries fewer fields than the mapping.
class ShareLinkEdit {
  final List<CustomProxy> previous;
  final List<String> links;
  final List<ShareLinkLine> lines;

  const ShareLinkEdit._(this.previous, this.links, this.lines);

  factory ShareLinkEdit.read(
    String text, {
    required List<CustomProxy> previous,
    required List<String> links,
  }) {
    final unused = <String, List<CustomProxy>>{};
    for (final (index, proxy) in previous.indexed) {
      if (links[index].isNotEmpty) {
        unused.putIfAbsent(links[index], () => []).add(proxy);
      }
    }
    final lines = <ShareLinkLine>[];
    for (final (index, line) in text.split('\n').indexed) {
      final link = line.trim();
      if (link.isEmpty) {
        continue;
      }
      final matches = unused[link];
      lines.add((
        line: index + 1,
        link: link,
        kept: matches == null || matches.isEmpty ? null : matches.removeAt(0),
      ));
    }
    return ShareLinkEdit._(previous, links, lines);
  }

  static String textOf(List<String> links) =>
      links.where((link) => link.isNotEmpty).join('\n');

  List<ShareLinkLine> get pending =>
      lines.where((line) => line.kept == null).toList();

  Map<int, String> get droppedLinks {
    final keptIds = {for (final line in lines) ?line.kept?.id};
    return {
      for (final (index, proxy) in previous.indexed)
        if (links[index].isNotEmpty && !keptIds.contains(proxy.id))
          proxy.id: links[index],
    };
  }

  /// A proxy named after one the edit dropped takes over its id, so each
  /// profile's dialer for it stays, and the options it listed without a
  /// value, which no link carries.
  List<CustomProxy> apply(
    Map<int, List<Map<String, dynamic>>> decoded, {
    required Set<String> groupNames,
    Map<int, Map<String, dynamic>> linked = const {},
  }) {
    final keptIds = {for (final line in lines) ?line.kept?.id};
    final dropped = <String, CustomProxy>{
      for (final (index, proxy) in previous.indexed)
        if (links[index].isNotEmpty && !keptIds.contains(proxy.id))
          proxy.name: proxy,
    };
    final taken = {
      ...reservedCustomProxyNames,
      ...groupNames,
      for (final (index, proxy) in previous.indexed)
        if (links[index].isEmpty) proxy.name,
      for (final line in lines) ?line.kept?.name,
    };
    final edited = <CustomProxy>[];
    for (final line in lines) {
      final kept = line.kept;
      if (kept != null) {
        edited.add(kept);
        continue;
      }
      for (final definition in decoded[line.line] ?? const []) {
        final base = linkProxyName(definition);
        final replaced = taken.contains(base) ? null : dropped.remove(base);
        final name = freeProxyName(base, taken);
        final named = <String, dynamic>{...definition, 'name': name};
        final proxy = CustomProxy.fromDefinition(
          replaced == null
              ? named
              : withUnlinkedFields(
                  named,
                  previous: replaced.definition,
                  linked: linked[replaced.id],
                ),
          id: replaced?.id,
        );
        edited.add(
          replaced == null
              ? proxy
              : proxy.copyWith(
                  emptyOptions: {
                    for (final field in replaced.emptyOptions)
                      if (replaced.valueOf(field) == null) field,
                  },
                ),
        );
      }
    }
    final following = <int?, List<CustomProxy>>{};
    int? anchor;
    for (final (index, proxy) in previous.indexed) {
      if (links[index].isEmpty) {
        following.putIfAbsent(anchor, () => []).add(proxy);
      } else if (keptIds.contains(proxy.id)) {
        anchor = proxy.id;
      }
    }
    return [
      ...?following[null],
      for (final proxy in edited) ...[proxy, ...?following[proxy.id]],
    ];
  }
}

// Duplicate empty link fragments receive numeric suffixes such as -01.
final _unnamedLinkPattern = RegExp(r'^(-\d+)?$');

String linkProxyName(Map<String, dynamic> definition) {
  final name = definition['name']?.toString().trim() ?? '';
  if (!_unnamedLinkPattern.hasMatch(name)) {
    return name;
  }
  return definition['server']?.toString() ?? definition['type'].toString();
}

String _numberedName(String base, int index) =>
    '$base-${index.toString().padLeft(2, '0')}';

String freeProxyName(String base, Set<String> taken) {
  var name = base;
  for (var index = 1; !taken.add(name); index++) {
    name = _numberedName(base, index);
  }
  return name;
}

final _numberSuffix = RegExp(r'-\d{2,}$');

String copiedProxyName(String name, Set<String> taken) {
  final base = name.replaceFirst(_numberSuffix, '');
  var index = 1;
  while (!taken.add(_numberedName(base, index))) {
    index++;
  }
  return _numberedName(base, index);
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
