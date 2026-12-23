import 'package:funclash_controller/common/api_worker_native.dart' as controller;
import 'package:rust_api/rust_api.dart';

export 'package:rust_api/rust_api.dart'
    show
        PreparedProfile,
        LocalStore,
        DavRequest,
        processBackup,
        SubscriptionUpdates,
        ProxyPicks,
        RunIntents,
        profileDecision,
        acceptsPanelTarget,
        desktopPanelAllows,
        prepareProfile,
        routeDecision,
        allocateProxyNames,
        planProxyImport,
        convertSubscription,
        convertShareLinks;

Future<void> initRustRuntime() async {
  await RustLib.init();
  controller.invokeApi = invokeApi;
}

Future<String> invokeApi(String request) async {
  if (!isRustRuntimeReady) await initRustRuntime();
  return processProfileRequest(request: request);
}

bool get isRustRuntimeReady => isRustLibInitialized;

Future<String> evaluateScriptSource({
  required String script,
  required String config,
}) => evaluateScript(script: script, config: config);

Future<String> summarizeLogRows(Iterable<(String, String)> rows) async {
  final summary = LogSummary.create();
  try {
    final batch = <(String, String)>[];
    for (final row in rows) {
      batch.add(row);
      if (batch.length == 512) {
        summary.append(entries: batch);
        batch.clear();
      }
    }
    if (batch.isNotEmpty) summary.append(entries: batch);
    return summary.csv();
  } finally {
    summary.dispose();
  }
}
