import 'dart:async';

import 'package:funclash/core/desktop/model.dart';
import 'package:funclash/core/event.dart';
import 'package:funclash/core/interface.dart';
import 'package:funclash/core/method.dart';
import 'package:funclash/remote/panel_protocol.dart';
import 'package:funclash/remote/panel_service.dart';
import 'package:funclash/remote/panel_session.dart';

const _disconnected = CoreMethodException(
  code: 'transport_disconnected',
  message: 'this panel is not linked to a host',
);

/// A panel asking the host to start says nothing the host was not already
/// going to decide for itself, so the request is reported as merged into it.
const _hostOwnsIt = CoreLifecycleResult(
  revision: 0,
  outcome: CoreLifecycleOutcome.coalesced,
);

final class PanelCoreClient extends CoreHandlerInterface {
  @override
  bool get supportsProbeBatches => false;

  PanelService? _service;
  PanelService? get service => _service;
  final _services = StreamController<PanelService?>.broadcast();
  Stream<PanelService?> get services => _services.stream;

  Future<void> importSubscription(String url, String label) =>
      _call<Object?>('panel.importSubscription', {'url': url, 'label': label});

  Future<void> updateSubscription(int id) async {
    if (await _call<Object?>('panel.updateSubscription', id.toString()) != true) {
      throw const CoreMethodException(
        code: 'subscription_superseded',
        message: 'Subscription refresh was superseded',
      );
    }
  }

  Future<void> deleteSubscription(int id) =>
      _call<Object?>('panel.deleteSubscription', id.toString());

  Future<void> setMode(String mode) => _call<Object?>('panel.setMode', mode);

  final Map<String, Completer<Object?>> _pending = {};
  final _traffic = StreamController<TrafficSnapshot>.broadcast();
  Stream<TrafficSnapshot> get traffic => _traffic.stream;

  void watchTraffic(bool enabled) {
    _session?.send(PanelFrame(PanelChannel.core, {'watchTraffic': enabled}));
  }

  final _refreshes = StreamController<void>.broadcast();
  Stream<void> get proxyRefreshes => _refreshes.stream;

  final _startTimes = StreamController<int?>.broadcast();

  Stream<int?> get startTimes => _startTimes.stream;

  Future<void> activateProfile(int id) =>
      _call<Object?>('panel.activateProfile', id.toString());

  Future<bool> selectProxy(int id, String group, String proxy) async =>
      await _call<bool>('panel.selectProxy', {
        'profileId': id.toString(),
        'group': group,
        'proxy': proxy,
      }) ??
      false;

  Future<int?> getStartTime() => _call<int>('panel.getStartTime');

  Future<bool> setRunning(bool running) async =>
      await _call<bool>('panel.setRunning', running) ?? false;

  Future<bool> applyProfile() async =>
      await _call<bool>('panel.applyProfile') ?? false;

  Future<bool> restartHostCore() async =>
      await _call<bool>('panel.restartCore') ?? false;

  PanelSession? _session;
  StreamSubscription<PanelFrame>? _frames;
  int _nextId = 0;

  bool get isLinked => _session != null;

  int get pendingCount => _pending.length;

  Future<void> bind(PanelSession session, {PanelService? service}) async {
    await unbind();
    _session = session;
    _service = service;
    _frames = session.frames
        .where((frame) => frame.channel == PanelChannel.core)
        .listen(_receive, onDone: () => unawaited(unbind()));
  }

  Future<void> unbind() async {
    clearProxySnapshot();
    if (_session != null && _service != null) _services.add(null);
    _session = null;
    await _frames?.cancel();
    _frames = null;
    _failPending();
  }

  @override
  Future<T?> invokeMethod<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
  }) => _call<T>(method.name, arguments);

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    final session = _session;
    if (session == null) {
      throw _disconnected;
    }
    final id = '${_nextId++}';
    final completer = Completer<Object?>();
    _pending[id] = completer;
    try {
      session.send(
        PanelFrame(
          PanelChannel.core,
          PanelCall(id: id, method: method, arguments: arguments).toJson(),
        ),
      );
      return await (_service == null
              ? completer.future
              : completer.future.timeout(const Duration(seconds: 45)))
          as T?;
    } finally {
      _pending.remove(id);
    }
  }

  @override
  Future<CoreLifecycleResult> start() async => _hostOwnsIt;

  @override
  Future<CoreLifecycleResult> restart() async => _hostOwnsIt;

  @override
  Future<CoreLifecycleResult> stop() async => _hostOwnsIt;

  @override
  Future<CoreLifecycleResult> close() async {
    final session = _session;
    await unbind();
    await session?.close();
    await _services.close();
    await _startTimes.close();
    await _refreshes.close();
    await _traffic.close();
    return _hostOwnsIt;
  }

  void _receive(PanelFrame frame) {
    if (frame.payload case {'traffic': final Map<String, dynamic> sample}) {
      _traffic.add(trafficSnapshotFromJson(sample));
      return;
    }
    if (frame.payload case {'refreshProxies': true}) {
      _refreshes.add(null);
      return;
    }
    if (frame.payload case {'startedAt': final Object? startedAt}) {
      if (startedAt == null || startedAt is int) {
        _startTimes.add(startedAt as int?);
      }
      return;
    }
    if (_service != null) {
      if (frame.payload case {'service': final Map<String, dynamic> data}) {
        _service = PanelService.fromJson(data);
        _services.add(_service);
        return;
      }
      if (frame.payload case {'event': _}) return;
    }
    final pushed = PanelEvent.fromJson(frame.payload);
    if (pushed != null) {
      for (final event in coreEventsFromData(pushed.data)) {
        coreEventManager.sendEvent(event);
      }
      return;
    }
    final reply = PanelReply.fromJson(frame.payload);
    if (reply == null) {
      return;
    }
    final completer = _pending.remove(reply.id);
    if (completer == null || completer.isCompleted) {
      return;
    }
    final error = reply.error;
    if (error == null) {
      completer.complete(reply.result);
      return;
    }
    completer.completeError(
      CoreMethodException(
        code: error.code,
        message: error.message,
        details: error.details,
      ),
    );
  }

  void _failPending() {
    final waiting = _pending.values.toList();
    _pending.clear();
    for (final completer in waiting) {
      if (!completer.isCompleted) {
        completer.completeError(_disconnected);
      }
    }
  }
}

final panelCoreClient = PanelCoreClient();
