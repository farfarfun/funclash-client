import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:funclash_controller/common/datetime.dart';
import 'package:funclash_controller/common/shape.dart';
import 'package:funclash_controller/common/subscription_quota.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:material_ui/material_ui.dart';

typedef ProfileCardLabels = ({
  String used,
  String expired,
  String soon,
  String low,
  String exhausted,
  String expiry,
  String updated,
});

class ProfileCardContent extends ConsumerWidget {
  const ProfileCardContent({
    super.key,
    required this.selected,
    required this.source,
    required this.title,
    required this.action,
    required this.updated,
    required this.amount,
    required this.usage,
    required this.expires,
    required this.labels,
  });

  final bool selected;
  final Widget source;
  final Widget title;
  final Widget? action;
  final Widget? updated;
  final String? amount;
  final double? usage;
  final DateTime? expires;
  final ProfileCardLabels labels;

  static const _header = 40.0;
  static const _gap = 6.0;
  static const _track = 5.0;
  static const _badgeInsets = EdgeInsets.symmetric(horizontal: 8, vertical: 2);

  static double heightFor({
    required double width,
    required Size Function(Text) measure,
    required TextStyle? style,
    required ProfileCardLabels labels,
    required String ageSample,
    required bool hasSubscriptions,
  }) {
    final line = max(16.0, measure(Text('X', style: style)).height);
    if (!hasSubscriptions) return _header + _gap + line;
    final bold = style?.copyWith(fontWeight: FontWeight.w600);
    double textWidth(String text) => measure(Text(text, style: bold)).width;
    final badgeWidth =
        _badgeInsets.horizontal +
        [
          labels.expired,
          labels.soon,
          labels.low,
          labels.exhausted,
        ].map(textWidth).reduce(max);
    final amountWidth = textWidth('1023.9GB / 1023.9GB');
    final metaWidth =
        textWidth('0000-00-00') + textWidth(ageSample) + 2 * (14 + 4);
    final extraRows =
        (width < amountWidth + _gap + badgeWidth ? 1 : 0) +
        (width < badgeWidth ? 1 : 0) +
        (width < metaWidth + _gap ? 1 : 0);
    return _header +
        3 * _gap +
        _track +
        _badgeInsets.vertical +
        2 * line +
        extraRows * (line + _gap);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final amount = this.amount;
    final usage = this.usage;
    final expires = this.expires;
    final notice = expires == null && usage == null
        ? null
        : ref.watch(subscriptionNotice((expires: expires, usage: usage))).value;
    final exhausted = usage == 1;
    final critical = exhausted || notice == 'expired';
    final warning = notice == 'low' || notice == 'soon';
    final color = critical
        ? colors.error
        : warning
        ? colors.tertiary
        : colors.primary;
    final alert = switch (notice) {
      'expired' => labels.expired,
      _ when exhausted => labels.exhausted,
      'low' => labels.low,
      'soon' => labels.soon,
      _ => null,
    };
    final badge =
        alert ??
        (usage == null ? null : '${(usage * 100).round().clamp(0, 99)}%');
    final style = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: _gap,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 8,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                source,
                if (selected)
                  Positioned(
                    bottom: -2,
                    right: -2,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: colors.surface,
                          shape: AppShape.circle,
                        ),
                        child: GlyphIcon(
                          AppGlyphs.checkCircle,
                          size: 16,
                          color: colors.primary,
                          fill: 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            Expanded(child: title),
            if (action != null)
              SizedBox.square(dimension: _header, child: action),
          ],
        ),
        if (amount != null)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: _gap,
            children: [
              Text(
                amount,
                style: style?.copyWith(
                  color: usage == null
                      ? colors.onSurfaceVariant
                      : colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (badge != null)
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: color.withValues(alpha: 0.12),
                    shape: AppShape.full,
                  ),
                  child: Padding(
                    padding: _badgeInsets,
                    child: Text(
                      badge,
                      semanticsLabel: alert ?? '${labels.used} $badge',
                      style: style?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        if (usage != null)
          ExcludeSemantics(
            child: LinearProgressIndicator(
              minHeight: _track,
              value: usage,
              color: color,
              backgroundColor: color.withValues(alpha: 0.15),
            ),
          ),
        if (expires != null || updated != null)
          Wrap(
            alignment: expires == null
                ? WrapAlignment.end
                : WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: _gap,
            children: [
              if (expires != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    GlyphIcon(
                      AppGlyphs.clock,
                      size: 14,
                      color: colors.onSurfaceVariant,
                    ),
                    Text(
                      expires.show,
                      semanticsLabel: '${labels.expiry} ${expires.show}',
                      style: style,
                    ),
                  ],
                ),
              if (updated != null)
                Semantics(
                  label: labels.updated,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      GlyphIcon(
                        AppGlyphs.sync,
                        size: 14,
                        color: colors.onSurfaceVariant,
                      ),
                      updated!,
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
