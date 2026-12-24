import 'dart:async';
import 'dart:convert';

import 'package:funclash/common/rust_runtime.dart' show invokeApi;

import 'package:funclash/common/constant.dart';
import 'package:funclash/common/preferences.dart';
import 'package:funclash/common/print.dart';
import 'package:funclash/common/system.dart';
import 'package:funclash/common/system_shell.dart';
import 'package:funclash/enum/enum.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;

class SystemDnsRecord {
  final String service;
  final List<String> servers;

  const SystemDnsRecord({required this.service, required this.servers});

  static SystemDnsRecord? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final service = json['service'];
    final servers = json['servers'];
    if (service is! String || service.isEmpty || servers is! List) {
      return null;
    }
    return SystemDnsRecord(
      service: service,
      servers: servers.whereType<String>().toList(),
    );
  }

  Map<String, Object?> toJson() => {'service': service, 'servers': servers};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SystemDnsRecord &&
          other.service == service &&
          stringListEquality.equals(other.servers, servers);

  @override
  int get hashCode => Object.hash(service, stringListEquality.hash(servers));

  @override
  String toString() => 'SystemDnsRecord($service, $servers)';
}

abstract interface class SystemDnsPort {
  Future<String?> resolveDefaultService();

  Future<List<String>?> readDnsServers(String service);

  Future<bool> writeDnsServers(String service, List<String> servers);
}

abstract interface class SystemDnsStore {
  Future<SystemDnsRecord?> read();

  Future<void> write(SystemDnsRecord record);

  Future<void> clear();
}

final class PreferencesSystemDnsStore implements SystemDnsStore {
  const PreferencesSystemDnsStore();

  @override
  Future<SystemDnsRecord?> read() => preferences.getSystemDnsRecord();

  @override
  Future<void> write(SystemDnsRecord record) =>
      preferences.saveSystemDnsRecord(record);

  @override
  Future<void> clear() => preferences.clearSystemDnsRecord();
}

final class SystemDnsCoordinator {
  final SystemDnsPort port;
  final SystemDnsStore store;
  final String fallbackDns;

  Future<void> _queue = Future.value();
  SystemDnsRecord? _applied;
  bool _desired = false;
  bool _recovered = false;
  bool _shutdown = false;

  SystemDnsCoordinator({
    required this.port,
    required this.store,
    this.fallbackDns = defaultSystemDnsFallback,
  });

  @visibleForTesting
  SystemDnsRecord? get appliedRecord => _applied;

  Future<void> sync(bool patch) {
    if (_shutdown) {
      return _queue;
    }
    _desired = patch;
    return _enqueue();
  }

  Future<void> resync() {
    if (_shutdown) {
      return _queue;
    }
    return _enqueue();
  }

  Future<void> shutdown() {
    _shutdown = true;
    _desired = false;
    final operation = _queue.then((_) => _converge()).catchError(_reportError);
    _queue = operation;
    return operation;
  }

  Future<void> _enqueue() {
    final operation = _queue.then((_) => _converge()).catchError(_reportError);
    _queue = operation;
    return operation;
  }

  void _reportError(Object error) {
    commonPrint.log(
      'System DNS update failed: ${compactError(error)}',
      logLevel: LogLevel.error,
    );
  }

  Future<void> _converge() async {
    if (!_recovered) {
      _applied = await store.read();
      _recovered = true;
    }
    final patch = _desired;
    final service = patch ? await port.resolveDefaultService() : null;
    if (patch && service == null) return;
    while (_desired == patch) {
      final target = _applied?.service ?? service;
      if (target == null) return;
      final current = await port.readDnsServers(target);
      if (current == null) return;
      final action = jsonDecode(await invokeApi(jsonEncode({
        'op': 'systemDns',
        'service': service,
        'current': current,
        'fallback': fallbackDns,
        'applied': _applied?.toJson(),
      }))) as Map<String, dynamic>;
      if (patch != _desired) return;
      if (action['save'] == true) {
        final record = SystemDnsRecord(service: target, servers: current);
        await store.write(record);
        _applied = record;
      }
      if (action['write'] case final List servers) {
        final actual = await port.readDnsServers(target);
        if (!listEquals(actual, current) || patch != _desired) {
          if (action['save'] == true) {
            await store.clear();
            _applied = null;
          }
          return;
        }
        if (!await port.writeDnsServers(target, servers.cast<String>())) {
          if (action['save'] == true) {
            await store.clear();
            _applied = null;
          }
          commonPrint.log('System DNS write failed', logLevel: LogLevel.warning);
          return;
        }
      }
      if (action['release'] == true) {
        await store.clear();
        _applied = null;
      }
      if (action['again'] != true) return;
    }
  }
}

final systemDnsCoordinator = system.isMacOS && !safeModeBuild
    ? SystemDnsCoordinator(
        port: macOS!,
        store: const PreferencesSystemDnsStore(),
      )
    : null;
