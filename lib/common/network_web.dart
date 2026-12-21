/// A tab is shown no interfaces; the desktop reports its own address.
Future<String?> getLocalIpAddress() async => null;

/// A browser reports one opaque failure for DNS, refusal and TLS alike.
String? transportFailureReason(Object? cause) => null;

Future<bool> canBindPort(String host, int port, {required bool udp}) async =>
    false;
