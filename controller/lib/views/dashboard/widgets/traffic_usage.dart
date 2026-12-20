import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/providers/app.dart';
import 'package:funclash_controller/views/dashboard/widget_metrics.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TrafficUsage extends StatelessWidget {
  const TrafficUsage({super.key});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 2),
      child: RepaintBoundary(
        child: CommonCard(
          radius: DashboardWidgetMetrics.radiusOf(context),
          infoPadding: DashboardWidgetMetrics.paddingOf(
            context,
          ).copyWith(bottom: 0),
          info: Info(
            label: appLocalizations.trafficUsage,
            glyph: AppGlyphs.dataUsage,
          ),
          inert: true,
          child: Consumer(
            builder: (_, ref, _) {
              final totalTraffic = ref.watch(totalTrafficProvider);
              return _TrafficUsageBody(
                up: totalTraffic.up,
                down: totalTraffic.down,
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TrafficUsageBody extends StatelessWidget {
  const _TrafficUsageBody({required this.up, required this.down});

  final num up;
  final num down;

  Widget _buildTotal(BuildContext context, BoxConstraints constraints) {
    if (constraints.maxWidth < 56.ap) return const SizedBox.shrink();
    final total = (up + down).traffic;
    return FractionallySizedBox(
      widthFactor: 0.58,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '${total.value} ${total.unit}',
          semanticsLabel:
              '${context.appLocalizations.totalTraffic} ${total.show}',
          style: DashboardWidgetMetrics.valueStyleOf(context),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final upColor = context.colorScheme.tertiary;
    final downColor = context.colorScheme.primary;
    final labels = context.appLocalizations;
    return Padding(
      padding: DashboardWidgetMetrics.paddingOf(context).copyWith(top: 0),
      child: Column(
        spacing: 4,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Center(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      DonutChart(
                        data: [
                          DonutChartData(
                            value: down.toDouble(),
                            color: downColor,
                          ),
                          DonutChartData(value: up.toDouble(), color: upColor),
                        ],
                      ),
                      LayoutBuilder(builder: _buildTotal),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _TrafficDataItem(
            glyph: AppGlyphs.arrowDown,
            color: downColor,
            label: labels.download,
            value: down,
          ),
          _TrafficDataItem(
            glyph: AppGlyphs.arrowUp,
            color: upColor,
            label: labels.upload,
            value: up,
          ),
        ],
      ),
    );
  }
}

class _TrafficDataItem extends StatelessWidget {
  const _TrafficDataItem({
    required this.glyph,
    required this.color,
    required this.label,
    required this.value,
  });

  final Glyph glyph;
  final Color color;
  final String label;
  final num value;

  @override
  Widget build(BuildContext context) {
    final amount = value.traffic;
    return Semantics(
      label: '$label ${amount.show}',
      excludeSemantics: true,
      child: Row(
        spacing: 4,
        children: [
          GlyphIcon(glyph, color: color, size: 16),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${amount.value} ${amount.unit}',
                  style: context.textTheme.labelLarge?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
