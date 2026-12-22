import 'dart:io';

import 'proxy_command.dart';

class MacosProxy {
  final ProxyCommandRunner _commandRunner;
  final _ports = <String, int>{};

  MacosProxy({required ProxyCommandRunner commandRunner})
    : _commandRunner = commandRunner;

  Future<bool> start(int port, List<String> bypassDomain) async {
    final services = await _networkServices();
    if (services.isEmpty) return false;
    for (final service in services) {
      _ports[service] = port;
      if (!await _commandRunner.run(
        MacosProxyCommands.buildStart(service, port, bypassDomain),
      )) {
        return false;
      }
    }
    return true;
  }

  Iterable<String> get services => _ports.keys;

  Future<bool> recover(int port, List<String> recorded) async {
    final current = await _networkServices();
    if (current.isEmpty) return false;
    for (final service in current.where(recorded.contains)) {
      _ports[service] = port;
    }
    return stop();
  }

  Future<bool> stop() async {
    var success = true;
    for (final service in _ports.keys.toList()) {
      var cleared = true;
      for (final type in ['web', 'secureweb', 'socksfirewall']) {
        const tool = '/usr/sbin/networksetup';
        try {
          final result = await _commandRunner.process(tool, [
            '-get${type}proxy',
            service,
          ]);
          if (result.exitCode != 0) {
            cleared = false;
            continue;
          }
          final lines = result.stdout.toString().split('\n').map((s) => s.trim());
          if (lines.contains('Enabled: Yes') &&
              lines.contains('Server: $proxyHost') &&
              lines.contains('Port: ${_ports[service]}')) {
            cleared &= await _commandRunner.run([
              ProxyCommand(tool, ['-set${type}proxystate', service, 'off']),
            ]);
          }
        } on ProcessException {
          cleared = false;
        }
      }
      if (cleared) _ports.remove(service);
      success &= cleared;
    }
    return success;
  }

  Future<List<String>> _networkServices() async {
    try {
      final result = await _commandRunner.process('/usr/sbin/networksetup', [
        '-listallnetworkservices',
      ]);
      if (result.exitCode != 0) {
        return [];
      }
      return MacosProxyCommands.parseNetworkServices(result.stdout.toString());
    } on ProcessException {
      return [];
    }
  }
}

class MacosProxyCommands {
  static List<ProxyCommand> buildStart(
    String service,
    int port,
    List<String> bypassDomain,
  ) {
    return [
      ProxyCommand('/usr/sbin/networksetup', [
        '-setwebproxy',
        service,
        proxyHost,
        '$port',
      ]),
      ProxyCommand('/usr/sbin/networksetup', [
        '-setsecurewebproxy',
        service,
        proxyHost,
        '$port',
      ]),
      ProxyCommand('/usr/sbin/networksetup', [
        '-setsocksfirewallproxy',
        service,
        proxyHost,
        '$port',
      ]),
      buildProxyBypass(service, bypassDomain),
      ProxyCommand('/usr/sbin/networksetup', [
        '-setwebproxystate',
        service,
        'on',
      ]),
      ProxyCommand('/usr/sbin/networksetup', [
        '-setsecurewebproxystate',
        service,
        'on',
      ]),
      ProxyCommand('/usr/sbin/networksetup', [
        '-setsocksfirewallproxystate',
        service,
        'on',
      ]),
    ];
  }

  static ProxyCommand buildProxyBypass(
    String service,
    List<String> bypassDomain,
  ) {
    return ProxyCommand('/usr/sbin/networksetup', [
      '-setproxybypassdomains',
      service,
      if (bypassDomain.isEmpty) 'Empty' else ...bypassDomain,
    ]);
  }

  static List<String> parseNetworkServices(String stdout) {
    return stdout
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .where((line) => !line.startsWith('*'))
        .where((line) => !line.startsWith('An asterisk '))
        .toList();
  }
}
