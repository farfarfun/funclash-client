import 'package:flutter/foundation.dart' show kIsWeb;

bool secureAddress(Uri uri) {
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasQuery) return false;
  return uri.scheme == 'https' ||
      (uri.scheme == 'http' &&
          (const {'localhost', '127.0.0.1', '::1'}.contains(uri.host) ||
              (kIsWeb && const bool.fromEnvironment('DESKTOP_PANEL') &&
                  uri.origin == Uri.base.origin)));
}

final class Endpoint {
  const Endpoint._(this.address, this.token, this.fingerprint);

  final Uri address;
  final String token;
  final String? fingerprint;
  Endpoint withToken(String value) => Endpoint._(address, value, fingerprint);
  String get link => address
      .replace(
        path: '/',
        fragment: Uri(
          queryParameters: {
            'token': token,
            if (fingerprint != null) 'sha256': fingerprint,
          },
        ).query,
      )
      .toString();
  String get name => address.origin;
  Uri get socket => address.replace(
    scheme: address.scheme == 'https' ? 'wss' : 'ws',
    path: '/bridge',
  );

  static Endpoint? parse(String input) => _parse(input, shared: false);
  static Endpoint? sharingAddress(String input) => _parse(input, shared: true);

  static Endpoint? _parse(String input, {required bool shared}) {
    try {
      final uri = Uri.parse(input.trim());
      if (!secureAddress(uri) || (uri.path.isNotEmpty && uri.path != '/')) {
        return null;
      }
      final parts = Uri.splitQueryString(uri.fragment);
      final token = parts['token'];
      final pin = parts['sha256'];
      if (pin != null &&
          (uri.scheme != 'https' || !RegExp(r'^[0-9a-f]{64}$').hasMatch(pin))) {
        return null;
      }
      if (shared) {
        if (token != null || pin == null) return null;
        return Endpoint._(Uri.parse(uri.origin), '', pin);
      }
      if (token == null || token.isEmpty) return null;
      return Endpoint._(Uri.parse(uri.origin), token, pin);
    } on FormatException {
      return null;
    }
  }
}
