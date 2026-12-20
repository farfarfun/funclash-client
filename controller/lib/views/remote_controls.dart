part of 'remote_panel.dart';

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

  String? _group;
  late Future<ProxiesData> _proxies = widget.client.getProxies();

  @override
  void didUpdateWidget(_Controls oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        oldWidget.client != widget.client ||
        oldWidget.service.active != widget.service.active;
    if (changed) _group = null;
    if ((changed || oldWidget.service != widget.service) &&
        widget.service.active != null) {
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
          title: Text(l.preview),
          subtitle: Text('${l.mode} · ${service.mode.label}'),
          onTap: () {
            final profile = service.profiles.where((p) => p.id == active).firstOrNull;
            dialogs.showMessage(
              title: l.preview,
              cancelable: false,
              message: TextSpan(text: [
                '${l.mode} · ${service.mode.label}',
                '${l.profiles} · ${service.profiles.length}',
                if (profile != null) ...[
                  '${l.selected} · ${profile.selectedMap.length}',
                  '${l.autoUpdate} · ${profile.autoUpdate ? l.enabled : l.disabled}',
                ],
                '${l.providers} · ${service.supportsProviders ? service.providerProfiles.length : l.hostUnsupported}',
                if (!service.supportsDnsOverrides) 'DNS · ${l.hostUnsupported}',
                if (!service.supportsAddedRules) '${l.addedRules} · ${l.hostUnsupported}',
              ].join('\n')),
            );
          },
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
                final data = snapshot.requireData;
                final groups = service.groups(data);
                if (groups.isEmpty) return const SizedBox.shrink();
                final selected = groups.contains(_group)
                    ? _group!
                    : groups.first;
                final group = data.proxies[selected];
                final names = (group['all'] as List).cast<String>();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (groups.length > 1 ||
                        (selected != 'Proxy' && selected != 'GLOBAL'))
                      SizedBox(
                        height: 52,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: groups.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, index) => ChoiceChip(
                            label: Text(groups[index]),
                            selected: groups[index] == selected,
                            onSelected: (_) =>
                                setState(() => _group = groups[index]),
                          ),
                        ),
                      ),
                    SizedBox(
                      height: (names.length * 60.0).clamp(0, 420).toDouble(),
                      child: ListView.builder(
                        key: ValueKey((active, selected)),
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
                                  client.selectProxy(active, selected, name),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ],
    );
  }
}
