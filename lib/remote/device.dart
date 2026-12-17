import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'connect.dart' if (dart.library.io) 'connect_io.dart';
import 'endpoint.dart';
import 'protocol.dart';

enum Outcome { success, failed }

class Device extends ChangeNotifier {
  Device(this.endpoint, {this.local = false});

  final Endpoint endpoint;
  final bool local;
  final samples = <int>[];
  final delays = <String, int?>{};
  int requests = 0;
  int dns = 0;
  int live = 0;
  bool probing = false;
  final usage = ValueNotifier<Usage?>(null);
  final _waiting = <String, Completer<Object?>>{};
  WebSocketChannel? _channel;
  int _serial = 0;
  DeviceStatus? status;
  Selector? selector;
  bool nodesUnavailable = false;
  bool owner = false;
  bool rejected = false;
  bool fingerprintChanged = false;
  Timer? _retry;
  int _attempt = 0;
  bool connecting = false;
  bool processing = false;
  Outcome? outcome;
  int? received;
  bool _disposed = false;
  int _version = 0;

  bool get online => status != null && _channel != null;
  bool get busy => connecting || processing;

  Future<void> open() async {
    if (_disposed || busy || online) return;
    _retry?.cancel();
    rejected = false;
    fingerprintChanged = false;
    connecting = true;
    outcome = null;
    notifyListeners();
    try {
      final channel = connect(endpoint, () => fingerprintChanged = true);
      _channel = channel;
      final frames = StreamIterator(channel.stream);
      await channel.ready.timeout(const Duration(seconds: 10));
      if (_disposed) return;
      channel.sink.add(
        jsonEncode({
          'hello': {'protocol': 2, 'token': endpoint.token},
        }),
      );
      if (!await frames.moveNext().timeout(const Duration(seconds: 10))) {
        throw StateError('closed');
      }
      final greeting = decodeFrame(frames.current as String);
      rejected = greeting['reject'] != null;
      final hello = greeting['welcome'] as Json;
      if (hello['protocol'] != 2) throw const FormatException();
      if (_disposed) return;
      owner = hello['config']['owner'] == true;
      status = DeviceStatus(hello['config']['service'] as Json);
      _attempt = 0;
      _send({'watchTraffic': true});
      unawaited(_read(channel, frames));
      unawaited(loadNodes());
    } catch (_) {
      _disconnect();
    } finally {
      connecting = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _send(Json payload) {
    final channel = _channel;
    if (channel == null) throw StateError('offline');
    channel.sink.add(jsonEncode({'c': 'core', 'p': payload}));
  }

  Future<void> _read(
    WebSocketChannel channel,
    StreamIterator<dynamic> frames,
  ) async {
    try {
      while (await frames.moveNext()) {
        final text = frames.current as String;
        final frame = text.length > 32768
            ? await compute(decodeFrame, text)
            : decodeFrame(text);
        if (_disposed || channel != _channel) return;
        if (frame['c'] != 'core') continue;
        final payload = frame['p'] as Json;
        if (payload['traffic'] case final Json stats) {
          final sample = readUsage(stats);
          if (samples.length == 60) samples.removeAt(0);
          samples.add(sample.down);
          requests = stats['requests'] as int? ?? 0;
          dns = stats['dns'] as int? ?? 0;
          live = stats['live'] as int? ?? 0;
          usage.value = sample;
        } else if (payload['service'] case final Json data) {
          status = DeviceStatus(data);
          if (!status!.running) _clearTraffic();
          unawaited(loadNodes());
          notifyListeners();
        } else if (payload['id'] case final String id) {
          final request = _waiting.remove(id);
          if (payload.containsKey('error')) {
            request?.completeError(StateError('command failed'));
          } else {
            request?.complete(payload['result']);
          }
        }
      }
    } catch (_) {
      // A broken frame invalidates this session and all its outstanding replies.
    } finally {
      if (_channel == channel) _disconnect();
      await frames.cancel();
    }
  }

  Future<Object?> _call(Command command) async {
    final id = (++_serial).toString();
    final receiver = Completer<Object?>();
    _waiting[id] = receiver;
    try {
      _send(command.request(id));
      return await receiver.future.timeout(const Duration(seconds: 135));
    } finally {
      _waiting.remove(id);
    }
  }

  Future<void> loadNodes() async {
    final version = ++_version;
    final view = status;
    selector = null;
    delays.clear();
    nodesUnavailable = false;
    if (view == null || view.active == null || view.mode == Routing.direct)
      return;
    try {
      final raw = await _call(Command.proxies) as Json;
      final value = await compute(readSelector, (raw, view.group));
      if (version == _version) selector = value;
    } catch (_) {
      if (version == _version) nodesUnavailable = true;
    }
    if (!_disposed && version == _version) notifyListeners();
  }

  void _clearTraffic() {
    samples.clear();
    requests = dns = live = 0;
    usage.value = null;
  }

  Future<List<Json>> activity(String page) async {
    final rows = await _call(Command.activity(page)) as List;
    return rows.cast<Json>();
  }

  Future<void> probe(List<String> names) async {
    final profile = status?.active;
    if (!online || probing || profile == null) return;
    final version = _version;
    probing = true;
    notifyListeners();
    try {
      for (
        var start = 0;
        start < names.length && version == _version;
        start += 6
      ) {
        final chunk = names.skip(start).take(6).toList();
        final result = await _call(Command.delays(profile, chunk)) as Json;
        if (version != _version) return;
        for (final name in chunk) {
          delays[name] = result[name] as int?;
        }
        notifyListeners();
      }
    } catch (_) {
      if (version == _version) outcome = Outcome.failed;
    } finally {
      probing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<Object?> run(Command command) async {
    if (!online || busy || _disposed) return null;
    processing = true;
    outcome = null;
    received = null;
    notifyListeners();
    try {
      final result = await _call(command);
      if (command == Command.restore) received = result as int;
      outcome = Outcome.success;
      return result;
    } catch (_) {
      outcome = Outcome.failed;
      return null;
    } finally {
      processing = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _disconnect() {
    ++_version;
    final channel = _channel;
    _channel = null;
    unawaited(channel?.sink.close().catchError((Object _) {}));
    for (final call in _waiting.values) {
      call.completeError(StateError('offline'));
    }
    _waiting.clear();
    status = null;
    owner = false;
    selector = null;
    if (!_disposed) {
      _clearTraffic();
      if (!local && !fingerprintChanged && !rejected) {
        _retry?.cancel();
        final delay = 1 << _attempt.clamp(0, 5);
        ++_attempt;
        _retry = Timer(Duration(seconds: delay), open);
      }
      outcome = Outcome.failed;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _disconnect();
    usage.dispose();
    super.dispose();
  }
}
