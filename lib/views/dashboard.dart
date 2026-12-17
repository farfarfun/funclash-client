import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../common/shape.dart';
import '../core/local.dart';
import '../l10n/generated/strings.dart';
import '../remote/device.dart';
import '../remote/endpoint.dart';
import '../remote/protocol.dart';
import 'forms.dart';
import 'inspector.dart';
import 'sharing.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final _host = LocalHost();
  final _devices = <String, Device>{};
  final _selected = <Device>{};
  Device? _focus;
  bool _launching = false;

  @override
  void initState() {
    super.initState();
    if (_host.desktop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_local());
      });
    }
    if (_host.canSave) {
      unawaited(_loadSaved());
    }
    if (kIsWeb) {
      final page = Endpoint.parse(Uri.base.toString());
      if (page != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _attach(page);
        });
      }
    }
  }

  Future<void> _loadSaved() async {
    try {
      final saved = await _host.saved();
      if (!mounted) return;
      for (final endpoint in saved) {
        if (!_devices.containsKey(endpoint.name)) _attach(endpoint);
      }
    } catch (_) {
      _storageError();
    }
  }

  void _storageError() {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(Strings.of(context)!.storageError)),
      );
  }

  Future<void> _persist() async {
    try {
      await _host.save([
        for (final d in _devices.values)
          if (!d.local) d.endpoint,
      ]);
    } catch (_) {
      _storageError();
    }
  }

  void _remove(Device device) {
    setState(() => _forget(device));
    if (!device.local && _host.canSave) unawaited(_persist());
  }

  void _attach(Endpoint endpoint, {bool local = false}) {
    final key = local ? 'local' : endpoint.name;
    final existing = _devices[key];
    if (existing != null && (existing.online || existing.busy)) {
      setState(() => _focus = existing);
      return;
    }
    if (existing != null) _forget(existing);
    final device = Device(endpoint, local: local);
    _devices[key] = device;
    _focus = device;
    device.addListener(_changed);
    unawaited(device.open());
  }

  void _changed() {
    setState(() => _selected.removeWhere((device) => !device.online));
  }

  void _forget(Device device) {
    _devices.removeWhere((_, item) => item == device);
    _selected.remove(device);
    device.removeListener(_changed);
    device.dispose();
    if (_focus == device) _focus = _devices.values.firstOrNull;
  }

  Future<void> _add() async {
    final raw = await input(context, Entry.link);
    if (!mounted || raw == null) return;
    _attach(Endpoint.parse(raw.first)!);
    if (_host.canSave) await _persist();
  }

  Future<void> _local() async {
    if (_launching) return;
    setState(() => _launching = true);
    try {
      final endpoint = await _host.start();
      if (mounted) _attach(endpoint, local: true);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(Strings.of(context)!.localError)),
        );
    } finally {
      if (mounted) setState(() => _launching = false);
    }
  }

  Future<void> _batch(
    List<Device> targets,
    Command action,
    String title, {
    String? warning,
  }) async {
    final l = Strings.of(context)!;
    if (!await confirm(
          context,
          title,
          targets.map((d) => d.local ? l.local : d.endpoint.name),
          warning: warning,
        ) ||
        !mounted)
      return;
    await Future.wait(targets.map((device) => device.run(action)));
    if (mounted) setState(() => _selected.removeAll(targets));
  }

  Future<void> _setup(List<Device> targets) async {
    final l = Strings.of(context)!;
    final values = await input(context, Entry.dav);
    if (values == null || !mounted) return;
    await _batch(
      targets,
      Command.webDav(values[0], values[1], values[2], values[3]),
      l.setup,
      warning: l.credentials,
    );
  }

  @override
  void dispose() {
    for (final d in _devices.values) {
      d.dispose();
    }
    unawaited(_host.close());
    super.dispose();
  }

  Widget _tile(Device device) {
    final l = Strings.of(context)!;
    final status = device.status;
    final active = device == _focus;
    return Card(
      shape: AppShape.control,
      color: active ? Theme.of(context).colorScheme.secondaryContainer : null,
      child: ListTile(
        selected: active,
        shape: AppShape.control,
        onTap: () => setState(() => _focus = device),
        leading: Checkbox(
          value: _selected.contains(device),
          onChanged: device.busy || !device.online
              ? null
              : (value) {
                  setState(() {
                    if (value == true) {
                      _selected.add(device);
                    } else {
                      _selected.remove(device);
                    }
                  });
                },
        ),
        title: Text(
          device.local ? l.local : device.endpoint.name,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          [
            if (device.connecting)
              l.connecting
            else if (device.fingerprintChanged)
              l.pinChanged
            else if (device.rejected)
              l.denied
            else if (!device.online)
              l.offline
            else if (status!.running)
              l.running
            else
              l.stopped,
            if (device.outcome == Outcome.failed) l.failed,
            if (device.outcome == Outcome.success)
              device.received == null
                  ? l.done
                  : '${l.added} ${device.received}',
          ].join(' · '),
        ),
        trailing: device.local
            ? null
            : device.busy
            ? const SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : TextButton(
                onPressed: () => _remove(device),
                child: Text(_host.canSave ? l.unpair : l.close),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = Strings.of(context)!;
    final focused = _focus;
    final selected = _selected.toList();
    final ready = selected.every((d) => d.online && !d.busy);
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (_host.supported)
              FilledButton(
                onPressed: _launching ? null : _local,
                child: Text(_launching ? l.connecting : l.local),
              ),
            FilledButton.tonal(onPressed: _add, child: Text(l.add)),
          ],
        ),
        const SizedBox(height: 18),
        if (_devices.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text(l.welcome),
          ),
        for (final d in _devices.values) _tile(d),
        if (_host.desktop &&
            (_devices['local']?.online == true || _host.sharing != null))
          Sharing(host: _host, device: _devices['local']!),
        if (selected.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('${l.selected} · ${selected.length}'),
          Wrap(
            spacing: 8,
            children: [
              for (final run in [true, false])
                TextButton(
                  onPressed:
                      !ready ||
                          (run && selected.any((d) => d.status?.active == null))
                      ? null
                      : () => _batch(
                          selected,
                          Command.running(run),
                          run ? l.start : l.stop,
                        ),
                  child: Text(run ? l.start : l.stop),
                ),
              if (selected.every((d) => d.status?.davAvailable == true))
                TextButton(
                  onPressed: ready ? () => _setup(selected) : null,
                  child: Text(l.setup),
                ),
              TextButton(
                onPressed:
                    ready && selected.every((d) => d.status?.configured == true)
                    ? () => _batch(
                        selected,
                        Command.restore,
                        l.restore,
                        warning: l.merge,
                      )
                    : null,
                child: Text(l.restore),
              ),
              TextButton(
                onPressed: () => setState(_selected.clear),
                child: Text(l.cancel),
              ),
            ],
          ),
        ],
      ],
    );
    final details = focused == null || selected.isNotEmpty
        ? const SizedBox.shrink()
        : focused.online
        ? Inspector(
            key: ObjectKey(focused),
            device: focused,
            setup: () => _setup([focused]),
            restore: () =>
                _batch([focused], Command.restore, l.restore, warning: l.merge),
          )
        : Center(
            child: TextButton(
              onPressed:
                  focused.busy || focused.fingerprintChanged || focused.rejected
                  ? null
                  : focused.local
                  ? _local
                  : focused.open,
              child: Text(l.reconnect),
            ),
          );
    const inset = EdgeInsets.all(18);
    return Scaffold(
      appBar: AppBar(title: const Text('FunClash')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1280),
            child: LayoutBuilder(
              builder: (_, size) {
                if (size.maxWidth < 900)
                  return ListView(
                    padding: inset,
                    children: [list, const SizedBox(height: 16), details],
                  );
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 370,
                      child: SingleChildScrollView(padding: inset, child: list),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: inset,
                        child: details,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
