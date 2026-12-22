import 'package:funclash/common/constant.dart';
import 'package:funclash/common/preferences.dart';
import 'package:funclash/common/system.dart';
import 'package:proxy/proxy.dart';

const _recordKey = 'systemProxyOwner';

final _proxy = system.isDesktop && !safeModeBuild
    ? Proxy(
        readRecord: () async {
          final store = await preferences.sharedPreferencesCompleter.future;
          return store?.getStringList(_recordKey);
        },
        saveRecord: (record) async {
          final store = await preferences.sharedPreferencesCompleter.future;
          if (record == null) {
            await store?.remove(_recordKey);
          } else {
            await store?.setStringList(_recordKey, record);
          }
        },
      )
    : null;

/// Null is a platform with no system proxy to set, which is not a failure the
/// caller should report; false is one that had it and refused.
Future<bool?> startSystemProxy(int port, List<String> bypassDomain) async =>
    _proxy?.startProxy(port, bypassDomain);

Future<bool?> stopSystemProxy() async => _proxy?.stopProxy();

Future<bool?> shutdownSystemProxy() async => _proxy?.shutdown();
