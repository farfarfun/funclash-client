import 'package:funclash/common/common.dart';
import 'package:funclash/common/service_probe.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/features/features.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/providers/outbound_ip.dart';
import 'package:funclash/providers/routed_probe.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/dashboard/probe_start_hold.dart';
import 'package:funclash/views/dashboard/widget_metrics.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class NetworkDetection extends ConsumerStatefulWidget {
  const NetworkDetection({super.key});

  @override
  ConsumerState<NetworkDetection> createState() => _NetworkDetectionState();
}

class _NetworkDetectionState extends ConsumerState<NetworkDetection>
    with ProbeStartHold<NetworkDetection> {
  late final OutboundIpProbe _probe;

  @override
  void initState() {
    super.initState();
    _probe = ref.read(outboundIpProbeProvider.notifier)..watch(routedOutbound);
  }

  @override
  void dispose() {
    _probe.unwatch(routedOutbound);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final entry = ref.watch(
      outboundIpProbeProvider.select((state) => state.entryOf(routedOutbound)),
    );
    final ipInfo = entry.value;
    final failed = shownPhase(entry) == ProbePhase.failed;
    final emojiTextStyle = context.textTheme.titleMedium?.toLight.copyWith(
      fontFamily: FontFamily.twEmoji.value,
    );
    final textScale = DashboardWidgetMetrics.textScaleOf(context);
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 1),
      child: CommonCard(
        radius: DashboardWidgetMetrics.radiusOf(context),
        inert: !failed,
        onPressed: failed ? () => _probe.retry(routedOutbound) : null,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              height: globalState.measure.titleMediumHeight * textScale + 16,
              padding: DashboardWidgetMetrics.paddingOf(
                context,
              ).copyWith(bottom: 0),
              child: Row(
                mainAxisSize: MainAxisSize.max,
                children: [
                  ipInfo != null
                      ? Text(
                          ipInfo.countryCode.countryFlagEmoji,
                          style: emojiTextStyle,
                        )
                      : GlyphIcon(
                          AppGlyphs.networkCheck,
                          color: context.colorScheme.primary,
                        ),
                  const SizedBox(width: InfoHeader.glyphGap),
                  Flexible(
                    flex: 1,
                    child: TooltipText(
                      text: Text(
                        appLocalizations.networkDetection,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.sectionHeaderStyle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  AspectRatio(
                    aspectRatio: 1,
                    child: IconButton(
                      tooltip: appLocalizations.tip,
                      padding: EdgeInsets.zero,
                      onPressed: () {
                        dialogs.showMessage(
                          title: appLocalizations.tip,
                          message: TextSpan(
                            text: appLocalizations.detectionTip,
                          ),
                          cancelable: false,
                        );
                      },
                      icon: GlyphIcon(
                        size: 16.ap,
                        AppGlyphs.info,
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: DashboardWidgetMetrics.paddingOf(
                context,
              ).copyWith(top: 0),
              child: SizedBox(
                height: globalState.measure.bodyMediumHeight * textScale + 2,
                child: FadeThroughBox(
                  child: ipInfo != null
                      ? IpQualityText(
                          ip: ipInfo.ip,
                          openDetails: true,
                          style: context.textTheme.bodyMedium?.adjustSize(1),
                        )
                      : failed
                      ? Text(
                          'Timeout',
                          style: context.textTheme.bodyMedium
                              ?.copyWith(color: context.colorScheme.error)
                              .adjustSize(1),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      : Container(
                          padding: const EdgeInsets.all(2),
                          child: const AspectRatio(
                            aspectRatio: 1,
                            child: CommonCircleLoading(),
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
