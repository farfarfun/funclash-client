import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'chrome.dart';
import '../core/local.dart';
import 'overview.dart';
import 'nodes.dart';
import 'activity.dart';
import 'profiles.dart';
import '../remote/device.dart';
import '../remote/endpoint.dart';
import '../remote/protocol.dart';
import 'forms.dart';
import 'inspector.dart';
import 'sharing.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({
    super.key,
    required this.mode,
    required this.changeMode,
    required this.locale,
    required this.changeLocale,
  });
  final ThemeMode mode;
  final Locale? locale;
  final ValueChanged<ThemeMode> changeMode;
  final ValueChanged<Locale?> changeLocale;

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final _host = LocalHost();
  final _devices = <String, Device>{};
  final _selected = <Device>{};
  Device? _focus;
  Section _section = Section.dashboard;
  bool? _compact;
  String _activity = 'live';
  void _go(Section page, [String activity = 'live']) => setState(() {
    _section = page;
    _activity = activity;
    _selected.clear();
  });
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
        if (!_devices.containsKey(endpoint.name))
          _attach(endpoint, focus: _focus == null);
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

  void _attach(Endpoint endpoint, {bool local = false, bool focus = true}) {
    final key = local ? 'local' : endpoint.name;
    final existing = _devices[key];
    if (existing != null && (existing.online || existing.busy)) {
      setState(() {
        _focus = existing;
        _section = Section.dashboard;
      });
      return;
    }
    if (existing != null) _forget(existing);
    final device = Device(endpoint, local: local);
    _devices[key] = device;
    if (focus) {
      _focus = device;
      _section = Section.dashboard;
    }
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
        onTap: () {
          _focus = device;
          _go(Section.dashboard);
          if (!device.online &&
              !device.busy &&
              !device.fingerprintChanged &&
              !device.rejected) {
            if (device.local) {
              _local();
            } else {
              device.open();
            }
          }
        },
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

  Widget _deviceList(BuildContext context) {
    final l = Strings.of(context)!;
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
    return PanelPage(
      title: l.devices,
      child: SingleChildScrollView(child: list),
    );
  }

  Future<void> _toggle() async {
    final device = _focus;
    if (device == null || !device.online) {
      if (_host.supported && (device == null || device.local)) {
        await _local();
      } else if (device != null &&
          !device.rejected &&
          !device.fingerprintChanged) {
        await device.open();
      } else {
        await _add();
      }
      return;
    }
    if (device.status!.active == null) {
      _go(Section.profiles);
      return;
    }
    await device.run(Command.running(!device.status!.running));
  }

  Widget _page(BuildContext context) {
    final l = Strings.of(context)!;
    final device = _focus;
    if (_section == Section.devices) return _deviceList(context);
    if (_section == Section.tools) {
      return ToolsPage(
        device: device,
        host: _host,
        mode: widget.mode,
        locale: widget.locale,
        changeMode: widget.changeMode,
        changeLocale: widget.changeLocale,
        go: _go,
        setup: () => _setup([device!]),
        restore: () =>
            _batch([device!], Command.restore, l.restore, warning: l.merge),
      );
    }
    if (device == null || !device.online) {
      final pending = _launching || device?.connecting == true;
      return PanelPage(
        title: _section.label(l),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('web/icons/Icon-192.png', height: 104, width: 104),
                const SizedBox(height: 14),
                const Text(
                  'FunClash',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Text(
                  pending
                      ? l.connecting
                      : device?.rejected == true
                      ? l.denied
                      : device?.fingerprintChanged == true
                      ? l.pinChanged
                      : device == null
                      ? l.welcome
                      : l.offline,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (_host.supported)
                      FilledButton(
                        onPressed: pending ? null : _local,
                        child: Text(l.local),
                      ),
                    if (device != null &&
                        !device.local &&
                        !device.rejected &&
                        !device.fingerprintChanged)
                      FilledButton(
                        onPressed: pending ? null : device.open,
                        child: Text(l.reconnect),
                      ),
                    FilledButton.tonal(onPressed: _add, child: Text(l.add)),
                    if (_devices.isNotEmpty)
                      TextButton(
                        onPressed: () => _go(Section.devices),
                        child: Text(l.devices),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    return KeyedSubtree(
      key: ObjectKey(device),
      child: switch (_section) {
        Section.dashboard => Overview(
          device: device,
          host: _host,
          go: _go,
          toggle: _toggle,
        ),
        Section.proxies => Nodes(
          device: device,
          add: () => _go(Section.profiles),
        ),
        Section.profiles => Profiles(device: device),
        Section.connections => Activity(device: device, initial: _activity),
        _ => _deviceList(context),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = Strings.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final phone = width < 700;
    final compact = width < 820 || (_compact ?? width < 960);
    final device = _focus;
    final started = device?.status?.started;
    final title = started != null ? l.stop : l.start;
    final canTap = !(device?.busy ?? false) && !_launching;
    final play = Tooltip(
      message: title,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          shape: phone ? AppShape.pill : AppShape.small,
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.symmetric(horizontal: phone ? 0 : 12),
        ),
        onPressed: canTap ? _toggle : null,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            GlyphIcon(
              started == null ? AppGlyphs.play : AppGlyphs.pause,
              size: 20,
            ),
            if (!phone && !compact) ...[
              const SizedBox(width: 14),
              Expanded(child: started == null ? Text(title) : RunTime(started)),
            ],
          ],
        ),
      ),
    );
    final tabs = [
      Section.dashboard,
      Section.proxies,
      Section.profiles,
      if (!phone) Section.connections,
      Section.tools,
    ];
    Widget tab(Section item) {
      final active =
          item == _section ||
          (item == Section.tools &&
              (_section == Section.devices ||
                  (phone && _section == Section.connections)));
      final color = active ? colors.primary : colors.onSurface;
      final icon = GlyphIcon(
        item.icon,
        selected: active,
        color: color,
        size: phone ? 21 : 20,
      );
      final label = Text(
        item.label(l),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: phone ? 11 : 14,
          fontWeight: active ? FontWeight.w700 : FontWeight.w400,
        ),
      );
      final shape = phone ? AppShape.pill : AppShape.small;
      return Semantics(
        selected: active,
        button: true,
        child: Tooltip(
          message: item.label(l),
          excludeFromSemantics: !compact || phone,
          child: Material(
            color: active ? colors.secondaryContainer : Colors.transparent,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: () => _go(item),
              child: phone
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        icon,
                        const SizedBox(height: 2),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: FittedBox(fit: BoxFit.scaleDown, child: label),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        SizedBox(
                          width: 4,
                          height: 16,
                          child: active
                              ? Material(color: color, shape: AppShape.pill)
                              : null,
                        ),
                        SizedBox(
                          width: compact ? 44 : 36,
                          child: Center(child: icon),
                        ),
                        if (!compact) ...[
                          const SizedBox(width: 4),
                          Expanded(child: label),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      );
    }

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: _page(context),
    );
    return Scaffold(
      body: SafeArea(
        child: phone
            ? Column(
                children: [
                  Expanded(child: content),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 470),
                        child: Row(
                          children: [
                            Expanded(
                              child: Material(
                                elevation: 3,
                                color: colors.surfaceContainerLow,
                                shadowColor: Colors.black26,
                                shape: AppShape.pill,
                                child: SizedBox(
                                  height: 62,
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Row(
                                      children: [
                                        for (final item in tabs)
                                          Expanded(child: tab(item)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox.square(dimension: 60, child: play),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  SizedBox(
                    width: compact ? 60 : 220,
                    child: ColoredBox(
                      color: colors.surfaceContainerLow,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Column(
                          children: [
                            SizedBox(
                              height: 48,
                              child: Row(
                                mainAxisAlignment: compact
                                    ? MainAxisAlignment.center
                                    : MainAxisAlignment.start,
                                children: [
                                  IconButton(
                                    onPressed: width < 820
                                        ? null
                                        : () => setState(
                                            () => _compact = !compact,
                                          ),
                                    tooltip: l.switchNav,
                                    icon: const GlyphIcon(AppGlyphs.sidebar),
                                  ),
                                  if (!compact)
                                    const Text(
                                      'FunClash',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 16,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Expanded(
                              child: ListView(
                                children: [
                                  for (final item in tabs)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: SizedBox(
                                        height: 40,
                                        child: tab(item),
                                      ),
                                    ),
                                  if (_devices.length > 1 ||
                                      _section == Section.devices)
                                    SizedBox(
                                      height: 40,
                                      child: tab(Section.devices),
                                    ),
                                ],
                              ),
                            ),
                            if (device != null && !device.local && !compact)
                              TextButton(
                                onPressed: () => _go(Section.devices),
                                child: Text(
                                  device.endpoint.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            SizedBox(height: 40, child: play),
                          ],
                        ),
                      ),
                    ),
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: colors.outlineVariant,
                  ),
                  Expanded(child: content),
                ],
              ),
      ),
    );
  }
}
