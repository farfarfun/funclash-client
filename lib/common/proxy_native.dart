import 'package:funclash/common/constant.dart';
import 'package:funclash/common/system.dart';
import 'package:proxy/proxy.dart';

final _proxy = system.isDesktop && !safeModeBuild ? Proxy() : null;

/// Null is a platform with no system proxy to set, which is not a failure the
/// caller should report; false is one that had it and refused.
Future<bool?> startSystemProxy(int port, List<String> bypassDomain) async =>
    _proxy?.startProxy(port, bypassDomain);

Future<bool?> stopSystemProxy() async => _proxy?.stopProxy();

Future<bool?> shutdownSystemProxy() async => _proxy?.shutdown();
