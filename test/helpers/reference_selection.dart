import 'package:funclash/enum/enum.dart';
import 'selection_path.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/models/models.dart';

/// Built-in adapters whose delay probe always fails, so a timeout says nothing.
const _unprobeableProxyTypes = {
  'Reject',
  'RejectDrop',
  'Pass',
  'PassRule',
  'Rematch',
  'Compatible',
  'Dns',
};

List<Group> computeHideTimeout({
  required List<Group> groups,
  required List<Group> allGroups,
  required DelayMap delayMap,
  required Map<String, String> selectedMap,
  required String defaultTestUrl,
}) {
  final resolver = SelectedProxyResolver(
    groups: allGroups,
    selectedMap: selectedMap,
  );
  final unprobeable = {
    for (final group in allGroups)
      for (final proxy in group.all)
        if (_unprobeableProxyTypes.contains(proxy.type)) proxy.name,
  };
  return groups.map((group) {
    final groupTestUrl = group.testUrl.takeFirstValid([defaultTestUrl]);
    final groupWithNow = resolver.groupOf(group.name) ?? group;
    final selectedName = groupWithNow.getCurrentSelectedName(
      selectedMap[group.name] ?? '',
    );
    final visible = group.all.where((proxy) {
      if (proxy.name == selectedName) {
        return true;
      }
      final state = resolver.stateOf(proxy.name);
      if (unprobeable.contains(state.proxyName)) {
        return true;
      }
      final testUrl = state.testUrl.takeFirstValid([groupTestUrl]);
      final delay = delayMap[testUrl]?[state.proxyName];
      return delay == null || delay > 0;
    }).toList();
    return group.copyWith(all: visible.isEmpty ? group.all : visible);
  }).toList();
}

/// Build one per pass and reuse it for every name: a scan of the group list
/// per hop is quadratic over a profile's groups.
final class SelectedProxyResolver {
  SelectedProxyResolver({
    required Iterable<Group> groups,
    required Map<String, String> selectedMap,
  }) : _groups = {for (final group in groups) group.name: group},
       _selectedMap = selectedMap;

  final Map<String, Group> _groups;
  final Map<String, String> _selectedMap;
  final Map<String, SelectedProxyState> _states = {};

  Group? groupOf(String groupName) => _groups[groupName];

  late final _paths = SelectionPath((name) {
    final group = _groups[name];
    if (group == null) return null;
    final child = group.getCurrentSelectedName(_selectedMap[name] ?? '');
    return child.isEmpty ? null : (name: child, testUrl: group.testUrl);
  });

  SelectedProxyState stateOf(String proxyName) => _states.putIfAbsent(proxyName, () {
    final leaf = _paths.resolve(proxyName);
    return SelectedProxyState(
      proxyName: leaf.name,
      group: proxyName.isNotEmpty,
      testUrl: leaf.testUrl,
    );
  });

  DelayState delayStateOf(
    String proxyName, {
    required String testUrl,
    required DelayMap delayMap,
  }) {
    final state = stateOf(proxyName);
    final delays =
        delayMap[state.testUrl.takeFirstValid([testUrl])] ?? const {};
    return DelayState(delay: delays[state.proxyName] ?? 0, group: state.group);
  }

}

SelectedProxyState computeRealSelectedProxyState(
  String proxyName, {
  required List<Group> groups,
  required Map<String, String> selectedMap,
}) {
  return SelectedProxyResolver(
    groups: groups,
    selectedMap: selectedMap,
  ).stateOf(proxyName);
}

DelayState computeProxyDelayState({
  required String proxyName,
  required String testUrl,
  required List<Group> groups,
  required Map<String, String> selectedMap,
  required DelayMap delayMap,
}) {
  return SelectedProxyResolver(
    groups: groups,
    selectedMap: selectedMap,
  ).delayStateOf(proxyName, testUrl: testUrl, delayMap: delayMap);
}

extension GroupExt on Group {
  String get realNow => now ?? '';

  String getCurrentSelectedName(String proxyName) {
    if (type.isComputedSelected) {
      return realNow.isNotEmpty ? realNow : proxyName;
    }
    if (proxyName.isEmpty) return realNow;
    if (all.isNotEmpty && !all.any((node) => node.name == proxyName)) {
      return realNow;
    }
    return proxyName;
  }
}
