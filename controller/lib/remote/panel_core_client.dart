import 'dart:async';
import 'dart:convert';

import 'package:funclash_controller/common/probe_batch.dart';

import 'package:funclash_controller/core/desktop/model.dart';
import 'package:funclash_controller/core/event.dart';
import 'package:funclash_controller/core/interface.dart';
import 'package:funclash_controller/core/method.dart';
import 'package:funclash_controller/models/models.dart'
    show DAVProps, Delay, TrackerInfo, Metadata, DnsQuery, ExternalProvider;
import 'package:funclash_controller/remote/panel_protocol.dart';
import 'package:funclash_controller/remote/panel_service.dart';
import 'package:funclash_controller/remote/panel_session.dart';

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
  PanelService? _service;
  PanelService? get service => _service;
  final _services = StreamController<PanelService?>.broadcast();
  Stream<PanelService?> get services => _services.stream;

  String origin = '';
  int live = 0;
  int requests = 0;
  int dns = 0;

  Future<Map<String, dynamic>> trafficReport(Map<String, dynamic> request) async =>
      (await _call<Map<String, dynamic>>('panel.trafficReport', request))!;

  Future<bool> trafficSettings(Map<String, dynamic> request) async =>
      await _call<bool>('panel.trafficSettings', request) == true;

  Future<List<Map<String, dynamic>>> activity(
    String page, {
    String query = '',
    int offset = 0,
    int? limit,
  }) async =>
      (await _call<List<dynamic>>(
        'panel.activity',
        service?.supportsActivityPages == true
            ? {
                'view': page,
                'offset': offset,
                if (limit != null) 'limit': limit,
                if (query.isNotEmpty && query.length <= 128) 'query': query,
              }
            : page,
      ))!.cast<Map<String, dynamic>>();

  // Protocol v2 does not expose event times.
  static final _unknownTime = DateTime.fromMillisecondsSinceEpoch(0);

  Future<List<TrackerInfo>> connections(String page) async =>
      _trackers(await activity(page));

  final _livePages = LivePageCache();

  Future<List<TrackerInfo>?> liveConnections({
    required String query,
    required int pages,
    required bool Function() current,
  }) async {
    final rows = await readLivePages(
      cache: _livePages,
      query: query,
      pages: pages,
      current: current,
      fetch: (args) async =>
          (await _call<Map<String, dynamic>>('panel.activity', args))!,
    );
    return rows == null ? null : _trackers(rows);
  }

  List<TrackerInfo> _trackers(List<Map<String, dynamic>> rows) {
    return [
      for (final (index, row) in rows.indexed)
        TrackerInfo(
          id: row['id'] as String? ?? '$index',
          uploadSpeed: row['uploadSpeed'] as int?,
          downloadSpeed: row['downloadSpeed'] as int?,
          metadata: Metadata(
            host: row['host'] as String? ?? '',
            destinationPort: row['port']?.toString() ?? '',
            network: row['type'] as String? ?? '',
          ),
          start: DateTime.tryParse(row['start'] as String? ?? '')?.toLocal() ??
              _unknownTime,
          rule: row['rule'] as String? ?? '',
          rulePayload: row['rulePayload'] as String? ?? '',
          timings: {
            if (row['timings'] case final Map values)
              for (final key in ['dns', 'tcp', 'tls', 'firstByte'])
                if (values[key] case final int us when us >= 0) key: us,
          },
          failureStage: switch (row['failureStage']) {
            'dns' || 'tcp' || 'tls' || 'dial' => row['failureStage'] as String,
            _ => null,
          },
          chains: [if (row['route'] case final String route) route],
          upload: row['up'] as int? ?? 0,
          download: row['down'] as int? ?? 0,
        ),
    ];
  }

  Future<List<DnsQuery>> dnsQueries({String query = ''}) async => [
    for (final row in await activity('dns', query: query))
      DnsQuery(
        domain: row['host'] as String? ?? '',
        type: row['type'] as String? ?? '',
        time: _unknownTime,
        rcode: row['route'] as String? ?? '',
        delay: (row['delay'] as num?)?.round() ?? 0,
      ),
  ];

  @override
  Future<List<TrackerInfo>> getConnections() => connections('live');

  @override
  Future<int> getConnectionCount() async => live;

  final _probes = ProbeBatch();

  @override
  Future<Delay?> asyncTestDelay(String url, String proxyName) async {
    final id = service?.active;
    final session = _session;
    if (id == null || session == null) return null;
    bool current() => identical(session, _session) && service?.active == id;
    final value = await _probes.enqueue((session, id, url), proxyName, (names) {
      if (!current()) throw _disconnected;
      return _call<Map<String, dynamic>>('panel.delays', {
        'profileId': id.toString(),
        'nodes': names,
        if (service?.supportsDelayDetails == true) ...{
          'details': true,
          'timeout': 8000,
        },
      });
    });
    if (!current()) return null;
    return Delay(name: proxyName, url: url, value: value ?? -1);
  }

  Future<void> importSubscription(String url, String label) =>
      _call<Object?>('panel.importSubscription', {'url': url, 'label': label});

  Future<String?> subscriptionRevision(int id) =>
      _call<String>('panel.getSubscriptionRevision', id.toString());

  Future<void> editSubscription(
    RemoteProfile profile,
    RemoteProfile original, {
    String? fileRevision,
  }) =>
      _call<Object?>('panel.editSubscription', {
        'id': profile.id.toString(),
        'label': profile.label,
        'expected': {
          'label': original.label,
          if (fileRevision != null) 'fileRevision': fileRevision,
          'updated': original.lastUpdateDate?.millisecondsSinceEpoch,
          'airportUrl': original.airportUrl,
          'autoUpdate': original.autoUpdate,
          'intervalMinutes': original.autoUpdateDuration.inMinutes,
        },
        if (profile.url.isNotEmpty) 'url': profile.url,
        'settings': {
          'airportUrl': profile.airportUrl,
          'autoUpdate': profile.autoUpdate,
          'intervalMinutes': profile.autoUpdateDuration.inMinutes,
        },
      });

  Future<List<ExternalProvider>> providers(int id) async {
    final rows = (await _call<List<dynamic>>(
      'panel.getProviders',
      id.toString(),
    ))!;
    return [
      for (final row in rows)
        ExternalProvider(
          name: row['name'] as String,
          type: row['type'] as String,
          count: row['count'] as int,
          updateAt: DateTime.fromMillisecondsSinceEpoch(row['updated'] as int),
          vehicleType: 'HTTP',
        ),
    ];
  }

  Future<void> refreshProvider(int id, ExternalProvider provider) =>
      _call<Object?>('panel.updateProvider', {
        'profileId': id.toString(),
        'name': provider.name,
        'type': provider.type,
        'updated': provider.updateAt.millisecondsSinceEpoch,
      });

  Future<({int revision, Map<String, dynamic> dns})> dnsOverrides(
    int id,
  ) async {
    final data = (await _call<Map<String, dynamic>>(
      'panel.getDnsOverrides',
      id.toString(),
    ))!;
    return (
      revision: data['revision'] as int,
      dns: data['dns'] as Map<String, dynamic>,
    );
  }

  Future<void> setDnsOverrides(
    int id,
    int revision,
    Map<String, Object?> dns,
  ) => _call<Object?>('panel.setDnsOverrides', {
    'profileId': id.toString(),
    'revision': revision,
    'dns': dns,
  });

  Future<({int revision, List<String> rules})> addedRules(int id) async {
    final data = (await _call<Map<String, dynamic>>(
      'panel.getAddedRules',
      id.toString(),
    ))!;
    return (
      revision: data['revision'] as int,
      rules: (data['rules'] as List).cast<String>(),
    );
  }

  Future<void> setAddedRules(int id, int revision, List<String> rules) =>
      _call<Object?>('panel.setAddedRules', {
        'profileId': id.toString(),
        'revision': revision,
        'rules': rules,
      });

  Future<void> updateSubscription(int id) async {
    if (await _call<Object?>('panel.updateSubscription', id.toString()) != true) {
      throw const CoreMethodException(
        code: 'subscription_superseded',
        message: 'Subscription refresh was superseded',
      );
    }
  }

  Future<void> rollbackSubscription(int id, int updated) =>
      _call<Object?>('panel.rollbackSubscription', {
        'profileId': id.toString(),
        'updated': updated,
      });

  Future<void> deleteSubscription(int id) =>
      _call<Object?>('panel.deleteSubscription', id.toString());

  Future<void> setWebDav(DAVProps? dav, [String? passphrase]) => _call<Object?>(
    'panel.setWebDav',
    dav == null
        ? null
        : {
            'uri': dav.uri,
            'user': dav.user,
            'password': dav.password,
            'passphrase': passphrase,
          },
  );

  Future<void> setWebDavAuto(bool enabled) =>
      _call<Object?>('panel.setWebDavAuto', enabled);

  Future<int> backupSubscriptions() async => (await _call<int>(
    'panel.backupSubscriptions',
    null,
    const Duration(seconds: 90),
  ))!;

  Future<int> restoreSubscriptions() async => (await _call<int>(
    'panel.restoreSubscriptions',
    null,
    const Duration(seconds: 135),
  ))!;

  Future<void> setMode(String mode) => _call<Object?>('panel.setMode', mode);

  final Map<String, Completer<Object?>> _pending = {};
  bool _visible = true;
  bool _watching = false;
  late final _traffic = StreamController<TrafficSnapshot>.broadcast(
    onListen: _syncTraffic,
    onCancel: _syncTraffic,
  );
  Stream<TrafficSnapshot> get traffic => _traffic.stream;

  void setVisible(bool visible) {
    _visible = visible;
    _syncTraffic();
  }

  void _syncTraffic() {
    final session = _session;
    final enabled = _visible && _traffic.hasListener;
    if (session == null || session.isClosed || enabled == _watching) return;
    _watching = enabled;
    session.send(PanelFrame(PanelChannel.core, {'watchTraffic': enabled}));
  }

  final _refreshes = StreamController<void>.broadcast();
  Stream<void> get proxyRefreshes => _refreshes.stream;

  final _startTimes = StreamController<int?>.broadcast();

  Stream<int?> get startTimes => _startTimes.stream;

  Future<String> pair(String name) async =>
      (await _call<String>('panel.pair', name))!;

  Future<List<Map<String, dynamic>>> controllers() async =>
      (await _call<List<dynamic>>(
        'panel.devices',
      ))!.cast<Map<String, dynamic>>();

  Future<void> revoke(String id) => _call<Object?>('panel.revoke', id);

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

  Future<void> retryTunAuthorization() async {
    if (service?.canRetryTun != true || await _call<bool>('panel.retryTunAuthorization') != true) {
      throw StateError('TUN unavailable');
    }
  }

  Future<bool> restartHostCore() async =>
      await _call<bool>('panel.restartCore') ?? false;

  bool _closed = false;
  int _revision = 0;
  PanelSession? _session;
  StreamSubscription<PanelFrame>? _frames;
  int _nextId = 0;

  bool get isLinked => _session != null;

  bool Function() sessionGuard() {
    final session = _session;
    return () => session != null && identical(session, _session);
  }

  int get pendingCount => _pending.length;

  Future<void> bind(PanelSession session, {PanelService? service}) async {
    final revision = ++_revision;
    await _detach();
    if (_closed || revision != _revision || session.isClosed) {
      throw _disconnected;
    }
    _session = session;
    _syncTraffic();
    _service = service;
    _services.add(service);
    _frames = session.frames
        .where((frame) => frame.channel == PanelChannel.core)
        .listen((frame) {
          if (_session == session) _receive(frame);
        }, onDone: () {
          if (_session == session) unawaited(unbind());
        });
  }

  Future<void> disconnect() async {
    final session = _session;
    await unbind();
    await session?.close();
  }

  Future<void> unbind() {
    _revision++;
    return _detach();
  }

  Future<void> _detach() async {
    _livePages.clear();
    clearProxySnapshot();
    if (_session != null && _service != null) _services.add(null);
    _session = null;
    _watching = false;
    _service = null;
    live = requests = dns = 0;
    final previous = _frames;
    _frames = null;
    _failPending();
    await previous?.cancel();
  }

  @override
  Future<T?> invokeMethod<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
  }) => _call<T>(method.name, arguments);

  Future<T?> _call<T>(
    String method, [
    Object? arguments,
    Duration timeout = const Duration(seconds: 45),
  ]) async {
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
              : completer.future.timeout(timeout))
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
    _closed = true;
    await disconnect();
    await _services.close();
    await _startTimes.close();
    await _refreshes.close();
    await _traffic.close();
    return _hostOwnsIt;
  }

  void _receive(PanelFrame frame) {
    if (frame.payload case {'traffic': final Map<String, dynamic> sample}) {
      live = sample['live'] as int? ?? 0;
      requests = sample['requests'] as int? ?? 0;
      dns = sample['dns'] as int? ?? 0;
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
        if (!_service!.running) live = requests = dns = 0;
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

final class LivePageCache {
  String? _query;
  String? _snapshot;
  int? _next;
  List<Map<String, dynamic>> _rows = const [];

  void clear() {
    _query = null;
    _snapshot = null;
    _next = null;
    _rows = const [];
  }
}

bool liveQueryTooLong(String query) => utf8.encode(query).length > 512;

Future<List<Map<String, dynamic>>?> readLivePages({
  LivePageCache? cache,
  required String query,
  required int pages,
  required bool Function() current,
  required Future<Map<String, dynamic>> Function(Map<String, Object>) fetch,
}) async {
  if (liveQueryTooLong(query)) return [];
  final extend = cache != null && cache._query == query &&
      cache._next != null && cache._rows.length == (pages - 1) * 200;
  final rows = <Map<String, dynamic>>[if (extend) ...cache._rows];
  final args = <String, Object>{
    'view': 'live',
    'paged': true,
    'recover': true,
    if (query.isNotEmpty) 'query': query,
    if (extend) 'cursor': cache._next!,
    if (extend) 'snapshot': cache._snapshot!,
  };
  cache?.clear();
  var restarted = false;
  var page = extend ? pages - 1 : 0;
  while (page < pages) {
    final result = await fetch(args);
    if (!current()) return null;
    if (result['stale'] == true && page > 0 && !restarted) {
      restarted = true;
      rows.clear();
      args.remove('cursor');
      args.remove('snapshot');
      page = 0;
      continue;
    }
    final batch = result['rows'] as List;
    final token = result['snapshot'];
    if (batch.length > 200 || (page > 0 && token != args['snapshot'])) {
      throw const FormatException('Invalid connection snapshot');
    }
    rows.addAll(batch.cast<Map<String, dynamic>>());
    final next = result['next'];
    if (next == null) {
      cache?.clear();
      break;
    }
    if (token is! String || next is! int ||
        next <= (args['cursor'] as int? ?? 0) || batch.isEmpty) {
      throw const FormatException('Invalid connection cursor');
    }
    args['snapshot'] = token;
    args['cursor'] = next;
    page++;
    if (page == pages && cache != null) {
      cache._query = query;
      cache._snapshot = token;
      cache._next = next;
      cache._rows = rows;
    }
  }
  return rows;
}
