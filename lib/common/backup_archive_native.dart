import 'dart:convert';
import 'dart:io';

import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/common/migration.dart';
import 'package:funclash/database/database.dart';
import 'package:funclash/models/models.dart';
import 'package:flutter/foundation.dart';

Future<void> uploadBackupFile(
  DAVTransport transport,
  String remotePath,
  String localPath,
) async {
  final file = File(localPath);
  await transport.put(remotePath, file.openRead, await file.length());
}

Future<void> downloadBackupFile(
  DAVTransport transport,
  String remotePath,
  String localPath,
) async {
  final file = File(localPath);
  await file.parent.create(recursive: true);
  final stream = await transport.get(remotePath);
  final sink = file.openWrite();
  try {
    await sink.addStream(stream);
  } finally {
    await sink.close();
  }
}

Future<void> backupTask(BackupArchiveRequest request) {
  return compute(_backupTask, request);
}

Future<void> _backupTask(BackupArchiveRequest request) {
  return writeBackupArchive(
    archivePath: request.archivePath,
    configMap: request.configMap,
    databaseSnapshotPath: request.databaseSnapshotPath,
    homeDirPath: request.homeDirPath,
  );
}

Future<MigrationData> restoreTask(RestoreArchiveRequest request) {
  return compute(_restoreTask, request);
}

Future<MigrationData> _restoreTask(RestoreArchiveRequest request) {
  return readBackupArchive(
    archivePath: request.archivePath,
    stagingDirPath: request.stagingDirPath,
  );
}

@visibleForTesting
Future<void> writeBackupArchive({
  required String archivePath,
  required Map<String, Object?> configMap,
  required String databaseSnapshotPath,
  required String homeDirPath,
}) async {
  if (!isRustRuntimeReady) await initRustRuntime();
  final result = await processBackup(request: jsonEncode({
    'op': 'write',
    'archive': archivePath,
    'home': homeDirPath,
    'config': configMap,
    'snapshot': databaseSnapshotPath,
  }));
  if (jsonDecode(result) != null) {
    throw const FileSystemException('Cannot write backup');
  }
}

/// Writes nothing outside [stagingDirPath]; the files the result names are left
/// there at their [BackupEntries] paths.
@visibleForTesting
Future<MigrationData> readBackupArchive({
  required String archivePath,
  required String stagingDirPath,
}) async {
  if (!isRustRuntimeReady) await initRustRuntime();
  final result = jsonDecode(await processBackup(request: jsonEncode({
    'op': 'read',
    'archive': archivePath,
    'staging': stagingDirPath,
    'current': Migration.currentVersion,
  }))) as Map<String, dynamic>;
  if (result['error'] == 'newerVersion') {
    throw const BackupException(BackupFailure.newerVersion);
  }
  if (result.containsKey('error')) {
    throw const BackupException(BackupFailure.invalid);
  }
  final configMap = result['config'] as Map<String, dynamic>;
  if (result['legacy'] == true) {
    return migrateLegacyConfig(
      configMap: configMap,
      sourcePath: stagingDirPath,
      targetPath: stagingDirPath,
    );
  }
  final path = result['database'] as String?;
  if (path == null) return MigrationData(configMap: configMap);
  final database = Database(path);
  try {
    final results = await Future.wait([
      database.profilesDao.query().get(),
      database.scriptsDao.query().get(),
      database.rulesDao.query().get(),
      database.disabledRules.query().get(),
      database.proxyGroupsDao.query().get(),
      database.clashProvidersDao.query().get(),
      database.customProxiesDao.query().get(),
      database.proxyDialersDao.query().get(),
      database.iconSetsDao.query().get(),
    ]);
    return MigrationData(
      configMap: configMap,
      profiles: results[0].cast<Profile>(),
      scripts: results[1].cast<Script>(),
      rules: results[2].cast<Rule>(),
      disabledRules: results[3].cast<DisabledRule>(),
      proxyGroups: results[4].cast<ProxyGroup>(),
      clashProviders: results[5].cast<ClashProvider>(),
      customProxies: results[6].cast<CustomProxy>(),
      proxyDialers: results[7].cast<ProxyDialer>(),
      iconSets: result['hasIcons'] == true || results[8].isNotEmpty
          ? results[8].cast<IconSet>()
          : null,
    );
  } catch (_) {
    throw const BackupException(BackupFailure.invalid);
  } finally {
    await database.close();
  }
}
