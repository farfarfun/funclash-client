import 'package:funclash_controller/enum/enum.dart';

Never _noHostShell(String what) =>
    throw UnsupportedError('a browser tab cannot run $what');

abstract final class SystemShell {
  static bool get hasHelperService => false;

  static Future<bool> checkIsAdmin() async => false;

  /// The desktop granted its own Core access long before a panel connected.
  static Future<void> grantHomeDirAccess(String homeDirPath) async {}

  static Future<AuthorizeCode> authorizeCore() async => AuthorizeCode.error;
}

class Windows {
  bool runas(String command, String arguments, {bool showWindow = true}) =>
      _noHostShell('a shell verb');
}

const Windows? windows = null;
