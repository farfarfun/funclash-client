part of '../action.dart';

class _DelayTestJob {
  _DelayTestJob(Iterable<String> keys) : held = keys.toSet();

  final Set<String> held;
  final Set<String> startedOnDispatch = {};
  bool cancelled = false;
}

@Riverpod(keepAlive: true)
class ProxiesAction extends _$ProxiesAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  TaskPool? _delayTestPool;
  int _probeRevision = 0;

  final List<_DelayTestJob> _delayTestJobs = [];

  final List<Delay> _bufferedDelays = [];

  final List<String> _bufferedStarts = [];

  final List<String> _bufferedFinishes = [];

  Timer? _delayFlushTimer;

  ProxyPicks? _picks;

  void _clearPicks() {
    _picks?.dispose();
    _picks = null;
  }

  @override
  void build() {
    ref.onDispose(() {
      _clearPicks();
      _delayFlushTimer?.cancel();
      for (final job in _delayTestJobs) {
        job.cancelled = true;
        job.held.clear();
      }
    });
    ref.listen(currentProfileIdProvider, (previous, next) {
      if (previous != next) {
        _clearPicks();
        cancelDelayTests();
      }
    });
    ref.listen(coreStatusProvider, (_, next) {
      if (next != CoreStatus.connected) {
        cancelDelayTests();
      }
    });
  }

  void cancelDelayTests() {
    _probeRevision++;
    for (final job in _delayTestJobs) {
      job.cancelled = true;
      job.held.clear();
    }
    _delayFlushTimer?.cancel();
    _delayFlushTimer = null;
    _bufferedDelays.clear();
    _bufferedStarts.clear();
    _bufferedFinishes.clear();
    ref.read(pendingDelayTestsProvider.notifier).clear();
  }

  void _scheduleDelayFlush() {
    _delayFlushTimer ??= Timer(renderThrottleDuration, _flushDelayResults);
  }

  void _flushDelayResults() {
    _delayFlushTimer?.cancel();
    _delayFlushTimer = null;
    if (_bufferedDelays.isNotEmpty) {
      final delays = List.of(_bufferedDelays);
      _bufferedDelays.clear();
      ref.read(delayDataSourceProvider.notifier).setDelays(delays);
    }
    if (_bufferedStarts.isNotEmpty || _bufferedFinishes.isNotEmpty) {
      final started = List.of(_bufferedStarts);
      final finished = List.of(_bufferedFinishes);
      _bufferedStarts.clear();
      _bufferedFinishes.clear();
      ref
          .read(pendingDelayTestsProvider.notifier)
          .apply(started: started, finished: finished);
    }
  }

  void updateGroupsDebounce([Duration? duration]) {
    debouncer.call(FunctionTag.updateGroups, updateGroups, duration: duration);
  }

  void changeProxyDebounce(String groupName, String proxyName) {
    final profileId = ref.read(currentProfileIdProvider);
    final session = system.isWeb ? null : (_picks ??= ProxyPicks.create());
    debouncer.call((FunctionTag.changeProxy, groupName), (
      String groupName,
      String proxyName,
    ) async {
      if (!ref.mounted || !identical(session, _picks) ||
          profileId != ref.read(currentProfileIdProvider)) {
        return;
      }
      await changeProxy(groupName: groupName, proxyName: proxyName);
      if (ref.mounted && identical(session, _picks)) updateGroupsDebounce();
    }, args: [groupName, proxyName]);
  }

  int _groupRevision = 0;

  Future<bool?> updateGroups() async {
    final revision = ++_groupRevision;
    final profile = ref.read(currentProfileIdProvider);
    try {
      final groups = await retry<List<Group>?>(
        task: () async {
          final sortType = ref.read(
            proxiesStyleSettingProvider.select((state) => state.sortType),
          );
          final delayMap = ref.read(delayDataSourceProvider);
          final testUrl = ref.read(
            appSettingProvider.select((state) => state.testUrl),
          );
          final selectedMap = ref.read(
            currentProfileProvider.select((state) => state?.selectedMap ?? {}),
          );
          try {
            return await _core.getProxiesGroups(
              selectedMap: selectedMap,
              sortType: sortType,
              delayMap: delayMap,
              defaultTestUrl: testUrl,
            );
          } catch (e) {
            commonPrint.log(
              'updateGroups error: $e',
              logLevel: coreFailureLogLevel(e),
            );
            return null;
          }
        },
        retryIf: (res) => res == null || res.isEmpty,
      );
      if (ref.mounted &&
          revision == _groupRevision &&
          profile == ref.read(currentProfileIdProvider)) {
        if (groups == null) return false;
        ref.read(groupsProvider.notifier).value = groups;
        return true;
      }
      return null;
    } catch (e) {
      commonPrint.log(
        'updateGroups failed: $e',
        logLevel: coreFailureLogLevel(e),
      );
      return false;
    }
  }

  void updateCurrentGroupName(String groupName) {
    final profile = ref.read(currentProfileProvider);
    if (profile == null || profile.currentGroupName == groupName) return;
    ref
        .read(profilesProvider.notifier)
        .put(profile.copyWith(currentGroupName: groupName));
  }

  void updateCurrentUnfoldSet(Set<String> value) {
    final currentProfile = ref.read(currentProfileProvider);
    if (currentProfile == null) return;
    ref
        .read(profilesProvider.notifier)
        .put(currentProfile.copyWith(unfoldSet: value));
  }

  void setDelay(Delay delay) {
    _bufferedDelays.add(delay);
    _scheduleDelayFlush();
  }

  Future<bool> changeProxy({
    required String groupName,
    required String proxyName,
  }) async {
    if (system.isWeb) {
      final id = ref.read(currentProfileIdProvider);
      if (id == null) return false;
      final ok = await globalState.safeRun(
        () => panelCoreClient.selectProxy(id, groupName, proxyName),
      );
      if (ok == false) {
        dialogs.showNotifier(
          currentAppLocalizations.changeProxyFailedTip,
          level: MessageLevel.error,
        );
      }
      return ok == true;
    }
    final profile = ref.read(currentProfileProvider);
    if (profile == null) return false;
    final picks = _picks ??= ProxyPicks.create();
    bool current() => ref.mounted && identical(picks, _picks) &&
        ref.read(currentProfileIdProvider) == profile.id;
    final closeConnections = ref.read(appSettingProvider).closeConnections;
    final token = picks.choose(
      group: groupName,
      current: profile.selectedMap[groupName] ?? '',
    );
    var temporary = false;
    final result = await picks.run(
      token: token,
      group: groupName,
      next: proxyName,
      profile: profile.id.toString(),
      active: ref.read(currentProfileIdProvider)?.toString(),
      port: (operation, member) async {
        if (!current()) return false;
        try {
          switch (operation) {
            case 'persist':
              if (temporary) return true;
              await ref.read(profilesProvider.notifier).confirmSelection(
                profile.id, groupName, member, current,
              );
              return true;
            case 'reload':
              return await ref.read(setupActionProvider.notifier).applyProfile(force: true);
            case 'select':
            case 'restore':
              final response = await _core.changeProxy(ChangeProxyParams(
                profileId: profile.id,
                groupName: groupName,
                proxyName: member,
                closeConnections: closeConnections,
              ));
              temporary = response.temporary;
              return response.message.isEmpty;
            default:
              return false;
          }
        } catch (error) {
          commonPrint.log(
            'Selection $operation failed: ${error.runtimeType}',
            logLevel: coreFailureLogLevel(error),
          );
          return false;
        }
      },
    );
    if (!current() || result == 'superseded') return false;
    if (result == 'saved') {
      panelCoreBridge?.refreshProxies();
      return true;
    }
    dialogs.showNotifier(
      currentAppLocalizations.changeProxyFailedTip,
      level: MessageLevel.error,
    );
    return false;
  }

  Future<String> updateProvider(
    ExternalProvider provider, {
    bool showLoading = false,
  }) async {
    final operation = showLoading
        ? ref
              .read(updatingKeysProvider.notifier)
              .start(provider.updatingKey, scope: UpdatingScope.core)
        : null;
    try {
      final clashProvidersAction = ref.read(
        clashProvidersActionProvider.notifier,
      );
      final ruleSet = await clashProvidersAction.remoteProviderOf(provider);
      if (ruleSet != null && !await clashProvidersAction.syncRemote(ruleSet)) {
        return '';
      }
      final message = await _core.updateExternalProvider(
        providerName: provider.name,
      );
      if (message.isNotEmpty) return message;
      ref
          .read(providersProvider.notifier)
          .setProvider(await _core.getExternalProvider(provider.name));
      return '';
    } finally {
      if (operation != null) {
        ref
            .read(updatingKeysProvider.notifier)
            .stop(provider.updatingKey, operation);
      }
    }
  }

  Future<String> sideLoadExternalProvider(
    ExternalProvider provider,
    String data, {
    bool showLoading = false,
  }) async {
    final operation = showLoading
        ? ref
              .read(updatingKeysProvider.notifier)
              .start(provider.updatingKey, scope: UpdatingScope.core)
        : null;
    try {
      final message = await _core.sideLoadExternalProvider(
        providerName: provider.name,
        data: data,
      );
      if (message.isNotEmpty) return message;
      ref
          .read(providersProvider.notifier)
          .setProvider(await _core.getExternalProvider(provider.name));
      return '';
    } finally {
      if (operation != null) {
        ref
            .read(updatingKeysProvider.notifier)
            .stop(provider.updatingKey, operation);
      }
    }
  }

  Future<void> proxyDelayTest(Proxy proxy, [String? testUrl]) {
    return _runDelayTests([
      (proxies: [proxy], testUrl: testUrl),
    ]);
  }

  Future<void> delayTest(List<Proxy> proxies, [String? testUrl]) async {
    await _runDelayTests([(proxies: proxies, testUrl: testUrl)]);
    if (ref.mounted) ref.read(sortNumProvider.notifier).add();
  }

  Future<void> delayTestGroups(List<Group> groups) async {
    await _runDelayTests([
      for (final group in groups) (proxies: group.all, testUrl: group.testUrl),
    ]);
    if (ref.mounted) ref.read(sortNumProvider.notifier).add();
  }

  Future<void> delayTestPageGroup(
    String groupName, {
    bool matchSearch = true,
  }) async {
    final group = ref.read(groupsProvider).getGroup(groupName);
    if (group == null) {
      return;
    }
    final testing = ref.read(delayTestingGroupsProvider.notifier);
    if (!testing.start(groupName)) {
      return;
    }
    try {
      final nodes = matchSearch
          ? matchingProxyNodes(
              group,
              SearchQuery(ref.read(queryProvider(QueryTag.proxies))),
              ref.read(favoriteFilterProvider),
            )
          : group.all;
      await delayTest(nodes, group.testUrl);
    } finally {
      testing.stop(groupName);
    }
  }

  Future<void> _runDelayTests(List<ProbeInput> batches) async {
    final revision = _probeRevision;
    final plan = await planProbes(
      invoke: invokeApi,
      groups: ref.read(groupsProvider),
      selected: ref.read(selectedMapProvider),
      defaultUrl: ref.read(realTestUrlProvider()),
      batches: batches,
    );
    if (!ref.mounted || revision != _probeRevision || plan.targets.isEmpty) {
      return;
    }
    final pool = _delayTestPool ??= TaskPool(plan.concurrency);
    final targets = plan.targets;
    final pending = ref.read(pendingDelayTestsProvider.notifier);
    final job = _DelayTestJob(targets.map((target) => target.key));
    _delayTestJobs.add(job);
    // TaskPool.run starts a task synchronously while it has an idle slot.
    job.startedOnDispatch.addAll(
      targets.take(pool.idleSlots).map((target) => target.key),
    );
    pending.apply(acquired: job.held, started: job.startedOnDispatch);
    try {
      await Future.wait(
        targets.map(
          (target) => pool.run(() => _runDelayTest(job, target)),
        ),
      );
    } finally {
      _delayTestJobs.remove(job);
      if (ref.mounted) _flushDelayResults();
      final abandoned = job.held.toList();
      job.held.clear();
      if (ref.mounted) pending.apply(
        finished: abandoned.where(job.startedOnDispatch.contains),
        released: abandoned.where(
          (key) => !job.startedOnDispatch.contains(key),
        ),
      );
    }
  }

  Future<void> _runDelayTest(_DelayTestJob job, ProbeTarget target) async {
    if (job.cancelled) {
      return;
    }
    if (!job.startedOnDispatch.contains(target.key)) {
      _bufferedStarts.add(target.key);
      _scheduleDelayFlush();
    }
    try {
      final delay = await _core.getDelay(target.testUrl, target.proxyName);
      if (delay != null && !job.cancelled) {
        setDelay(delay);
      }
    } catch (error) {
      if (error is CoreMethodException && error.isCoreUnavailable) {
        job.cancelled = true;
      }
      commonPrint.log(
        'Delay test failed: ${error.runtimeType}',
        logLevel: coreFailureLogLevel(error),
      );
    } finally {
      if (job.held.remove(target.key)) {
        _bufferedFinishes.add(target.key);
        _scheduleDelayFlush();
      }
    }
  }
}
