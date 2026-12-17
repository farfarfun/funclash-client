bool secureAddress(Uri uri) {
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasQuery) return false;
  return uri.scheme == 'https' ||
      (uri.scheme == 'http' &&
          const {'localhost', '127.0.0.1', '::1'}.contains(uri.host));
}

final class Endpoint {
  const Endpoint._(this.address, this.token, this.fingerprint);

  final Uri address;
  final String token;
  final String? fingerprint;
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

  static Endpoint? parse(String input) {
    try {
      final uri = Uri.parse(input.trim());
      if (!secureAddress(uri) || (uri.path.isNotEmpty && uri.path != '/'))
        return null;
      final parts = Uri.splitQueryString(uri.fragment);
      final token = parts['token'];
      final pin = parts['sha256'];
      if (pin != null &&
          (uri.scheme != 'https' || !RegExp(r'^[0-9a-f]{64}$').hasMatch(pin)))
        return null;
      if (token == null || token.isEmpty) return null;
      return Endpoint._(Uri.parse(uri.origin), token, pin);
    } on FormatException {
      return null;
    }
  }
}
