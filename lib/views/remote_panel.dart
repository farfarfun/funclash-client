import 'dart:async';

import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/remote/panel_address.dart';
import 'package:funclash/remote/panel_core_client.dart';
import 'package:funclash/remote/panel_linker.dart';
import 'package:funclash/remote/panel_service.dart';
import 'package:funclash/remote/panel_session.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

part 'remote_controls.dart';

class RemotePanelView extends StatefulWidget {
  const RemotePanelView({super.key, this.initial});

  final PanelCoreClient? initial;

  @override
  State<RemotePanelView> createState() => _RemotePanelViewState();
}

class _RemotePanelViewState extends State<RemotePanelView> {
  final _hosts = <String, PanelCoreClient>{};
  final _selected = <String>{};
  final _pending = <String>{};
  final _failed = <String>{};
  String? _current;
  bool _connecting = false;

  @override
  void initState() {
    super.initState();
    if (widget.initial case final client?) {
      _attach(Uri.base.origin, client);
    }
  }

  void _attach(String address, PanelCoreClient client) {
    _hosts[address] = client;
    _current = address;
    client.watchTraffic(true);
    client.services.listen((service) {
      if (!mounted || _hosts[address] != client) return;
      setState(() {
        if (service == null) _selected.remove(address);
      });
    });
  }

  void _remove(String address) {
    final client = _hosts.remove(address)!;
    _selected.remove(address);
    _failed.remove(address);
    if (_current == address) _current = _hosts.keys.firstOrNull;
    unawaited(client.close());
  }

  @override
  void dispose() {
    for (final client in _hosts.values) {
      unawaited(client.close());
    }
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
    final page = serviceAddress(input);
    if (page == null) return;
    final address = page.origin;
    if (_hosts[address]?.isLinked == true) {
      setState(() => _current = address);
      return;
    }
    setState(() => _connecting = true);
    final client = PanelCoreClient();
    try {
      final result = await PanelLinker(
        client,
        page: page,
      ).link(requireService: true);
      if (result is! PanelLinked || !client.isLinked) {
        throw StateError(l.disconnected);
      }
      if (!mounted) return;
      setState(() {
        if (_hosts.containsKey(address)) _remove(address);
        _attach(address, client);
      });
    } catch (_) {
      if (mounted) {
        dialogs.showNotifier(
          '$address · ${l.disconnected}',
          level: MessageLevel.error,
        );
      }
    } finally {
      if (!mounted || _hosts[address] != client) await client.close();
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _run(
    String address,
    Future<void> Function(PanelCoreClient client) action,
  ) async {
    final client = _hosts[address];
    if (client == null || !client.isLinked || !_pending.add(address)) return;
    setState(() => _failed.remove(address));
    try {
      await action(client);
    } catch (_) {
      if (mounted) _failed.add(address);
    } finally {
      if (mounted) setState(() => _pending.remove(address));
    }
  }

  Future<void> _batch(bool running) async {
    final targets = _selected.toList();
    final l = context.appLocalizations;
    if (await dialogs.showMessage(
              title: running ? l.start : l.stop,
              message: TextSpan(text: targets.join('\n')),
            ) !=
            true ||
        !mounted) {
      return;
    }
    await Future.wait([
      for (final address in targets)
        _run(address, (client) => client.setRunning(running)),
    ]);
    if (mounted) setState(_selected.clear);
  }

  Widget _host(String address, PanelCoreClient client) {
    final l = context.appLocalizations;
    final status = !client.isLinked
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
        title: Text(address, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: StreamBuilder(
          stream: client.traffic,
          builder: (_, sample) => Text(
            [
              status,
              if (_failed.contains(address)) l.error,
              if (client.isLinked && client.service!.running && sample.hasData)
                sample.data!.rate.speedText,
            ].join(' · '),
          ),
        ),
        trailing: _pending.contains(address)
            ? const CircularProgressIndicator()
            : IconButton(
                tooltip: l.close,
                onPressed: () => setState(() => _remove(address)),
                icon: const GlyphIcon(AppGlyphs.close),
              ),
        onTap: () => setState(() => _current = address),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final address = _current;
    final client = _hosts[address];
    return CommonScaffold(
      title: l.remotePanel,
      isLoading: _connecting,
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
              if (_hosts.isEmpty)
                ListItem(
                  title: Text(l.add),
                  subtitle: const Text('https://nas.example/#token=…'),
                  leading: const GlyphIcon(AppGlyphs.devices),
                  onTap: _connecting ? null : _connect,
                ),
              for (final entry in _hosts.entries) _host(entry.key, entry.value),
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
                  ],
                ),
              if (address != null && client != null && client.isLinked) ...[
                const Divider(height: 32),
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
