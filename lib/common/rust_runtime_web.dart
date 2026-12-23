import 'dart:typed_data';

Future<void> initRustRuntime() async {}

bool get isRustRuntimeReady => false;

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

Future<Uint32List?> delayOrder({
  required List<int> delays,
  required List<int> groups,
  required List<int> sizes,
}) async => null;

String summarizeLogRows(Iterable<(String, String)> rows) =>
    throw UnsupportedError('native log summaries require the desktop host');
