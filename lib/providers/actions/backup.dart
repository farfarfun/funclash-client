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
      final revision = await database.revision();
      Future<void> checkUnchanged() async {
        final latest = await database.revision();
        if (!ref.mounted ||
            revision != latest ||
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
        final plan = await database.restorePreview(data.profiles);
        if (!await confirm(plan.added, plan.replaced, plan.local, strategy)) {
          return false;
        }
      }
      await applyRestore(
        data,
        option,
        stagingDirPath: stagingDirPath,
        checkUnchanged: checkUnchanged,
        expectedRevision: revision,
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
      final revision = await database.revision();
      final plan = await database.importPreview(data.profiles, staging);
      final accepted = await confirm((
        added: plan.added,
        conflicts: plan.conflicts,
        skipped: plan.skipped,
      ));
      if (!accepted || plan.rows.isEmpty) return false;
      for (final p in plan.rows) {
        final file = BackupEntries.resolve(staging, BackupEntries.profile(p.id));
        if ((await validate(file)).isNotEmpty) {
          throw MessageException(currentAppLocalizations.invalidBackupFile);
        }
      }
      await _createArchive(workDir);
      if (await database.revision() != revision) {
        throw MessageException(currentAppLocalizations.databaseWriteFailedTip);
      }
      await database.importProfiles(plan.rows, revision, staging);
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
    await ref.read(profilesProvider.notifier).pendingWrites;
    await database.snapshot(databaseSnapshotPath);
    final config = ref.read(configProvider);
    final configMap = config.copyWith(
      davProps: null,
      networkProps: config.networkProps.copyWith(authentication: const AuthenticationProps()),
      patchClashConfig: config.patchClashConfig.copyWith(secret: ''),
    ).toJson();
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
    String? expectedRevision,
  }) async {
    final configMap = data.configMap;
    final config = option == RestoreOption.onlyProfiles || configMap == null
        ? null
        : Config.fromJson(configMap);
    final restoredConfig = config == null ? null : config.copyWith(
      patchClashConfig: config.patchClashConfig.copyWith(
        secret: ref.read(patchClashConfigProvider).secret,
      ).ensureControllerSecret(),
      networkProps: config.networkProps.copyWith(
        authentication: ref.read(networkSettingProvider).authentication,
      ),
      davProps: ref.read(davSettingProvider),
    );
    if (restoredConfig != null) {
      await database.saveSettings(restoredConfig, validateOnly: true);
    }
    final isOverride =
        ref.read(appSettingProvider).restoreStrategy ==
        RestoreStrategy.override;
    final previousProviders = await database.clashProvidersDao.query().get();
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
      expectedRevision: expectedRevision,
      staging: stagingDirPath,
      beforeWrite: checkUnchanged,
    );
    ref.read(profilesActionProvider.notifier).clearRollbackHistory();
    await _clearReplacedProviderCaches(previousProviders);
    await _clearOutdatedCompiledRuleSets(data.clashProviders);
    if (restoredConfig == null) {
      return;
    }
    // A desktop backup carries no package lists; the apps picked here stay.
    final accessControlProps = restoredConfig.vpnProps.accessControlProps.hasPackages
        ? restoredConfig.vpnProps.accessControlProps
        : ref.read(vpnSettingProvider).accessControlProps;
    final restored = await database.resumeSubscriptions(
      restoredConfig.currentProfileId, reset: true,
    );
    final saved = restoredConfig.copyWith(
      currentProfileId: restored,
      vpnProps: restoredConfig.vpnProps.copyWith(accessControlProps: accessControlProps),
    );
    await database.saveSettings(saved);
    writeConfig(ref.read, saved);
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
