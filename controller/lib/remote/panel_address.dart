import 'package:funclash/common/constant.dart';

bool allowsWebDavCredentials(Uri uri) =>
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty &&
    !uri.hasQuery &&
    !uri.hasFragment &&
    (uri.isScheme('https') ||
        (uri.isScheme('http') &&
            const {'localhost', '127.0.0.1', '::1'}.contains(uri.host)));

/// The bridge beside the page the panel was served from, which is the only one
/// the host's origin check accepts.
Uri bridgeBeside(Uri page) => Uri(
  scheme: page.isScheme('https') ? 'wss' : 'ws',
  host: page.host,
  port: page.hasPort ? page.port : null,
  path: panelBridgePath,
);

/// A token in the fragment reaches no server and lands in no `Referer`, which
/// a query string does both of.
String tokenInFragment(String fragment) =>
    Uri.splitQueryString(fragment)['token'] ?? '';

/// What a person opens to reach a panel. Always the loopback, whatever the
/// bridge is bound to: this is the link the host itself hands out.
Uri panelLink({required int port, required String token}) => Uri(
  scheme: 'http',
  host: localhost,
  port: port,
  path: '/',
  fragment: 'token=$token',
);

Uri? serviceAddress(String input) {
  try {
    final page = Uri.parse(input.trim());
    final pin = Uri.splitQueryString(page.fragment)['sha256'];
    if ((pin != null &&
            (!page.isScheme('https') ||
                !RegExp(r'^[0-9a-f]{64}$').hasMatch(pin))) ||
        !allowsWebDavCredentials(page.removeFragment()) ||
        page.host.isEmpty ||
        page.userInfo.isNotEmpty ||
        page.hasQuery ||
        (page.path.isNotEmpty && page.path != '/') ||
        tokenInFragment(page.fragment).isEmpty) {
      return null;
    }
    return page;
  } on FormatException {
    return null;
  }
}
