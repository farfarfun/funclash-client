import 'package:funclash_controller/common/shape.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/widgets/emoji_text.dart';
import 'package:material_ui/material_ui.dart';

class ConnectionSummary extends StatelessWidget {
  const ConnectionSummary({
    super.key,
    required this.device,
    required this.status,
    required this.running,
    required this.action,
    required this.onAction,
    required this.profileLabel,
    required this.profile,
    required this.onProfile,
    required this.group,
    required this.node,
    required this.onNode,
  });

  static String subscriptionLabel({
    required DateTime now,
    required DateTime? expires,
    required double? usage,
    required String normal,
    required String expired,
    required String soon,
    required String low,
  }) => switch (expires) {
    final end? when !end.isAfter(now) => expired,
    final end? when end.difference(now) <= const Duration(days: 3) => soon,
    _ when usage != null && usage > 0.9 => low,
    _ => normal,
  };

  final String device;
  final String status;
  final bool running;
  final String action;
  final VoidCallback onAction;
  final String profileLabel;
  final String? profile;
  final VoidCallback onProfile;
  final String? group;
  final String? node;
  final VoidCallback onNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final ink = running
        ? (dark ? colors.onSurface : colors.onPrimary)
        : colors.onSurface;
    final base = running
        ? (dark
            ? Color.lerp(colors.primaryContainer, colors.surface, 0.45)!
            : colors.primary)
        : colors.surfaceContainerHigh;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final toggle = FilledButton(
      onPressed: onAction,
      style: running
          ? FilledButton.styleFrom(backgroundColor: ink, foregroundColor: base)
          : null,
      child: Text(action),
    );
    final identity = Row(
      spacing: 12,
      children: [
        GlyphIcon(running ? AppGlyphs.checkCircle : AppGlyphs.devices,
            size: 32, color: ink),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(status, style: theme.textTheme.titleLarge?.copyWith(
                  color: ink, fontWeight: FontWeight.w700,
                )),
              ),
              Text(device, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: ink)),
            ],
          ),
        ),
      ],
    );
    Widget link(Glyph icon, String label, String value, VoidCallback onTap) {
      return Material(
        color: ink.withValues(alpha: running ? 0.08 : 0.06),
        shape: AppShape.md,
        child: InkWell(
          customBorder: AppShape.md,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              spacing: 6,
              children: [
                if (MediaQuery.sizeOf(context).width >= 600)
                  GlyphIcon(icon, color: ink, size: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(color: ink)),
                      EmojiText(value, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(color: ink)),
                    ],
                  ),
                ),
                GlyphIcon(AppGlyphs.chevronForward, size: 16, color: ink),
              ],
            ),
          ),
        ),
      );
    }

    final links = [
      if (profile != null) link(AppGlyphs.profiles, profileLabel, profile!, onProfile),
      if (group != null && node != null)
        link(AppGlyphs.proxies, group!, node!, onNode),
    ];
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: AppShape.xl,
        gradient: LinearGradient(
          colors: [base, Color.lerp(base, colors.secondary, dark ? 0.08 : 0.2)!],
          end: Alignment.bottomRight,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 850 * scale;
            final stack = box.maxWidth < 290 * scale;
            final controls = stack
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12, children: [identity, toggle])
                : Row(spacing: 12, children: [
                    Expanded(child: identity),
                    ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth * 0.45), child: toggle),
                  ]);
            if (links.isEmpty) return controls;
            final details = box.maxWidth < 288 * scale
                ? Column(spacing: 8, children: links)
                : Row(spacing: 10, children: [
                    for (final item in links) Expanded(child: item),
                  ]);
            if (wide) {
              return Row(spacing: 24, children: [
                Expanded(flex: 2, child: controls),
                Expanded(flex: 3, child: details),
              ]);
            }
            return Column(spacing: 14, children: [controls, details]);
          },
        ),
      ),
    );
  }
}
