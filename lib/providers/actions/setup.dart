part of '../action.dart';

@Riverpod(keepAlive: true)
class SetupAction extends _$SetupAction {
  Timer? _runtimeTimer;
  StreamSubscription<TrafficSnapshot>? _panelTraffic;
  DateTime? _startTime;

  @override
  void build() {
    ref.onDispose(() {
      _stopRuntimeTicker();
      unawaited(_panelTraffic?.cancel());
    });
    ref.listen(appVisibleProvider, (_, _) => syncRuntimeTicker());
  }

  void resetHost() {
    unawaited(_panelTraffic?.cancel());
    _panelTraffic = null;
    _runtimeTimer?.cancel();
    _runtimeTimer = null;
    _startTime = null;
    ref.read(trafficsProvider.notifier).value = FixedList(trafficSampleLength);
    ref.read(totalTrafficProvider.notifier).value = const Traffic();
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

  void syncRuntimeTicker() {
    if (_startTime == null || !ref.read(appVisibleProvider)) {
      _stopRuntimeTicker();
      return;
    }
    if (_runtimeTimer != null) {
      return;
    }
    panelCoreClient.watchTraffic(true);
    _refreshRunningState();
    _runtimeTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _refreshRunningState(),
    );
  }

  void _stopRuntimeTicker() {
    if (_runtimeTimer != null) {
      panelCoreClient.watchTraffic(false);
    }
    _runtimeTimer?.cancel();
    _runtimeTimer = null;
  }

  void _refreshRunningState() {
    _updateRunTime();
  }

  void _updateRunTime() {
    final startTime = _startTime;
    ref.read(runTimeProvider.notifier).value = startTime == null
        ? null
        : DateTime.now().millisecondsSinceEpoch -
              startTime.millisecondsSinceEpoch;
  }

  void followHost(int? startedAt) {
    if (startedAt == null) {
      ref.read(trafficsProvider.notifier).value = FixedList(
        trafficSampleLength,
      );
      ref.read(totalTrafficProvider.notifier).value = const Traffic();
      ref.read(requestCountProvider.notifier).value = 0;
      ref.read(dnsQueryCountProvider.notifier).value = 0;
    }
    _startTime = startedAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(startedAt);
    _updateRunTime();
    syncRuntimeTicker();
    _panelTraffic ??= panelCoreClient.traffic.listen((sample) {
      if (_runtimeTimer == null) return;
      ref.read(requestCountProvider.notifier).value = panelCoreClient.requests;
      ref.read(dnsQueryCountProvider.notifier).value = panelCoreClient.dns;
      ref.read(commonActionProvider.notifier).recordTraffic(sample);
    });
  }

  Future<bool> setRunning(bool running, {bool initialize = false}) {
    return panelCoreClient.setRunning(running);
  }

  void changeMode(Mode mode) {
    unawaited(globalState.safeRun(() => panelCoreClient.setMode(mode.name)));
  }
}
