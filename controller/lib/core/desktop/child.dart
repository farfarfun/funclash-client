import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../remote/endpoint.dart';

final class DesktopChild {
  Process? _child;
  StreamIterator<String>? _lines;
  String? shared;
  bool hasPanel = false;
  bool _changing = false;
  Future<List<String>> addresses() async {
    final adapters = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    return [
      for (final adapter in adapters)
        for (final ip in adapter.addresses)
          if (_local(ip.rawAddress)) ip.address,
    ];
  }

  bool _local(List<int> ip) =>
      ip[0] == 10 ||
      (ip[0] == 192 && ip[1] == 168) ||
      (ip[0] == 172 && ip[1] >= 16 && ip[1] <= 31);

  Future<void> share(String? address) async {
    final process = _child;
    final lines = _lines;
    if (process == null || lines == null || _changing) {
      throw StateError('unavailable');
    }
    _changing = true;
    try {
      process.stdin.writeln(address ?? 'off');
      if (!await lines.moveNext()) throw StateError('offline');
      final answer = lines.current;
      if (answer == 'off') {
        shared = null;
        return;
      }
      if (Endpoint.sharingAddress(answer) == null) {
        throw StateError('sharing failed');
      }
      shared = answer;
    } finally {
      _changing = false;
    }
  }

  Future<Endpoint>? _opening;
  bool _closing = false;

  Future<Endpoint> start(List<int>? key) => _opening ??= _spawn(key);

  Future<Endpoint> _spawn(List<int>? key) async {
    try {
      final directory = await getApplicationSupportDirectory();
      final folder = File(Platform.resolvedExecutable).parent.path;
      final file = Platform.isWindows ? 'funclash-cli.exe' : 'funclash-cli';
      final bundled = Platform.isMacOS
          ? '${File(Platform.resolvedExecutable).parent.parent.path}/Resources/web'
          : '$folder/web';
      final web = await File('$bundled/index.html').exists()
          ? bundled
          : '${directory.path}/web';
      hasPanel = await File('$web/index.html').exists();
      if (_closing) throw StateError('closing');
      final child = await Process.start(
        '$folder/$file',
        ['managed'],
        environment: {
          'FUNCLASH_DATA': '${directory.path}/local-service',
          'FUNCLASH_WEB': web,
          if (key != null) 'FUNCLASH_KEY_STDIN': '1',
          'FUNCLASH_PROXY_PORT': '7890',
        },
      );
      _child = child;
      if (key != null) {
        child.stdin.add(key);
        await child.stdin.flush();
      }
      unawaited(child.stderr.drain<void>());
      unawaited(
        child.exitCode.then((_) {
          if (_child == child) {
            shared = null;
            _lines = null;
            _opening = null;
            _child = null;
          }
        }),
      );
      if (_closing) throw StateError('closing');
      final lines = StreamIterator(
        child.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      _lines = lines;
      if (!await lines.moveNext().timeout(const Duration(seconds: 25))) {
        throw StateError('offline');
      }
      final link = lines.current;
      final endpoint = Endpoint.parse(link);
      if (endpoint == null ||
          endpoint.address.host != '127.0.0.1' ||
          _closing) {
        throw const FormatException();
      }
      return endpoint;
    } catch (_) {
      await _stop();
      rethrow;
    }
  }

  Future<void> _stop() async {
    final process = _child;
    _opening = null;
    _child = null;
    if (process == null) return;
    await process.stdin.close().catchError((Object _) {});
    try {
      await process.exitCode.timeout(const Duration(seconds: 4));
    } on TimeoutException {
      process.kill();
    }
  }

  Future<void> close() async {
    _closing = true;
    await _stop();
  }
}
