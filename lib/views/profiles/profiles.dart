import 'dart:async';
import 'dart:math';

import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/profiles/custom/custom.dart';
import 'package:funclash/views/profiles/extend/extend.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:funclash_controller/common/refresh_subscriptions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../resources.dart';
import 'add.dart';
import 'edit.dart';
import 'preview.dart';

const _infoGap = 4.0;
const _usageHeight = 4.0;

double get _profileItemHeight {
  final measure = globalState.measure;
  return max(
        SourceIcon.size,
        measure.titleMediumHeight +
            measure.bodySmallHeight +
            _infoGap * 2 +
            _usageHeight,
      ) +
      2 * listRowVerticalPadding;
}

class ProfilesView extends ConsumerStatefulWidget {
  const ProfilesView({super.key});

  @override
  ConsumerState<ProfilesView> createState() => _ProfilesViewState();
}

class _ProfilesViewState extends ConsumerState<ProfilesView> {
  Function? applyConfigDebounce;
  int? _remaining;

  Future<void> _updateProfiles(List<Profile> profiles) async {
    if (_remaining != null) return;
    bool valid() => mounted;
    final l = context.appLocalizations;
    final action = ref.read(profilesActionProvider.notifier);
    final reviews = SerialTaskScheduler();
    var updated = 0;
    final total = profiles.where((p) => p.type == ProfileType.url).length;
    try {
      await refreshSubscriptions(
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
          final saved = await action.updateProfile(
            item,
            showLoading: true,
            confirmChanges: (summary) => reviews.run(
              () => reviewChanges(context, item, summary),
            ),
          );
          if (saved) updated++;
          return saved;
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
      if (valid()) {
        dialogs.showNotifier('${l.update} · ${l.hostDone} $updated/$total');
      }
    } finally {
      if (mounted) setState(() => _remaining = null);
    }
  }

  List<IconButtonData> _buildActions(List<Profile> profiles) {
    return profiles.isNotEmpty
        ? [
            IconButtonData(
              glyph: AppGlyphs.resources,
              tooltip: context.appLocalizations.resources,
              onPressed: () => showExtend(context, builder: (_) => const ResourcesView()),
            ),
            if (profiles.any((p) => p.type == ProfileType.url))
              IconButtonData(
                glyph: AppGlyphs.sync,
                isLoading: _remaining != null,
                onPressed: _remaining == null ? () => _updateProfiles(profiles) : null,
                tooltip: [
                  context.appLocalizations.update,
                  if (_remaining != null) '$_remaining',
                ].join(' · '),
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
        final grid = _ProfilesGrid(
          profiles: state.profiles,
          currentProfileId: state.currentProfileId,
          spacing: cardSpacing,
        );
        return CommonScaffold(
          isLoading: isLoading,
          title: appLocalizations.profiles,
          primaryAction: state.profiles.isEmpty
              ? null
              : IconButtonData(
                  glyph: AppGlyphs.addCircle,
                  onPressed: () => showAddProfilePage(context),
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
                  onPressed: () => showAddProfilePage(context),
                  icon: const GlyphIcon(AppGlyphs.addCircle, fill: 1),
                  label: Text(appLocalizations.addProfile),
                ),
              ),
            ),
            child: state.profiles.any((p) => p.type == ProfileType.url)
                ? RefreshIndicator(
                    edgeOffset: context.appBarInset,
                    onRefresh: () => _updateProfiles(state.profiles),
                    child: grid,
                  )
                : grid,
          ),
        );
      },
    );
  }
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
    final height = _profileItemHeight;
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
          physics: const AlwaysScrollableScrollPhysics(),
          controller: _controller,
          padding: _padding,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: _columnsFor(constraints.maxWidth),
            mainAxisSpacing: widget.spacing,
            crossAxisSpacing: widget.spacing,
            mainAxisExtent: _profileItemHeight,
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
    final users = await profilesAction.providerUsers(profile);
    final res = await dialogs.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(
        text: users.isEmpty
            ? appLocalizations.deleteTip(appLocalizations.profile)
            : appLocalizations.providerInUse(
                profile.realLabel,
                users.map((item) => item.realLabel).join(', '),
              ),
      ),
    );
    if (res != true) {
      return;
    }
    await profilesAction.deleteProfile(profile.id);
  }

  Future<void> _handlePreview(BuildContext context) async {
    unawaited(
      BaseNavigator.push<String>(context, PreviewProfileView(profile: profile)),
    );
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
          .updateProfile(
            profile,
            showLoading: true,
            confirmChanges: (summary) => reviewChanges(ref.context, profile, summary),
          );
    }, tag: LoadingTag.profiles);
  }

  void _handleShowEditExtendPage(BuildContext context) {
    showExtend(
      context,
      builder: (context) => EditProfileView(profile: profile, context: context),
    );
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

  Future<void> _handleCopyLink(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: profile.url));
    if (context.mounted) {
      context.showNotifier(
        context.appLocalizations.copySuccess,
        level: MessageLevel.success,
      );
    }
  }

  Future<void> _handleExportFile(BuildContext context) async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.safeRun<bool>(() async {
      final value = await picker.saveFile(
        profile.realLabel,
        await readPathAsBytesOrEmpty(await profile.path),
      );
      if (value == null) return false;
      return true;
    }, title: appLocalizations.tip);
    if (res == true && context.mounted) {
      context.showNotifier(
        appLocalizations.exportSuccess,
        level: MessageLevel.success,
      );
    }
  }

  void _handlePushGenProfilePage(BuildContext context, int id) {
    BaseNavigator.push(context, ExtendView(profileId: id));
  }

  void _handlePushCustomProfilePage(BuildContext context, int id) {
    BaseNavigator.push(context, CustomProfileView(profileId: id));
  }

  void _handleEdit(BuildContext context) {
    if (profile.type == ProfileType.custom) {
      _handlePushCustomProfilePage(context, profile.id);
    } else {
      _handleShowEditExtendPage(context);
    }
  }

  List<CommonPopupMenuItem> _menuItems(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final isUrl = profile.type == ProfileType.url;
    final isCustom = profile.type == ProfileType.custom;
    final action = ref.read(profilesActionProvider.notifier);
    return [
      CommonPopupMenuItem(
        glyph: AppGlyphs.edit,
        label: appLocalizations.edit,
        onPressed: () => _handleEdit(context),
      ),
      if (isCustom) ...[
        CommonPopupMenuItem(
          glyph: AppGlyphs.textShort,
          label: appLocalizations.rename,
          onPressed: () {
            renameProfile(context, ref, profile);
          },
        ),
        CommonPopupMenuItem(
          glyph: AppGlyphs.eye,
          label: appLocalizations.finalConfig,
          onPressed: () {
            _handlePreview(context);
          },
        ),
      ] else
        CommonPopupMenuItem(
          glyph: AppGlyphs.puzzle,
          label: appLocalizations.extend,
          onPressed: () {
            _handlePushGenProfilePage(context, profile.id);
          },
        ),
      if (isUrl)
        CommonPopupMenuItem(
          glyph: AppGlyphs.sync,
          label: appLocalizations.sync,
          onPressed: () {
            updateProfile(ref);
          },
        ),
      if (action.changesFor(profile) case final summary?)
        CommonPopupMenuItem(
          glyph: AppGlyphs.info,
          label: appLocalizations.profileDiff,
          onPressed: () => dialogs.showMessage(
            context: context,
            title: appLocalizations.profileDiff,
            message: TextSpan(text: profileChangeText(appLocalizations, summary)),
            cancelable: false,
          ),
        ),
      if (isUrl && action.canRollback(profile))
        CommonPopupMenuItem(
          glyph: AppGlyphs.undo,
          label: appLocalizations.rollbackSubscription,
          onPressed: () async {
            final confirmed = await dialogs.showMessage(
              title: appLocalizations.rollbackSubscription,
              message: TextSpan(text: appLocalizations.rollbackSubscriptionHint),
            );
            if (confirmed != true || !context.mounted) return;
            await globalState.safeRun(() => action.rollback(profile));
          },
        ),
      if (!isCustom)
        CommonPopupMenuItem(
          glyph: AppGlyphs.moreCircle,
          label: appLocalizations.more,
          subItems: [
            CommonPopupMenuItem(
              glyph: AppGlyphs.eye,
              label: appLocalizations.finalConfig,
              onPressed: () {
                _handlePreview(context);
              },
            ),
            if (isUrl)
              CommonPopupMenuItem(
                glyph: AppGlyphs.copy,
                label: appLocalizations.copyLink,
                onPressed: () {
                  _handleCopyLink(context);
                },
              ),
            CommonPopupMenuItem(
              glyph: AppGlyphs.export,
              label: appLocalizations.exportFile,
              onPressed: () {
                _handleExportFile(context);
              },
            ),
          ],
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
            horizontalTitleGap: 12,
            minTileHeight: _profileItemHeight,
            minVerticalPadding: listRowVerticalPadding,
            padding: const EdgeInsets.only(left: SourceIcon.inset, right: 16),
            leading: SourceIcon(
              kind: switch (profile.type) {
                ProfileType.url => SourceKind.remote,
                ProfileType.file => SourceKind.file,
                ProfileType.custom => SourceKind.custom,
              },
              usage: usage,
              tooltip: context.appLocalizations.subscriptionInfo,
              onPressed: usage == null
                  ? null
                  : () => _handleShowSubscriptionInfo(context),
            ),
            trailing: profile.airportUrl.isEmpty
                ? profile.type == ProfileType.url
                    ? IconButton(
                        tooltip: context.appLocalizations.sync,
                        onPressed: isUpdating ? null : () => updateProfile(ref),
                        icon: const GlyphIcon(AppGlyphs.sync),
                      )
                    : null
                : IconButton(
                    tooltip: context.appLocalizations.visitAirport,
                    icon: const GlyphIcon(AppGlyphs.openExternal),
                    onPressed: () => dialogs.openUrl(profile.airportUrl),
                  ),
            title: _ProfileCardTitle(
              selected: selected,
              label: profile.realLabel,
              info: subscriptionInfo,
              status: isUpdating || profile.lastUpdateDate != null
                  ? _buildUpdateStatus(context, isUpdating: isUpdating)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileCardTitle extends StatelessWidget {
  const _ProfileCardTitle({
    required this.selected,
    required this.label,
    required this.info,
    required this.status,
  });

  final bool selected;
  final String label;
  final SubscriptionInfo? info;
  final Widget? status;

  @override
  Widget build(BuildContext context) {
    final info = this.info;
    final status = this.status;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: _infoGap,
      children: [
        Row(
          spacing: 6,
          children: [
            if (selected)
              GlyphIcon(AppGlyphs.checkCircle, size: 18, color: context.colorScheme.primary),
            Expanded(
              child: ChipTitle(
                showSuffix: true,
                title: label,
                expire: info?.expireDate,
                style: context.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        if (info != null && info.total > 0) ...[
          Row(
            spacing: 8,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                flex: 3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${(info.upload + info.download).traffic.show} / ${info.total.traffic.show}',
                    style: context.textTheme.bodySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              if (status != null)
                Flexible(
                  flex: 2,
                  child: FittedBox(fit: BoxFit.scaleDown, child: status),
                ),
            ],
          ),
          LinearProgressIndicator(
            minHeight: _usageHeight,
            value: info.usage,
            backgroundColor: context.colorScheme.primary.opacity15,
          ),
        ] else
          ?status,
      ],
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
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
          ).copyWith(top: context.contentTopPadding),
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
