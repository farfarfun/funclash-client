import 'package:funclash/common/common.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/providers/app.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/dashboard/widget_metrics.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class RunTimeCard extends StatelessWidget {
  const RunTimeCard({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 1),
      child: RepaintBoundary(
        child: CommonCard(
          radius: DashboardWidgetMetrics.radiusOf(context),
          infoPadding: DashboardWidgetMetrics.paddingOf(
            context,
          ).copyWith(bottom: 0),
          info: Info(
            label: context.appLocalizations.runTime,
            glyph: AppGlyphs.history,
          ),
          onPressed: () {},
          child: Container(
            padding: DashboardWidgetMetrics.paddingOf(context).copyWith(top: 0),
            child: Column(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                SizedBox(
                  height:
                      globalState.measure.bodyMediumHeight *
                          DashboardWidgetMetrics.textScaleOf(context) +
                      2,
                  child: Consumer(
                    builder: (_, ref, _) {
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          getTimeText(ref.watch(runTimeProvider)),
                          style: DashboardWidgetMetrics.valueStyleOf(context),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
