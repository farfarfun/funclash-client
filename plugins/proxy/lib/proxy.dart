import 'dart:io';

import 'proxy_platform_interface.dart';
import 'src/linux_proxy.dart';
import 'src/macos_proxy.dart';
import 'src/proxy_command.dart';
import 'src/windows_proxy.dart';

export 'src/proxy_command.dart' show ProxyExecutableChecker, ProxyProcessRunner;

class Proxy {
  static const int _minPort = 1;
  static const int _maxPort = 65535;

  late final LinuxProxy _linuxProxy;
  late final MacosProxy _macosProxy;

  final Future<List<String>?> Function()? readRecord;
  final Future<void> Function(List<String>?)? saveRecord;

  Proxy({
    this.readRecord,
    this.saveRecord,
    ProxyProcessRunner? processRunner,
    ProxyExecutableChecker? executableChecker,
  }) {
    final commandRunner = ProxyCommandRunner(processRunner ?? Process.run);
    _linuxProxy = LinuxProxy(
      commandRunner: commandRunner,
      executableChecker: executableChecker,
    );
    _macosProxy = MacosProxy(commandRunner: commandRunner);
  }

  Future<bool>? _starting;
  Future<bool>? _shutdown;

  Future<bool> startProxy(
    int port, [
    List<String> bypassDomain = const [],
  ]) {
    if (_shutdown != null) return Future.value(false);
    return _starting = _start(port, bypassDomain);
  }

  Future<bool> shutdown() => _shutdown ??= _finish();

  Future<bool> _finish() async {
    await _starting?.catchError((Object _) => false);
    return stopProxy();
  }

  Future<bool> _start(int port, List<String> bypassDomain) async {
    if (port < _minPort || port > _maxPort) {
      return false;
    }
    final applied = switch (Platform.operatingSystem) {
      'macos' => await _macosProxy.start(port, bypassDomain),
      'linux' => await _linuxProxy.start(
        port,
        bypassDomain,
        desktop: Platform.environment['XDG_CURRENT_DESKTOP'],
        homeDir: Platform.environment['HOME'],
      ),
      'windows' => await ProxyPlatform.instance.startProxy(
        port,
        windowsBypassList(bypassDomain),
      ),
      String() => false,
    };
    if (applied) {
      await saveRecord?.call([
        Platform.operatingSystem,
        '$port',
        if (Platform.isLinux) _linuxProxy.backend.name,
        if (Platform.isMacOS) ..._macosProxy.services,
      ]);
    }
    return applied;
  }

  Future<bool> _recover(List<String> record) async {
    if (record.length < 2 || record.first != Platform.operatingSystem) {
      return true;
    }
    final port = int.tryParse(record[1]);
    if (port == null || port < _minPort || port > _maxPort) return true;
    if (Platform.isWindows) return ProxyPlatform.instance.recoverProxy(port);
    try {
      final socket = await Socket.connect(
        proxyHost,
        port,
        timeout: const Duration(seconds: 1),
      );
      socket.destroy();
      return true;
    } on SocketException catch (error) {
      // Only ECONNREFUSED establishes that the recorded endpoint is idle.
      if (error.osError?.errorCode != (Platform.isMacOS ? 61 : 111)) {
        return false;
      }
    }
    if (Platform.isMacOS) return _macosProxy.recover(port, record.sublist(2));
    if (!Platform.isLinux || record.length != 3) return true;
    return _linuxProxy.recover(port, record.last);
  }

  Future<bool> stopProxy() async {
    if (_starting == null && readRecord != null) {
      final record = await readRecord!();
      if (record == null) return true;
      if (!await _recover(record)) return false;
      await saveRecord?.call(null);
      return true;
    }
    final stopped = switch (Platform.operatingSystem) {
      'macos' => await _macosProxy.stop(),
      'linux' => await _linuxProxy.stop(
        desktop: Platform.environment['XDG_CURRENT_DESKTOP'],
        homeDir: Platform.environment['HOME'],
      ),
      'windows' => await ProxyPlatform.instance.stopProxy(),
      String() => false,
    };
    if (stopped) await saveRecord?.call(null);
    return stopped;
  }
}
