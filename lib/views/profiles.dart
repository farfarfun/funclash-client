import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../remote/device.dart';
import '../remote/protocol.dart';
import 'chrome.dart';
import 'forms.dart';

class Profiles extends StatefulWidget {
  const Profiles({super.key, required this.device});
  final Device device;
  @override
  State<Profiles> createState() => _ProfilesState();
}

class _ProfilesState extends State<Profiles> {
  bool sorted = false;
  bool updating = false;
  Device get device => widget.device;
  Future<void> _manage(Subscription sub) async {
    final l = Strings.of(context)!;
    final result = await choose(context, sub.label, {
      'refresh': l.refresh,
      'remove': l.remove,
    });
    if (!mounted || result == null) return;
    if (result == 'refresh') {
      await device.run(Command.refresh(sub.id));
    } else if (await confirm(context, l.remove, [sub.label]) && mounted) {
      await device.run(Command.remove(sub.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = Strings.of(context)!;
    final state = device.status!;
    final c = Theme.of(context).colorScheme;
    final profiles = state.profiles.toList();
    if (sorted) profiles.sort((a, b) => a.label.compareTo(b.label));
    final busy = updating || device.busy;
    return PanelPage(
      title: l.profiles,
      actions: [
        IconButton(
          onPressed: busy || profiles.isEmpty
              ? null
              : () async {
                  setState(() => updating = true);
                  try {
                    for (final sub in profiles) {
                      if (!mounted || !device.online) break;
                      await device.run(Command.refresh(sub.id));
                    }
                  } finally {
                    if (mounted) setState(() => updating = false);
                  }
                },
          tooltip: l.refresh,
          icon: const GlyphIcon(AppGlyphs.refresh),
        ),
        IconButton(
          onPressed: () => setState(() => sorted = !sorted),
          tooltip: l.sort,
          icon: GlyphIcon(AppGlyphs.sort, color: sorted ? c.primary : null),
        ),
      ],
      floating: ActionButton(
        l.addConfig,
        AppGlyphs.add,
        busy
            ? null
            : () async {
                final data = await input(context, Entry.profile);
                if (mounted && data != null)
                  await device.run(Command.subscribe(data.first, data.last));
              },
      ),
      child: profiles.isEmpty
          ? Center(child: Text(l.notConfigured))
          : GridView.builder(
              padding: const EdgeInsets.only(bottom: 90),
              itemCount: profiles.length,
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 430,
                mainAxisExtent:
                    76 * MediaQuery.textScalerOf(context).scale(14) / 14,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
              ),
              itemBuilder: (_, i) {
                final profile = profiles[i];
                final q = profile.quota;
                final total = q?['total'] as int? ?? 0;
                final used =
                    (q?['upload'] as int? ?? 0) + (q?['download'] as int? ?? 0);
                final expiry = q?['expire'] as int? ?? 0;
                final expiryDate = expiry > 0 && expiry < 253402300800
                    ? DateTime.fromMillisecondsSinceEpoch(expiry * 1000)
                    : null;
                final time = profile.updated;
                final selected = profile.id == state.active;
                return GestureDetector(
                  onSecondaryTap: busy ? null : () => _manage(profile),
                  onLongPress: busy ? null : () => _manage(profile),
                  child: TileSurface(
                    selected: selected,
                    onTap: busy
                        ? null
                        : () => selected
                              ? _manage(profile)
                              : device.run(Command.activate(profile.id)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 9,
                        horizontal: 13,
                      ),
                      child: Row(
                        children: [
                          SizedBox.square(
                            dimension: 40,
                            child: Material(
                              color: c.secondaryContainer,
                              shape: AppShape.control,
                              child: GlyphIcon(
                                AppGlyphs.cloud,
                                color: c.primary,
                                size: 27,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        profile.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                    if (expiryDate != null) ...[
                                      const SizedBox(width: 6),
                                      Material(
                                        shape: AppShape.pill,
                                        color: c.secondaryContainer,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 1,
                                          ),
                                          child: Text(
                                            DateFormat('yyyy-MM-dd')
                                                .format(expiryDate),
                                            style: TextStyle(
                                              fontSize: 11,
                                              color:
                                                  expiryDate.isBefore(
                                                    DateTime.now(),
                                                  )
                                                  ? c.error
                                                  : c.primary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        total > 0
                                            ? '${bytes(used)} / ${bytes(total)}'
                                            : selected
                                            ? l.active
                                            : '',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: c.onSurfaceVariant,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (time != null)
                                      Text(
                                        DateFormat('MM-dd HH:mm').format(
                                          DateTime.fromMillisecondsSinceEpoch(
                                            time,
                                          ),
                                        ),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: c.onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                                if (total > 0) ...[
                                  const SizedBox(height: 3),
                                  ClipRSuperellipse(
                                    borderRadius: AppRadius.pill,
                                    child: LinearProgressIndicator(
                                      value: (used / total).clamp(0.0, 1.0),
                                      minHeight: 4,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
