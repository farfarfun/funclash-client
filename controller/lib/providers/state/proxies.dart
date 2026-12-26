part of '../state.dart';

@riverpod
GroupsState currentGroupsState(Ref ref) {
  final mode = ref.watch(
    patchClashConfigProvider.select((state) => state.mode),
  );
  final groups = ref.watch(groupsProvider);
  final shown = switch (mode) {
    Mode.direct => const <Group>[],
    Mode.global => groups,
    Mode.rule => groups.where((item) => item.hidden == false),
  };
  return GroupsState(value: shown.map(_withoutSelection).toList());
}

final _visibleGroups = Expando<Group>();

Group _withoutSelection(Group group) =>
    _visibleGroups[group] ??= _stripSelections(group);

Group _stripSelections(Group group) {
  final all = group.all.any(_hasSelection)
      ? [
          for (final proxy in group.all)
            _hasSelection(proxy) ? proxy.copyWith(now: '') : proxy,
        ]
      : group.all;
  return group.copyWith(now: '', all: all);
}

bool _hasSelection(Proxy proxy) => proxy.now?.isNotEmpty ?? false;

@riverpod
ProxyState proxyState(Ref ref) {
  final suspend = ref.watch(suspendProvider);
  final isStart = ref.watch(runTimeProvider.select((state) => state != null));
  final systemProxySelector = ref.watch(
    networkSettingProvider.select(
      (state) => SystemProxySelectorState(
        systemProxy: state.systemProxy,
        bypassDomain: state.bypassDomain,
      ),
    ),
  );
  final mixedPort = ref.watch(
    patchClashConfigProvider.select((state) => state.mixedPort),
  );
  return ProxyState(
    isStart: suspend ? false : isStart,
    systemProxy: systemProxySelector.systemProxy,
    bassDomain: systemProxySelector.bypassDomain,
    port: mixedPort,
  );
}

@riverpod
ProxiesActionsState proxiesActionsState(Ref ref) {
  final pageLabel = ref.watch(currentPageLabelProvider);
  final hasProviders = ref.watch(
    providersProvider.select((state) => state.isNotEmpty),
  );
  final type = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.type),
  );
  return ProxiesActionsState(
    pageLabel: pageLabel,
    hasProviders: hasProviders,
    type: type,
  );
}

/// Watching the delay map instead would drop nodes one probe at a time, and
/// reading it on any other rebuild would drop them whenever something
/// unrelated changed mid-test.
@riverpod
DelayMap delaysAtLastTestBatch(Ref ref) {
  ref.watch(sortNumProvider);
  ref.listen(delayDataSourceProvider.select((state) => state.isEmpty), (
    _,
    isEmpty,
  ) {
    if (isEmpty) ref.invalidateSelf();
  });
  return {
    for (final entry in ref.read(delayDataSourceProvider).entries)
      entry.key: {...entry.value},
  };
}

@riverpod
Future<SelectionPlan> nodeSelection(Ref ref) async {
  final groups = ref.watch(groupsProvider);
  if (groups.isEmpty) return const SelectionPlan({}, {});
  final hide = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.hideTimeoutProxies),
  );
  return planSelection(
    invoke: invokeApi,
    groups: groups,
    selected: ref.watch(selectedMapProvider),
    defaultUrl: ref.watch(realTestUrlProvider()),
    delays: hide ? ref.watch(delaysAtLastTestBatchProvider) : null,
  );
}

@riverpod
GroupsState visibleGroupsState(Ref ref) {
  final current = ref.watch(currentGroupsStateProvider);
  if (!ref.watch(
    proxiesStyleSettingProvider.select((state) => state.hideTimeoutProxies),
  )) {
    return current;
  }
  final hidden = ref.watch(nodeSelectionProvider).asData?.value.hidden;
  if (hidden == null || hidden.isEmpty) return current;
  return current.copyWith(value: [
    for (final group in current.value)
      if (hidden[group.name] case final names?)
        group.copyWith(all: [
          for (final node in group.all)
            if (!names.contains(node.name)) node,
        ])
      else
        group,
  ]);
}

final favoriteScopeProvider = Provider<String>((ref) {
  final id = ref.watch(currentProfileIdProvider);
  return 'remote:${panelCoreClient.origin}:$id';
});

final _proxySearch = SearchRefinement<Proxy>((proxy) => proxy.searchFields);

final favoriteFilterProvider = Provider.autoDispose<Set<String>?>((ref) {
  final favorites = nodeFavorites(ref.watch(favoriteScopeProvider));
  return ref.watch(favorites.select((s) => s.only ? s.names : null));
});

List<Proxy> matchingProxyNodes(
  Group group,
  SearchQuery query,
  Set<String>? favorites,
) {
  final matches = _proxySearch.filter(group, group.all, query);
  if (favorites == null) return matches;
  return matches.where((node) => favorites.contains(node.name)).toList();
}

@riverpod
GroupsState filterGroupsState(Ref ref, String query) {
  final currentGroups = ref.watch(visibleGroupsStateProvider);
  final searchQuery = SearchQuery(query);
  final favorites = ref.watch(favoriteFilterProvider);
  if (searchQuery.isEmpty && favorites == null) return currentGroups;
  final groups = <Group>[];
  for (final group in currentGroups.value) {
    final visible = matchingProxyNodes(group, searchQuery, favorites);
    if (visible.isNotEmpty) groups.add(group.copyWith(all: visible));
  }
  return currentGroups.copyWith(value: groups);
}

@riverpod
ProxiesListState proxiesListState(Ref ref) {
  final query = ref.watch(queryProvider(QueryTag.proxies));
  final currentGroups = ref.watch(filterGroupsStateProvider(query));
  final currentUnfoldSet = ref.watch(unfoldSetProvider);
  final cardType = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.cardType),
  );
  return ProxiesListState(
    groups: currentGroups.value,
    currentUnfoldSet: currentUnfoldSet,
    proxyCardType: cardType,
  );
}

@riverpod
ProxiesTabState proxiesTabState(Ref ref) {
  final query = ref.watch(queryProvider(QueryTag.proxies));
  final currentGroups = ref.watch(filterGroupsStateProvider(query));
  final currentGroupName = ref.watch(
    currentProfileProvider.select((state) => state?.currentGroupName),
  );
  final cardType = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.cardType),
  );
  return ProxiesTabState(
    groups: currentGroups.value,
    currentGroupName: currentGroupName,
    proxyCardType: cardType,
  );
}

@riverpod
bool isStart(Ref ref) {
  return ref.watch(runTimeProvider.select((state) => state != null));
}

@riverpod
ProxiesTabControllerState proxiesTabControllerState(Ref ref) {
  return ref.watch(
    proxiesTabStateProvider.select(
      (state) => ProxiesTabControllerState(
        groupNames: state.groups.map((group) => group.name).toList(),
        currentGroupName: state.currentGroupName,
      ),
    ),
  );
}

@riverpod
ProxyGroupSelectorState proxyGroupSelectorState(
  Ref ref,
  String groupName,
  String query,
) {
  final proxiesStyle = ref.watch(proxiesStyleSettingProvider);
  final group = ref.watch(
    visibleGroupsStateProvider.select(
      (state) => state.value.getGroup(groupName),
    ),
  );
  final sortNum = ref.watch(sortNumProvider);
  final proxies = group == null
      ? const <Proxy>[]
      : _proxySearch.filter(group, group.all, SearchQuery(query));
  return ProxyGroupSelectorState(
    testUrl: group?.testUrl,
    proxiesSortType: proxiesStyle.sortType,
    proxyCardType: proxiesStyle.cardType,
    sortNum: sortNum,
    groupType: group?.type ?? GroupType.Selector,
    proxies: proxies,
  );
}

@riverpod
String realTestUrl(Ref ref, [String? testUrl]) {
  final currentTestUrl = ref.watch(appSettingProvider.select((s) => s.testUrl));
  return testUrl.takeFirstValid([currentTestUrl]);
}

@riverpod
int? delay(Ref ref, {required String proxyName, String? testUrl}) {
  final currentTestUrl = ref.watch(realTestUrlProvider(testUrl));
  final proxyState = ref.watch(realSelectedProxyStateProvider(proxyName));
  final effectiveTestUrl = proxyState.testUrl.takeFirstValid([currentTestUrl]);
  final effectiveProxyName = proxyState.proxyName;
  return ref.watch(
    delayDataSourceProvider.select(
      (state) => state[effectiveTestUrl]?[effectiveProxyName],
    ),
  );
}

@riverpod
DelayTestPhase? delayTestPhase(
  Ref ref, {
  required String proxyName,
  String? testUrl,
}) {
  final currentTestUrl = ref.watch(realTestUrlProvider(testUrl));
  final proxyState = ref.watch(realSelectedProxyStateProvider(proxyName));
  final effectiveTestUrl = proxyState.testUrl.takeFirstValid([currentTestUrl]);
  final key = delayTestKey(effectiveTestUrl, proxyState.proxyName);
  return ref.watch(pendingDelayTestsProvider.select((state) => state[key]));
}

@riverpod
Map<String, String> selectedMap(Ref ref) {
  final selectedMap = ref.watch(
    currentProfileProvider.select((state) => state?.selectedMap ?? {}),
  );
  return selectedMap;
}

@riverpod
Set<String> unfoldSet(Ref ref) {
  final unfoldSet = ref.watch(
    currentProfileProvider.select((state) => state?.unfoldSet ?? {}),
  );
  return unfoldSet;
}

NodeChoice? _choice(Ref ref, String name) => ref.watch(
  nodeSelectionProvider.select((value) => value.asData?.value.choices[name]),
);

@riverpod
SelectedProxyState realSelectedProxyState(Ref ref, String proxyName) {
  final choice = _choice(ref, proxyName);
  return SelectedProxyState(
    proxyName: choice?.leaf ?? proxyName,
    group: proxyName.isNotEmpty,
    testUrl: choice?.testUrl,
  );
}

@riverpod
String? proxyName(Ref ref, String groupName) {
  final proxyName = ref.watch(
    selectedMapProvider.select((state) => state[groupName]),
  );
  return proxyName;
}

@riverpod
String? selectedProxyName(Ref ref, String groupName) =>
    _choice(ref, groupName)?.child;

final _groupTypes = GroupType.values.map((type) => type.name).toSet();

@riverpod
String proxyDesc(Ref ref, Proxy proxy) {
  if (!_groupTypes.contains(proxy.type)) return proxy.type;
  if (_choice(ref, proxy.name) == null) return proxy.type;
  final state = ref.watch(realSelectedProxyStateProvider(proxy.name));
  return '${proxy.type}(${state.proxyName.isNotEmpty ? state.proxyName : '*'})';
}

@riverpod
({bool isProxies, int sortNum, ProxiesSortType sortType}) needUpdateGroups(
  Ref ref,
) {
  final isProxies = ref.watch(
    currentPageLabelProvider.select((state) => state == PageLabel.proxies),
  );
  final sortNum = ref.watch(sortNumProvider);
  final sortType = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.sortType),
  );
  return (isProxies: isProxies, sortNum: sortNum, sortType: sortType);
}
