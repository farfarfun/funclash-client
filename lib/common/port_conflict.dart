import 'package:funclash/models/clash_config.dart';

import 'rust_runtime.dart';

String? proxyPortError(int port, bool allowDisabled, Iterable<int> others) =>
    lifecycleDecision('port', {
      'port': port,
      'disabled': allowDisabled,
      'others': others.toList(),
    }) as String?;

final _occupied = RegExp(
  r'^Address already in use \((TCP|UDP) (\[[0-9a-fA-F:%.]+\]|[0-9.]+):([0-9]{1,5})\)$',
);

final class PortConflict {
  final String host;
  final int port;
  final bool udp;

  const PortConflict._(this.host, this.port, this.udp);

  static PortConflict? parse(String message) {
    final match = _occupied.firstMatch(message);
    if (match == null) return null;
    final host = match[2]!;
    return PortConflict._(
      host.startsWith('[') ? host.substring(1, host.length - 1) : host,
      int.parse(match[3]!),
      match[1] == 'UDP',
    );
  }

  int get next => port + 1;

  PatchClashConfig? change(PatchClashConfig config) {
    final ports = [
      config.mixedPort,
      config.port,
      config.socksPort,
      config.redirPort,
      config.tproxyPort,
    ];
    final index = lifecycleDecision('switchPort', {'port': port, 'ports': ports});
    return switch (index) {
      0 => config.copyWith(mixedPort: next),
      1 => config.copyWith(port: next),
      2 => config.copyWith(socksPort: next),
      3 => config.copyWith(redirPort: next),
      4 => config.copyWith(tproxyPort: next),
      _ => null,
    };
  }
}
