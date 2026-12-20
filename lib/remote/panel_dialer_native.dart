import 'dart:io';

import 'package:funclash/remote/panel_session.dart';

Future<PanelSocket> dialPanel(Uri bridge) async {
  final origin = bridge
      .replace(scheme: bridge.isScheme('wss') ? 'https' : 'http')
      .origin;
  return _IoPanelSocket(
    await WebSocket.connect(bridge.toString(), headers: {'Origin': origin}),
  );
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
