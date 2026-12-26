part of '../action.dart';

enum _SetupTaskResult { completed, handoffToCoreRestart, failed }

typedef _SetupInputs = (SetupState, PatchClashConfig, NetworkProps);

extension _RunDecisions on RunIntents {
  dynamic decide(String action, [Map<String, Object?> input = const {}]) =>
      jsonDecode(step(request: jsonEncode({'action': action, ...input})));
}

@Riverpod(keepAlive: true)
class SetupAction extends _$SetupAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  Timer? _runtimeTimer;
  StreamSubscription<int?>? _panelStartTimes;
  StreamSubscription<TrafficSnapshot>? _panelTraffic;
  final _setupScheduler = SerialTaskScheduler();
  final _listenerScheduler = SerialTaskScheduler();
  RunIntents? _intents;
  RunIntents get _runs => _intents ??= RunIntents.create();
  DateTime? _startTime;
  _SetupInputs? _appliedInputs;
  bool _resetting = false;

  Future<void> _stopForReset() async {
    _resetting = true;
    _stopRuntimeTicker();
    debouncer.cancel(FunctionTag.applyProfile);
    debouncer.cancel(FunctionTag.updateConfig);
    debouncer.cancel(FunctionTag.suspend);
    await Future.wait([_setupScheduler.drained, _listenerScheduler.drained]);
  }

  bool get _isRunning => _startTime != null && _startTime!.isBeforeNow;

  DateTime? get startTime => _startTime;

  @override
  void build() {
    ref.onDispose(() {
      _intents?.dispose();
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

  SetupParams _setupParams({required bool staged, required int? profileId}) {
    final selectedMap = ref.read(selectedMapProvider);
    final appSetting = ref.read(appSettingProvider);
    return SetupParams(
      profileId: profileId,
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
      _updateRunTime();
      return;
    }

    _startTime ??= DateTime.now();
    _updateRunTime();
    syncRuntimeTicker();
  }

  void syncRuntimeTicker() {
    if (_resetting || _startTime == null || !_isTrafficShown) {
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
    final shouldRun = lifecycleDecision('initial', {
      'running': _isRunning,
      'auto': ref.read(appSettingProvider).autoRun,
    }) as bool;
    if (shouldRun) {
      await setRunning(true, initialize: true);
    } else {
      await globalState.safeRun(() => applyProfile(force: true));
    }
  }

  Future<bool> setRunning(bool running, {bool initialize = false}) {
    if (_resetting) return Future.value(false);
    if (system.isWeb) {
      return panelCoreClient.setRunning(running);
    }
    return _run(running, initialize: initialize);
  }

  Future<bool> _run(
    bool running, {
    bool initialize = false,
    bool restart = false,
  }) async {
    final ready = ref.read(initProvider);
    final selected = running && ready ? ref.read(currentProfileIdProvider) : null;
    final request = _runs.decide('request', {
      'running': running,
      'initialize': initialize ||
          (selected != null && selected != _appliedInputs?.$1.profileId),
      'ready': ready,
    }) as Map?;
    if (request == null) return true;
    final ticket = request['ticket'] as int;
    final previous = _startTime;
    _setLocalRunning(running);
    String finish({bool failed = false}) => _runs.decide('finish', {
      'ticket': ticket,
      'failed': failed,
      'initialize': request['initialize'],
    }) as String;

    if (request['initialize'] == true) {
      globalState.needInitStatus = false;
      var applied = false;
      try {
        applied = await applyProfile(
          force: true,
          preloadInvoke: () => _listen(ticket),
        );
      } catch (_) {
        applied = false;
      }
      if (ref.mounted && !applied && finish(failed: true) == 'stop') {
        await globalState.safeRun(() => setRunning(false));
      }
      return applied;
    }

    try {
      await _listen(ticket);
    } catch (_) {
      if (ref.mounted && finish(failed: true) == 'rollback') {
        _startTime = previous;
        _setLocalRunning(previous != null);
      }
      rethrow;
    }
    if (!ref.mounted) return false;
    switch (finish()) {
      case 'apply':
        applyProfileDebounce(force: true, silence: true);
      case 'reset':
        resetCoreTraffic();
        ref.read(trafficsProvider.notifier).clear();
        ref.read(totalTrafficProvider.notifier).value = const Traffic();
        ref.read(trafficSampleTimeProvider.notifier).value = null;
        if (restart) return setRunning(true);
    }
    return true;
  }

  Future<void> _listen(int? ticket) => _listenerScheduler.run(() async {
    bool? target() => _resetting || !ref.mounted ? null : _runs.decide('listener', {
      'ticket': ticket,
      'sync': ticket == null,
      'safe': ref.read(safeModeProvider),
      'suspended': ref.read(suspendProvider),
      'started': ref.read(isStartProvider),
    }) as bool?;

    final initial = target();
    if (initial == null) return;
    final vpnOptions = initial ? await ref.read(vpnOptionsProvider.future) : null;
    final running = target();
    if (running == null) return;
    await setCoreRunning(running);
    if (!ref.mounted ||
        ticket != null && _runs.decide('current', {'ticket': ticket}) != true) {
      return;
    }
    ref.read(runningVpnOptionsProvider.notifier).value = running
        ? vpnOptions
        : null;
  });

  void syncSuspend() {
    if (system.isWeb) return;
    debouncer.call(FunctionTag.suspend, () => _listen(null));
  }

  Future<void> restartVpn() async {
    if (!ref.read(isStartProvider) || system.isWeb) return;
    await _run(false, restart: true);
  }

  Future<void> updateConfigDebounce() async {
    debouncer.call(FunctionTag.updateConfig, updateConfig);
  }

  @protected
  Future<bool> setCoreRunning(bool running) {
    if (running && ref.read(currentProfileProvider) == null) {
      throw MessageException(currentAppLocalizations.nullProfileDesc);
    }
    return running ? _core.startListener() : _core.stopListener();
  }

  @protected
  void resetCoreTraffic() {
    _core.resetTraffic();
  }

  @visibleForTesting
  Future<void> updateConfig() async {
    if (_resetting || system.isWeb) return;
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
    if (_resetting) return;
    if (system.isWeb) {
      debouncer.call(FunctionTag.applyProfile, () => panelCoreClient.applyProfile());
      return;
    }
    _runs.decide('debounce', {'force': force});
    debouncer.call(FunctionTag.applyProfile, (silence) {
      if (!ref.mounted) return;
      final force = _runs.decide('consume') as bool;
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
    if (_resetting) return false;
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
    if (_resetting) return false;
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

  Future<void> validateCandidate(Profile profile, String path) async {
    final state = await ref.read(setupStateProvider(profile.id).future);
    if (state.profileId != profile.id) throw StateError('Subscription changed');
    final data = await _profileInputs(
      state,
      _effectivePatchConfig(ref.read(patchClashConfigProvider)),
      candidate: path,
    );
    if (data == null) throw StateError('Missing profile');
    final candidate = await appPath.tempFilePath;
    final prepared = await prepareProfileFileTask(data);
    try {
      await prepared.write(candidate);
      final error = await _core.validateConfig(candidate, runtime: true);
      if (error.isNotEmpty) throw Exception(error);
    } finally {
      prepared.dispose?.call();
      await safeDeletePath(candidate);
    }
  }

  Future<MakeRealProfileState?> _profileInputs(
    SetupState setupState,
    PatchClashConfig patchConfig, {
    String? candidate,
  }) async {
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
    final rawConfig = isCustom
        ? {
            'proxies': await compute(_appProxies, (
              setupState.appProxies,
              setupState.proxyDialers,
              setupState.proxyGroups,
            )),
          }
        : candidate == null
        ? await _core.getConfig(profileId)
        : await _core.readConfigFile(candidate);
    final proxyGroups = isCustom ? setupState.proxyGroups : <ProxyGroup>[];
    final rules = isCustom ? setupState.rules : <Rule>[];
    final scriptContent =
        !isCustom && setupState.extendType == ExtendType.script
        ? await setupState.script?.content
        : null;
    final panel = ref.read(panelSettingProvider);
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
      scriptSource: scriptContent,
      subscription: setupState.profileType == ProfileType.url,
      realPatchConfig: realPatchConfig,
      overrides: setupState.overrides,
      keepEmptyDnsOverrides: setupState.profileType != ProfileType.custom,
      appendSystemDns: appendSystemDns,
      addedRules: setupState.addedRules,
      defaultUA: defaultUA,
      authentication: networkSetting.authentication.credentials,
      matchTarget: setupState.matchTarget,
      panelPort: panel.isUsable ? panel.port : null,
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
    final used = providerNames(
      proxyGroups,
      rules,
      setupState.profileType == ProfileType.custom ? setupState.overrides : null,
    );
    final usedProxyProviders = used.proxy.toSet();
    final usedRuleProviders = used.rule.toSet();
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

  Future<ProfilePreview> getProfileWithId(int profileId) async {
    try {
      final setupState = await ref.read(setupStateProvider(profileId).future);
      final patchClashConfig = ref.read(patchClashConfigProvider);
      final data = await _profileInputs(setupState, _effectivePatchConfig(patchClashConfig));
      if (data != null) return await traceProfileTask(data);
    } catch (e) {
      dialogs.showNotifier(e.toString(), level: MessageLevel.error);
    }
    return (yaml: '', trace: const <String, dynamic>{});
  }

  PatchClashConfig _effectivePatchConfig(PatchClashConfig patchConfig) {
    final effective = lifecycleDecision('effective', {
      'safe': ref.read(safeModeProvider),
      'tun': patchConfig.tun.enable,
      'authorized': ref.read(authorizedTunEnableProvider) ==
          TunAuthorizationState.authorized,
      'hasSecret': patchConfig.secret.isNotEmpty,
    }) as Map;
    return patchConfig.copyWith(
      tun: patchConfig.tun.copyWith(
        enable: effective['tun'] as bool,
        stack: patchConfig.tun.supportedStack(linux: system.isLinux),
        congestionController: patchConfig.tun.supportedCongestion,
      ),
      externalController: effective['controller'] == true
          ? patchConfig.externalController
          : ExternalControllerStatus.close,
    );
  }

  @protected
  Future<AuthorizeCode> authorizeCore() {
    return SystemShell.authorizeCore();
  }

  Future<void> retryTunAuthorization() async {
    if (ref.read(authorizedTunEnableProvider) != TunAuthorizationState.denied ||
        !ref.read(patchClashConfigProvider).tun.enable) {
      return;
    }
    ref.read(authorizedTunEnableProvider.notifier).value = TunAuthorizationState.none;
    await updateConfig();
  }

  @visibleForTesting
  Future<bool> requestAdmin(bool enableTun) async {
    if (!enableTun && ref.read(authorizedTunEnableProvider) == TunAuthorizationState.denied) {
      ref.read(authorizedTunEnableProvider.notifier).value = TunAuthorizationState.none;
    }
    if (lifecycleDecision('authorize', {
      'tun': enableTun,
      'safe': ref.read(safeModeProvider),
      'state': ref.read(authorizedTunEnableProvider).name,
    }) != true) {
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

    final AuthorizeCode code;
    try {
      code = await authorizeCore();
    } catch (_) {
      if (ref.mounted) authorizationNotifier.value = TunAuthorizationState.denied;
      rethrow;
    }
    if (!ref.mounted) return true;
    switch (code) {
      case AuthorizeCode.success:
        authorizationNotifier.value = TunAuthorizationState.authorized;
        return false;
      case AuthorizeCode.none:
        authorizationNotifier.value = TunAuthorizationState.authorized;
        return true;
      case AuthorizeCode.error:
        authorizationNotifier.value = TunAuthorizationState.denied;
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
    if (profile == null) {
      if (preloadInvoke != null) {
        dialogs.showNotifier(currentAppLocalizations.nullProfileDesc, level: MessageLevel.error);
      }
      return _SetupTaskResult.failed;
    }
    commonPrint.log('setup ===> ${profile.realLabel}');
    final patchConfig = ref.read(patchClashConfigProvider);
    final shouldContinueSetup = await requestAdmin(patchConfig.tun.enable);
    if (!shouldContinueSetup) {
      return _SetupTaskResult.handoffToCoreRestart;
    }
    final realPatchConfig = _effectivePatchConfig(patchConfig);
    final networkSetting = ref.read(networkSettingProvider);
    SetupState? setupState;
    final realProfile = await globalState.safeRun(() async {
      final state = await ref.read(setupStateProvider(profile.id).future);
      if (state.profileId != profile.id) throw StateError('Subscription changed');
      setupState = state;
      final data = await _profileInputs(state, realPatchConfig);
      if (data == null) throw StateError('Missing profile');
      return prepareProfileFileTask(data);
    }, title: 'build profile');
    final profileId = profile.id;
    final yamlMd5 = realProfile?.md5 ?? '';
    final plan = lifecycleDecision('apply', {
      'failed': realProfile == null || profileId != setupState?.profileId,
      'profile': profileId,
      'applied': _appliedInputs?.$1.profileId,
      'digest': yamlMd5,
      'previous': globalState.lastConfigMd5,
      'force': force,
    });
    final staged = plan == 'stage';
    if (realProfile == null || plan == 'reject') {
      realProfile?.dispose?.call();
      return _SetupTaskResult.failed;
    }
    final inputs = switch (setupState) {
      final state? => (
        state,
        realPatchConfig,
        networkSetting,
      ),
      _ => null,
    };
    try {
      if (plan == 'skip') {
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
            await appPath.ensureProviderDirs(profileId);
            final configPath = await appPath.configFilePath;
            final target = staged ? '$configPath.pending' : configPath;
            await realProfile.write(target);
            if (staged) pending = target;
            final message = await _core.setupConfig(
              params: _setupParams(staged: staged, profileId: profileId),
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
      if (setupFailed) {
        return _SetupTaskResult.failed;
      }
      return _SetupTaskResult.completed;
    } finally {
      realProfile.dispose?.call();
    }
  }
}

Future<List<Map<String, dynamic>>> _appProxies(
  (List<CustomProxy>, Map<int, String>, List<ProxyGroup>) input,
) async {
  if (!isRustRuntimeReady) await initRustRuntime();
  return appProxiesPayload(input.$1, dialers: input.$2, groups: input.$3);
}
