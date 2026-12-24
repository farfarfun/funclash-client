import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:funclash_controller/core/local.dart';

import '../common/api_worker_native.dart'
    if (dart.library.js_interop) '../common/api_worker_web.dart';
import 'endpoint.dart';
import 'panel_core_client.dart';
import 'panel_dialer.dart';
import 'panel_linker.dart';
import 'panel_protocol.dart';
import 'panel_session.dart';

Future<dynamic> _panel(String action, Map<String, Object?> data) async =>
    jsonDecode(await invokeApi(jsonEncode({
      'op': 'panel',
      'action': action,
      ...data,
    })));

late final DeviceDirectory devices;
final _offline = PanelCoreClient();
PanelCoreClient get panelCoreClient => devices.active?.client ?? _offline;

final class Device extends ChangeNotifier {
  Device(this.endpoint, {this.local = false, this.restored = false}) {
    _updates = client.services.listen((service) {
      if (_disposed) return;
      if (service != null) lastSeen = DateTime.now();
      if (service == null) {
        owner = false;
        if (!connecting) unawaited(_settle(false));
      }
      notifyListeners();
    });
  }

  final Endpoint endpoint;
  final bool local;
  final bool restored;
  int _generation = 0;
  bool _saveEndpoint = false;
  bool _restoreFocus = false;
  final client = PanelCoreClient();
  late final StreamSubscription<Object?> _updates;
  Timer? _retry;
  int _attempt = 0;
  DateTime? lastSeen;
  bool connecting = false;
  bool fingerprintChanged = false;
  PanelRejectReason? refusal;
  bool get rejected => refusal == PanelRejectReason.badToken;
  bool get incompatible => refusal == PanelRejectReason.protocolMismatch;
  bool get timedOut => refusal == PanelRejectReason.timeout;
  bool owner = false;
  bool _disposed = false;

  bool get online => client.isLinked && client.service != null;

  void _retryNow() {
    if (_retry?.isActive == true) unawaited(open());
  }

  Future<void> _settle(bool granted) async {
    final generation = ++_generation;
    final connected = online;
    final Map state;
    try {
      state = await _panel('session', {
        'online': connected,
        'local': local,
        'restored': restored,
        'owner': granted,
        'mismatch': fingerprintChanged,
        'refusal': refusal?.name,
        'attempt': _attempt,
      }) as Map;
    } catch (_) {
      if (_disposed || generation != _generation) return;
      owner = _saveEndpoint = _restoreFocus = false;
      refusal = PanelRejectReason.malformed;
      if (online) await client.disconnect();
      return;
    }
    if (_disposed || generation != _generation) return;
    if (connected != online) return _settle(false);
    owner = state['owner'] as bool;
    _saveEndpoint = state['save'] as bool;
    _restoreFocus = state['restoreFocus'] as bool;
    _attempt = state['attempt'] as int;
    _retry?.cancel();
    if (state['retry'] case final int seconds) {
      _retry = Timer(Duration(seconds: seconds), open);
    }
  }

  Future<void> open() async {
    if (_disposed || connecting || online) return;
    _generation++;
    _retry?.cancel();
    connecting = true;
    var granted = false;
    refusal = null;
    owner = fingerprintChanged = false;
    notifyListeners();
    try {
      final result = await PanelLinker(
        client,
        page: Uri.parse(endpoint.link),
        dial: (address) => dialPanel(
          address,
          endpoint.fingerprint,
          () => fingerprintChanged = true,
        ),
      ).link(requireService: true);
      if (_disposed) return;
      switch (result) {
        case PanelLinked(:final config):
          lastSeen = DateTime.now();
          granted = config['owner'] == true;
        case PanelRefused(:final reason):
          refusal = reason;
      }
    } on TimeoutException {
      refusal = PanelRejectReason.timeout;
    } catch (_) {
      owner = false;
    } finally {
      try {
        if (!_disposed) await _settle(granted);
      } finally {
        connecting = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    unawaited(_updates.cancel());
    unawaited(client.close());
    super.dispose();
  }
}

final class DeviceDirectory extends ChangeNotifier {
  DeviceDirectory({LocalHost? host, this.embedded = false})
    : host = host ?? LocalHost();

  final bool embedded;
  bool get supportsLocal => !embedded && host.supported;

  final LocalHost host;
  final _items = <String, Device>{};
  final _verified = <String, Endpoint>{};
  final _forgotten = <String>{};
  final _replacements = <String, Device>{};
  Iterable<Device> get all => _items.values;
  Device? operator [](String? name) => _items[name];
  Device? _active;
  Device? get active => _active;
  bool starting = false;
  bool storageError = false;
  bool localError = false;
  bool _disposed = false;
  Future<void> _saving = Future.value();
  bool _restored = false;
  List<Endpoint>? _pendingSave;

  Future<void> initialize() async {
    if (kIsWeb) {
      final endpoint = Endpoint.parse(Uri.base.toString());
      if (endpoint != null) await add(endpoint);
      return;
    }
    if (supportsLocal && host.desktop) unawaited(startLocal());
    await syncStorage();
  }

  Future<void> syncStorage() {
    if (!host.canSave || _disposed) return Future.value();
    return _saving = _saving.then((_) async {
      try {
        if (!_restored) {
          final saved = await host.saved();
          if (_disposed) return;
          for (final endpoint in saved) {
            final name = endpoint.name;
            if (_forgotten.contains(name) || _verified.containsKey(name)) {
              continue;
            }
            _verified[name] = endpoint;
            final current = _items[name];
            if (current?.local == true) continue;
            if (current != null) _remove(current);
            unawaited(add(endpoint, restored: true));
          }
          _forgotten.clear();
          _restored = true;
          if (_pendingSave != null) _pendingSave = _remoteEndpoints;
        }
        final pending = _pendingSave;
        if (pending != null) {
          await host.save(pending);
          if (identical(pending, _pendingSave)) _pendingSave = null;
        }
        storageError = false;
      } catch (_) {
        storageError = true;
      }
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> startLocal() async {
    if (_disposed || !supportsLocal || starting) return;
    starting = true;
    localError = false;
    notifyListeners();
    final previous = active;
    try {
      final endpoint = await host.start();
      if (_disposed) return;
      await add(
        endpoint,
        local: true,
        focus: previous == active || active?.online != true,
      );
      localError = _items[endpoint.name]?.online != true;
    } catch (_) {
      localError = true;
    } finally {
      starting = false;
      if (!_disposed) notifyListeners();
    }
  }

  bool _visible = true;

  void setVisible(bool visible) {
    _visible = visible;
    for (final device in all) {
      device.client.setVisible(visible);
    }
  }

  void retryOffline() {
    for (final device in all.toList()) {
      device._retryNow();
    }
  }

  Future<Device> add(
    Endpoint endpoint, {
    bool local = false,
    bool restored = false,
    bool focus = true,
  }) async {
    final name = endpoint.name;
    final existing = _items[name];
    final previous = active;
    var replacing = false;
    if (existing != null) {
      final busy = existing.online || existing.connecting;
      final plan = await _panel('add', {
        'local': local,
        'restored': restored,
        'existingLocal': existing.local,
        'busy': busy,
        'same': existing.endpoint.link == endpoint.link,
      });
      if (_disposed || _items[name] != existing) return existing;
      if (plan == 'keep') {
        if (focus && !restored && existing.online) select(existing);
        return existing;
      }
      replacing = plan == 'verify';
    }
    final device = Device(endpoint, local: local, restored: restored);
    if (replacing) {
      _replacements[name]?.dispose();
      _replacements[name] = device;
      await device.open();
      if (_replacements[name] != device) return device;
      _replacements.remove(name);
      if (!device.online || _items[name] != existing) {
        device.dispose();
        return device;
      }
    }
    if (local) {
      for (final other in all.where((d) => d.local).toList()) {
        _remove(other);
      }
    }
    if (existing != null && !existing.local) _remove(existing);
    device.client.setVisible(_visible);
    _items[endpoint.name] = device;
    var awaitingRestore = restored;
    void changed() {
      if (device._saveEndpoint && !device.connecting && device.online &&
          _verified[name] != endpoint) {
        _verified[name] = endpoint;
        _forgotten.remove(name);
        _save();
      }
      if (awaitingRestore && device._restoreFocus && !device.connecting && device.online) {
        awaitingRestore = false;
        _active ??= device;
      }
      notifyListeners();
    }
    device.addListener(changed);
    if (active == null && !restored && focus) _active = device;
    if (replacing) {
      changed();
    } else {
      await device.open();
    }
    if (!restored &&
        !_disposed &&
        _items[endpoint.name] == device &&
        device.online &&
        (focus && previous == active || active == null)) {
      select(device);
    }
    return device;
  }

  void select(Device device) {
    if (_items[device.endpoint.name] != device || !device.online) return;
    _active = device;
    notifyListeners();
  }

  void _remove(Device device) {
    _replacements.remove(device.endpoint.name)?.dispose();
    _items.remove(device.endpoint.name);
    if (active == device) _active = null;
    device.dispose();
  }

  void forget(Device device) {
    if (_items[device.endpoint.name] != device || device.local) return;
    _remove(device);
    _verified.remove(device.endpoint.name);
    if (!_restored) _forgotten.add(device.endpoint.name);
    _save();
    notifyListeners();
  }

  List<Endpoint> get _remoteEndpoints => _verified.values.toList();

  void _save() {
    if (!host.canSave) return;
    _pendingSave = _remoteEndpoints;
    unawaited(syncStorage());
  }

  @override
  void dispose() {
    _disposed = true;
    for (final device in _replacements.values) {
      device.dispose();
    }
    _replacements.clear();
    for (final device in all) {
      device.dispose();
    }
    _items.clear();
    _active = null;
    unawaited(host.close());
    super.dispose();
  }
}

final class DeviceBatch {
  DeviceBatch(this.directory, Iterable<String> addresses)
    : remaining = addresses.toList() {
    for (final address in remaining) {
      final client = directory[address]?.client;
      if (client == null) continue;
      final valid = client.sessionGuard();
      _valid[address] = () => directory[address]?.client == client && valid();
    }
  }

  final DeviceDirectory directory;
  final _valid = <String, bool Function()>{};
  List<String> remaining;

  Future<void> run(
    Future<String?> Function(PanelCoreClient) action, {
    required Set<String> pending,
    required void Function(String, String) report,
    required String done,
    required String error,
    required String skipped,
  }) async {
    final failed = <String>[];
    await Future.wait(remaining.map((address) async {
      final valid = _valid[address];
      if (valid == null || !valid() || !pending.add(address)) {
        report(address, skipped);
        return;
      }
      try {
        final result = await action(directory[address]!.client);
        report(address, valid() ? result ?? done : skipped);
      } catch (_) {
        if (valid()) {
          report(address, error);
          failed.add(address);
        } else {
          report(address, skipped);
        }
      } finally {
        pending.remove(address);
      }
    }));
    remaining = failed;
  }
}
