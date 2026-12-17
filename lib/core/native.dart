import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../remote/endpoint.dart';
import 'desktop/child.dart';

class LocalHost {
  static const _vpn = MethodChannel('funclash/host');
  final _desktop = DesktopChild();
  static const _local = bool.fromEnvironment(
    'FUNCLASH_LOCAL',
    defaultValue: true,
  );
  bool get supported =>
      _local &&
      (Platform.isAndroid ||
          Platform.isLinux ||
          Platform.isWindows ||
          Platform.isMacOS);

  Future<Endpoint> start() async {
    if (!supported) throw UnsupportedError('local service');
    if (Platform.isAndroid) {
      final link = await _vpn.invokeMethod<String>('connect');
      return Endpoint.parse(link ?? '') ?? (throw const FormatException());
    }
    return _desktop.start();
  }

  bool get desktop => !Platform.isAndroid && supported;
  bool get canSave => Platform.isAndroid;
  bool get hasPanel => _desktop.hasPanel;
  String? get sharing => _desktop.shared;
  Future<List<String>> addresses() => _desktop.addresses();
  Future<void> share(String? ip) => _desktop.share(ip);

  static const _storage = FlutterSecureStorage();
  Future<List<Endpoint>> saved() async {
    if (!canSave) return [];
    final text = await _storage.read(key: 'devices');
    if (text == null) return [];
    return (jsonDecode(text) as List)
        .cast<String>()
        .map(Endpoint.parse)
        .nonNulls
        .toList();
  }

  Future<void> save(List<Endpoint> devices) async {
    if (!canSave) return;
    await _storage.write(
      key: 'devices',
      value: jsonEncode([for (final d in devices) d.link]),
    );
  }

  Future<void> close() => _desktop.close();
}
