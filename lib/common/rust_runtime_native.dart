import 'package:rust_api/rust_api.dart';

export 'package:rust_api/rust_api.dart'
    show
        PreparedProfile,
        assembleProfile,
        allocateProxyNames,
        planProxyImport,
        delayOrder,
        convertSubscription,
        convertShareLinks;

Future<void> initRustRuntime() => RustLib.init();

bool get isRustRuntimeReady => isRustLibInitialized;

Future<String> evaluateScriptSource({
  required String script,
  required String config,
}) => evaluateScript(script: script, config: config);
