import 'dart:io';

import 'package:funclash/common/path.dart';
import 'package:funclash/common/rust_runtime.dart';

export 'package:funclash/common/rust_runtime.dart' show LocalStore;

Future<LocalStore> openLocalStore(String? path) async {
  if (!isRustRuntimeReady) await initRustRuntime();
  if (path == null) {
    path = await appPath.databasePath;
    await File(path).parent.create(recursive: true);
  }
  return LocalStore.open(path: path);
}

Future<void> prepareDatabase(String path) async {
  (await openLocalStore(path)).dispose();
}
