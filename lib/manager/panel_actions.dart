part of 'app_manager.dart';

Map<String, Object?> panelServiceSnapshot(ProviderReader read, {String? version}) => {
  if (version != null) 'serviceVersion': version,
  'supportsTunRetry': !desktopStartup.headless,
  'webDav': read(backupActionProvider.notifier).subscriptionSync,
  'supportsLiveSearch': true,
  'tunEnabled': read(isStartProvider) && !read(suspendProvider) && read(effectiveTunProvider),
  'tunAuthorization': read(authorizedTunEnableProvider).name,
  'supportsActivityPages': true,
  'supportsAddedRules': true,
  'supportsSubscriptionRevision': true,
  'supportsDnsOverrides': true,
  'mode': read(patchClashConfigProvider).mode.name,
  'active': read(currentProfileIdProvider)?.toString(),
  'startedAt': read(setupActionProvider.notifier).startTime?.millisecondsSinceEpoch,
  'profiles': [
    for (final p in read(profilesProvider))
      {
        'id': p.id.toString(),
        'label': p.realLabel,
        'kind': p.type.name,
        'updated': p.lastUpdateDate?.millisecondsSinceEpoch,
        'quota': p.subscriptionInfo?.toJson(),
        'picks': p.selectedMap,
        'canRollback': read(profilesActionProvider.notifier).canRollback(p),
        'settings': {
          'autoUpdate': p.realAutoUpdate,
          'intervalMinutes': p.autoUpdateDuration.inMinutes,
          if (p.airportUrl != p.url) 'airportUrl': p.airportUrl,
        },
      },
  ],
};

Profile _panelProfile(ProviderReader read, String id, {bool remote = false}) {
  final profile = read(profilesProvider).getProfile(int.tryParse(id));
  if (profile == null || profile.id.toString() != id ||
      (remote && profile.type != ProfileType.url)) {
    throw ArgumentError('Subscription unavailable');
  }
  return profile;
}

Future<bool> _changeMode(
  ProviderReader read, String mode, bool Function()? authorized,
) async {
  final desired = Mode.values.byName(mode);
  final current = read(configProvider);
  final config = current.copyWith.patchClashConfig(mode: desired);
  await database.saveSettings(config, authorized: () =>
      authorized?.call() != false && read(configProvider) == current);
  read(setupActionProvider.notifier).changeMode(desired);
  return true;
}

Future<bool> _editPolicy(
  ProviderReader read, String method, Object? data, bool Function()? authorized,
) async {
  final profiles = read(profilesProvider.notifier);
  await profiles.pendingWrites;
  final reload = await database.editSubscriptionPolicy(method, data, authorized);
  await profiles.reload();
  if (reload) read(setupActionProvider.notifier).applyProfileDebounce(silence: true);
  return true;
}

Future<Map<String, int?>> _delays(
  ProviderReader read, String id, List<String> names,
) async {
  final core = read(coreHandlerProvider);
  final url = read(appSettingProvider).testUrl;
  final result = await Future.wait(names.map((name) => core.getDelay(url, name)));
  if (read(currentProfileIdProvider)?.toString() != id) return {};
  return {
    for (final (i, delay) in result.indexed) names[i]: delay?.value,
  };
}

Future<Object?> handlePanelHostAction(
  ProviderReader read,
  String method,
  Object? arguments, {
  bool Function()? authorized,
}) async {
  if (authorized?.call() == false) throw StateError('Session revoked');
  if (switch ((method, arguments)) {
    ('panel.setWebDav', null || Map()) ||
    ('panel.setWebDavAuto', bool()) ||
    ('panel.backupSubscriptions' || 'panel.restoreSubscriptions', null) => true,
    _ => false,
  }) {
    try {
      return await read(backupActionProvider.notifier).syncSubscriptions(
        method, arguments, authorized ?? () => true,
      );
    } finally {
      if (authorized?.call() != false && panelCoreBridge?.connected == true) {
        panelCoreBridge!.pushService(panelServiceSnapshot(read, version: globalState.packageInfo.version));
      }
    }
  }
  return switch ((method, arguments)) {
    ('panel.retryTunAuthorization', null)
        when !desktopStartup.headless && read(isStartProvider) &&
            read(authorizedTunEnableProvider) == TunAuthorizationState.denied &&
            read(patchClashConfigProvider).tun.enable =>
      await read(setupActionProvider.notifier).retryTunAuthorization().then(
        (_) => read(authorizedTunEnableProvider) == TunAuthorizationState.authorized,
      ),
    ('panel.setMode', final String value)
        when panelDecision('mode', {'mode': value}) != null =>
      await _changeMode(read, value, authorized),
    ('panel.getDnsOverrides' || 'panel.getAddedRules', final String id) =>
      await database.readSubscriptionPolicy(method, id),
    ('panel.setDnsOverrides' || 'panel.setAddedRules', final Map data) =>
      await _editPolicy(read, method, data, authorized),
    ('panel.activity', final Object view) when view is String || view is Map =>
      await read(coreHandlerProvider).panelActivity(view),
    ('panel.delays', {'profileId': final String id, 'nodes': final List names})
        when id == read(currentProfileProvider)?.id.toString() &&
            names.isNotEmpty && names.length <= 6 && names.every(
              (name) => name is String && name.isNotEmpty && name.length <= 1024,
            ) =>
      await _delays(read, id, names.cast<String>()),
    ('panel.getSubscriptionRevision', final String id) =>
      (await database.draftFile(_panelProfile(read, id, remote: true).id)).revision,
    ('panel.importSubscription' || 'panel.editSubscription', final Map data) =>
      await read(profilesActionProvider.notifier).panelSubscription(
        method, data.cast<String, dynamic>(), authorized: authorized,
      ),
    ('panel.updateSubscription', final String id) =>
      await read(profilesActionProvider.notifier).updateProfile(
        _panelProfile(read, id, remote: true), authorized: authorized,
      ),
    ('panel.rollbackSubscription', {
      'profileId': final String id, 'updated': final int updated,
    }) when _panelProfile(read, id).lastUpdateDate?.millisecondsSinceEpoch == updated =>
      await read(profilesActionProvider.notifier).rollback(_panelProfile(read, id), authorized: authorized).then((_) => true),
    ('panel.deleteSubscription', final String id) =>
      await read(profilesActionProvider.notifier).deleteProfile(
        _panelProfile(read, id).id, authorized: authorized,
      ).then((_) => true),
    ('panel.activateProfile', final String id)
        when acceptsPanelTarget(
          method: method,
          id: id,
          profiles: [for (final p in read(profilesProvider)) p.id.toString()],
        ) =>
      read(
        profilesActionProvider.notifier,
      ).activateProfile(int.parse(id), authorized: authorized).then((_) => null),
    (
      'panel.selectProxy',
      {
        'profileId': final String id,
        'group': final String group,
        'proxy': final String proxy,
      },
    )
        when acceptsPanelTarget(
          method: method,
          id: id,
          active: read(currentProfileProvider)?.id.toString(),
          profiles: const [],
        ) =>
      await read(
        proxiesActionProvider.notifier,
      ).changeProxy(groupName: group, proxyName: proxy),
    ('panel.getStartTime', null) => read(
      setupActionProvider.notifier,
    ).startTime?.millisecondsSinceEpoch,
    ('panel.setRunning', final bool running) => await read(
      setupActionProvider.notifier,
    ).setRunning(running),
    ('panel.applyProfile', null) => await read(
      setupActionProvider.notifier,
    ).applyProfile(force: true),
    ('panel.restartCore', null) => await read(
      coreActionProvider.notifier,
    ).restartCore(),
    _ => throw ArgumentError('invalid panel action: $method'),
  };
}
