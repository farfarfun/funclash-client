part of '../action.dart';

enum _SetupTaskResult { completed, handoffToCoreRestart, failed }

typedef _SetupInputs = (SetupState, PatchClashConfig, NetworkProps);

class _RunRequest {
  final bool running;
  final bool initialize;
  final DateTime? previousStartTime;

  const _RunRequest({
    required this.running,
    required this.initialize,
    required this.previousStartTime,
  });
}

@Riverpod(keepAlive: true)
class SetupAction extends _$SetupAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  Timer? _runtimeTimer;
  StreamSubscription<int?>? _panelStartTimes;
  StreamSubscription<TrafficSnapshot>? _panelTraffic;
  final _setupScheduler = SerialTaskScheduler();
  final _listenerScheduler = SerialTaskScheduler();
  _RunRequest? _latestRunRequest;
  DateTime? _startTime;
  _SetupInputs? _appliedInputs;
  var _pendingForceApply = false;

  bool get _isRunning => _startTime != null && _startTime!.isBeforeNow;

  DateTime? get startTime => _startTime;

  @override
  void build() {
    ref.onDispose(() {
      _stopRuntimeTicker();
      unawaited(_panelTraffic?.cancel());
    });
    ref.onDispose(() => unawaited(_panelStartTimes?.cancel()));
    ref.listen(appVisibleProvider, (_, _) => syncRuntimeTicker());
    ref.listen(
      appSettingProvider.select((state) => state.showTrayTitle),
      (_, _) => syncRuntimeTicker(),
    );
  }

  bool get _isTrafficShown =>
      (panelCoreBridge?.needsTraffic ?? false) ||
      ref.read(appVisibleProvider) ||
      (system.isMacOS &&
          !ref.read(safeModeProvider) &&
          ref.read(appSettingProvider).showTrayTitle);

  SetupParams _setupParams({required bool staged}) {
    final selectedMap = ref.read(selectedMapProvider);
    final appSetting = ref.read(appSettingProvider);
    return SetupParams(
      selectedMap: selectedMap,
      testUrl: appSetting.testUrl,
      skipCertVerify: !appSetting.checkCertificate,
      staged: staged,
    );
  }

  Future<bool> fullSetup() async {
    if (!ref.read(initProvider)) return true;
    clearProfileHistory();
    final setupResult = applyProfile(force: true);
    try {
      return await setupResult;
    } catch (e, s) {
      commonPrint.log('fullSetup ===> ${compactError(e)}, $s');
      return false;
    }
  }

  void clearProfileHistory() {
    ref.read(proxiesActionProvider.notifier).cancelDelayTests();
    ref.read(delayDataSourceProvider.notifier).value = {};
    ref.read(logsProvider.notifier).value = FixedList(maxLogsLength);
    ref.read(requestsProvider.notifier).value = FixedList(maxRequestsLength);
    ref.read(dnsQueriesProvider.notifier).value = FixedList(
      maxDnsQueriesLength,
    );
    ref.read(dnsQueryCountProvider.notifier).value = 0;
    ref.read(requestCountProvider.notifier).value = 0;
  }

  void _setLocalRunning(bool running) {
    _stopRuntimeTicker();
    if (!running) {
      _startTime = null;
      debouncer.cancel(FunctionTag.applyProfile);
      _pendingForceApply = false;
      _updateRunTime();
      return;
    }

    _startTime ??= DateTime.now();
    _updateRunTime();
    syncRuntimeTicker();
  }

  void syncRuntimeTicker() {
    if (_startTime == null || !_isTrafficShown) {
      _stopRuntimeTicker();
      return;
    }
    if (_runtimeTimer != null) {
      return;
    }
    if (system.isWeb) panelCoreClient.watchTraffic(true);
    _refreshRunningState();
    _runtimeTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _refreshRunningState(),
    );
  }

  void _stopRuntimeTicker() {
    if (system.isWeb && _runtimeTimer != null) {
      panelCoreClient.watchTraffic(false);
    }
    _runtimeTimer?.cancel();
    _runtimeTimer = null;
  }

  void _refreshRunningState() {
    _updateRunTime();
    if (!system.isWeb) {
      unawaited(ref.read(commonActionProvider.notifier).updateTraffic());
    }
  }

  void _updateRunTime() {
    final startTime = _startTime;
    ref.read(runTimeProvider.notifier).value = startTime == null
        ? null
        : DateTime.now().millisecondsSinceEpoch -
              startTime.millisecondsSinceEpoch;
  }

  Future<void> _updateStartTime() async {
    _startTime = await service?.getRunTime();
  }

  Future<void> initStatus() async {
    if (system.isWeb) {
      void followHost(int? startedAt) {
        _startTime = startedAt == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(startedAt);
        _updateRunTime();
        syncRuntimeTicker();
      }

      _panelTraffic ??= panelCoreClient.traffic.listen((sample) {
        if (_runtimeTimer != null) {
          ref.read(commonActionProvider.notifier).recordTraffic(sample);
        }
      });
      _panelStartTimes ??= panelCoreClient.startTimes.listen(followHost);
      followHost(await panelCoreClient.getStartTime());
      return;
    }
    if (!globalState.needInitStatus) {
      return;
    }
    if (system.isAndroid) {
      await _updateStartTime();
    }
    final shouldRun = _isRunning || ref.read(appSettingProvider).autoRun;
    if (shouldRun) {
      await setRunning(true, initialize: true);
    } else {
      await globalState.safeRun(() => applyProfile(force: true));
    }
  }

  Future<bool> setRunning(bool running, {bool initialize = false}) {
    if (system.isWeb) {
      return panelCoreClient.setRunning(running);
    }
    if (running && !initialize && !ref.read(initProvider)) {
      return Future.value(true);
    }

    final request = _RunRequest(
      running: running,
      initialize: running && initialize,
      previousStartTime: _startTime,
    );
    _latestRunRequest = request;
    _setLocalRunning(running);
    if (request.initialize) {
      globalState.needInitStatus = false;
    }
    return running ? _start(request) : _stop(request);
  }

  Future<bool> _start(_RunRequest request) async {
    if (request.initialize) {
      var applied = false;
      try {
        applied = await applyProfile(
          force: true,
          preloadInvoke: () => _setCoreRunning(request),
        );
      } catch (_) {
        applied = false;
      }
      if (!applied && _isCurrent(request)) {
        await globalState.safeRun(() => setRunning(false));
      }
      return applied;
    }

    try {
      await _setCoreRunning(request);
    } catch (_) {
      _rollbackRunning(request);
      rethrow;
    }
    if (_isCurrent(request)) {
      applyProfileDebounce(force: true, silence: true);
    }
    return true;
  }

  Future<bool> _stop(_RunRequest request) async {
    try {
      await _setCoreRunning(request);
    } catch (_) {
      _rollbackRunning(request);
      rethrow;
    }
    if (!_isCurrent(request)) {
      return true;
    }
    resetCoreTraffic();
    ref.read(trafficsProvider.notifier).clear();
    ref.read(totalTrafficProvider.notifier).value = const Traffic();
    return true;
  }

  Future<void> _setCoreRunning(_RunRequest request) {
    return _listenerScheduler.run(() async {
      if (!_isCurrent(request)) {
        return;
      }
      if (request.running && ref.read(suspendProvider)) {
        return;
      }
      if (ref.read(safeModeProvider)) {
        return;
      }
      await _setListening(request.running);
    });
  }

  Future<void> _setListening(bool running) async {
    final vpnOptions = await ref.read(vpnOptionsProvider.future);
    await setCoreRunning(running);
    ref.read(runningVpnOptionsProvider.notifier).value = running
        ? vpnOptions
        : null;
  }

  /// An excluded SSID parks the listener without ending the run.
  void syncSuspend() {
    if (system.isWeb) return;
    debouncer.call(FunctionTag.suspend, () {
      return _listenerScheduler.run(() async {
        if (!ref.read(isStartProvider) || ref.read(safeModeProvider)) {
          return;
        }
        await _setListening(!ref.read(suspendProvider));
      });
    });
  }

  Future<void> restartVpn() async {
    if (!ref.read(isStartProvider)) {
      return;
    }
    await setRunning(false);
    await setRunning(true);
  }

  void _rollbackRunning(_RunRequest request) {
    if (!_isCurrent(request)) {
      return;
    }
    _startTime = request.previousStartTime;
    _setLocalRunning(!request.running);
  }

  bool _isCurrent(_RunRequest request) => identical(_latestRunRequest, request);

  Future<void> updateConfigDebounce() async {
    debouncer.call(FunctionTag.updateConfig, updateConfig);
  }

  @protected
  Future<bool> setCoreRunning(bool running) {
    return running ? _core.startListener() : _core.stopListener();
  }

  @protected
  void resetCoreTraffic() {
    _core.resetTraffic();
  }

  @visibleForTesting
  Future<void> updateConfig() async {
    if (system.isWeb) return;
    await globalState.safeRun(() async {
      final patchConfig = ref.read(patchClashConfigProvider);
      final shouldContinueSetup = await requestAdmin(patchConfig.tun.enable);
      if (!shouldContinueSetup) {
        await _restartCoreAfterAuthorization();
        return;
      }
      final networkSetting = ref.read(networkSettingProvider);
      final message = await _core.updateConfig(
        _effectivePatchConfig(patchConfig).toUpdateParams(
          bypassPrivateRoute: networkSetting.bypassPrivateRoute,
          authentication: networkSetting.authentication.credentials,
          skipCertVerify: !ref.read(appSettingProvider).checkCertificate,
        ),
      );
      if (message.isNotEmpty) throw MessageException(message);
    });
  }

  void applyProfileDebounce({bool silence = false, bool force = false}) {
    _pendingForceApply |= force;
    debouncer.call(FunctionTag.applyProfile, (silence) {
      final force = _pendingForceApply;
      _pendingForceApply = false;
      applyProfile(silence: silence, force: force);
    }, args: [silence]);
  }

  void changeMode(Mode mode) {
    ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: mode));
    if (mode == Mode.global) {
      ref
          .read(proxiesActionProvider.notifier)
          .updateCurrentGroupName(GroupName.GLOBAL.name);
    }
  }

  /// For leaving an editor: a profile whose inputs match the config the Core
  /// already runs is not rebuilt, which on a large profile takes a while.
  void autoApplyProfile() {
    runAfterFrame(() async {
      if (!await _inputsApplied()) {
        await applyProfile();
      }
    });
  }

  Future<bool> _inputsApplied() async {
    final applied = _appliedInputs;
    if (applied == null) {
      return false;
    }
    final profileId = ref.read(currentProfileIdProvider);
    final SetupState setupState;
    try {
      setupState = await ref.read(setupStateProvider(profileId).future);
    } catch (_) {
      return false;
    }
    return applied ==
        (
          setupState,
          _effectivePatchConfig(ref.read(patchClashConfigProvider)),
          ref.read(networkSettingProvider),
        );
  }

  Future<bool> applyProfile({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) async {
    if (system.isWeb) {
      return panelCoreClient.applyProfile();
    }
    final result = await _runSetup(
      force: force,
      silence: silence,
      preloadInvoke: preloadInvoke,
    );
    return result != _SetupTaskResult.failed;
  }

  Future<_SetupTaskResult> _runSetup({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) async {
    final result = await _setupScheduler.run(() {
      return _setupConfig(
        force: force,
        silence: silence,
        preloadInvoke: preloadInvoke,
        onUpdated: () async {
          panelCoreBridge?.refreshProxies();
          await ref.read(proxiesActionProvider.notifier).updateGroups();
          await ref.read(providersProvider.notifier).syncProviders();
        },
      );
    });
    if (result != _SetupTaskResult.handoffToCoreRestart) {
      return result;
    }
    // Release the current serial task before restartCore reapplies the profile.
    final restarted = await _restartCoreAfterAuthorization();
    return restarted ? _SetupTaskResult.completed : _SetupTaskResult.failed;
  }

  Future<bool> _restartCoreAfterAuthorization() async {
    try {
      return await ref.read(coreActionProvider.notifier).restartCore();
    } catch (_) {
      ref.read(authorizedTunEnableProvider.notifier).value =
          TunAuthorizationState.none;
      rethrow;
    }
  }

  Future<({String yaml, String md5})> getProfile({
    required SetupState setupState,
    required PatchClashConfig patchConfig,
  }) async {
    final data = await _profileInputs(setupState, patchConfig);
    if (data == null) return (yaml: '', md5: '');
    return makeRealProfileTask(data);
  }

  Future<MakeRealProfileState?> _profileInputs(
    SetupState setupState,
    PatchClashConfig patchConfig,
  ) async {
    final profileId = setupState.profileId;
    if (profileId == null) return null;
    final defaultUA = globalState.packageInfo.ua;
    final networkSetting = ref.read(
      networkSettingProvider.select(
        (state) => (
          appendSystemDns: state.appendSystemDns,
          bypassPrivateRoute: state.bypassPrivateRoute,
          authentication: state.authentication,
        ),
      ),
    );
    final appendSystemDns = networkSetting.appendSystemDns;
    final isCustom = setupState.profileType == ProfileType.custom;
    Map<String, dynamic> rawConfig = isCustom
        ? {
            'proxies': appProxiesPayload(
              setupState.appProxies,
              dialers: setupState.proxyDialers,
              groups: setupState.proxyGroups,
            ),
          }
        : await _core.getConfig(profileId);
    final proxyGroups = isCustom ? setupState.proxyGroups : <ProxyGroup>[];
    final rules = isCustom ? setupState.rules : <Rule>[];
    final scriptContent =
        !isCustom && setupState.extendType == ExtendType.script
        ? await setupState.script?.content
        : null;
    if (scriptContent?.isNotEmpty == true) {
      rawConfig = await handleEvaluate(scriptContent!, rawConfig);
    }
    final panel = ref.read(panelSettingProvider);
    if (panel.isUsable) {
      rawConfig = excludePanelPortInTun(rawConfig, panel.port);
    }
    final realPatchConfig = patchConfig.copyWith(
      tun: patchConfig.tun.getRealTun(
        bypassPrivateRoute: networkSetting.bypassPrivateRoute,
      ),
    );
    final directory = await appPath.profilesPath;
    final injected = await _resolveInjectedProviders(
      setupState,
      proxyGroups: proxyGroups,
      rules: rules,
    );
    return MakeRealProfileState(
      rules: rules,
      proxyGroups: proxyGroups,
      injectedProxyProviders: injected.proxies,
      injectedRuleProviders: injected.rules,
      profilesPath: directory,
      profileId: profileId,
      rawConfig: rawConfig,
      realPatchConfig: realPatchConfig,
      overrides: setupState.overrides,
      keepEmptyDnsOverrides: setupState.profileType != ProfileType.custom,
      appendSystemDns: appendSystemDns,
      addedRules: setupState.addedRules,
      defaultUA: defaultUA,
      authentication: networkSetting.authentication.credentials,
      matchTarget: setupState.matchTarget,
      safeMode: ref.read(safeModeProvider),
    );
  }

  /// Only what the custom profile actually references is injected, so an
  /// app-level provider costs nothing in the profiles that never name it.
  Future<({Map<String, dynamic> proxies, Map<String, dynamic> rules})>
  _resolveInjectedProviders(
    SetupState setupState, {
    required List<ProxyGroup> proxyGroups,
    required List<Rule> rules,
  }) async {
    final usedProxyProviders = <String>{
      for (final proxyGroup in proxyGroups) ...?proxyGroup.use,
    };
    final usedRuleProviders = <String>{
      for (final rule in rules) ...rule.ruleSets,
      if (setupState.profileType == ProfileType.custom)
        ...setupState.overrides.ruleSets,
    };
    if (usedProxyProviders.isEmpty && usedRuleProviders.isEmpty) {
      return (
        proxies: const <String, dynamic>{},
        rules: const <String, dynamic>{},
      );
    }
    final options = setupState.overrides.proxyProviders;
    final proxies = <String, dynamic>{};
    for (final entry in setupState.profileProviders.entries) {
      if (!usedProxyProviders.contains(entry.key)) {
        continue;
      }
      proxies[entry.key] = {
        'type': 'file',
        'path': await appPath.getProfilePath(entry.value.toString()),
        ...?options[entry.key]?.definition,
      };
    }
    final clashProvidersAction = ref.read(
      clashProvidersActionProvider.notifier,
    );
    final ruleProviders = <String, dynamic>{};
    for (final provider in setupState.clashProviders) {
      if (!usedRuleProviders.contains(provider.label)) {
        continue;
      }
      final prepared = await clashProvidersAction.prepare(provider);
      ruleProviders[prepared.label] = prepared.definition(
        await prepared.corePath,
      );
    }
    return (proxies: proxies, rules: ruleProviders);
  }

  Future<String> getProfileWithId(int profileId) async {
    try {
      final setupState = await ref.read(setupStateProvider(profileId).future);
      final patchClashConfig = ref.read(patchClashConfigProvider);
      final res = await getProfile(
        setupState: setupState,
        patchConfig: patchClashConfig,
      );
      return res.yaml;
    } catch (e) {
      dialogs.showNotifier(e.toString(), level: MessageLevel.error);
    }
    return '';
  }

  PatchClashConfig _effectivePatchConfig(PatchClashConfig patchConfig) {
    if (ref.read(safeModeProvider)) {
      return patchConfig.copyWith(
        tun: patchConfig.tun.copyWith(enable: false),
        externalController: ExternalControllerStatus.close,
      );
    }
    final authorized =
        ref.read(authorizedTunEnableProvider) ==
        TunAuthorizationState.authorized;
    return patchConfig.copyWith(
      tun: patchConfig.tun.copyWith(
        enable: patchConfig.tun.enable && authorized,
      ),
      externalController: patchConfig.secret.isEmpty
          ? ExternalControllerStatus.close
          : patchConfig.externalController,
    );
  }

  @protected
  Future<AuthorizeCode> authorizeCore() {
    return SystemShell.authorizeCore();
  }

  @visibleForTesting
  Future<bool> requestAdmin(bool enableTun) async {
    if (!enableTun || ref.read(safeModeProvider)) {
      return true;
    }
    final authorizationState = ref.read(authorizedTunEnableProvider);
    if (authorizationState != TunAuthorizationState.none) {
      return true;
    }

    if (desktopStartup.headless && !await SystemShell.checkIsAdmin()) {
      commonPrint.log(
        SystemShell.hasHelperService
            ? 'Install the helper from a terminal: sudo "${appPath.helperPath}" install'
            : 'Headless TUN requires a pre-authorized Core. Use a DEB/RPM installation with its Helper service.',
      );
      throw StateError(currentAppLocalizations.tunAuthorizationFailed);
    }
    final authorizationNotifier = ref.read(
      authorizedTunEnableProvider.notifier,
    );
    authorizationNotifier.value = TunAuthorizationState.unauthorized;

    final code = await authorizeCore();

    switch (code) {
      case AuthorizeCode.success:
        authorizationNotifier.value = TunAuthorizationState.authorized;
        return false;
      case AuthorizeCode.none:
        authorizationNotifier.value = TunAuthorizationState.authorized;
        return true;
      case AuthorizeCode.error:
        authorizationNotifier.value = TunAuthorizationState.none;
        ref
            .read(patchClashConfigProvider.notifier)
            .update((state) => state.copyWith.tun(enable: false));
        dialogs.showNotifier(
          currentAppLocalizations.tunAuthorizationFailed,
          level: MessageLevel.error,
        );
        return true;
    }
  }

  /// An empty profile list is left alone: it is the first-run state, and it is
  /// what the profile stream holds before its first emission.
  @visibleForTesting
  Profile? recoverMissingProfile() {
    final profileId = ref.read(currentProfileIdProvider);
    if (profileId == null) return null;
    final profiles = ref.read(profilesProvider);
    if (profiles.isEmpty) return null;
    final fallback = profiles.first;
    commonPrint.log(
      'profile $profileId is missing, falling back to ${fallback.id}',
      logLevel: LogLevel.warning,
    );
    ref.read(currentProfileIdProvider.notifier).value = fallback.id;
    return fallback;
  }

  Future<_SetupTaskResult> _setupConfig({
    bool force = false,
    bool silence = false,
    Future<void> Function()? preloadInvoke,
    FutureOr Function()? onUpdated,
  }) async {
    final requestedProfile =
        ref.read(currentProfileProvider) ?? recoverMissingProfile();
    // A refresh failure is surfaced by safeRun; setup keeps the old profile.
    await globalState.safeRun(() async {
      if (requestedProfile == null ||
          requestedProfile.type != ProfileType.url) {
        return;
      }
      if (await pathExists(await requestedProfile.path)) return;
      final latest = ref.read(profilesProvider).getProfile(requestedProfile.id);
      if (latest != null) {
        await ref
            .read(profilesActionProvider.notifier)
            .updateProfile(latest, apply: false);
      }
    });
    final profile = requestedProfile == null
        ? null
        : ref.read(profilesProvider).getProfile(requestedProfile.id);
    commonPrint.log('setup ===> ${profile?.realLabel}');
    final patchConfig = ref.read(patchClashConfigProvider);
    final shouldContinueSetup = await requestAdmin(patchConfig.tun.enable);
    if (!shouldContinueSetup) {
      return _SetupTaskResult.handoffToCoreRestart;
    }
    final realPatchConfig = _effectivePatchConfig(patchConfig);
    final networkSetting = ref.read(networkSettingProvider);
    SetupState? setupState;
    final realProfile = await globalState.safeRun(() async {
      final state = await ref.read(setupStateProvider(profile?.id).future);
      setupState = state;
      return prepareProfileFileTask(
        await _profileInputs(state, realPatchConfig),
      );
    }, title: 'build profile');
    final profileFailed = realProfile == null;
    final profileId = profile?.id;
    final staged =
        profileId != null && _appliedInputs?.$1.profileId == profileId;
    if (profileFailed && staged) return _SetupTaskResult.failed;
    final inputs = switch (setupState) {
      final state? when !profileFailed => (
        state,
        realPatchConfig,
        networkSetting,
      ),
      _ => null,
    };
    try {
      final yamlMd5 = realProfile?.md5 ?? '';
      if (!profileFailed && yamlMd5 == globalState.lastConfigMd5 && !force) {
        _appliedInputs = inputs;
        return _SetupTaskResult.completed;
      }
      if (!staged) _appliedInputs = null;
      globalState.lastConfigMd5 = null;
      if (system.isAndroid) {
        await ref.read(vpnOptionsProvider.future);
        await preferences.saveShareState(ref.read(sharedStateProvider));
      }
      // Recaptured so _start's catch can roll back after safeRun swallows it.
      (Object, StackTrace)? handoffFailure;
      var setupFailed = false;
      await globalState.loadingRun(
        () async {
          String? pending;
          try {
            if (profileId != null) {
              await appPath.ensureProviderDirs(profileId);
            }
            final configPath = await appPath.configFilePath;
            final target = staged ? '$configPath.pending' : configPath;
            if (realProfile == null) {
              await writePathAsStringAtomically(target, '');
            } else {
              await realProfile.write(target);
            }
            if (staged) pending = target;
            final message = await _core.setupConfig(
              params: _setupParams(staged: staged),
              preloadInvoke: preloadInvoke,
            );
            if (message.isNotEmpty) {
              await globalState.safeRun(() => onUpdated?.call());
              throw MessageException(message);
            }
          } catch (e, s) {
            setupFailed = true;
            if (preloadInvoke != null) {
              handoffFailure = (e, s);
            }
            if (pending case final path?) {
              await globalState.safeRun(() => safeDeletePath(path));
            }
            rethrow;
          }
          globalState.lastConfigMd5 = yamlMd5;
          _appliedInputs = inputs;
          await onUpdated?.call();
        },
        silence: true,
        tag: !silence ? LoadingTag.proxies : null,
      );
      if (handoffFailure != null) {
        Error.throwWithStackTrace(handoffFailure!.$1, handoffFailure!.$2);
      }
      if (setupFailed || profileFailed) {
        return _SetupTaskResult.failed;
      }
      return _SetupTaskResult.completed;
    } finally {
      realProfile?.dispose?.call();
    }
  }
}

@visibleForTesting
Map<String, dynamic> excludePanelPortInTun(
  Map<String, dynamic> rawConfig,
  int port,
) {
  if (port < 1 || port > 65535) {
    return rawConfig;
  }
  final existingTun = rawConfig['tun'];
  final tun = existingTun is Map
      ? Map<String, dynamic>.from(existingTun)
      : <String, dynamic>{};
  tun['exclude-src-port'] = _appendTunPort(tun['exclude-src-port'], port);
  tun['exclude-dst-port'] = _appendTunPort(tun['exclude-dst-port'], port);
  return {...rawConfig, 'tun': tun};
}

List<int> _appendTunPort(Object? raw, int port) {
  final ports = <int>[
    if (raw is List)
      for (final item in raw)
        if (item is int)
          item
        else if (item is num)
          item.toInt()
        else if (item is String && int.tryParse(item) != null)
          int.parse(item),
  ];
  if (!ports.contains(port)) {
    ports.add(port);
  }
  return ports;
}
