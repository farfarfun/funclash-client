import 'dart:typed_data';

Future<void> initRustRuntime() async {}

bool get isRustRuntimeReady => false;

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

Future<List<String>> allocateProxyNames({
  required List<String> names,
  required List<String> reserved,
}) => throw UnsupportedError(
  'native name allocation belongs to the desktop host',
);
