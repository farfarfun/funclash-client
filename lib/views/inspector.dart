import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../common/shape.dart';
import '../l10n/generated/strings.dart';
import '../remote/device.dart';
import '../remote/protocol.dart';
import 'forms.dart';
import 'sharing.dart';

class Inspector extends StatefulWidget {
  const Inspector({
    super.key,
    required this.device,
    required this.setup,
    required this.restore,
  });
  final Device device;
  final VoidCallback setup;
  final VoidCallback restore;

  @override
  State<Inspector> createState() => _InspectorState();
}

class _InspectorState extends State<Inspector> {
  final _scroll = ScrollController();
  Device get device => widget.device;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _import(BuildContext context) async {
    final entry = await input(context, Entry.profile);
    if (entry != null && context.mounted)
      await device.run(Command.subscribe(entry.first, entry.last));
  }

  Future<void> _confirm(
    BuildContext context,
    String title,
    Command command, {
    String? warning,
  }) async {
    final l = Strings.of(context)!;
    if (await confirm(context, title, [
          device.local ? l.local : device.endpoint.name,
        ], warning: warning) &&
        context.mounted) {
      await device.run(command);
    }
  }

  Widget _area(String title, List<Widget> body) => Card(
    shape: AppShape.surface,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          ...body,
        ],
      ),
    ),
  );

  String _size(int value) {
    if (value >= 1048576) return '${(value / 1048576).toStringAsFixed(1)} MiB';
    if (value >= 1024) return '${(value / 1024).toStringAsFixed(1)} KiB';
    return '$value B';
  }

  @override
  Widget build(BuildContext context) {
    final l = Strings.of(context)!;
    final state = device.status!;
    final nodes = device.selector;
    final profile = state.active;
    return AbsorbPointer(
      absorbing: device.busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _area(device.local ? l.local : device.endpoint.name, [
            if (device.local && defaultTargetPlatform != TargetPlatform.android)
              SelectableText('${l.systemProxy}  127.0.0.1:7890'),
            if (state.running)
              ValueListenableBuilder(
                valueListenable: device.usage,
                builder: (_, sample, child) => sample == null
                    ? Text(l.running)
                    : Text(
                        '↑ ${_size(sample.up)}/s    ↓ ${_size(sample.down)}/s\n${l.total}   ↑ ${_size(sample.sent)}    ↓ ${_size(sample.received)}',
                      ),
              ),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: profile == null
                      ? null
                      : () => device.run(Command.running(!state.running)),
                  child: Text(state.running ? l.stop : l.start),
                ),
                if (profile != null)
                  TextButton(
                    onPressed: () => device.run(Command.restart),
                    child: Text(l.reload),
                  ),
              ],
            ),
            if (profile != null)
              Wrap(
                spacing: 8,
                children: [
                  for (final mode in Routing.values)
                    ChoiceChip(
                      shape: AppShape.control,
                      showCheckmark: false,
                      label: Text(switch (mode) {
                        Routing.rule => l.rule,
                        Routing.global => l.global,
                        Routing.direct => l.direct,
                      }),
                      selected: mode == state.mode,
                      onSelected: (_) => device.run(Command.mode(mode)),
                    ),
                ],
              ),
          ]),
          if (!device.local && device.owner)
            _area(l.controllers, [
              Pairing(device: device, address: device.endpoint),
            ]),
          _area(l.subscriptions, [
            for (final sub in state.profiles)
              ListTile(
                shape: AppShape.control,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  sub.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                selected: profile == sub.id,
                subtitle: profile == sub.id ? Text(l.active) : null,
                onTap: () => device.run(Command.activate(sub.id)),
                trailing: PopupMenuButton<String>(
                  tooltip: l.manage,
                  shape: AppShape.control,
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('•••'),
                  ),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'refresh', child: Text(l.refresh)),
                    PopupMenuItem(value: 'remove', child: Text(l.remove)),
                  ],
                  onSelected: (key) {
                    if (key == 'refresh') {
                      device.run(Command.refresh(sub.id));
                    } else {
                      _confirm(
                        context,
                        l.remove,
                        Command.remove(sub.id),
                        warning: sub.label,
                      );
                    }
                  },
                ),
              ),
            TextButton(
              onPressed: () => _import(context),
              child: Text(l.addProfile),
            ),
          ]),
          if (profile != null && state.mode != Routing.direct)
            _area(l.nodes, [
              if (device.nodesUnavailable)
                TextButton(onPressed: device.loadNodes, child: Text(l.retry))
              else if (nodes == null)
                const LinearProgressIndicator()
              else
                SizedBox(
                  height: (nodes.names.length * 56.0)
                      .clamp(56.0, 336.0)
                      .toDouble(),
                  child: ListView.builder(
                    key: ValueKey((profile, state.group)),
                    controller: _scroll,
                    itemCount: nodes.names.length,
                    itemBuilder: (_, i) {
                      final name = nodes.names[i];
                      return ListTile(
                        shape: AppShape.control,
                        selected: name == nodes.current,
                        title: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: name == nodes.current ? Text(l.active) : null,
                        onTap: () => device.run(
                          Command.choose(profile, state.group, name),
                        ),
                      );
                    },
                  ),
                ),
            ]),
          if (state.davAvailable)
            _area('WebDAV', [
              if (state.syncFailed) Text(l.syncError),
              if (state.synced case final synced?)
                Text(
                  '${l.synced} ${synced.toLocal().toString().split('.').first}',
                ),
              if (state.configured)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.autoSync),
                  value: state.automatic,
                  onChanged: (value) => device.run(Command.automatic(value)),
                ),
              Wrap(
                spacing: 6,
                children: [
                  TextButton(onPressed: widget.setup, child: Text(l.setup)),
                  if (state.configured) ...[
                    TextButton(
                      onPressed: widget.restore,
                      child: Text(l.restore),
                    ),
                    TextButton(
                      onPressed: profile == null
                          ? null
                          : () => _confirm(
                              context,
                              l.backup,
                              Command.backup,
                              warning: l.overwrite,
                            ),
                      child: Text(l.backup),
                    ),
                    TextButton(
                      onPressed: () =>
                          _confirm(context, l.forget, Command.forget),
                      child: Text(l.forget),
                    ),
                  ],
                ],
              ),
            ]),
        ],
      ),
    );
  }
}
