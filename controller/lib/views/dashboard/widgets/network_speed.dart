import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/providers/app.dart';
import 'package:funclash_controller/views/dashboard/widget_metrics.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _minSpeedScale = 8 * 1024.0;

class NetworkSpeed extends StatelessWidget {
  const NetworkSpeed({super.key});

  @override
  Widget build(BuildContext context) {
    final labels = context.appLocalizations;
    final padding = DashboardWidgetMetrics.paddingOf(context);
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 2),
      child: RepaintBoundary(
        child: CommonCard(
          radius: DashboardWidgetMetrics.radiusOf(context),
          info: Info(label: labels.networkSpeed, glyph: AppGlyphs.speed),
          infoPadding: padding.copyWith(bottom: 0),
          inert: true,
          child: Consumer(
            builder: (_, ref, _) {
              final traffics = ref.watch(trafficsProvider);
              final current = traffics.list.safeLast(const Traffic());
              return Column(
                children: [
                  Padding(
                    padding: padding.copyWith(top: 10, bottom: 8),
                    child: Row(
                      spacing: 12,
                      children: [
                        Expanded(
                          child: _Speed(
                            label: labels.download,
                            glyph: AppGlyphs.arrowDown,
                            color: context.colorScheme.primary,
                            rate: current.down.traffic,
                          ),
                        ),
                        Expanded(
                          child: _Speed(
                            label: labels.upload,
                            glyph: AppGlyphs.arrowUp,
                            color: context.colorScheme.tertiary,
                            rate: current.up.traffic,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: LineChart(
                      values: [
                        for (final traffic in traffics.list)
                          traffic.speed.toDouble(),
                      ],
                      revision: traffics.revision,
                      capacity: traffics.maxLength,
                      minScale: _minSpeedScale,
                      color: context.colorScheme.primary,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Speed extends StatelessWidget {
  const _Speed({
    required this.label,
    required this.glyph,
    required this.color,
    required this.rate,
  });

  final String label;
  final Glyph glyph;
  final Color color;
  final TrafficShow rate;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label ${rate.show}/s',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          Row(
            spacing: 4,
            children: [
              GlyphIcon(glyph, size: 16, color: color),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.labelMedium?.copyWith(color: color),
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              TextSpan(
                text: rate.value,
                children: [
                  TextSpan(
                    text: ' ${rate.unit}/s',
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              style: context.textTheme.headlineSmall?.copyWith(
                height: 1.1,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
