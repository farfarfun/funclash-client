import 'dart:io';

import 'package:flutter/foundation.dart';

typedef NetworkInterfaceLister =
    Future<List<NetworkInterface>> Function({bool includeLoopback});

@visibleForTesting
NetworkInterfaceLister listNetworkInterfaces =
    ({bool includeLoopback = false}) =>
        NetworkInterface.list(includeLoopback: includeLoopback);

extension NetworkInterfaceExt on NetworkInterface {
  bool get isWifi {
    final nameLowCase = name.toLowerCase();
    if (nameLowCase.contains('wlan') ||
        nameLowCase.contains('wi-fi') ||
        nameLowCase == 'en0' ||
        nameLowCase == 'eth0') {
      return true;
    }

    return false;
  }

  bool get includesIPv4 {
    return addresses.any((addr) => addr.isIPv4);
  }
}

extension InternetAddressExt on InternetAddress {
  bool get isIPv4 {
    return type == InternetAddressType.IPv4;
  }
}

/// Named in the same words the Core uses for its own transport failures.
String? transportFailureReason(Object? cause) {
  return switch (cause) {
    TlsException() => 'tls',
    SocketException(:final message)
        when message.startsWith('Failed host lookup') =>
      'dns',
    SocketException() || HttpException() => 'connection',
    _ => null,
  };
}

Future<String?> getLocalIpAddress() async {
  final List<NetworkInterface> interfaces =
      await listNetworkInterfaces(includeLoopback: false)
        ..sort((a, b) {
          if (a.isWifi && !b.isWifi) return -1;
          if (!a.isWifi && b.isWifi) return 1;
          if (a.includesIPv4 && !b.includesIPv4) return -1;
          if (!a.includesIPv4 && b.includesIPv4) return 1;
          return 0;
        });
  for (final interface in interfaces) {
    if (interface.name.toLowerCase().contains('teredo')) continue;
    final addresses = interface.addresses.where((address) {
      if (address.isIPv4) return true;
      final bytes = InternetAddress.tryParse(address.address)?.rawAddress;
      return bytes == null || bytes[0] != 0x20 || bytes[1] != 1 || bytes[2] != 0 || bytes[3] != 0;
    }).toList();
    if (addresses.isEmpty) {
      continue;
    }
    addresses.sort((a, b) {
      if (a.isIPv4 && !b.isIPv4) return -1;
      if (!a.isIPv4 && b.isIPv4) return 1;
      return 0;
    });
    return addresses.first.address;
  }
  return '';
}

Future<bool> canBindPort(String host, int port, {required bool udp}) async {
  final address = InternetAddress.tryParse(host);
  if (address == null) return false;
  ServerSocket? server;
  RawDatagramSocket? datagram;
  try {
    server = await ServerSocket.bind(address, port);
    if (udp) {
      datagram = await RawDatagramSocket.bind(address, port, reuseAddress: false);
    }
    return true;
  } on SocketException {
    return false;
  } finally {
    datagram?.close();
    await server?.close();
  }
}
