import 'dart:convert';

import 'package:funclash/common/rust_runtime.dart';

import 'clash_config.dart';
import 'profile.dart';

Object? _resolve(Map<String, Object?> fields) => jsonDecode(
  profileDecision(request: jsonEncode({'op': 'references', ...fields})),
);

Map<String, dynamic> _rename(
  String kind,
  Map<String, String> names,
  Map<String, Object?> fields,
) => _resolve({'kind': kind, 'rename': names, ...fields}) as Map<String, dynamic>;

List<String> _strings(Object? value) => (value as List).cast<String>();

List<String> dnsServerProxies(String server) =>
    _strings(_resolve({'server': server}));

extension RuleReferences on Rule {
  List<String> get ruleSets =>
      _strings((_resolve({'rules': [this]}) as Map)['rule']);

  Rule renamedRuleSets(Map<String, String> names) => Rule.fromJson(
    _rename('rule', names, {'rule': this}),
  ).copyWith(profileId: profileId);
}

extension ProxyGroupReferences on ProxyGroup {
  ProxyGroup renamedProxies(Map<String, String> names) =>
      ProxyGroup.fromJson(_rename('group', names, {'group': this}));
}

final _references = Expando<Map<String, dynamic>>();

extension ProfileOverridesReferences on ProfileOverrides {
  Map<String, dynamic> get _active => _references[this] ??=
      _resolve({'overrides': this}) as Map<String, dynamic>;

  Set<String> get ruleSets => _strings(_active['rule']).toSet();
  Set<String> get dnsProxies => _strings(_active['dns']).toSet();
  String? get ntpProxy => _active['ntp'] as String?;

  ProfileOverrides _renamed(String kind, Map<String, String> names) =>
      ProfileOverrides.fromJson(_rename(kind, names, {'overrides': this}));

  ProfileOverrides renamedProxies(Map<String, String> names) =>
      _renamed('proxies', names);

  ProfileOverrides renamedRuleSets(Map<String, String> names) =>
      _renamed('sets', names);

  ProfileOverrides renamedProxyProviders(Map<String, String> names) =>
      _renamed('providers', names);
}

extension ProfileReferences on Profile {
  Profile renamedPicks(
    Map<String, String> names, {
    required Map<String, List<String>> members,
    bool groups = false,
  }) {
    final result = _rename('picks', names, {
      'groups': groups,
      'members': members,
      'selected': selectedMap,
      'current': currentGroupName,
      'open': unfoldSet.toList(),
    });
    return copyWith(
      selectedMap: Map<String, String>.from(result['selected'] as Map),
      currentGroupName: result['current'] as String?,
      unfoldSet: _strings(result['open']).toSet(),
    );
  }
}

Set<String> proxyNamesInUse(
  Set<String> names, {
  required Iterable<ProxyGroup> groups,
  required Iterable<String> ruleTargets,
  required Iterable<String> dialerTargets,
  required ProfileOverrides overrides,
}) => _strings(_resolve({
  'names': names.toList(),
  'groups': [
    for (final group in groups)
      {'proxies': group.proxies, 'default-selected': group.defaultSelected},
  ],
  'targets': [...ruleTargets, ...dialerTargets],
  'overrides': overrides,
})).toSet();

typedef ReferencedProviders = ({List<String> proxy, List<String> rule});

ReferencedProviders providerNames(
  List<ProxyGroup> groups,
  List<Rule> rules,
  ProfileOverrides? overrides,
) {
  final result = _resolve({
    'groups': [for (final group in groups) {'use': group.use}],
    'rules': rules,
    'overrides': overrides,
  }) as Map<String, dynamic>;
  return (
    proxy: _strings(result['proxy']).toSet().toList(),
    rule: _strings(result['rule']).toSet().toList(),
  );
}
