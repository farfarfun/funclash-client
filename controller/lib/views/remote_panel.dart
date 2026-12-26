import 'dart:async';

import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/remote/panel_address.dart';
import 'package:funclash_controller/remote/panel_core_client.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/remote/endpoint.dart';
import 'package:funclash_controller/views/sharing.dart';
import 'package:funclash_controller/remote/panel_service.dart';
import 'package:funclash_controller/remote/panel_version.dart';
import 'package:funclash_controller/views/backup_and_restore.dart'
    show WebDAVFormDialog, BackupCredentials;
import 'package:funclash_controller/widgets/traffic_statistics.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

part 'remote_controls.dart';

class RemotePanelView extends StatefulWidget {
  const RemotePanelView({super.key, this.backups = false});

  final bool backups;

  @override
  State<RemotePanelView> createState() => _RemotePanelViewState();
}

class _RemotePanelViewState extends State<RemotePanelView> {
  final _selected = <String>{};
  final _pending = <String>{};
  final _results = <Device, String>{};
  String? _current;
  bool _connecting = false;

  @override
  void initState() {
    super.initState();
    _current = devices.active?.endpoint.name;
    devices.addListener(_refresh);
  }

  void _refresh() {
    setState(() {
      _results.removeWhere((device, _) =>
          !device.online || devices[device.endpoint.name] != device);
      _selected.removeWhere((key) => devices[key]?.online != true);
      if (devices[_current] == null) {
        _current = devices.all.firstOrNull?.endpoint.name;
      }
    });
  }

  @override
  void dispose() {
    devices.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _connect() async {
    final l = context.appLocalizations;
    final input = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: l.remotePanel,
        value: '',
        labelText: l.link,
        hintText: 'https://nas.example/#token=…',
        obscureText: true,
        validator: (value) =>
            serviceAddress(value ?? '') == null ? l.urlTip(l.link) : null,
      ),
    );
    if (input == null || !mounted) return;
    final endpoint = Endpoint.parse(input);
    if (endpoint == null) return;
    setState(() => _connecting = true);
    try {
      final device = await devices.add(
        endpoint,
        focus: devices.active?.online != true,
      );
      if (!mounted) return;
      if (devices[endpoint.name] != device) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_status(device))),
        );
        return;
      }
      setState(() => _current = device.endpoint.name);
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _importSelected() async {
    final l = context.appLocalizations;
    final targets = _selected.toList();
    final batch = DeviceBatch(devices, targets);
    final source = await dialogs.showNamedUrlInput(
      title: l.importFromLink,
      urlValidator: (url) =>
          url?.isSubscriptionUrl == true ? null : l.urlTip(l.link),
    );
    if (!mounted || source == null) return;
    await _confirm(targets, l.importFromLink, (client) async {
      await client.importSubscription(source.url, source.label);
      return l.hostDone;
    }, batch: batch);
  }

  Future<void> _run(
    String address,
    Future<void> Function(PanelCoreClient client) action, {
    String? error,
  }) async {
    final device = devices[address];
    if (device == null || !device.online || !_pending.add(address)) return;
    final client = device.client;
    final valid = client.sessionGuard();
    setState(() => _results.remove(device));
    try {
      await action(client);
    } catch (_) {
      if (mounted && valid() && devices[address]?.client == client) {
        _results[device] = error ?? context.appLocalizations.error;
      }
    } finally {
      if (mounted) setState(() => _pending.remove(address));
    }
  }

  Future<void> _confirm(
    List<String> targets,
    String title,
    Future<String?> Function(PanelCoreClient) action, {
    String? tip,
    String? error,
    DeviceBatch? batch,
  }) async {
    final l = context.appLocalizations;
    final commands = batch ?? DeviceBatch(devices, targets);
    var retry = false;
    while (mounted && commands.remaining.isNotEmpty) {
      if (await dialogs.showMessage(
            title: retry ? l.hostRetryFailed : title,
            confirmText: retry ? l.retry : null,
            message: TextSpan(
              text: [if (retry) title, ?tip, ...commands.remaining].join('\n'),
            ),
          ) != true || !mounted) {
        return;
      }
      setState(() {
        for (final address in commands.remaining) {
          _results.remove(devices[address]);
        }
      });
      await commands.run(
        action,
        pending: _pending,
        done: l.hostDone,
        skipped: l.hostSkipped,
        error: error ?? l.error,
        report: (address, result) {
          final device = devices[address];
          if (mounted && device != null && device.online && result != l.hostSkipped) {
            setState(() => _results[device] = result);
          }
        },
      );
      if (!mounted) return;
      setState(() => _selected.removeAll(targets));
      retry = true;
    }
  }

  Future<void> _batch(bool running) {
    final l = context.appLocalizations;
    return _confirm(_selected.toList(), running ? l.start : l.stop, (
      client,
    ) async {
      await client.setRunning(running);
      return l.hostDone;
    });
  }

  Future<void> _configure(List<String> targets) async {
    final l = context.appLocalizations;
    if (targets.any(
      (address) => !allowsWebDavCredentials(Uri.parse(address)),
    )) {
      dialogs.showNotifier(
        '${l.webDAVConfiguration} · HTTPS',
        level: MessageLevel.error,
      );
      return;
    }
    final batch = DeviceBatch(devices, targets);
    final dav = await dialogs.showCommonDialog<BackupCredentials>(
      child: const WebDAVFormDialog.remote(),
    );
    if (dav == null || !mounted) return;
    await _confirm(
      targets,
      l.webDAVConfiguration,
      (client) async {
        await client.setWebDav(dav.dav, dav.passphrase);
        return '${l.webDavSubscriptions} · ${l.enabled}';
      },
      batch: batch,
      tip: l.webDavSaveTip,
      error: l.webDavFailed,
    );
  }

  Future<void> _pull(List<String> targets) {
    final l = context.appLocalizations;
    return _confirm(
      targets,
      l.webDavPull,
      (client) async {
        final added = await client.restoreSubscriptions();
        return '${l.webDavAdded} · $added';
      },
      tip: l.webDavPullTip,
      error: l.webDavFailed,
    );
  }

  Widget _webDav(String address, PanelWebDav dav, bool hasProfiles) {
    final l = context.appLocalizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListItem(
          title: Text(l.webDavSubscriptions),
          subtitle: Text(
            [
              if (dav.failed) l.webDavFailed,
              if (dav.lastSync case final time?)
                '${l.webDavLastSync} · ${time.showFull}'
              else if (!dav.failed)
                dav.configured ? l.enabled : l.pleaseBindWebDAV,
            ].join('\n'),
          ),
          trailing: TextButton(
            onPressed: () => _configure([address]),
            child: Text(l.settings),
          ),
        ),
        if (dav.configured) ...[
          ListItem.toggle(
            title: Text(l.webDavAutoPull),
            value: dav.auto,
            onChanged: (value) => _run(
              address,
              (client) => client.setWebDavAuto(value),
              error: l.webDavFailed,
            ),
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: () => _pull([address]),
                child: Text(l.webDavPull),
              ),
              TextButton(
                onPressed: !hasProfiles
                    ? null
                    : () => _confirm(
                        [address],
                        l.webDavUpload,
                        (client) async {
                          final count = await client.backupSubscriptions();
                          return '${l.backupSuccess} · $count';
                        },
                        tip: l.webDavUploadTip,
                        error: l.webDavFailed,
                      ),
                child: Text(l.webDavUpload),
              ),
              TextButton(
                onPressed: () =>
                    _confirm([address], l.webDavForget, (client) async {
                      await client.setWebDav(null);
                      return null;
                    }, error: l.webDavFailed),
                child: Text(l.webDavForget),
              ),
            ],
          ),
        ],
      ],
    );
  }

  String _status(Device device) {
    final l = context.appLocalizations;
    if (device.connecting) return l.hostConnecting;
    if (device.fingerprintChanged) return l.hostPinChanged;
    if (device.incompatible) return l.hostIncompatible;
    if (device.rejected) return l.hostDenied;
    if (device.timedOut) return l.hostTimedOut;
    if (!device.online) return l.disconnected;
    return device.client.service!.running ? l.sessionRunning : l.sessionStopped;
  }

  List<String> _health(Device device) {
    final l = context.appLocalizations;
    final service = device.online ? device.client.service : null;
    return [
      if (service != null) ...[
        if (service.tunAuthorization == 'denied')
          l.tunAuthorizationFailed
        else
          'VPN · ${switch (service.tunEnabled) {
            true => l.enabled, false => l.disabled, null => l.unknown,
          }}',
        if (service.webDav?.lastSync case final sync?)
          '${l.webDavLastSync} · ${sync.showFull}',
      ],
      if (device.lastSeen case final time?)
        '${device.online ? l.lastUpdated : l.hostLastSeen} · ${time.showFull}',
    ];
  }

  Widget _host(Device device) {
    final address = device.endpoint.name;
    final client = device.client;
    final l = context.appLocalizations;
    final service = device.online ? client.service : null;
    final blocked = device.rejected || device.fingerprintChanged;
    final colors = context.colorScheme;
    final title = device.local ? l.hostLocal : address;
    return ListItem(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      horizontalTitleGap: 4,
      leading: Checkbox(
        value: _selected.contains(address),
        semanticLabel: '${l.hostBatchSelect} · $title',
        onChanged: !client.isLinked || _pending.contains(address)
            ? null
            : (checked) => setState(
                () => checked == true
                    ? _selected.add(address)
                    : _selected.remove(address),
              ),
      ),
      title: Text(title, style: context.textTheme.titleSmall),
      subtitle: StreamBuilder(
        key: ObjectKey(device),
        stream: client.traffic,
        builder: (_, sample) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_current == address)
                TonalChip(
                  label: l.hostViewing,
                  color: colors.primaryContainer,
                  foregroundColor: colors.onPrimaryContainer,
                ),
              if (device == devices.active)
                TonalChip(
                  label: l.dashboard,
                  color: colors.secondaryContainer,
                  foregroundColor: colors.onSecondaryContainer,
                ),
              Text(_status(device)),
              if (service?.tunAuthorization == 'denied') Text(l.tunAuthorizationFailed),
              if (service?.webDav?.failed == true) Text(l.webDavFailed),
              if (_results[device] case final result?) Text(result),
              if (!device.online && device.lastSeen != null)
                Text('${l.hostLastSeen} · ${device.lastSeen!.showFull}'),
              if (!device.online && !device.connecting)
                Text(blocked ? l.hostAdd : l.retry),
              if (client.service?.running == true && sample.hasData)
                Text(sample.data!.rate.speedText),
            ],
          ),
        ),
      ),
      trailing: _pending.contains(address) || device.connecting
          ? const CircularProgressIndicator()
          : device.local
          ? null
          : IconButton(
              tooltip: l.hostUnpair,
              onPressed: () async {
                if (await dialogs.showMessage(
                          title: l.hostUnpair,
                          message: TextSpan(text: address),
                        ) ==
                        true &&
                    mounted) {
                  devices.forget(device);
                  _results.remove(device);
                }
              },
              icon: const GlyphIcon(AppGlyphs.close),
            ),
      onTap: () {
        setState(() => _current = address);
        if (blocked) {
          if (!_connecting) unawaited(_connect());
        } else if (!device.online) {
          unawaited(device.local ? devices.startLocal() : device.open());
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final address = _current;
    final device = devices[address];
    final client = device?.client;
    if (widget.backups) {
      final service = client?.service;
      final dav = service?.webDav;
      return CommonScaffold(
        title: l.backupAndRestore,
        isLoading: _pending.isNotEmpty,
        body: ListView(
          padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 36),
          children: [
            if (dav != null && address != null)
              generateSectionV3(
                title: address,
                items: [
                  AbsorbPointer(
                    absorbing: _pending.isNotEmpty,
                    child: _webDav(address, dav, service!.profiles.isNotEmpty),
                  ),
                  if (_results[device] case final result?)
                    ListItem(title: Text(result)),
                ],
              )
            else
              ListItem(title: Text(l.disconnected)),
          ],
        ),
      );
    }
    final selectedDav = _selected.map(
      (key) => devices[key]?.client.service?.webDav,
    );
    return CommonScaffold(
      title: l.hostDevices,
      isLoading: _connecting || devices.starting,
      actions: [
        IconButton(
          tooltip: l.add,
          onPressed: _connecting ? null : _connect,
          icon: const GlyphIcon(AppGlyphs.addCircle),
        ),
      ],
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 48),
            children: [
              if (devices.supportsLocal && !devices.all.any((d) => d.local))
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.cpu),
                  title: Text(l.hostLocal),
                  subtitle: devices.localError ? Text(l.hostLocalError) : null,
                  onTap: devices.starting ? null : devices.startLocal,
                ),
              if (devices.storageError)
                ListItem(
                  title: Text(l.hostStorageError),
                  trailing: TextButton(
                    onPressed: devices.syncStorage,
                    child: Text(l.retry),
                  ),
                ),
              if (devices.all.isEmpty)
                ListItem(
                  title: Text(l.hostAdd),
                  subtitle: const Text('https://nas.example/#token=…'),
                  leading: const GlyphIcon(AppGlyphs.devices),
                  onTap: _connecting ? null : _connect,
                ),
              if (devices.all.isNotEmpty)
                generateSectionV3(
                  title: '${l.connected} · ${devices.all.where((d) => d.online).length}/${devices.all.length}',
                  items: [for (final item in devices.all) _host(item)],
                ),
              if (device != null && device.online && _selected.isEmpty) ...[
                if (device.client.service case final PanelService service)
                  ListItem(
                    title: Text('${l.hostVersion} ${service.version ?? l.unknown} · '
                        '${l.protocol} v$panelProtocolVersion'),
                    subtitle: Text([
                      l.hostCapabilities,
                      if (service.supportsDelayDetails) l.delay,
                      if (service.supportsProviders) l.proxyProviders,
                      if (service.supportsDnsOverrides) 'DNS',
                      if (service.supportsAddedRules) l.rules,
                      if (service.webDav != null) 'WebDAV',
                    ].join(' · ')),
                  ),
                ListItem(
                  title: Text('${l.networkDetection} · ${device.endpoint.name}'),
                  subtitle: Text(_health(device).join('\n')),
                  trailing: device.client.service?.canRetryTun == true
                      ? TextButton(
                          onPressed: _pending.contains(address)
                              ? null
                              : () => _run(device.endpoint.name,
                                  (client) => client.retryTunAuthorization(),
                                  error: l.tunAuthorizationFailed),
                          child: Text(l.retry),
                        )
                      : null,
                ),
                if (device.owner && device.client.service?.supportsTrafficHistory == true)
                  ListItem(
                    title: Text(l.trafficHistoryTitle),
                    leading: const GlyphIcon(AppGlyphs.dataUsage),
                    onTap: () {
                      final valid = device.client.sessionGuard();
                      showExtend(
                        context,
                        builder: (context) => CommonScaffold(
                          title: l.trafficHistoryTitle,
                          body: ListenableBuilder(
                            listenable: devices,
                            builder: (context, _) {
                              if (!valid() || !device.owner || !device.online ||
                                  devices[device.endpoint.name] != device) {
                                return Center(child: Text(l.serviceUnavailable));
                              }
                              return TrafficStatistics(
                                key: ObjectKey(device),
                                device: device.local ? null : device.endpoint.name,
                                read: device.client.trafficReport,
                                configure: device.client.trafficSettings,
                                padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 24),
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
                if (device != devices.active)
                  FilledButton(
                    onPressed: () => devices.select(device),
                    child: Text(l.dashboard),
                  ),
                if (device.local && devices.host.desktop)
                  Sharing(host: devices.host, device: device)
                else if (!device.local && device.owner)
                  Pairing(
                    key: ObjectKey(device),
                    device: device,
                    address: device.endpoint,
                  ),
              ],
              if (_selected.isNotEmpty)
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('${l.selected} · ${_selected.length}\n${_selected.join('\n')}'),
                    TextButton(
                      onPressed: () => _batch(true),
                      child: Text(l.start),
                    ),
                    TextButton(
                      onPressed: () => _batch(false),
                      child: Text(l.stop),
                    ),
                    TextButton(
                      onPressed: _importSelected,
                      child: Text(l.importFromLink),
                    ),
                    if (selectedDav.every((dav) => dav != null)) ...[
                      TextButton(
                        onPressed: () => _configure(_selected.toList()),
                        child: Text(l.webDAVConfiguration),
                      ),
                      TextButton(
                        onPressed: selectedDav.every((dav) => dav!.configured)
                            ? () => _pull(_selected.toList())
                            : null,
                        child: Text(l.webDavPull),
                      ),
                    ],
                  ],
                ),
              if (_selected.isEmpty && address != null && client != null && client.isLinked) ...[
                const Divider(height: 32),
                if (client.service!.webDav != null)
                  AbsorbPointer(
                    absorbing: _pending.contains(address),
                    child: _webDav(
                      address,
                      client.service!.webDav!,
                      client.service!.profiles.isNotEmpty,
                    ),
                  ),
                AbsorbPointer(
                  absorbing: _pending.contains(address),
                  child: _Controls(
                    key: ObjectKey(client),
                    address: address,
                    client: client,
                    service: client.service!,
                    run: (action) => _run(address, action),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
