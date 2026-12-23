import 'package:collection/collection.dart' show mergeSort;
import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';

import 'reference_selection.dart';

List<Group> computeSort({
  required List<Group> groups,
  required ProxiesSortType sortType,
  required DelayMap delayMap,
  required Map<String, String> selectedMap,
  required String defaultTestUrl,
}) {
  if (sortType == ProxiesSortType.none) return groups;
  late final resolver = SelectedProxyResolver(
    groups: groups,
    selectedMap: selectedMap,
  );

  final delays = <String, Map<String, DelayState>>{};
  List<Proxy> sortOfDelay(List<Proxy> proxies, String testUrl) {
    final states = delays.putIfAbsent(testUrl, () => {});
    for (final proxy in proxies) {
      states.putIfAbsent(
        proxy.name,
        () => resolver.delayStateOf(
          proxy.name,
          testUrl: testUrl,
          delayMap: delayMap,
        ),
      );
    }
    final sorted = List.of(proxies);
    mergeSort(sorted, compare: (a, b) => states[a.name]!.compareTo(states[b.name]!));
    return sorted;
  }

  List<Proxy> sortOfName(List<Proxy> proxies) {
    return List.of(proxies)..sort((a, b) => a.name.compareTo(b.name));
  }

  return groups.map((group) {
    final proxies = group.all;
    final newProxies = switch (sortType) {
      ProxiesSortType.none => proxies,
      ProxiesSortType.delay => sortOfDelay(
        proxies,
        group.testUrl.takeFirstValid([defaultTestUrl]),
      ),
      ProxiesSortType.name => sortOfName(proxies),
    };
    return group.copyWith(all: newProxies);
  }).toList();
}
