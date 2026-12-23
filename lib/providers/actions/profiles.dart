part of '../action.dart';

Object? _updatePlan(String action, Map<String, Object?> fields) =>
    jsonDecode(profileDecision(
      request: jsonEncode({'op': 'update', 'action': action, ...fields}),
    ));

bool _refreshDue({
  required bool enabled,
  required bool remote,
  required DateTime? updated,
  required Duration interval,
}) => _updatePlan('due', {
  'enabled': enabled,
  'remote': remote,
  'updated': updated?.microsecondsSinceEpoch,
  'interval': interval.inMicroseconds,
  'now': DateTime.now().microsecondsSinceEpoch,
}) as bool;

Map<String, Object?> _revision(Profile p) => {
  'id': p.id,
  'kind': p.type.name,
  'url': p.url,
  'key': p.ageSecretKey,
  'label': p.label,
  'updated': p.lastUpdateDate?.microsecondsSinceEpoch,
  'quota': p.subscriptionInfo,
};

Future<Map<String, int?>?> _profileStat(String path) async {
  final stat = await readPathStat(path);
  return stat == null ? null : {
    'size': stat.size,
    'modified': stat.lastModified?.microsecondsSinceEpoch,
  };
}

class _SupersededRefresh implements Exception {
  const _SupersededRefresh();
}

@Riverpod(keepAlive: true)
class ProfilesAction extends _$ProfilesAction {
  CoreController get _core => ref.read(coreHandlerProvider);
  final _fileWrites = SerialTaskScheduler();
  SubscriptionUpdates? _updates;

  @override
  void build() {
    ref.onDispose(clearRollbackHistory);
  }

  void clearRollbackHistory() {
    _updates?.dispose();
    _updates = null;
  }

  Object? _step(String action, int id, {
    Profile? profile,
    int? ticket,
    Map<String, Object?> extra = const {},
  }) {
    final updates = _updates;
    if (updates == null) return null;
    return jsonDecode(updates.step(request: jsonEncode({
      'action': action,
      'id': id,
      if (ticket != null) 'ticket': ticket,
      if (profile != null) 'profile': _revision(profile),
      ...extra,
    })));
  }

  bool canRollback(Profile profile) =>
      _step('undo', profile.id, profile: profile) != null;

  Future<void> rollback(Profile profile, {bool Function()? authorized}) => _fileWrites.run(() async {
    final id = profile.id;
    final updates = _updates;
    if (updates == null || !canRollback(profile)) {
      throw StateError('History unavailable');
    }
    final path = await profile.path;
    await writePathAtomically(path, (temp) async {
      if (!identical(updates, _updates)) throw StateError('History unavailable');
      await updates.stagePrevious(request: jsonEncode(_revision(profile)), path: temp);
      final error = await _core.validateConfig(temp);
      if (error.isNotEmpty) throw Exception(error);
      final stat = await _profileStat(path);
      if (authorized?.call() == false || !ref.mounted || !identical(updates, _updates) ||
          _step('undo', id, profile: ref.read(profilesProvider).getProfile(id),
              extra: {'stat': stat}) == null) {
        throw StateError('Subscription changed');
      }
    });
    if (!ref.mounted || !identical(updates, _updates)) return;
    final latest = ref.read(profilesProvider).getProfile(id);
    final data = _step('restored', id, profile: latest);
    if (latest != null && data is Map<String, dynamic>) {
      await _saveRefresh(latest, data, apply: true);
    }
  });

  Future<void> _saveRefresh(
    Profile profile,
    Map<String, dynamic> data, {
    required bool apply,
  }) async {
    final updated = data['updated'] as int?;
    final quota = data['quota'] as Map<String, dynamic>?;
    final saved = profile.copyWith(
      label: data['label'] as String? ?? profile.label,
      lastUpdateDate: updated == null ? null : DateTime.fromMicrosecondsSinceEpoch(updated),
      subscriptionInfo: quota == null ? null : SubscriptionInfo.fromJson(quota),
    );
    final profiles = ref.read(profilesProvider.notifier);
    profiles.put(saved);
    switch (_updatePlan('apply', {
      'id': saved.id,
      'active': ref.read(currentProfileIdProvider),
      'apply': apply,
    })) {
      case 'reload':
        ref.read(setupActionProvider.notifier).applyProfileDebounce(silence: true);
      case 'references':
        await ref.read(clashProvidersActionProvider.notifier)
            .applyIfReferenced(ProviderKind.proxy, {profiles.labeled(saved).realLabel}, force: true);
    }
  }

  Future<void> activateProfile(int id) async {
    if (system.isWeb) {
      await panelCoreClient.activateProfile(id);
    } else if (_updatePlan('activate', {
      'id': id,
      'active': ref.read(currentProfileIdProvider),
      'exists': ref.read(profilesProvider).getProfile(id) != null,
    }) == true) {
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

  Future<void> deleteProfile(int id, {bool Function()? authorized}) async {
    await _fileWrites.run(() async {
      if (authorized != null) {
        final profile = ref.read(profilesProvider).getProfile(id);
        if (profile == null || (await providerUsers(profile)).isNotEmpty || !authorized()) {
          throw StateError('Subscription unavailable');
        }
      }
      _step('delete', id);
      await ref.read(profilesProvider.notifier).del(id);
      await safeDeletePath(await appPath.getProfilePath(id.toString()));
    });
    await clearEffect(id);
    final plan = _updatePlan('remove', {
      'id': id,
      'active': ref.read(currentProfileIdProvider),
      'first': ref.read(profilesProvider).firstOrNull?.id,
    }) as Map<String, dynamic>;
    if (plan['change'] == true) {
      ref.read(currentProfileIdProvider.notifier).value = plan['next'] as int?;
    }
    if (plan['stop'] == true) {
      unawaited(ref.read(setupActionProvider.notifier).setRunning(false));
    }
  }

  Future<String> validateConfigWithData(String data) async {
    return _core.validateConfigWithData(data);
  }

  Future<void> autoUpdateProfiles() async {
    for (final id in ref.read(profilesProvider).map((profile) => profile.id)) {
      final profile = ref.read(profilesProvider).getProfile(id);
      if (profile == null) continue;
      if (!_refreshDue(
        enabled: profile.autoUpdate,
        remote: profile.type == ProfileType.url,
        updated: profile.lastUpdateDate,
        interval: profile.autoUpdateDuration,
      )) continue;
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

  Future<bool> panelSubscription(
    String method,
    Map<String, dynamic> data, {
    bool Function()? authorized,
  }) async {
    await ref.read(profilesProvider.notifier).pendingWrites;
    final draft = await database.draftSubscription(method, data);
    Future<void> commit(Profile next, String? staged) => _fileWrites.run(() async {
      final reload = await database.saveSubscription(
        next, draft.previous, staged, authorized,
      );
      if (!ref.mounted) return;
      if (ref.read(currentProfileIdProvider) == null) {
        ref.read(currentProfileIdProvider.notifier).value = next.id;
      } else if (reload && ref.read(currentProfileIdProvider) == next.id) {
        ref.read(setupActionProvider.notifier).applyProfileDebounce(silence: true);
      }
    });
    if (draft.download) {
      await draft.profile.update(
        parseQuota: _core.parseSubscriptionQuota,
        validate: (path, key) => _core.validateProfile(path, key),
        commit: commit,
      );
    } else {
      await commit(draft.profile, null);
    }
    return true;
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
    bool Function()? authorized,
  }) async {
    final id = profile.id;
    if (ref.read(profilesProvider).getProfile(id) == null) return;
    final updates = system.isWeb ? null : (_updates ??= SubscriptionUpdates.create());
    final ticket = _step('begin', id, profile: profile) as int?;
    final operation = showLoading
        ? ref.read(updatingKeysProvider.notifier).start(profile.updatingKey)
        : null;
    Profile? current() {
      if (authorized?.call() == false || !ref.mounted || !identical(updates, _updates)) return null;
      final latest = ref.read(profilesProvider).getProfile(id);
      return _step('check', id, ticket: ticket, profile: latest) == true
          ? latest
          : null;
    }

    try {
      if (updates == null || ticket == null) {
        await panelCoreClient.updateSubscription(id);
        return;
      }
      if (authorized == null) ref.read(profilesProvider.notifier).put(profile);
      await profile.update(
        parseQuota: _core.parseSubscriptionQuota,
        validate: (path, key) async =>
            current() == null ? '' : _core.validateProfile(path, key),
        commit: (updated, stagedPath) => _fileWrites.run(() async {
          final path = await profile.path;
          if (current() == null) return;
          await updates.capture(ticket: ticket, path: path);
          if (current() == null) return;
          await writePathAtomically(path, (temp) async {
            await safeCopyPath(stagedPath, temp);
            if (current() == null) throw const _SupersededRefresh();
          });
          final stat = await _profileStat(path);
          final latest = current();
          if (latest == null) return;
          final data = _step('commit', id, ticket: ticket, profile: latest, extra: {
            'stat': stat,
            'label': updated.label,
            'updated': updated.lastUpdateDate!.microsecondsSinceEpoch,
            'quota': updated.subscriptionInfo,
          });
          if (data is Map<String, dynamic>) {
            await _saveRefresh(latest, data, apply: apply);
          }
        }),
      );
    } on _SupersededRefresh {
      return;
    } finally {
      if (identical(updates, _updates)) _step('end', id, ticket: ticket);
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
        Profile.normal(id: snowflake.id, label: platformFile.name),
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
      Profile.custom(id: snowflake.id, label: label);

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
      return await compute(readCustomProfileImport, (bytes: bytes, app: app));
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
        id: snowflake.id,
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
      await clashProviders.put(provider);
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
          ? _fromShareLinks(Profile.normal(id: snowflake.id, label: label), [
              link,
            ])
          : _withAgeSecretKey(
              Profile.normal(
                id: snowflake.id,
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

  Future<void> addProfilesFromLinks(List<String> links) async {
    _showProfiles();
    final batches = await decodeJSONTask<List>(await invokeApi(await encodeJSONTask({
      'op': 'links',
      'action': 'batches',
      'links': links,
      'schemes': shareLinkSchemes.toList(),
    })));
    if (!ref.mounted) return;
    await globalState.batchRun(
      [
        for (final batch in batches)
          (
            profile: Profile.normal(id: snowflake.id, url: batch['url'] as String),
            shareLinks: (batch['shares'] as List).cast<String>(),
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
    final proxies = await decodeJSONTask<List<dynamic>>(
      await invokeApi(await encodeJSONTask({
        'op': 'links',
        'action': 'import',
        'definitions': definitions,
        'reserved': taken.toList(),
      })),
    );
    final config = await encodeYamlTask({'proxies': proxies});
    return (proxies.first['name'] as String, proxies.length, utf8.encode(config));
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
