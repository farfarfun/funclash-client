import 'dart:convert';
import 'dart:typed_data';

import 'package:funclash_controller/common/api_worker_web.dart' show invokeApi;

export 'package:funclash_controller/common/api_worker_web.dart' show invokeApi;

Future<void> initRustRuntime() async {}

bool get isRustRuntimeReady => false;

String routeDecision({required String request}) =>
    throw UnsupportedError('native route monitoring requires the host');

bool desktopPanelAllows({required String method}) => false;

bool acceptsPanelTarget({
  required String method,
  required String id,
  String? active,
  required List<String> profiles,
}) => false;

Future<(String, Uint8List)?> convertShareLinks({
  required List<String> links,
  required List<String> reserved,
}) =>
    throw UnsupportedError('share link conversion belongs to the desktop host');

Future<Uint8List?> convertSubscription({required String path}) =>
    throw UnsupportedError(
      'subscription conversion belongs to the desktop host',
    );

Future<String> evaluateScriptSource({
  required String script,
  required String config,
}) => throw UnsupportedError('script evaluation belongs to the desktop host');

abstract interface class PreparedProfile {
  Future<String> preview();
  Future<void> writeTo({required String path});
  void dispose();
}

Future<(PreparedProfile, String)> prepareProfile({required String request}) =>
    throw UnsupportedError('profile assembly requires the native host');

Future<List<String>> allocateProxyNames({
  required List<String> names,
  required List<String> reserved,
}) => throw UnsupportedError(
  'native name allocation belongs to the desktop host',
);

Future<String?> planProxyImport({
  required List<int> bytes,
  required String request,
}) => throw UnsupportedError('native proxy import requires the desktop host');

Future<String> summarizeLogRows(Iterable<(String, String)> rows) =>
    invokeApi(jsonEncode({
      'op': 'logSummary',
      'rows': [for (final (minute, level) in rows) [minute, level]],
    }));

String profileDecision({required String request}) =>
    throw UnsupportedError('profile decisions belong to the host');

abstract interface class SubscriptionUpdates {
  static SubscriptionUpdates create() =>
      throw UnsupportedError('subscriptions belong to the host');
  String step({required String request});
  Future<void> capture({required int ticket, required String path});
  Future<void> stagePrevious({required String request, required String path});
  void dispose();
}

abstract interface class ProxyPicks {
  static ProxyPicks create() =>
      throw UnsupportedError('proxy selection belongs to the host');
  int choose({required String group, required String current});
  Future<String> run({
    required int token,
    required String profile,
    String? active,
    required String group,
    required String next,
    required Future<bool> Function(String, String) port,
  });
  void dispose();
}

Future<String> processBackup({required String request}) =>
    throw UnsupportedError('Local backup operations require the native host');

abstract interface class DavRequest {
  static DavRequest? start({
    required String base,
    required String user,
    required String password,
    required String method,
    required String path,
  }) => throw UnsupportedError('WebDAV requests belong to the host');

  (String, String?)? headers();
  bool? response({
    required int status,
    String? location,
    required List<String> challenges,
  });
  void dispose();
}

abstract interface class RunIntents {
  static RunIntents create() =>
      throw UnsupportedError('Listener requests belong to the native host');
  String step({required String request});
  void dispose();
}
