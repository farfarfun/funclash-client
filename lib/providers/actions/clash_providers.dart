part of '../action.dart';

@Riverpod(keepAlive: true)
class ClashProvidersAction extends _$ClashProvidersAction {
  @override
  void build() {}

  CoreController get _core => ref.read(coreHandlerProvider);

  Map<String, Object?>? _item(ClashProvider? provider) => provider == null
      ? null
      : {
          'file': provider.fileName,
          'remote': provider.isRemote,
          'label': provider.label,
          'behavior': provider.behavior.name,
          'format': provider.format.name,
        };

  Object? _plan(String action, Map<String, Object?> data) => jsonDecode(
    profileDecision(request: jsonEncode({'op': 'resource', 'action': action, ...data})),
  );

  Future<({ClashProvider? next, bool changed, bool evict})> _merge(
    ClashProvider compiled, {
    required ClashProvider? before,
    ClashProvider? previous,
  }) async {
    final latest = before == null ? null : await _stored(compiled.id);
    final plan = _plan('merge', {
      'item': _item(compiled),
      'before': _item(before),
      'previous': _item(previous),
      'latest': _item(latest),
    }) as Map<String, dynamic>;
    if (plan['stale'] == true) {
      if (plan['discard'] == true) await _clearCache(compiled);
      return (next: null, changed: false, evict: false);
    }
    final next = (latest ?? compiled).copyWith(
      label: plan['label'] as String,
      url: compiled.url,
      behavior: compiled.behavior,
      format: compiled.format,
    );
    return (next: next, changed: plan['changed'] as bool, evict: plan['evict'] as bool);
  }

  Future<ClashProvider> putProvider(
    ClashProvider provider, {
    ClashProvider? previous,
    List<int>? content,
    bool refresh = false,
  }) async {
    final before = await _stored(provider.id);
    final load = _plan('load', {
      'item': _item(provider),
      'previous': _item(previous),
      'refresh': refresh,
      'content': content != null,
    });
    final compiled = switch (load) {
      'compile' => await _compileContent(provider, content!),
      'download' => await _compile(provider, download: true),
      'reuse' => provider,
      _ => throw StateError('Unexpected rule provider operation'),
    };
    final (:next, :evict, changed: _) = await _merge(
      compiled,
      before: before,
      previous: previous,
    );
    if (next == null) return await _stored(provider.id) ?? compiled;
    ref.read(clashProvidersProvider.notifier).put(next);
    if (evict) unawaited(_clearCache(previous!));
    unawaited(
      applyIfReferenced(ProviderKind.rule, {
        next.label,
        ?previous?.label,
      }, force: load != 'reuse'),
    );
    return next;
  }

  /// Downloads outlast edits, so a result lands on the set as it is by then.
  Future<ClashProvider?> _stored(int id) async {
    final rows =
        ref.read(clashProvidersProvider).value ??
        await database.clashProvidersDao.query().get();
    return rows.where((item) => item.id == id).firstOrNull;
  }

  Future<ClashProvider> _compile(
    ClashProvider provider, {
    bool download = false,
  }) async {
    // Made here, or a Core running as root would create it as its own.
    await ensurePathDir(dirname(await provider.path));
    final info = await _core.compileRuleSet(
      provider.fileName,
      url: download ? provider.url : '',
    );
    final next = provider.withInfo(info);
    if (!next.isCompiled) {
      await safeDeletePath(await next.compiledPath);
    }
    return next;
  }

  Future<ClashProvider> _compileContent(
    ClashProvider provider,
    List<int> content,
  ) async {
    final stagedName = '${provider.fileName}.new';
    final staged = await appPath.getProviderCachePath(stagedName);
    try {
      await safeWritePathAsBytes(staged, content);
      final next = provider.withInfo(await _core.compileRuleSet(stagedName));
      if (next.isCompiled) {
        await renamePath('$staged.mrs', await next.compiledPath);
      } else {
        await safeDeletePath(await next.compiledPath);
      }
      await renamePath(staged, await next.path);
      return next;
    } finally {
      await safeDeletePath(staged);
      await safeDeletePath('$staged.mrs');
    }
  }

  /// A subscription's set can share the name, so match by path.
  Future<ClashProvider?> remoteProviderOf(ExternalProvider external) async {
    final source = {
      'type': external.type,
      'vehicle': external.vehicleType,
      'path': external.path,
    };
    if (_plan('external', source) != 'lookup') return null;
    final rows = await database.clashProvidersDao.query().get();
    final index = _plan('external', {
      ...source,
      'entries': [
        for (final row in rows)
          {'remote': row.isRemote, 'path': await row.corePath},
      ],
    });
    return index is int ? rows[index] : null;
  }

  /// Returns false when the set changed shape, which only a reapply loads.
  Future<bool> syncRemote(ClashProvider provider) async {
    final compiled = await _compile(provider, download: true);
    final (:next, :changed, evict: _) = await _merge(compiled, before: provider);
    if (next == null) return false;
    if (!changed) return true;
    await database.clashProviders.put(next.toCompanion());
    unawaited(applyIfReferenced(ProviderKind.rule, {next.label}, force: true));
    return false;
  }

  /// Backups leave remote sets out and older sets have no mrs yet.
  Future<ClashProvider> prepare(ClashProvider provider) async {
    final plan = _plan('prepare', {
      'item': _item(provider),
      'ready': await pathExists(await provider.corePath),
      'cached': await pathExists(await provider.path),
    });
    if (plan == 'reuse') return provider;
    try {
      final before = await _stored(provider.id);
      if (before != null && before.fileName != provider.fileName) return before;
      final compiled = await _compile(provider, download: plan == 'download');
      final (:next, :changed, evict: _) = await _merge(compiled, before: before);
      if (next == null) return await _stored(provider.id) ?? provider;
      if (changed && before != null) {
        await database.clashProviders.put(next.toCompanion());
      }
      return next;
    } catch (e) {
      commonPrint.log(
        'prepare rule set ${provider.label}: $e',
        logLevel: LogLevel.warning,
      );
      return provider;
    }
  }

  void delProvider(ClashProvider provider) {
    ref.read(clashProvidersProvider.notifier).del(provider.id);
    unawaited(_clearCache(provider));
  }

  Future<List<Profile>> profilesUsing(ClashProvider provider) {
    return profilesReferencing(ProviderKind.rule, provider.label);
  }

  Future<List<Profile>> profilesReferencing(
    ProviderKind kind,
    String name,
  ) async {
    final ids = switch (kind) {
      ProviderKind.proxy => await database.proxyGroupsDao.profileIdsUsing(name),
      ProviderKind.rule => await database.rulesDao.profileIdsUsingRuleProvider(
        name,
      ),
    };
    return [
      for (final profile in ref.read(profilesProvider))
        if (ids.contains(profile.id) ||
            kind == ProviderKind.rule &&
                profile.type == ProfileType.custom &&
                profile.overrides.ruleSets.contains(name))
          profile,
    ];
  }

  Future<void> _clearCache(ClashProvider provider) async {
    await safeDeletePath(await provider.path);
    await safeDeletePath(await provider.compiledPath);
  }

  Future<void> applyIfReferenced(
    ProviderKind kind,
    Set<String> labels, {
    bool force = false,
  }) => _applyIf(kind, labels, force: force);

  Future<void> applyIfProxiesNamed(Set<String> names) =>
      _applyIf(null, names, force: false);

  Future<void> _applyIf(
    ProviderKind? kind,
    Set<String> labels, {
    required bool force,
  }) async {
    final profile = ref.read(currentProfileProvider);
    if (profile == null || profile.type != ProfileType.custom) return;
    final id = profile.id;
    final used = switch (kind) {
      ProviderKind.proxy => providerNames(
        await database.proxyGroupsDao.query(id).get(), const [], null,
      ).proxy,
      ProviderKind.rule => providerNames(
        const [], await database.rulesDao.queryProfileRules(id).get(),
        profile.overrides,
      ).rule,
      null => [
        for (final group in await database.proxyGroupsDao.query(id).get())
          ...?group.proxies,
      ],
    };
    if (!ref.mounted) return;
    final plan = _plan('apply', {
      'profile': id,
      'active': ref.read(currentProfileProvider)?.id,
      'custom': ref.read(currentProfileProvider)?.type == ProfileType.custom,
      'labels': labels.toList(),
      'used': used,
      'force': force,
    });
    if (plan == 'skip') return;
    ref.read(setupActionProvider.notifier).applyProfileDebounce(
      silence: true,
      force: plan == 'force',
    );
  }
}
