import 'package:funclash_controller/common/exception.dart';
import 'package:funclash_controller/common/rust_runtime.dart';
import 'package:funclash_controller/common/string.dart';
import 'package:funclash_controller/common/task.dart';
import 'package:flutter/foundation.dart';

typedef ScriptEvaluator =
    Future<String> Function({required String script, required String config});

@visibleForTesting
ScriptEvaluator scriptEvaluator = evaluateScriptSource;

Future<Map<String, dynamic>> handleEvaluate(
  String scriptContent,
  Map<String, dynamic> config,
) async {
  if (config['proxy-providers'] == null) {
    config['proxy-providers'] = {};
  }
  final String result;
  try {
    result = await scriptEvaluator(
      script: scriptContent,
      config: await encodeJSONTask(config),
    );
  } catch (e) {
    throw MessageException(e.toString());
  }
  final decoded = await result.decodeJson<Object?>();
  if (decoded is! Map<String, dynamic>) {
    throw const MessageException(
      'script did not return a configuration object',
    );
  }
  return decoded;
}
