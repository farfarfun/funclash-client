import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/providers/app.dart';
import 'package:funclash_controller/providers/config.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/views/dashboard/widget_metrics.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class IntranetIP extends StatelessWidget {
  const IntranetIP({super.key});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 1),
      child: CommonCard(
        radius: DashboardWidgetMetrics.radiusOf(context),
        infoPadding: DashboardWidgetMetrics.paddingOf(
          context,
        ).copyWith(bottom: 0),
        info: Info(
          label: appLocalizations.intranetIP,
          glyph: AppGlyphs.devices,
        ),
        inert: true,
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
                    final hideIp = ref.watch(
                      appSettingProvider.select((state) => state.hideIp),
                    );
                    if (hideIp) {
                      return Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          '••••',
                          semanticsLabel: appLocalizations.hideIp,
                          style: DashboardWidgetMetrics.valueStyleOf(context),
                        ),
                      );
                    }
                    final localIp = ref.watch(localIpProvider) ?? '';
                    return FadeThroughBox(
                      child: TooltipText(
                        text: Text(
                          localIp.isNotEmpty
                              ? localIp
                              : appLocalizations.noNetwork,
                          style: DashboardWidgetMetrics.valueStyleOf(context),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
