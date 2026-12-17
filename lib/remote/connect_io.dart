import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'endpoint.dart';

WebSocketChannel connect(Endpoint target) {
  HttpClient? client;
  if (target.fingerprint case final pin?) {
    client = HttpClient(context: SecurityContext(withTrustedRoots: false));
    client.findProxy = (_) => 'DIRECT';
    client.badCertificateCallback = (cert, host, port) =>
        host == target.address.host &&
        port == target.address.port &&
        sha256.convert(cert.der).toString() == pin;
  }
  return IOWebSocketChannel.connect(
    target.socket,
    customClient: client,
    headers: {'Origin': target.name},
    connectTimeout: const Duration(seconds: 10),
    pingInterval: const Duration(seconds: 20),
  );
}
