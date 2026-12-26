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

@Riverpod(keepAlive: true)
class ProfilesAction extends _$ProfilesAction {
  CoreController get _core => ref.read(coreHandlerProvider);
  final _fileWrites = SerialTaskScheduler();
  final _rollback = <int, Profile>{};
  final _summaries = <int, (DateTime?, Map<String, dynamic>)>{};
  int _generation = 0;

  Map<String, dynamic>? changesFor(Profile profile) {
    final last = _summaries[profile.id];
    return last != null && last.$1 == profile.lastUpdateDate ? last.$2 : null;
  }

  Future<Map<String, dynamic>?> compareProfile(Profile profile, String candidate) async {
    final String? original;
    try {
      original = await readTextFileTask(await profile.path);
    } on FormatException {
      return null;
    }
    if (original == null) return null;
    return jsonDecode(await invokeApi(await encodeJSONTask({
      'op': 'compare',
      'before': original,
      'after': candidate,
      'picks': profile.selectedMap,
    }))) as Map<String, dynamic>?;
  }

  Future<String> _validate(Profile profile, String path, String key) async {
    final error = await _core.validateProfile(path, key, profile.extendType == ExtendType.script);
    if (error.isNotEmpty || !ref.mounted) return error;
    if (ref.read(profilesProvider).getProfile(profile.id) != null) {
      await ref.read(setupActionProvider.notifier).validateCandidate(profile, path);
    }
    return '';
  }

  Future<bool> saveDraft(Profile original, Profile draft, Uint8List? bytes, {String? fileRevision}) =>
      _fileWrites.run(() async {
        final profiles = ref.read(profilesProvider.notifier);
        await profiles.pendingWrites;
        final previous = await database.editBase(original);
        final latest = ref.read(profilesProvider).getProfile(original.id);
        if (previous == null || latest == null) return false;
        final next = profiles.labeled(latest.copyWith(
          label: draft.label,
          url: draft.url,
          ageSecretKey: draft.ageSecretKey,
          airportUrl: draft.airportUrl,
          autoUpdate: draft.autoUpdate,
          autoUpdateDuration: draft.autoUpdateDuration,
        ));
        Future<void> commit(Profile updated, String? path) async {
          await database.saveSubscription(
            updated, previous, path,
            () => ref.mounted && ref.read(profilesProvider).getProfile(original.id) == latest,
            fileRevision: fileRevision,
          );
        }
        if (bytes == null && (next.url != original.url || next.ageSecretKey != original.ageSecretKey)) {
          await next.update(
            parseQuota: _core.parseSubscriptionQuota,
            validate: (path, key) => _validate(next, path, key),
            commit: commit,
          );
        } else if (bytes == null) {
          await commit(next, null);
        } else {
          await next.saveFile(
            bytes,
            validate: (path, key) => _validate(next, path, key),
            commit: commit,
          );
        }
        final changed = bytes != null || next.url != original.url ||
            next.ageSecretKey != original.ageSecretKey;
        if (changed) {
          _rollback.remove(original.id);
          _summaries.remove(original.id);
        }
        await profiles.reload();
        if (changed && ref.mounted) await _applyReferences(next);
        return true;
      }).onError<DraftConflict>((_, _) => false);

  @override
  void build() {
    ref.onDispose(clearRollbackHistory);
  }

  void clearRollbackHistory() {
    _generation++;
    _rollback.clear();
    _summaries.clear();
  }

  bool canRollback(Profile profile) {
    final saved = _rollback[profile.id];
    return saved != null && saved.url == profile.url &&
        saved.ageSecretKey == profile.ageSecretKey &&
        saved.lastUpdateDate == profile.lastUpdateDate;
  }

  Future<void> rollback(Profile profile, {bool Function()? authorized}) =>
      _fileWrites.run(() async {
    if (!canRollback(profile)) throw StateError('History unavailable');
    final generation = _generation;
    final temp = await appPath.tempFilePath;
    try {
      try {
        await database.stageRollback(profile, temp);
      } on Exception {
        throw StateError('Subscription changed');
      }
      final error = await _validate(profile, temp, profile.ageSecretKey);
      if (error.isNotEmpty) throw Exception(error);
      await _commitRefresh(profile, temp, null, true, () =>
          generation == _generation && authorized?.call() != false);
    } finally {
      await safeDeletePath(temp);
    }
  });

  Future<bool> _commitRefresh(
    Profile profile,
    String staged,
    int? ticket,
    bool apply,
    bool Function() authorized, [
    Map<String, dynamic>? summary,
    String? etag,
  ]) async {
    if (!ref.mounted || !authorized()) return false;
    final result = await ref.read(profilesProvider.notifier).refresh(
      () async {
        final saved = await database.commitRefresh(
          profile, staged, ticket: ticket, apply: apply, etag: etag,
          active: ref.read(currentProfileIdProvider),
          authorized: () => ref.mounted && authorized(),
        );
        if (ref.mounted && saved != null) {
          _rollback.removeWhere((id, _) => !saved.history.contains(id));
          if (saved.history.contains(profile.id)) _rollback[profile.id] = saved.profile;
        }
        return saved;
      },
    );
    if (result == null || !ref.mounted) return false;
    _summaries.remove(profile.id);
    if (summary != null) {
      if (_summaries.length >= 64) _summaries.remove(_summaries.keys.first);
      _summaries[profile.id] = (result.profile.lastUpdateDate, summary);
    }
    if (summary?['identical'] == true) return true;
    switch (result.apply) {
      case 'reload':
        ref.read(setupActionProvider.notifier).applyProfileDebounce(silence: true);
      case 'references':
        await _applyReferences(result.profile);
    }
    return true;
  }

  Future<void> _applyReferences(Profile profile) =>
      ref.read(clashProvidersActionProvider.notifier)
          .applyIfReferenced(ProviderKind.proxy, {profile.realLabel}, force: true);

  Future<void> activateProfile(int id, {bool Function()? authorized}) async {
    if (system.isWeb) return panelCoreClient.activateProfile(id);
    await _fileWrites.run(() => _transition(id, remove: false, authorized: authorized));
  }

  Future<void> deleteProfile(int id, {bool Function()? authorized}) async {
    await _fileWrites.run(() => _transition(id, remove: true, authorized: authorized));
    await clearEffect(id);
  }

  Future<void> _transition(
    int id, {required bool remove, bool Function()? authorized}
  ) async {
    final result = await ref.read(profilesProvider.notifier).transition(
      id, ref.read(currentProfileIdProvider), remove: remove, authorized: authorized,
    );
    if (!ref.mounted) return;
    if (remove) _rollback.remove(id);
    ref.read(currentProfileIdProvider.notifier).value = result.active;
    if (result.stop) {
      unawaited(ref.read(setupActionProvider.notifier).setRunning(false));
    }
  }

  Future<String> validateConfigWithData(Profile profile, String data) async {
    final path = await appPath.tempFilePath;
    try {
      await safeWritePathAsString(path, data);
      final error = await _core.validateConfig(path, syntaxOnly: profile.extendType == ExtendType.script);
      if (error.isEmpty) {
        await ref.read(setupActionProvider.notifier).validateCandidate(profile, path);
      }
      return error;
    } finally {
      await safeDeletePath(path);
    }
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

  Future<void> putProfile(Profile profile) async {
    ref.read(profilesProvider.notifier).put(profile);
    if (ref.read(currentProfileIdProvider) != null) return;
    await _fileWrites.run(() async {
      if (ref.mounted && ref.read(currentProfileIdProvider) == null) {
        await _transition(profile.id, remove: false);
      }
    });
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
        fileRevision: draft.fileRevision,
      );
      if (!ref.mounted) return;
      if (staged != null) {
        _rollback.remove(next.id);
        _summaries.remove(next.id);
      }
      await ref.read(profilesProvider.notifier).reload();
      if (!ref.mounted) return;
      if (ref.read(currentProfileIdProvider) == null) {
        await _transition(next.id, remove: false, authorized: authorized);
      } else if (reload && ref.read(currentProfileIdProvider) == next.id) {
        ref.read(setupActionProvider.notifier).applyProfileDebounce(silence: true);
      } else if (staged != null) {
        await _applyReferences(next);
      }
    });
    if (draft.download) {
      await draft.profile.update(
        parseQuota: _core.parseSubscriptionQuota,
        validate: (path, key) => _validate(draft.profile, path, key),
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

  Future<bool> updateProfile(
    Profile profile, {
    bool showLoading = false,
    bool apply = true,
    Future<bool> Function(Map<String, dynamic> summary)? confirmChanges,
    bool Function()? authorized,
  }) async {
    final id = profile.id;
    final latest = ref.read(profilesProvider).getProfile(id);
    if (latest == null) return false;
    if (latest.url != profile.url || latest.ageSecretKey != profile.ageSecretKey ||
        latest.lastUpdateDate != profile.lastUpdateDate) {
      throw StateError('Subscription changed');
    }
    profile = latest;
    final generation = _generation;
    bool current() => ref.mounted && generation == _generation &&
        authorized?.call() != false;
    final operation = showLoading
        ? ref.read(updatingKeysProvider.notifier).start(profile.updatingKey)
        : null;
    int? pending;
    try {
      if (system.isWeb) {
        await panelCoreClient.updateSubscription(id);
        return true;
      }
      final profiles = ref.read(profilesProvider.notifier);
      if (profile.url.webUri == null) throw const FormatException('Invalid subscription URL');
      await profiles.pendingWrites;
      if (!current() || ref.read(profilesProvider).getProfile(id) != profile) return false;
      final cache = await database.beginRefresh(profile);
      final ticket = cache.ticket;
      pending = ticket;
      String? validator;
      if (!current()) return false;
      var committed = false;
      await profile.update(
        etag: cache.etag,
        onValidator: (tag) => validator = tag,
        parseQuota: _core.parseSubscriptionQuota,
        validate: (path, key) async =>
            current() ? _validate(profile, path, key) : '',
        commit: (updated, stagedPath) async {
          if (!current()) return;
          if (stagedPath.isEmpty) {
            committed = await _fileWrites.run(
              () => _commitRefresh(updated, stagedPath, ticket, false, current, null, cache.etag),
            );
            return;
          }
          final candidate = await readTextFileTask(stagedPath);
          final summary = candidate == null ? null : await compareProfile(profile, candidate);
          if (!current()) return;
          if (confirmChanges != null && summary != null &&
              summary['identical'] != true && !await confirmChanges(summary)) {
            return;
          }
          committed = await _fileWrites.run(
            () => _commitRefresh(updated, stagedPath, ticket, apply, current, summary, validator),
          );
        },
      );
      return committed;
    } finally {
      if (pending != null) await database.endRefresh(id, pending);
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
      await putProfile(profile);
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

  Future<int> readCustomImport(int profileId, Uint8List bytes) async {
    await ref.read(profilesProvider.notifier).pendingWrites;
    final result = await database.previewCustom(
      profileId, bytes, customImportCapabilities(),
    );
    if (result?['token'] case final int token) return token;
    final messages = currentAppLocalizations;
    if (result?['invalidRule'] case final String line) {
      throw MessageException(messages.failedItem(line, messages.ruleTextInvalid));
    }
    if (result?['invalidGroup'] case final String group) {
      throw MessageException(messages.failedItem(group, messages.importConfigInvalid));
    }
    throw MessageException(messages.importConfigInvalid);
  }

  Future<void> importCustomProfile(int profileId, int token) async {
    final jobs = await database.importCustom(profileId, token);
    if (!ref.mounted) return;
    await ref.read(profilesProvider.notifier).reload();
    await globalState.batchRun(
      jobs,
      (job) async {
        if (!ref.mounted) return;
        if (job.kind == 'subscription') {
          final profile = ref.read(profilesProvider).getProfile(job.id);
          if (profile != null) await updateProfile(profile, showLoading: true);
          return;
        }
        final provider = await database.clashProvidersDao.get(job.id);
        if (provider == null || !ref.mounted) return;
        if (job.kind == 'downloadRule') {
          await ref.read(resourcesActionProvider.notifier).updateRuleProvider(provider);
        } else if (job.kind == 'compileRule') {
          await ref.read(clashProvidersActionProvider.notifier).putProvider(
            provider, previous: provider, content: await readPathAsBytes(await provider.path),
          );
        }
      },
      label: (job) => job.label,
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
      await putProfile(profile);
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
