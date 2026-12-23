import 'dart:async';
import 'dart:io';

import 'package:funclash/common/constant.dart';
import 'package:funclash/common/print.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/remote/panel_protocol.dart' show panelDecision;
import 'package:funclash/remote/panel_session.dart';
import 'package:funclash/remote/panel_settings.dart';
import 'package:path/path.dart' as p;

typedef PanelConfigSource = Map<String, Object?> Function();

final class PanelServer {
  PanelServer({required PanelConfigSource config, String? pageRoot})
    : _config = config,
      _pageRoot = pageRoot;

  final PanelConfigSource _config;
  final String? _pageRoot;
  final _sessions = StreamController<PanelSession>.broadcast();
  final _live = <PanelSession>{};
  final _handshakes = <PanelSocket>{};

  HttpServer? _server;
  PanelSettings _settings = const PanelSettings();
  int _pending = 0;

  Stream<PanelSession> get sessions => _sessions.stream;

  bool get isRunning => _server != null;

  Uri? get address {
    final server = _server;
    if (server == null) {
      return null;
    }
    return Uri(scheme: 'http', host: _settings.bindAddress, port: server.port);
  }

  Future<void> start(PanelSettings settings) async {
    await stop();
    if (!settings.isUsable) {
      return;
    }
    _settings = settings;
    final server = await HttpServer.bind(
      settings.allowLan
          ? InternetAddress.anyIPv4
          : InternetAddress.loopbackIPv4,
      settings.port,
    );
    _server = server;
    server.listen(
      (request) => _handle(server, request),
      onError: (Object error) => commonPrint.log(
        'panel server error $error',
        logLevel: LogLevel.warning,
      ),
    );
    commonPrint.log('panel server listening on $address');
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _pending = 0;
    final live = _live.toList();
    _live.clear();
    final waiting = _handshakes.toList();
    _handshakes.clear();
    await Future.wait([
      for (final session in live) session.close(),
      for (final socket in waiting) socket.close(),
    ]);
    await server?.close(force: true);
  }

  Future<void> dispose() async {
    await stop();
    await _sessions.close();
  }

  Future<void> _handle(HttpServer server, HttpRequest request) async {
    if (_server != server) {
      await _refuse(request, HttpStatus.serviceUnavailable);
      return;
    }
    // The page too: a name resolving here could rebind its own DNS past this.
    final host = request.headers.value(HttpHeaders.hostHeader);
    if (host == null || !_isLiteralHost(host)) {
      await _refuse(request, HttpStatus.forbidden);
      return;
    }
    if (request.uri.path != panelBridgePath) {
      await _servePage(request);
      return;
    }
    final refusal = _refuseBridge(request, host);
    if (refusal != null) {
      await _refuse(request, refusal);
      return;
    }
    _pending++;
    PanelSocket? socket;
    try {
      socket = _WebSocketPanelSocket(await WebSocketTransformer.upgrade(request));
      if (_server != server) {
        await socket.close();
        return;
      }
      _handshakes.add(socket);
      final session = await acceptPanel(
        socket,
        token: _settings.token,
        config: _config(),
      );
      if (session == null) {
        return;
      }
      if (_server != server) {
        await session.close();
        return;
      }
      _live.add(session);
      unawaited(
        session.frames.drain<void>().whenComplete(() => _live.remove(session)),
      );
      _sessions.add(session);
    } catch (error) {
      commonPrint.log(
        'panel handshake failed $error',
        logLevel: LogLevel.warning,
      );
    } finally {
      _handshakes.remove(socket);
      if (_server == server && _pending > 0) {
        _pending--;
      }
    }
  }

  int? _refuseBridge(HttpRequest request, String host) {
    final origin = request.headers.value('origin');
    return panelDecision('bridge', {
      'upgrade': WebSocketTransformer.isUpgradeRequest(request),
      'pending': _pending,
      'host': host,
      'origin': origin == null ? null : Uri.tryParse(origin)?.authority ?? '',
    }) as int?;
  }

  Future<void> _servePage(HttpRequest request) async {
    final root = _pageRoot;
    final file = root == null || request.method != 'GET'
        ? null
        : panelPageFile(root, request.uri.path);
    if (file == null) {
      await _refuse(request, HttpStatus.notFound);
      return;
    }
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) {
      await _refuse(request, HttpStatus.notFound);
      return;
    }
    final etag = 'W/"${stat.size}-${stat.modified.millisecondsSinceEpoch}"';
    request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    request.response.headers.set(HttpHeaders.etagHeader, etag);
    if (_matchesIfNoneMatch(
      request.headers.value(HttpHeaders.ifNoneMatchHeader),
      etag,
    )) {
      request.response.statusCode = HttpStatus.notModified;
      await request.response.close();
      return;
    }
    request.response.headers.contentType = panelPageType(file.path);
    request.response.headers.contentLength = stat.size;
    await request.response.addStream(file.openRead());
    await request.response.close();
  }

  Future<void> _refuse(HttpRequest request, int status) async {
    request.response.statusCode = status;
    await request.response.close();
  }
}

/// Null for a path that would leave [root], which a `..` in a request does.
File? panelPageFile(String root, String path) {
  final base = p.normalize(p.absolute(root));
  final resolved = p.normalize(
    p.join(base, path == '/' ? 'index.html' : path.replaceFirst('/', '')),
  );
  if (resolved != base && !p.isWithin(base, resolved)) {
    return null;
  }
  return File(resolved);
}

ContentType panelPageType(String path) => switch (p.extension(path)) {
  '.html' => ContentType.html,
  '.js' || '.mjs' => ContentType('application', 'javascript', charset: 'utf-8'),
  '.json' => ContentType.json,
  '.css' => ContentType('text', 'css', charset: 'utf-8'),
  '.wasm' => ContentType('application', 'wasm'),
  '.png' => ContentType('image', 'png'),
  '.svg' => ContentType('image', 'svg+xml'),
  '.ico' => ContentType('image', 'x-icon'),
  '.ttf' => ContentType('font', 'ttf'),
  '.otf' => ContentType('font', 'otf'),
  '.woff2' => ContentType('font', 'woff2'),
  _ => ContentType.binary,
};

bool _matchesIfNoneMatch(String? header, String etag) {
  if (header == null) {
    return false;
  }
  final target = _stripWeakEtag(etag);
  for (final raw in header.split(',')) {
    final token = raw.trim();
    if (token == '*' || _stripWeakEtag(token) == target) {
      return true;
    }
  }
  return false;
}

String _stripWeakEtag(String value) =>
    value.startsWith('W/') ? value.substring(2) : value;

bool _isLiteralHost(String host) {
  final hostname = Uri.tryParse('http://$host')?.host ?? '';
  return hostname == 'localhost' || InternetAddress.tryParse(hostname) != null;
}

final class _WebSocketPanelSocket implements PanelSocket {
  _WebSocketPanelSocket(this._socket);

  final WebSocket _socket;

  @override
  Stream<String> get messages =>
      _socket.map((message) => message is String ? message : '');

  // A panel already gone is nothing to report from here: the host hears of it
  // through the closed frame stream, while a reject written into a dead socket
  // throws inside a handshake no longer being awaited.
  @override
  void send(String message) {
    if (_socket.readyState == WebSocket.open) {
      _socket.add(message);
    }
  }

  @override
  Future<void> close() => _socket.close();
}
