import 'package:funclash/models/clash_config.dart';

const minProxyPort = 1024;
const maxProxyPort = 49151;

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
    if (port < minProxyPort ||
        next > maxProxyPort ||
        ports.contains(next) ||
        ports.where((value) => value == port).length != 1) {
      return null;
    }
    if (config.mixedPort == port) return config.copyWith(mixedPort: next);
    if (config.port == port) return config.copyWith(port: next);
    if (config.socksPort == port) return config.copyWith(socksPort: next);
    if (config.redirPort == port) return config.copyWith(redirPort: next);
    return config.copyWith(tproxyPort: next);
  }
}
