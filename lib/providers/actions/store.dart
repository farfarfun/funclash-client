part of '../action.dart';

@Riverpod(keepAlive: true)
class StoreAction extends _$StoreAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  final _preferenceWrites = SerialTaskScheduler();
  Future<void>? _clearing;

  @override
  void build() {}

  Future<void> shakingStore() async {
    // The lists leave out rows they cannot read, whose files must survive, and
    // the tables may not hold an optimistic write yet.
    final profileIds = {
      ...ref.read(profilesProvider).map((item) => item.id),
      ...await database.profilesDao.ids().get(),
    };
    final scripts = await ref.read(scriptsProvider.future);
    final scriptIds = {
      ...scripts.map((item) => item.id),
      ...await database.scriptsDao.ids().get(),
    };
    final providerFileNames = await database.clashProvidersDao
        .fileNames()
        .get();
    final pathsToDelete = await shakingProfileTask((
      profileIds: profileIds,
      scriptIds: scriptIds,
      providerFileNames: providerFileNames,
    ));
    await Future.wait(pathsToDelete.map(safeDeletePath));
  }

  void savePreferencesDebounce() {
    if (_clearing != null) return;
    debouncer.call(FunctionTag.savePreferences, () {
      return _preferenceWrites.run(() async {
        if (_clearing != null || !ref.mounted) return;
        await preferences.saveConfig(ref.read(configProvider));
      });
    });
  }

  Future<void> handleClear() => _clearing ??= _clear();

  Future<void> _clear() async {
    debouncer.cancel(FunctionTag.savePreferences);
    final profiles = ref.read(profilesActionProvider.notifier);
    profiles.clearRollbackHistory();
    await Future.wait([
      if (initializedPanelHost != null) initializedPanelHost!.shutdown(),
      ref.read(setupActionProvider.notifier)._stopForReset(),
      profiles._fileWrites.drained,
      ref.read(profilesProvider.notifier).pendingWrites,
      _preferenceWrites.drained,
    ]);
    final profileIds = ref
        .read(profilesProvider)
        .map((item) => item.id)
        .toSet();
    final providersDir = await appPath.getProvidersRootPath();
    for (final entry in listPathEntriesSync(providersDir)) {
      if (!entry.isDirectory) continue;
      final profileId = int.tryParse(basename(entry.path));
      if (profileId != null && profileId > 0) {
        profileIds.add(profileId);
      }
    }
    final clearResults = await Future.wait(
      profileIds.map((profileId) async {
        try {
          return await _core.clearEffect(profileId);
        } catch (error) {
          return 'clearEffect($profileId) failed: $error';
        }
      }),
    );
    for (final error in clearResults.where((error) => error.isNotEmpty)) {
      commonPrint.log(error, logLevel: LogLevel.warning);
    }
    final stopped = await _core.stop();
    if (stopped.outcome == CoreLifecycleOutcome.superseded) {
      throw StateError('Core stop was superseded');
    }
    await _core.close();
    await clearAppData();
    unawaited(ref.read(systemActionProvider.notifier).handleExit(false));
  }
}
