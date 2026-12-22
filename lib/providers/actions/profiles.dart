part of '../action.dart';

@Riverpod(keepAlive: true)
class ProfilesAction extends _$ProfilesAction {
  CoreController get _core => ref.read(coreHandlerProvider);
  final _updates = <int, Object>{};
  final _fileWrites = SerialTaskScheduler();
  final _history = <int, ({
    Profile old,
    DateTime? updated,
    Uint8List bytes,
    ({int size, DateTime? lastModified}) stat,
  })>{};

  void clearRollbackHistory() => _history.clear();

  bool canRollback(Profile profile) {
    final entry = _history[profile.id];
    return entry != null && profile.type == ProfileType.url &&
        entry.updated == profile.lastUpdateDate &&
        entry.old.url == profile.url &&
        entry.old.ageSecretKey == profile.ageSecretKey;
  }

  Future<void> rollback(Profile profile) => _fileWrites.run(() async {
    final id = profile.id;
    final entry = _history[id];
    bool valid() {
      if (!ref.mounted || _updates.containsKey(id)) return false;
      final latest = ref.read(profilesProvider).getProfile(id);
      return latest != null && _history[id] == entry &&
          canRollback(latest) && canRollback(profile);
    }
    if (entry == null || !valid()) throw StateError('History unavailable');
    final path = await profile.path;
    await writePathAtomically(path, (temp) async {
      await safeWritePathAsBytes(temp, entry.bytes, flush: true);
      final error = await _core.validateConfig(temp);
      if (error.isNotEmpty) throw Exception(error);
      if (await readPathStat(path) != entry.stat || !valid()) {
        throw StateError('Subscription changed');
      }
    });
    _history.remove(id);
    if (!ref.mounted) return;
    final latest = ref.read(profilesProvider).getProfile(id);
    if (latest == null || latest.url != profile.url) return;
    ref.read(profilesProvider.notifier).put(latest.copyWith(
      lastUpdateDate: entry.old.lastUpdateDate,
      subscriptionInfo: entry.old.subscriptionInfo,
    ));
    if (ref.read(currentProfileIdProvider) == id) {
      ref.read(setupActionProvider.notifier).applyProfileDebounce(silence: true);
    } else {
      final label = ref.read(profilesProvider.notifier).labeled(latest).realLabel;
      await ref.read(clashProvidersActionProvider.notifier)
          .applyIfReferenced(ProviderKind.proxy, {label}, force: true);
    }
  });

  @override
  void build() {}

  Future<int> _nextId() async =>
      system.isWeb ? await panelCoreClient.nextProfileId() : snowflake.id;

  Future<void> activateProfile(int id) async {
    if (system.isWeb) {
      await panelCoreClient.activateProfile(id);
    } else {
      ref.read(currentProfileIdProvider.notifier).value = id;
    }
  }

  void updateCurrentSelectedMap(String groupName, String proxyName) {
    final currentProfile = ref.read(currentProfileProvider);
    if (currentProfile != null &&
        currentProfile.selectedMap[groupName] != proxyName) {
      final selectedMap = Map<String, String>.from(currentProfile.selectedMap)
        ..[groupName] = proxyName;
      ref
          .read(profilesProvider.notifier)
          .put(currentProfile.copyWith(selectedMap: selectedMap));
    }
  }

  Future<void> deleteProfile(int id) async {
    _updates.remove(id);
    _history.remove(id);
    await _fileWrites.run(() async {
      await ref.read(profilesProvider.notifier).del(id);
      await safeDeletePath(await appPath.getProfilePath(id.toString()));
    });
    await clearEffect(id);
    final currentProfileId = ref.read(currentProfileIdProvider);
    if (currentProfileId == id) {
      final profiles = ref.read(profilesProvider);
      if (profiles.isNotEmpty) {
        final updateId = profiles.first.id;
        ref.read(currentProfileIdProvider.notifier).value = updateId;
      } else {
        ref.read(currentProfileIdProvider.notifier).value = null;
        unawaited(ref.read(setupActionProvider.notifier).setRunning(false));
      }
    }
  }

  Future<String> validateConfigWithData(String data) async {
    return _core.validateConfigWithData(data);
  }

  Future<void> autoUpdateProfiles() async {
    for (final id in ref.read(profilesProvider).map((profile) => profile.id)) {
      final profile = ref.read(profilesProvider).getProfile(id);
      if (profile == null) continue;
      if (!profile.autoUpdate) continue;
      final isNotNeedUpdate = profile.lastUpdateDate
          ?.add(profile.autoUpdateDuration)
          .isBeforeNow;
      if (isNotNeedUpdate == false || profile.type != ProfileType.url) {
        continue;
      }
      try {
        await updateProfile(profile);
      } catch (e) {
        commonPrint.log(compactError(e), logLevel: LogLevel.warning);
      }
    }
  }

  void putProfile(Profile profile) {
    ref.read(profilesProvider.notifier).put(profile);
    if (ref.read(currentProfileIdProvider) != null) return;
    ref.read(currentProfileIdProvider.notifier).value = profile.id;
  }

  Future<List<Profile>> providerUsers(Profile profile) async {
    if (profile.type == ProfileType.custom) {
      return const [];
    }
    final users = await ref
        .read(clashProvidersActionProvider.notifier)
        .profilesReferencing(ProviderKind.proxy, profile.realLabel);
    return [
      for (final user in users)
        if (user.id != profile.id) user,
    ];
  }

  /// Where a profile's own group takes a name, the name stands for that group.
  Future<List<Profile>> proxyUsers(Set<String> names) async {
    final (ruleTargets, dialerTargets) = await (
      database.rulesDao.targetsNaming(names),
      database.proxyDialersDao.targetsNaming(names),
    ).wait;
    final users = <Profile>[];
    for (final profile in ref.read(profilesProvider)) {
      if (profile.type != ProfileType.custom) {
        continue;
      }
      final groups = await database.proxyGroupsDao.query(profile.id).get();
      final inUse = proxyNamesInUse(
        names.difference({for (final group in groups) group.name}),
        groups: groups,
        ruleTargets: ruleTargets[profile.id] ?? const {},
        dialerTargets: dialerTargets[profile.id] ?? const {},
        overrides: profile.overrides,
      );
      if (inUse.isNotEmpty) {
        users.add(profile);
      }
    }
    return users;
  }

  Future<Set<String>> groupsInUse(int profileId, Set<int> groupIds) async {
    final groups = await database.proxyGroupsDao.query(profileId).get();
    final names = {
      for (final group in groups)
        if (groupIds.contains(group.id)) group.name,
    };
    final (ruleTargets, dialerTargets) = await (
      database.rulesDao.targetsNaming(names),
      database.proxyDialersDao.targetsNaming(names),
    ).wait;
    return proxyNamesInUse(
      names,
      groups: groups.where((group) => !groupIds.contains(group.id)),
      ruleTargets: ruleTargets[profileId] ?? const {},
      dialerTargets: dialerTargets[profileId] ?? const {},
      overrides:
          ref.read(profilesProvider).getProfile(profileId)?.overrides ??
          const ProfileOverrides(),
    );
  }

  Future<void> updateProfiles() async {
    for (final id in ref.read(profilesProvider).map((profile) => profile.id)) {
      final profile = ref.read(profilesProvider).getProfile(id);
      if (profile == null || profile.type != ProfileType.url) continue;
      await updateProfile(profile, showLoading: true);
    }
  }

  Future<void> updateProfile(
    Profile profile, {
    bool showLoading = false,
    bool apply = true,
  }) async {
    if (ref.read(profilesProvider).getProfile(profile.id) == null) return;
    final update = Object();
    _updates[profile.id] = update;
    Profile? current() {
      if (!ref.mounted || !identical(_updates[profile.id], update)) return null;
      final latest = ref.read(profilesProvider).getProfile(profile.id);
      return latest?.url == profile.url &&
              latest?.ageSecretKey == profile.ageSecretKey &&
              latest?.type == profile.type &&
              latest?.lastUpdateDate == profile.lastUpdateDate
          ? latest
          : null;
    }

    final operation = showLoading
        ? ref.read(updatingKeysProvider.notifier).start(profile.updatingKey)
        : null;
    try {
      ref.read(profilesProvider.notifier).put(profile);
      Profile? saved;
      await profile.update(
        parseQuota: _core.parseSubscriptionQuota,
        validate: (path, key) async =>
            current() == null ? '' : _core.validateProfile(path, key),
        commit: (updated, stagedPath) => _fileWrites.run(() async {
          final path = await profile.path;
          if (current() == null) return;
          Uint8List? bytes;
          if (system.isWeb) {
            await safeCopyPath(stagedPath, path);
          } else {
            final stat = await readPathStat(path);
            if (stat != null && stat.size > 0 && stat.size <= 2 * 1024 * 1024) {
              bytes = await readPathAsBytesOrNull(path);
            }
            if (current() == null) return;
            await writePathAtomically(path, (temp) => safeCopyPath(stagedPath, temp));
          }
          final written = bytes == null ? null : await readPathStat(path);
          final latest = current();
          if (latest == null) return;
          saved = latest.copyWith(
            label: latest.label == profile.label ? updated.label : latest.label,
            subscriptionInfo: updated.subscriptionInfo,
            lastUpdateDate: updated.lastUpdateDate,
          );
          _history.remove(profile.id);
          if (bytes != null && written != null && written.lastModified != null) {
            if (_history.length == 8) _history.remove(_history.keys.first);
            _history[profile.id] = (
              old: latest, updated: updated.lastUpdateDate, bytes: bytes, stat: written,
            );
          }
          ref.read(profilesProvider.notifier).put(saved!);
        }),
      );
      if (saved == null ||
          !apply ||
          !ref.mounted ||
          !identical(_updates[profile.id], update)) {
        return;
      }
      if (profile.id == ref.read(currentProfileIdProvider)) {
        ref
            .read(setupActionProvider.notifier)
            .applyProfileDebounce(silence: true);
      } else {
        final label = ref
            .read(profilesProvider.notifier)
            .labeled(saved!)
            .realLabel;
        unawaited(
          ref.read(clashProvidersActionProvider.notifier).applyIfReferenced(
            ProviderKind.proxy,
            {label},
            force: true,
          ),
        );
      }
    } finally {
      if (identical(_updates[profile.id], update)) {
        _updates.remove(profile.id);
      }
      if (operation != null && ref.mounted) {
        ref
            .read(updatingKeysProvider.notifier)
            .stop(profile.updatingKey, operation);
      }
    }
  }

  Future<void> addProfileFormFile() async {
    final platformFile = await globalState.safeRun(picker.pickerFile);
    if (platformFile == null) return;
    final bytes = await platformFile.readBytes();
    globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    ref.read(currentPageLabelProvider.notifier).toProfiles();
    final profile = await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () async => _withAgeSecretKey(
        Profile.normal(id: await _nextId(), label: platformFile.name),
        (profile) => profile.saveFile(
          bytes,
          validate: (path, key) => _core.validateProfile(path, key),
        ),
      ),
      title: currentAppLocalizations.addProfile,
    );
    if (profile != null) {
      putProfile(profile);
    }
  }

  Future<Profile> createCustomProfile(String label) async =>
      Profile.custom(id: await _nextId(), label: label);

  void touchProfile(int id) {
    final profile = ref.read(profilesProvider).getProfile(id);
    if (profile == null) return;
    ref
        .read(profilesProvider.notifier)
        .put(profile.copyWith(lastUpdateDate: DateTime.now()));
  }

  Future<CustomProfileImport> readCustomImport(
    int profileId,
    Uint8List bytes,
  ) async {
    final profiles = ref.read(profilesProvider);
    final (ruleProviders, proxies, groupNames) = await (
      database.clashProvidersDao.query().get(),
      database.customProxiesDao.query().get(),
      database.proxyGroupsDao.names(except: profileId).get(),
    ).wait;
    final CustomImportApp app = (
      profileLabels: {
        for (final profile in profiles) ...[profile.label, profile.realLabel],
      },
      profileSources: {
        for (final profile in profiles)
          if (profile.type == ProfileType.url)
            (url: profile.url, ageSecretKey: profile.ageSecretKey):
                profile.realLabel,
      },
      ruleProviderLabels: {
        for (final provider in ruleProviders) provider.label,
      },
      ruleProviderSources: {
        for (final provider in ruleProviders)
          if (provider.isRemote)
            (url: provider.url, ageSecretKey: ''): provider.label,
      },
      proxies: [for (final proxy in proxies) proxy.definition],
      groupNames: groupNames.toSet(),
    );
    try {
      return await compute(readCustomProfileImport, (
        bytes: bytes,
        app: app,
        native: isRustRuntimeReady,
      ));
    } on CustomImportException catch (error) {
      final appLocalizations = currentAppLocalizations;
      throw MessageException(switch (error.issue) {
        CustomImportIssue.unreadable => appLocalizations.importConfigInvalid,
        CustomImportIssue.ruleType => appLocalizations.failedItem(
          error.item,
          appLocalizations.ruleTextInvalid,
        ),
        CustomImportIssue.entry => appLocalizations.failedItem(
          error.item,
          error.detail,
        ),
      });
    }
  }

  /// [config] replaces what [profileId] holds. The providers it adds are saved
  /// before the groups and rules naming them, and loaded afterwards; the
  /// future completes once they have loaded.
  Future<void> importCustomProfile(
    int profileId,
    CustomProfileImport config,
  ) async {
    final profiles = ref.read(profilesProvider.notifier);
    final clashProviders = ref.read(clashProvidersProvider.notifier);
    final loads = <({String label, Future<void> Function() load})>[];
    for (final (:label, :url, :ageSecretKey, :content)
        in config.proxyProviders) {
      final profile = Profile.normal(
        id: await _nextId(),
        label: label,
        url: url,
      ).copyWith(ageSecretKey: ageSecretKey);
      profiles.put(profile);
      loads.add((
        label: label,
        load: url.isNotEmpty
            ? () => updateProfile(profile, showLoading: true)
            : () async => profiles.put(
                await profile.saveFile(
                  utf8.encode(content),
                  validate: (path, key) => _core.validateProfile(path, key),
                ),
              ),
      ));
    }
    for (final (:label, :url, ageSecretKey: _, :content)
        in config.ruleProviders) {
      final provider = ClashProvider.create(label: label, url: url);
      clashProviders.put(provider);
      loads.add((
        label: label,
        load: url.isNotEmpty
            ? () => ref
                  .read(resourcesActionProvider.notifier)
                  .updateRuleProvider(provider)
            : () => ref
                  .read(clashProvidersActionProvider.notifier)
                  .putProvider(provider, content: utf8.encode(content)),
      ));
    }
    final customProxies = ref.read(customProxiesProvider.notifier);
    customProxies.putAll([
      for (final definition in config.proxies)
        CustomProxy.fromDefinition(definition),
    ]);
    final proxyIds = {
      for (final proxy in customProxies.value) proxy.name: proxy.id,
    };
    ref.read(proxyGroupsProvider(profileId).notifier).setAll([
      for (final group in config.proxyGroups) group.copyWith(id: snowflake.id),
    ]);
    ref.read(profileRulesProvider(profileId).notifier).setAll([
      for (final rule in config.rules) rule.copyWith(id: snowflake.id),
    ]);
    ref.read(proxyDialersProvider(profileId).notifier).setAll({
      for (final MapEntry(:key, :value) in config.dialers.entries)
        ?proxyIds[key]: value,
    });
    profiles.updateProfile(
      profileId,
      (profile) => profile.copyWith(overrides: config.overrides),
    );
    return globalState.batchRun(
      loads,
      (item) => item.load(),
      label: (item) => item.label,
      concurrency: maxConcurrentImports,
      tag: null,
    );
  }

  void _showProfiles() {
    if (globalState.navigatorKey.currentState?.canPop() ?? false) {
      globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    ref.read(currentPageLabelProvider.notifier).value = PageLabel.profiles;
  }

  Future<void> addProfileFromLink(
    String link, {
    String? label,
    String ageSecretKey = '',
  }) async {
    _showProfiles();
    final profile = await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () async => link.isShareLink
          ? _fromShareLinks(Profile.normal(id: await _nextId(), label: label), [
              link,
            ])
          : _withAgeSecretKey(
              Profile.normal(
                id: await _nextId(),
                label: label,
                url: link,
              ).copyWith(ageSecretKey: ageSecretKey),
              _download,
            ),
      title: currentAppLocalizations.addProfile,
    );
    if (profile != null) {
      putProfile(profile);
    }
  }

  /// Ids are taken up front so the list keeps the order of [links]; the share
  /// links among them make up one profile, in the place of the first.
  Future<void> addProfilesFromLinks(List<String> links) async {
    _showProfiles();
    final uniqueLinks = links.toSet();
    final shareLinks = [
      for (final link in uniqueLinks)
        if (link.isShareLink) link,
    ];
    await globalState.batchRun(
      [
        for (final link in uniqueLinks)
          if (!link.isShareLink)
            (
              profile: Profile.normal(id: await _nextId(), url: link),
              shareLinks: const <String>[],
            )
          else if (link == shareLinks.first)
            (
              profile: Profile.normal(id: await _nextId()),
              shareLinks: shareLinks,
            ),
      ],
      (item) async => putProfile(
        await (item.shareLinks.isEmpty
            ? _download(item.profile)
            : _fromShareLinks(item.profile, item.shareLinks)),
      ),
      label: (item) => item.shareLinks.firstOrNull ?? item.profile.url,
      concurrency: maxConcurrentImports,
      tag: LoadingTag.profiles,
    );
  }

  Future<Profile> _download(Profile profile) {
    return profile.update(
      parseQuota: _core.parseSubscriptionQuota,
      validate: (path, key) => _core.validateProfile(path, key),
    );
  }

  Future<Profile> _withAgeSecretKey(
    Profile profile,
    Future<Profile> Function(Profile profile) save,
  ) async {
    try {
      return await save(profile);
    } on AgeSecretKeyRequiredException {
      final key = (await dialogs.showAgeSecretKeyInput())?.trim();
      if (key == null || key.isEmpty) {
        rethrow;
      }
      return save(profile.copyWith(ageSecretKey: key));
    }
  }

  Future<Profile> _fromShareLinks(Profile profile, List<String> links) async {
    final (first, count, config) = await _shareLinkConfig(links);
    final label = count == 1
        ? first
        : currentAppLocalizations.proxiesProfileLabel(first, count);
    return profile
        .copyWith(label: profile.label.takeFirstValid([label]))
        .saveFile(config, validate: (path, _) => _core.validateConfig(path));
  }

  Future<(String, int, Uint8List)> _shareLinkConfig(List<String> links) async {
    final taken = {...reservedCustomProxyNames};
    if (isRustRuntimeReady) {
      final converted = await convertShareLinks(
        links: links,
        reserved: taken.toList(),
      );
      if (converted != null) {
        return (converted.$1, links.length, converted.$2);
      }
    }
    final appLocalizations = currentAppLocalizations;
    final decoded = await _core.decodeShareLinks(links);
    final definitions = <Map<String, dynamic>>[];
    for (final (index, batch) in decoded.indexed) {
      if (batch.isEmpty) {
        throw MessageException(
          links.length == 1
              ? appLocalizations.shareLinksInvalid
              : appLocalizations.shareLinkUnreadable(links[index]),
        );
      }
      definitions.addAll(batch);
    }
    final names = definitions.map(linkProxyName).toList();
    final allocated = isRustRuntimeReady
        ? await allocateProxyNames(names: names, reserved: taken.toList())
        : [for (final name in names) freeProxyName(name, taken)];
    final proxies = [
      for (final (i, definition) in definitions.indexed)
        {...definition, 'name': allocated[i]},
    ];
    final config = await encodeYamlTask({'proxies': proxies});
    return (allocated.first, proxies.length, utf8.encode(config));
  }

  void setProfileAndAutoApply(Profile profile) {
    ref.read(profilesProvider.notifier).put(profile);
    if (profile.id == ref.read(currentProfileIdProvider)) {
      ref.read(setupActionProvider.notifier).applyProfileDebounce();
    }
  }

  Future<void> addProfileFormQrCode() async {
    final url = await globalState.safeRun(picker.pickerConfigQRCode);
    if (url == null) return;
    unawaited(addProfileFromLink(url));
  }

  void reorder(List<Profile> profiles) {
    ref.read(profilesProvider.notifier).reorder(profiles);
  }

  Future<void> clearEffect(int profileId) async {
    try {
      final error = await _core.clearEffect(profileId);
      if (error.isNotEmpty) {
        commonPrint.log(error, logLevel: LogLevel.warning);
      }
    } catch (error) {
      commonPrint.log(
        'clearEffect($profileId) failed: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }
}
