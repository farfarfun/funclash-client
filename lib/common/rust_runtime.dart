import 'dart:convert';

import 'rust_runtime_native.dart'
    if (dart.library.js_interop) 'rust_runtime_web.dart';

export 'rust_runtime_native.dart'
    if (dart.library.js_interop) 'rust_runtime_web.dart';

Object? editorRequest(String action, Map<String, Object?> args) {
  final result = jsonDecode(profileDecision(request: jsonEncode({
    'op': 'editor',
    'action': action,
    ...args,
  }))) as Map;
  if (result['error'] case final String error) throw FormatException(error);
  return result['data'];
}

dynamic lifecycleDecision(String action, Map<String, Object?> data) =>
    jsonDecode(profileDecision(request: jsonEncode({
      'op': 'lifecycle',
      'action': action,
      ...data,
    })));
