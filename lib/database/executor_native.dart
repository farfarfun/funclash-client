import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:funclash/common/path.dart';
import 'package:funclash/common/rust_runtime.dart';

Future<void> prepareDatabase(String path) async {
  if (!isRustRuntimeReady) await initRustRuntime();
  final store = await LocalStore.open(path: path);
  store.dispose();
}

QueryExecutor openDatabaseExecutor() => LazyDatabase(() async {
  final file = File(await appPath.databasePath);
  await file.parent.create(recursive: true);
  await prepareDatabase(file.path);
  return NativeDatabase.createInBackground(file);
});
