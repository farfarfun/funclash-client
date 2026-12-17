import 'dart:async';

import 'package:flutter/material.dart';

import '../common/shape.dart';
import '../icons/glyph.dart';
import '../l10n/generated/strings.dart';

export '../common/shape.dart';
export '../icons/glyph.dart';
export '../l10n/generated/strings.dart';

enum Section {
  dashboard(AppGlyphs.dashboard),
  proxies(AppGlyphs.proxies),
  profiles(AppGlyphs.profiles),
  connections(AppGlyphs.connections),
  tools(AppGlyphs.tools),
  devices(AppGlyphs.devices);

  const Section(this.icon);
  final AppGlyphs icon;
  String label(Strings l) => switch (this) {
    dashboard => l.dashboard,
    proxies => l.proxies,
    profiles => l.profiles,
    connections => l.connections,
    tools => l.tools,
    devices => l.devices,
  };
}

String bytes(int value) {
  var n = value.toDouble();
  var index = 0;
  const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
  while (n >= 1024 && index < units.length - 1) {
    n /= 1024;
    index++;
  }
  return '${n.toStringAsFixed(index == 0 || n >= 100 || n == n.round() ? 0 : 1)} ${units[index]}';
}

class RunTime extends StatefulWidget {
  const RunTime(this.started, {super.key});
  final int started;
  @override
  State<RunTime> createState() => _RunTimeState();
}

class _RunTimeState extends State<RunTime> {
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = Duration(
      milliseconds: (DateTime.now().millisecondsSinceEpoch - widget.started)
          .clamp(0, 8640000000000000),
    );
    return Text(
      [
        duration.inHours,
        duration.inMinutes % 60,
        duration.inSeconds % 60,
      ].map((n) => n.toString().padLeft(2, '0')).join(':'),
      maxLines: 1,
    );
  }
}

class PanelPage extends StatelessWidget {
  const PanelPage({
    super.key,
    required this.title,
    this.actions = const [],
    this.floating,
    required this.child,
  });
  final String title;
  final List<Widget> actions;
  final Widget? floating;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 700;
    return Column(
      children: [
        SizedBox(
          height: 64,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (actions.isNotEmpty)
                Material(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  shape: AppShape.pill,
                  child: IconButtonTheme(
                    data: IconButtonThemeData(
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(40),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: Theme.of(context)
                            .colorScheme
                            .onPrimaryContainer,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: actions,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Padding(padding: const EdgeInsets.only(top: 12), child: child),
              if (floating != null)
                Positioned(right: 0, bottom: phone ? 8 : 16, child: floating!),
            ],
          ),
        ),
      ],
    );
  }
}

class TileSurface extends StatelessWidget {
  const TileSurface({
    super.key,
    this.onTap,
    this.selected = false,
    required this.child,
  });
  final VoidCallback? onTap;
  final bool selected;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final border = AppShape.surface.copyWith(
      side: BorderSide(
        color: selected ? colors.primary : colors.outlineVariant,
        width: selected ? 2 : 1,
      ),
    );
    return Material(
      shape: border,
      color: selected
          ? colors.surfaceContainerLow
          : colors.surfaceContainerLowest,
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? child
          : InkWell(customBorder: border, onTap: onTap, child: child),
    );
  }
}

class ActionButton extends StatelessWidget {
  const ActionButton(this.label, this.icon, this.action, {super.key});
  final String label;
  final AppGlyphs icon;
  final VoidCallback? action;
  @override
  Widget build(BuildContext context) => FilledButton.icon(
    icon: GlyphIcon(icon, size: 22),
    label: Text(label),
    onPressed: action,
    style: FilledButton.styleFrom(
      minimumSize: const Size(48, 56),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      shape: AppShape.card,
    ),
  );
}

Future<T?> choose<T>(
  BuildContext context,
  String title,
  Map<T, String> options,
) => showDialog<T>(
  context: context,
  builder: (ctx) => SimpleDialog(
    shape: AppShape.surface,
    title: Text(title),
    children: [
      for (final entry in options.entries)
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, entry.key),
          child: Text(entry.value),
        ),
    ],
  ),
);
