import 'dart:async';

import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/providers/providers.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:funclash_controller/common/refresh_subscriptions.dart';
import 'package:funclash_controller/widgets/profile_card_content.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'add.dart';
import 'edit.dart';

class ProfilesView extends ConsumerStatefulWidget {
  const ProfilesView({super.key});

  @override
  ConsumerState<ProfilesView> createState() => _ProfilesViewState();
}

class _ProfilesViewState extends ConsumerState<ProfilesView> {
  int? _remaining;

  Future<void> _updateProfiles(List<Profile> profiles) async {
    if (_remaining != null) return;
    final client = panelCoreClient;
    final sameSession = client.sessionGuard();
    bool valid() => mounted && client == panelCoreClient && sameSession();
    final l = context.appLocalizations;
    final action = ref.read(profilesActionProvider.notifier);
    try {
      final done = await refreshSubscriptions(
        profiles.where((p) => p.type == ProfileType.url),
        valid: valid,
        remaining: (count) => setState(() => _remaining = count),
        update: (original) async {
          final item = ref.read(profilesProvider).getProfile(original.id);
          if (item == null ||
              item.type != ProfileType.url ||
              item.url != original.url ||
              item.lastUpdateDate != original.lastUpdateDate ||
              ref.read(isUpdatingProvider(item.updatingKey))) {
            return false;
          }
          await action.updateProfile(item, showLoading: true);
          return true;
        },
        retry: (failed) async {
          final failures = [
            for (final (profile, error) in failed)
              UpdatingMessage(
                label: profile.realLabel,
                message: userFacingErrorMessage(error, l),
              ),
          ];
          final again = await dialogs.showMessage(
            title: l.failedCount(failures.length),
            message: TextSpan(
              text: failures.take(5).map((f) => '${f.label} · ${f.message}').join('\n'),
            ),
            confirmText: l.retry,
            cancelText: l.view,
          );
          if (valid() && again == false) await dialogs.showFailureDetails(failures);
          return again == true;
        },
      );
      if (valid() && done) dialogs.showNotifier('${l.update} · ${l.hostDone}');
    } finally {
      if (mounted) setState(() => _remaining = null);
    }
  }

  List<IconButtonData> _buildActions(List<Profile> profiles) {
    return profiles.isNotEmpty
        ? [
            if (profiles.any((p) => p.type == ProfileType.url))
              IconButtonData(
                glyph: AppGlyphs.sync,
                isLoading: _remaining != null,
                onPressed: _remaining == null
                    ? () => _updateProfiles(profiles)
                    : null,
                tooltip: context.appLocalizations.update,
              ),
            IconButtonData(
              glyph: AppGlyphs.sort,
              onPressed: () {
                showSheet(
                  context: context,
                  builder: (_) {
                    return ReorderableProfilesSheet(profiles: profiles);
                  },
                );
              },
              tooltip: context.appLocalizations.profilesSort,
            ),
          ]
        : [];
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (_, ref, _) {
        final appLocalizations = context.appLocalizations;
        final isLoading = ref.watch(loadingProvider(LoadingTag.profiles));
        final state = ref.watch(profilesStateProvider);
        final spacing = cardSpacing;
        return CommonScaffold(
          isLoading: isLoading,
          title: appLocalizations.profiles,
          titleWidget: (_remaining ?? 0) == 0
              ? null
              : Semantics(
                  liveRegion: true,
                  child: Text(
                    appLocalizations.refreshRemaining(_remaining!),
                    style: context.textTheme.titleSmall,
                    softWrap: true,
                    maxLines: 2,
                  ),
                ),
          primaryAction: state.profiles.isEmpty
              ? null
              : IconButtonData(
                  glyph: AppGlyphs.addCircle,
                  onPressed: showAddProfilePage,
                  tooltip: appLocalizations.addProfile,
                ),
          iconActions: _buildActions(state.profiles),
          foldPrimaryAction: true,
          body: NullStatusSwitcher(
            isEmpty: state.profiles.isEmpty,
            nullStatus: NullStatus(
              label: appLocalizations.nullTip(appLocalizations.profiles),
              description: appLocalizations.nullProfileDesc,
              illustration: NullStatusIllustration.profile,
              action: ElasticButton(
                child: FilledButton.tonalIcon(
                  onPressed: showAddProfilePage,
                  icon: const GlyphIcon(AppGlyphs.addCircle, fill: 1),
                  label: Text(appLocalizations.addProfile),
                ),
              ),
            ),
            child: _ProfilesGrid(
              profiles: state.profiles,
              currentProfileId: state.currentProfileId,
              spacing: spacing,
            ),
          ),
        );
      },
    );
  }
}

ProfileCardLabels _profileLabels(BuildContext context) {
  final l = context.appLocalizations;
  return (
    used: l.quotaUsed,
    expired: l.subscriptionExpired,
    soon: l.expiresSoon,
    low: l.quotaLow,
    exhausted: l.quotaExhausted,
    expiry: l.expireTime,
    updated: l.lastUpdated,
  );
}

class _ProfilesGrid extends ConsumerStatefulWidget {
  const _ProfilesGrid({
    required this.profiles,
    required this.currentProfileId,
    required this.spacing,
  });

  final List<Profile> profiles;
  final int? currentProfileId;
  final double spacing;

  @override
  ConsumerState<_ProfilesGrid> createState() => _ProfilesGridState();
}

class _ProfilesGridState extends ConsumerState<_ProfilesGrid> {
  static const _horizontalPadding = 16.0;

  late final ScrollController _controller;
  var _revealed = false;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_revealed || !PageActivityScope.isActiveOf(context)) {
      return;
    }
    _revealed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealSelected());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  EdgeInsets get _padding => EdgeInsets.only(
    left: _horizontalPadding,
    right: _horizontalPadding,
    top: context.contentTopPadding,
    bottom: 16 + BottomInsetScope.of(context),
  );

  int _columnsFor(double width) => getProfilesColumns(
    width - _horizontalPadding * 2,
    spacing: widget.spacing,
    minItemWidth: profileItemMinWidth.ap,
  );

  double _heightFor(double width) {
    final columns = _columnsFor(width);
    final cardWidth =
        (width - _horizontalPadding * 2 - (columns - 1) * widget.spacing) /
        columns;
    return 2 * listRowVerticalPadding +
        ProfileCardContent.heightFor(
          width: cardWidth - 2 * SourceIcon.inset,
          measure: globalState.measure.computeTextSize,
          style: context.textTheme.bodySmall,
          labels: _profileLabels(context),
          ageSample: context.appLocalizations.minutesAgoShort(59),
          hasSubscriptions: widget.profiles.any(
            (p) => p.type == ProfileType.url,
          ),
        );
  }

  void _revealSelected() {
    if (!mounted || !_controller.hasClients) {
      return;
    }
    final index = widget.profiles.indexWhere(
      (profile) => profile.id == widget.currentProfileId,
    );
    if (index == -1) {
      return;
    }
    final position = _controller.position;
    final padding = _padding;
    final height = _heightFor(context.size!.width);
    final row = index ~/ _columnsFor(context.size!.width);
    final atTop = row * (height + widget.spacing);
    final atBottom =
        atTop + padding.vertical + height - position.viewportDimension;
    if (position.pixels >= atBottom && position.pixels <= atTop) {
      return;
    }
    _controller.jumpTo(
      ((atTop + atBottom) / 2).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profiles = widget.profiles;
    return LayoutBuilder(
      builder: (_, constraints) {
        return GridView.builder(
          key: profilesStoreKey,
          controller: _controller,
          padding: _padding,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: _columnsFor(constraints.maxWidth),
            mainAxisSpacing: widget.spacing,
            crossAxisSpacing: widget.spacing,
            mainAxisExtent: _heightFor(constraints.maxWidth),
          ),
          itemCount: profiles.length,
          itemBuilder: (context, index) {
            final profile = profiles[index];
            return ProfileItem(
              key: ValueKey(profile.id),
              profile: profile,
              groupValue: widget.currentProfileId,
              onChanged: (profileId) {
                if (profileId == null) return;
                globalState.safeRun(
                  () => ref
                      .read(profilesActionProvider.notifier)
                      .activateProfile(profileId),
                );
              },
            );
          },
        );
      },
    );
  }
}

class ProfileItem extends ConsumerWidget {
  final Profile profile;
  final int? groupValue;
  final void Function(int? value) onChanged;

  const ProfileItem({
    super.key,
    required this.profile,
    required this.groupValue,
    required this.onChanged,
  });

  Future<void> _handleDeleteProfile(BuildContext context, WidgetRef ref) async {
    final profilesAction = ref.read(profilesActionProvider.notifier);
    final appLocalizations = context.appLocalizations;
    final res = await dialogs.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(
        text: appLocalizations.deleteTip(appLocalizations.profile),
      ),
    );
    if (res != true) {
      return;
    }
    await globalState.safeRun(() => profilesAction.deleteProfile(profile.id));
  }

  void _handleShowSubscriptionInfo(BuildContext context) {
    unawaited(
      dialogs.showCommonDialog<void>(
        context: context,
        child: Builder(
          builder: (context) {
            return CommonDialog(
              backgroundColor: context.colorScheme.surfaceContainerLow,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              title: context.appLocalizations.subscriptionInfo,
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                  },
                  child: Text(context.appLocalizations.confirm),
                ),
              ],
              child: SubscriptionInfoDetailView(
                subscriptionInfo: profile.subscriptionInfo!,
              ),
            );
          },
        ),
      ),
    );
  }

  Future updateProfile(WidgetRef ref) async {
    if (profile.type != ProfileType.url) return;
    await globalState.loadingRun(() async {
      await ref
          .read(profilesActionProvider.notifier)
          .updateProfile(profile, showLoading: true);
    }, tag: LoadingTag.profiles);
  }

  SubscriptionInfo? get _subscriptionInfo =>
      profile.type == ProfileType.url ? profile.subscriptionInfo : null;

  Widget _buildUpdateStatus(BuildContext context, {required bool isUpdating}) {
    return AnimatedSwitcher(
      duration: context.motionDuration(commonDuration),
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: AlignmentDirectional.centerEnd,
        children: [...previousChildren, ?currentChild],
      ),
      child: isUpdating
          ? const SizedBox.square(
              key: ValueKey('updating'),
              dimension: 16,
              child: CommonCircleLoading(),
            )
          : LastUpdateTimeText(
              key: const ValueKey('lastUpdate'),
              lastUpdateDate: profile.lastUpdateDate,
              style: context.textTheme.bodySmall?.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
              compact: true,
            ),
    );
  }

  List<CommonPopupMenuItem> _menuItems(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final client = panelCoreClient;
    final sameSession = client.sessionGuard();
    return [
      if (profile.type == ProfileType.url) CommonPopupMenuItem(
        glyph: AppGlyphs.edit,
        label: appLocalizations.edit,
        onPressed: () => showExtend<void>(
          context,
          builder: (_) => EditProfileView(profile: profile, client: client),
        ),
      ),
      if (profile.type == ProfileType.url) CommonPopupMenuItem(
        glyph: AppGlyphs.sync,
        label: appLocalizations.sync,
        onPressed: () {
          updateProfile(ref);
        },
      ),
      if (client.service?.rollbackProfiles[profile.id] case final int updated)
        CommonPopupMenuItem(
          glyph: AppGlyphs.undo,
          label: appLocalizations.rollbackSubscription,
          onPressed: () async {
            final confirmed = await dialogs.showMessage(
              title: appLocalizations.rollbackSubscription,
              message: TextSpan(text: appLocalizations.rollbackSubscriptionHint),
            );
            if (confirmed != true || !context.mounted || !sameSession() || panelCoreClient != client) return;
            await globalState.safeRun(() => client.rollbackSubscription(profile.id, updated));
          },
        ),
      CommonPopupMenuItem(
        danger: true,
        glyph: AppGlyphs.delete,
        label: appLocalizations.delete,
        onPressed: () {
          _handleDeleteProfile(context, ref);
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = ref.watch(isUpdatingProvider(profile.updatingKey));
    final subscriptionInfo = _subscriptionInfo;
    final usage = subscriptionInfo?.usage;
    final hasDetails =
        subscriptionInfo != null &&
        (usage != null ||
            subscriptionInfo.expireDate != null ||
            subscriptionInfo.upload + subscriptionInfo.download > 0);
    final l = context.appLocalizations;
    final selected = profile.id == groupValue;
    return ContextMenuRegion(
      menuItems: isUpdating ? null : _menuItems(context, ref),
      child: Semantics(
        selected: selected,
        child: CommonCard(
          enterActionsOnRight: true,
          radius: AppCorner.xl,
          isSelected: selected,
          onPressed: () {
            onChanged(profile.id);
          },
          child: ListItem(
            key: Key(profile.id.toString()),
            padding: const EdgeInsets.symmetric(horizontal: SourceIcon.inset),
            title: ProfileCardContent(
              selected: selected,
              source: SourceIcon(
                kind: switch (profile.type) {
                  ProfileType.url => SourceKind.remote,
                  ProfileType.file => SourceKind.file,
                  ProfileType.custom => SourceKind.custom,
                },
                usage: usage,
                tooltip: l.subscriptionInfo,
                onPressed: hasDetails
                    ? () => _handleShowSubscriptionInfo(context)
                    : null,
              ),
              title: ChipTitle(
                showSuffix: true,
                title: profile.realLabel,
                style: context.textTheme.titleMedium,
              ),
              action: switch (profile.type) {
                _ when profile.airportUrl.isNotEmpty => IconButton(
                  tooltip: l.visitAirport,
                  icon: const GlyphIcon(AppGlyphs.openExternal),
                  onPressed: () => dialogs.openUrl(profile.airportUrl),
                ),
                ProfileType.url => IconButton(
                  tooltip: l.sync,
                  onPressed: isUpdating ? null : () => updateProfile(ref),
                  icon: const GlyphIcon(AppGlyphs.sync),
                ),
                _ => null,
              },
              updated: isUpdating || profile.lastUpdateDate != null
                  ? _buildUpdateStatus(context, isUpdating: isUpdating)
                  : null,
              amount: switch (subscriptionInfo) {
                final info? when info.total > 0 =>
                  '${(info.upload + info.download).traffic.show} / ${info.total.traffic.show}',
                _ when profile.type == ProfileType.url => l.quotaUnknown,
                _ => null,
              },
              usage: usage,
              expires: subscriptionInfo?.expireDate,
              labels: _profileLabels(context),
            ),
          ),
        ),
      ),
    );
  }
}

class ReorderableProfilesSheet extends ConsumerStatefulWidget {
  final List<Profile> profiles;

  const ReorderableProfilesSheet({super.key, required this.profiles});

  @override
  ConsumerState<ReorderableProfilesSheet> createState() =>
      _ReorderableProfilesSheetState();
}

class _ReorderableProfilesSheetState
    extends ConsumerState<ReorderableProfilesSheet> {
  late List<Profile> profiles;

  @override
  void initState() {
    super.initState();
    profiles = List.from(widget.profiles);
  }

  Widget _buildItem(int index) {
    final position = ItemPosition.get(index, profiles.length);
    final profile = profiles[index];
    return ItemPositionProvider(
      key: Key(profile.id.toString()),
      position: position,
      child: DecorationListItem(
        contentPadding: const EdgeInsets.only(left: 16),
        trailing: SortHandle(index: index),
        title: Text(profile.realLabel),
      ),
    );
  }

  void _handleSave() {
    Navigator.of(context).pop();
    ref.read(profilesProvider.notifier).reorder(profiles);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonScaffold(
      actions: [
        AppBarActionButton(
          data: IconButtonData(
            glyph: AppGlyphs.check,
            onPressed: _handleSave,
            tooltip: context.appLocalizations.save,
          ),
        ),
      ],
      body: Padding(
        padding: const EdgeInsets.only(bottom: 32),
        child: ReorderableListView.builder(
          buildDefaultDragHandles: false,
          padding: const EdgeInsets.symmetric(horizontal: 16)
              .copyWith(top: context.contentTopPadding),
          proxyDecorator: (child, index, animation) {
            return commonProxyDecorator(_buildItem(index), index, animation);
          },
          onReorderItem: (oldIndex, newIndex) {
            setState(() {
              profiles = profiles.copyAndReorder(oldIndex, newIndex);
            });
          },
          itemBuilder: (_, index) {
            return _buildItem(index);
          },
          itemCount: profiles.length,
        ),
      ),
      title: appLocalizations.profilesSort,
    );
  }
}
