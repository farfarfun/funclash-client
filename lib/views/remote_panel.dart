import 'dart:async';

import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/remote/panel_address.dart';
import 'package:funclash/remote/panel_core_client.dart';
import 'package:funclash/remote/device.dart';
import 'package:funclash/remote/endpoint.dart';
import 'package:funclash/views/sharing.dart';
import 'package:funclash/remote/panel_service.dart';
import 'package:funclash/views/backup_and_restore.dart'
    show WebDAVFormDialog, BackupCredentials;
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

class RemotePanelView extends StatefulWidget {
  const RemotePanelView({super.key, this.backups = false});

  final bool backups;

  @override
  State<RemotePanelView> createState() => _RemotePanelViewState();
}

class _RemotePanelViewState extends State<RemotePanelView> {
  final _selected = <String>{};
  final _pending = <String>{};
  final _results = <String, String>{};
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
      if (mounted) setState(() => _current = device.endpoint.name);
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _importSelected() async {
    final l = context.appLocalizations;
    final targets = _selected.toList();
    final source = await dialogs.showNamedUrlInput(
      title: l.importFromLink,
      urlValidator: (url) =>
          url?.isSubscriptionUrl == true ? null : l.urlTip(l.link),
    );
    if (!mounted || source == null) return;
    await _confirm(targets, l.importFromLink, (client) async {
      await client.importSubscription(source.url, source.label);
      return l.hostDone;
    });
  }

  Future<void> _run(
    String address,
    Future<void> Function(PanelCoreClient client) action, {
    String? error,
  }) async {
    final client = devices[address]?.client;
    if (client == null || !client.isLinked || !_pending.add(address)) return;
    setState(() => _results.remove(address));
    try {
      await action(client);
    } catch (_) {
      if (mounted && devices[address]?.client == client) {
        _results[address] = error ?? context.appLocalizations.error;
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
  }) async {
    if (await dialogs.showMessage(
              title: title,
              message: TextSpan(text: [?tip, ...targets].join('\n')),
            ) !=
            true ||
        !mounted) {
      return;
    }
    await Future.wait([
      for (final address in targets)
        _run(address, (client) async {
          final result = await action(client);
          if (result != null && mounted && devices[address]?.client == client) {
            _results[address] = result;
          }
        }, error: error),
    ]);
    if (mounted) setState(() => _selected.removeAll(targets));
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

  Widget _host(Device device) {
    final address = device.endpoint.name;
    final client = device.client;
    final l = context.appLocalizations;
    final status = device.connecting
        ? l.hostConnecting
        : device.rejected
        ? l.hostDenied
        : device.fingerprintChanged
        ? l.hostPinChanged
        : !client.isLinked
        ? l.disconnected
        : client.service!.running
        ? l.enabled
        : l.disabled;
    return Semantics(
      selected: _current == address,
      child: ListItem(
        color: _current == address
            ? context.colorScheme.secondaryContainer
            : null,
        leading: Checkbox(
          value: _selected.contains(address),
          semanticLabel: '${l.selected} $address',
          onChanged: !client.isLinked || _pending.contains(address)
              ? null
              : (checked) => setState(
                  () => checked == true
                      ? _selected.add(address)
                      : _selected.remove(address),
                ),
        ),
        title: Text(
          device.local ? l.hostLocal : address,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: StreamBuilder(
          key: ObjectKey(device),
          stream: client.traffic,
          builder: (_, sample) => Text(
            [
              status,
              ?_results[address],
              if (client.isLinked && client.service!.running && sample.hasData)
                sample.data!.rate.speedText,
            ].join(' · '),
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
                    _results.remove(address);
                  }
                },
                icon: const GlyphIcon(AppGlyphs.close),
              ),
        onTap: () {
          setState(() => _current = address);
          if (!device.online &&
              !device.rejected &&
              !device.fingerprintChanged) {
            unawaited(device.local ? devices.startLocal() : device.open());
          }
        },
      ),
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
                  if (_results[address] case final result?)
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
              if (devices.host.supported && !devices.all.any((d) => d.local))
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.cpu),
                  title: Text(l.hostLocal),
                  subtitle: devices.localError ? Text(l.hostLocalError) : null,
                  onTap: devices.starting ? null : devices.startLocal,
                ),
              if (devices.storageError)
                ListItem(title: Text(l.hostStorageError)),
              if (devices.all.isEmpty)
                ListItem(
                  title: Text(l.hostAdd),
                  subtitle: const Text('https://nas.example/#token=…'),
                  leading: const GlyphIcon(AppGlyphs.devices),
                  onTap: _connecting ? null : _connect,
                ),
              for (final item in devices.all) _host(item),
              if (device != null && device.online && _selected.isEmpty) ...[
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
                    Text('${l.selected} · ${_selected.length}'),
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
              if (address != null && client != null && client.isLinked) ...[
                const Divider(height: 32),
                if (_selected.isEmpty && client.service!.webDav != null)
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

class _Controls extends StatefulWidget {
  const _Controls({
    super.key,
    required this.address,
    required this.client,
    required this.service,
    required this.run,
  });

  final String address;
  final PanelCoreClient client;
  final PanelService service;
  final Future<void> Function(Future<void> Function(PanelCoreClient client))
  run;

  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    _scroll = sheetScrollController(context);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  late Future<ProxiesData> _proxies = widget.client.getProxies();

  @override
  void didUpdateWidget(_Controls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service && widget.service.active != null) {
      _proxies = widget.client.getProxies();
    }
  }

  Future<void> _import() async {
    final l = context.appLocalizations;
    final source = await dialogs.showNamedUrlInput(
      title: '${l.importFromLink} · ${widget.address}',
      urlValidator: (url) =>
          url?.isSubscriptionUrl == true ? null : l.urlTip(l.link),
    );
    if (source == null || !mounted) return;
    await widget.run(
      (client) => client.importSubscription(source.url, source.label),
    );
  }

  Future<void> _delete(RemoteProfile profile) async {
    final l = context.appLocalizations;
    if (await dialogs.showMessage(
              title: l.delete,
              message: TextSpan(text: '${widget.address}\n${profile.label}'),
            ) !=
            true ||
        !mounted) {
      return;
    }
    await widget.run((client) => client.deleteSubscription(profile.id));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final service = widget.service;
    final active = service.active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListItem(
          title: Text(widget.address),
          subtitle: Text(l.remotePanel),
          trailing: FilledButton(
            onPressed: active == null
                ? null
                : () => widget.run(
                    (client) => client.setRunning(!service.running),
                  ),
            child: Text(service.running ? l.stop : l.start),
          ),
        ),
        ListItem(
          title: Text(l.profiles),
          trailing: TextButton(
            onPressed: _import,
            child: Text(l.importFromLink),
          ),
        ),
        for (final profile in service.profiles)
          ListItem(
            title: Text(profile.label),
            leading: profile.id == active
                ? const GlyphIcon(AppGlyphs.check)
                : null,
            onTap: () =>
                widget.run((client) => client.activateProfile(profile.id)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: l.update,
                  onPressed: () => widget.run(
                    (client) => client.updateSubscription(profile.id),
                  ),
                  icon: const GlyphIcon(AppGlyphs.sync),
                ),
                IconButton(
                  tooltip: l.delete,
                  onPressed: () => _delete(profile),
                  icon: const GlyphIcon(AppGlyphs.delete),
                ),
              ],
            ),
          ),
        if (active != null) ...[
          const Divider(),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              for (final mode in Mode.values)
                ChoiceChip(
                  label: Text(mode.label),
                  selected: mode == service.mode,
                  onSelected: (_) =>
                      widget.run((client) => client.setMode(mode.name)),
                ),
            ],
          ),
          if (service.mode != Mode.direct)
            FutureBuilder(
              future: _proxies,
              builder: (_, snapshot) {
                if (snapshot.hasError) {
                  return TextButton(
                    onPressed: () =>
                        setState(() => _proxies = widget.client.getProxies()),
                    child: Text(l.retry),
                  );
                }
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                final group = snapshot.data?.proxies[service.group];
                final names =
                    (group?['all'] as List?)?.cast<String>() ??
                    const <String>[];
                return SizedBox(
                  height: (names.length * 60.0).clamp(0, 420).toDouble(),
                  child: ListView.builder(
                    key: ValueKey((active, service.group)),
                    controller: _scroll,
                    itemCount: names.length,
                    itemBuilder: (_, index) {
                      final name = names[index];
                      return ListItem(
                        title: Text(name),
                        trailing: name == group['now']
                            ? const GlyphIcon(AppGlyphs.check)
                            : null,
                        onTap: () => widget.run(
                          (client) =>
                              client.selectProxy(active, service.group, name),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
        ],
      ],
    );
  }
}
