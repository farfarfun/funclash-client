import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/common/network.dart';
import 'package:funclash/common/port_conflict.dart';
import 'package:funclash/models/clash_config.dart';
import '../plugins/code_forge/support.dart' show initEditorNative;

void main() {
  setUpAll(initEditorNative);
  test('only changes the port identified by the local listener', () {
    final conflict = PortConflict.parse(
      'Address already in use (TCP 127.0.0.1:7890)',
    )!;
    expect(conflict.host, '127.0.0.1');
    expect(conflict.udp, isFalse);
    expect(conflict.change(defaultClashConfig)?.mixedPort, 7891);
    const http = PatchClashConfig(mixedPort: 8100, port: 7890);
    expect(conflict.change(http), http.copyWith(port: 7891));
    expect(conflict.change(const PatchClashConfig(port: 7890)), isNull);
    expect(conflict.change(const PatchClashConfig(port: 7891)), isNull);
    expect(conflict.change(const PatchClashConfig(mixedPort: 8100)), isNull);
    expect(PortConflict.parse('Address already in use'), isNull);
    expect(PortConflict.parse('Address already in use (TCP host:7890)'), isNull);
  });

  test('IPv6 UDP respects the settings limit', () {
    final conflict = PortConflict.parse('Address already in use (UDP [::]:49151)')!;
    expect(conflict.host, '::');
    expect(conflict.udp, isTrue);
    expect(conflict.change(const PatchClashConfig(mixedPort: 49151)), isNull);
  });

  test('checks occupied listeners and releases probe sockets', () async {
    const host = '127.0.0.1';
    final tcp = await ServerSocket.bind(host, 0);
    final port = tcp.port;
    try {
      expect(await canBindPort(host, port, udp: false), isFalse);
    } finally {
      await tcp.close();
    }
    final udp = await RawDatagramSocket.bind(host, port, reuseAddress: false);
    try {
      expect(await canBindPort(host, port, udp: true), isFalse);
      expect(await canBindPort(host, port, udp: false), isTrue);
    } finally {
      udp.close();
    }
    expect(await canBindPort(host, port, udp: true), isTrue);
  });
}
