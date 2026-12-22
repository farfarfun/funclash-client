part of '../action.dart';

typedef MigrationPreview = ({
  List<int> added,
  List<int> conflicts,
  List<int> skipped,
});

typedef BackupDelivery = Future<bool> Function(String archivePath);

/// Returns the archive to restore, or null when the user backed out. A source
/// that downloads writes to [downloadPath], which is removed afterwards.
typedef BackupFetch = Future<String?> Function(String downloadPath);

@Riverpod(keepAlive: true)
class BackupAction extends _$BackupAction {
  @override
  void build() {}

  Future<bool> backup(BackupDelivery deliver) {
    return _withWorkDir((workDir) async {
      return deliver(await _createArchive(workDir));
    });
  }

  Future<bool> restore(
    RestoreOption option,
    BackupFetch fetch, {
    Future<bool> Function(int added, int replaced, int localOnly, RestoreStrategy strategy)? confirm,
  }) {
    return _withWorkDir((workDir) async {
      final strategy = ref.read(appSettingProvider).restoreStrategy;
      final current = await database.profilesDao.query().get();
      Future<void> checkUnchanged() async {
        final latest = await database.profilesDao.query().get();
        if (!ref.mounted ||
            !listEquals(current, latest) ||
            strategy != ref.read(appSettingProvider).restoreStrategy) {
          throw MessageException(currentAppLocalizations.databaseWriteFailedTip);
        }
      }

      final archivePath = await fetch(join(workDir, 'download.zip'));
      if (archivePath == null) {
        return false;
      }
      final stagingDirPath = join(workDir, 'staging');
      final data = await _readArchive(archivePath, stagingDirPath);
      if (confirm != null) {
        await checkUnchanged();
        final before = current.map((p) => p.id).toSet();
        final incoming = data.profiles.map((p) => p.id).toSet();
        final matches = before.intersection(incoming).length;
        if (!await confirm(incoming.length - matches, matches, before.length - matches, strategy)) {
          return false;
        }
      }
      await applyRestore(
        data,
        option,
        stagingDirPath: stagingDirPath,
        checkUnchanged: checkUnchanged,
      );
      return true;
    });
  }

  Future<MigrationData> _readArchive(String path, String staging) async {
    try {
      return await restoreTask((archivePath: path, stagingDirPath: staging));
    } on BackupException catch (e) {
      throw MessageException(switch (e.failure) {
        BackupFailure.invalid => currentAppLocalizations.invalidBackupFile,
        BackupFailure.newerVersion =>
          currentAppLocalizations.backupFromNewerVersion,
      });
    }
  }

  Future<bool> importSubscriptions(
    String path, {
    required Future<bool> Function(MigrationPreview) confirm,
    required Future<String> Function(String) validate,
  }) {
    return _withWorkDir((workDir) async {
      final staging = join(workDir, 'staging');
      final data = await _readArchive(path, staging);
      final original = await database.profilesDao.query().get();
      final ids = original.map((p) => p.id).toSet();
      final urls = original.map((p) => p.url).toSet();
      final labels = original.map((p) => p.label.trim()).toSet();
      final additions = <Profile>[];
      final preview = (added: <int>[], conflicts: <int>[], skipped: <int>[]);
      for (final (i, p) in data.profiles.indexed) {
        final file = BackupEntries.resolve(staging, BackupEntries.profile(p.id));
        final uri = Uri.tryParse(p.url);
        if (p.type != ProfileType.url || p.extendType != ExtendType.standard ||
            p.ageSecretKey.isNotEmpty || uri == null || uri.host.isEmpty ||
            !const {'http', 'https'}.contains(uri.scheme) ||
            uri.userInfo.isNotEmpty || !await pathExists(file)) {
          preview.skipped.add(i + 1);
          continue;
        }
        final label = p.label.trim();
        if (ids.contains(p.id) || urls.contains(p.url) ||
            label.isNotEmpty && labels.contains(label) || await pathExists(await p.path)) {
          preview.conflicts.add(i + 1);
          continue;
        }
        ids.add(p.id);
        urls.add(p.url);
        labels.add(label);
        preview.added.add(i + 1);
        additions.add(Profile.normal(id: p.id, label: label, url: p.url).copyWith(
          autoUpdate: false,
          selectedMap: p.selectedMap,
          lastUpdateDate: p.lastUpdateDate,
        ));
      }
      if (!await confirm(preview) || additions.isEmpty) return false;
      for (final p in additions) {
        final file = BackupEntries.resolve(staging, BackupEntries.profile(p.id));
        if ((await validate(file)).isNotEmpty) {
          throw MessageException(currentAppLocalizations.invalidBackupFile);
        }
      }
      await _createArchive(workDir);
      Future<void> Function()? rollback;
      try {
        await database.transaction(() async {
          final current = await database.profilesDao.query().get();
          if (!listEquals(current, original)) {
            throw MessageException(currentAppLocalizations.databaseWriteFailedTip);
          }
          rollback = await _copyStagedFiles(
            MigrationData(profiles: additions),
            staging,
            overwrite: false,
          );
          await database.batch((batch) {
            batch.insertAll(database.profiles, [
              for (final (i, profile) in additions.indexed)
                profile.toCompanion(original.length + i),
            ]);
          });
        });
      } catch (_) {
        await rollback?.call();
        rethrow;
      }
      return true;
    });
  }

  Future<bool> _withWorkDir(Future<bool> Function(String workDir) run) async {
    final workDir = join(await appPath.tempPath, 'backup$uniqueId');
    await ensurePathDir(workDir);
    try {
      return await run(workDir);
    } finally {
      await safeDeletePath(workDir);
      await _discardLegacyStaging();
    }
  }

  /// Earlier versions staged restores in the home directory and never removed
  /// the downloaded archive.
  Future<void> _discardLegacyStaging() async {
    final homeDirPath = await appPath.homeDirPath;
    await safeDeletePath(join(homeDirPath, 'backup.zip'));
    await safeDeletePath(join(homeDirPath, 'restore'));
  }

  Future<String> _createArchive(String workDir) async {
    final databaseSnapshotPath = join(workDir, backupDatabaseName);
    await database.customStatement('VACUUM INTO ?', [databaseSnapshotPath]);
    final configMap = ref.read(configProvider).copyWith(davProps: null).toJson();
    configMap['version'] = await preferences.getVersion();
    final archivePath = join(workDir, 'backup.zip');
    await backupTask((
      archivePath: archivePath,
      configMap: configMap,
      databaseSnapshotPath: databaseSnapshotPath,
      homeDirPath: await appPath.homeDirPath,
    ));
    return archivePath;
  }

  @visibleForTesting
  Future<void> applyRestore(
    MigrationData data,
    RestoreOption option, {
    String? stagingDirPath,
    Future<void> Function()? checkUnchanged,
  }) async {
    final configMap = data.configMap;
    final config = option == RestoreOption.onlyProfiles || configMap == null
        ? null
        : Config.fromJson(configMap);
    final isOverride =
        ref.read(appSettingProvider).restoreStrategy ==
        RestoreStrategy.override;
    final previousProviders = await database.clashProvidersDao.query().get();
    Future<void> Function()? putBack;
    try {
      await database.restore(
        data.profiles,
        data.scripts,
        data.rules,
        data.disabledRules,
        data.proxyGroups,
        clashProviders: data.clashProviders,
        customProxies: data.customProxies,
        proxyDialers: data.proxyDialers,
        iconSets: option == RestoreOption.all ? data.iconSets : null,
        isOverride: isOverride,
        beforeWrite: () async {
          await checkUnchanged?.call();
          if (stagingDirPath != null) {
            putBack = await _copyStagedFiles(data, stagingDirPath);
          }
          await checkUnchanged?.call();
        },
      );
    } catch (_) {
      await putBack?.call();
      rethrow;
    }
    ref.read(profilesActionProvider.notifier).clearRollbackHistory();
    await _clearReplacedProviderCaches(previousProviders);
    await _clearOutdatedCompiledRuleSets(data.clashProviders);
    if (config == null) {
      return;
    }
    // A desktop backup carries no package lists; the apps picked here stay.
    final accessControlProps = config.vpnProps.accessControlProps.hasPackages
        ? config.vpnProps.accessControlProps
        : ref.read(vpnSettingProvider).accessControlProps;
    writeConfig(
      ref.read,
      config.copyWith(
        davProps: config.davProps ?? ref.read(davSettingProvider),
        vpnProps: config.vpnProps.copyWith(
          accessControlProps: accessControlProps,
        ),
      ),
    );
  }

  /// The files go in before the rows that name them, so the returned callback
  /// is how a restore whose rows fail takes them back out.
  Future<Future<void> Function()> _copyStagedFiles(
    MigrationData data,
    String stagingDirPath, {
    bool overwrite = true,
  }) async {
    final homeDirPath = await appPath.homeDirPath;
    final replacedDirPath = join(stagingDirPath, 'replaced');
    final copied = <String, bool>{};
    Future<void> putBack() async {
      for (final MapEntry(key: entry, value: replaced) in copied.entries) {
        final target = BackupEntries.resolve(homeDirPath, entry);
        if (replaced) {
          await safeCopyPath(
            BackupEntries.resolve(replacedDirPath, entry),
            target,
          );
        } else {
          await safeDeletePath(target);
        }
      }
    }

    try {
      for (final entry in BackupEntries.ofData(data)) {
        final staged = BackupEntries.resolve(stagingDirPath, entry);
        if (!await pathExists(staged)) {
          continue;
        }
        final target = BackupEntries.resolve(homeDirPath, entry);
        final replaced = await pathExists(target);
        if (replaced && !overwrite) {
          throw MessageException(currentAppLocalizations.databaseWriteFailedTip);
        }
        if (replaced) {
          await safeCopyPath(
            target,
            BackupEntries.resolve(replacedDirPath, entry),
          );
        }
        copied[entry] = replaced;
        await safeCopyPath(staged, target);
      }
    } catch (_) {
      await putBack();
      rethrow;
    }
    return putBack;
  }

  Future<void> _clearReplacedProviderCaches(
    List<ClashProvider> previousProviders,
  ) async {
    final kept = (await database.clashProvidersDao.fileNames().get()).toSet();
    for (final provider in previousProviders) {
      if (kept.contains(provider.fileName)) {
        continue;
      }
      await safeDeletePath(await provider.path);
      await safeDeletePath(await provider.compiledPath);
    }
  }

  /// A restored source outdates the mrs compiled from the one it replaced.
  Future<void> _clearOutdatedCompiledRuleSets(
    List<ClashProvider> restored,
  ) async {
    for (final provider in restored) {
      if (!provider.isRemote) {
        await safeDeletePath(await provider.compiledPath);
      }
    }
  }
}
