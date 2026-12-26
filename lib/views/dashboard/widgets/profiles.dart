import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/dashboard/widget_metrics.dart';
import 'package:funclash/views/profiles/add.dart';
import 'package:funclash/views/profiles/custom/custom.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:funclash_controller/views/dashboard/widgets/profile_usage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'profile_detail.dart';

class ProfilesCard extends ConsumerWidget {
  const ProfilesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final profile = ref.watch(currentProfileProvider);
    final canSwitch = ref.watch(
      profilesProvider.select((profiles) => profiles.length > 1),
    );
    final colorScheme = context.colorScheme;
    final textScale = DashboardWidgetMetrics.textScaleOf(context);
    final padding = DashboardWidgetMetrics.paddingOf(context);
    final info = profile?.subscriptionInfo;
    final usage = info?.usage;
    final inset = usage == null ? padding.top : padding.top / 2;
    return SizedBox(
      height: DashboardWidgetMetrics.heightOf(context, 1),
      child: CommonCard(
        radius: DashboardWidgetMetrics.radiusOf(context),
        onPressed: switch (profile) {
          null => () => showAddProfilePage(context),
          Profile(type: ProfileType.custom, :final id) =>
            () => showCustomProfileSheet(context, id),
          _ => () => showProfileDetailSheet(context),
        },
        child: Column(
          children: [
            Container(
              height:
                  globalState.measure.titleMediumHeight * textScale + inset + 2,
              padding: padding.copyWith(top: inset, bottom: 0),
              child: Row(
                children: [
                  GlyphIcon(AppGlyphs.profiles, color: colorScheme.primary),
                  const SizedBox(width: InfoHeader.glyphGap),
                  Expanded(
                    child: TooltipText(
                      text: Text(
                        appLocalizations.profiles,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.sectionHeaderStyle,
                      ),
                    ),
                  ),
                  if (canSwitch) ...[
                    const SizedBox(width: 2),
                    AspectRatio(
                      aspectRatio: 1,
                      child: IconButton.filledTonal(
                        tooltip: appLocalizations.switchProfile,
                        padding: EdgeInsets.zero,
                        style: IconButton.styleFrom(
                          backgroundColor: colorScheme.surfaceContainerHighest,
                          foregroundColor: colorScheme.onSurfaceVariant,
                        ),
                        onPressed: () => _showPicker(context),
                        icon: GlyphIcon(AppGlyphs.picker, size: 16.ap, fill: 1),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: Container(
                padding: padding.copyWith(
                  top: 0,
                  bottom: usage == null ? inset : 0,
                ),
                alignment: usage == null
                    ? AlignmentDirectional.bottomStart
                    : AlignmentDirectional.centerStart,
                child: profile == null
                    ? Text(
                        appLocalizations.addProfile,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodyMedium?.toLight.adjustSize(
                          1,
                        ),
                      )
                    : NameText(
                        profile.realLabel,
                        style: context.textTheme.bodyMedium?.adjustSize(1),
                      ),
              ),
            ),
            if (usage != null && info != null)
              Padding(
                padding: padding.copyWith(top: 0, bottom: inset),
                child: ProfileUsage(
                  usage: usage,
                  label: appLocalizations.quotaUsed,
                  amount:
                      '${(info.upload + info.download).traffic.show} / '
                      '${info.total.traffic.show}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

void _showPicker(BuildContext context) {
  showSheet<void>(
    context: context,
    builder: (_) => const _ProfilePickerSheet(),
  );
}

class _ProfilePickerSheet extends ConsumerWidget {
  const _ProfilePickerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(profilesProvider);
    final currentId = ref.watch(currentProfileIdProvider);
    void select(int? profileId) {
      if (profileId != null) {
        globalState.safeRun(
          () => ref
              .read(profilesActionProvider.notifier)
              .activateProfile(profileId),
        );
      }
      Navigator.of(context).pop();
    }

    return CommonScaffold(
      title: context.appLocalizations.switchProfile,
      body: RadioGroup<int>(
        groupValue: currentId,
        onChanged: select,
        child: ListView.builder(
          shrinkWrap: true,
          padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 16),
          itemCount: profiles.length,
          itemBuilder: (context, index) {
            final profile = profiles[index];
            return ItemPositionProvider(
              position: ItemPosition.get(index, profiles.length),
              child: ListItem.radio(
                value: profile.id,
                onTap: () => select(profile.id),
                title: NameText(profile.realLabel),
              ),
            );
          },
        ),
      ),
    );
  }
}
