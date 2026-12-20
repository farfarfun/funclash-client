import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:funclash_controller/remote/panel_session.dart';

Future<PanelSocket> dialPanel(
  Uri bridge, [
  String? pin,
  void Function()? onMismatch,
]) async {
  final origin = bridge
      .replace(scheme: bridge.isScheme('wss') ? 'https' : 'http')
      .origin;
  final client = HttpClient(
    context: pin == null ? null : SecurityContext(withTrustedRoots: false),
  )..findProxy = (_) => 'DIRECT';
  if (pin != null) {
    client.badCertificateCallback = (cert, host, port) {
      final matches =
          host == bridge.host &&
          port == bridge.port &&
          sha256.convert(cert.der).toString() == pin;
      if (!matches) onMismatch?.call();
      return matches;
    };
  }
  try {
    return _IoPanelSocket(
      await WebSocket.connect(
        bridge.toString(),
        headers: {'Origin': origin},
        customClient: client,
      ),
    );
  } finally {
    client.close();
  }
}

final class _IoPanelSocket implements PanelSocket {
  _IoPanelSocket(this._socket) {
    _socket.pingInterval = const Duration(seconds: 20);
  }

  final WebSocket _socket;

  @override
  Stream<String> get messages =>
      _socket.map((message) => message is String ? message : '');

  @override
  void send(String message) {
    if (_socket.readyState == WebSocket.open) {
      _socket.add(message);
    }
  }

  @override
  Future<void> close() => _socket.close();
}
