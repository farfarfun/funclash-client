import 'package:funclash/common/common.dart';
import 'package:funclash/core/core.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:funclash_controller/common/subscription_quota.dart';
import 'package:funclash_controller/widgets/connection_summary.dart';

import '../profiles/add.dart';
import '../remote_panel.dart';
import '../controller.dart';
import 'widget_metrics.dart';
import 'widget_registry.dart';
import 'widgets/core_status_button.dart';

typedef _IsEditWidgetBuilder = Widget Function(bool isEdit);

class DashboardView extends ConsumerStatefulWidget {
  const DashboardView({super.key});

  @override
  ConsumerState<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends ConsumerState<DashboardView> {
  bool _compact = false;
  final key = GlobalKey<SuperGridState>();
  final _isEditNotifier = ValueNotifier<bool>(false);
  final _addedWidgetsNotifier = ValueNotifier<List<GridItem>>([]);

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      dashboardStateProvider.select((state) => state.dashboardWidgets),
      (_, dashboardWidgets) => _syncAddedWidgets(dashboardWidgets),
      fireImmediately: true,
    );
  }

  void _syncAddedWidgets(List<DashboardWidget> dashboardWidgets) {
    bool onThisPlatform(DashboardWidget item) =>
        item.platforms.contains(SupportPlatform.currentPlatform);
    final shown = dashboardWidgets
        .where(onThisPlatform)
        .map((item) => item.widget)
        .toSet();
    _addedWidgetsNotifier.value = DashboardWidget.values
        .where((item) => onThisPlatform(item) && !shown.contains(item.widget))
        .map((item) => item.widget)
        .toList();
  }

  @override
  void dispose() {
    _isEditNotifier.dispose();
    _addedWidgetsNotifier.dispose();
    super.dispose();
  }

  Widget _buildIsEdit(_IsEditWidgetBuilder builder) {
    return ValueListenableBuilder(
      valueListenable: _isEditNotifier,
      builder: (_, isEdit, _) {
        return builder(isEdit);
      },
    );
  }

  List<Widget> _buildActions(bool isEdit) {
    return [
      if (!isEdit && coreLib == null) const CoreStatusButton(),
      if (!isEdit)
        IconButton(
          tooltip: _compact
              ? context.appLocalizations.expandDashboard
              : context.appLocalizations.compactDashboard,
          onPressed: () => setState(() => _compact = !_compact),
          icon: GlyphIcon(
            _compact ? AppGlyphs.chevronDown : AppGlyphs.chevronUp,
          ),
        ),
      if (!isEdit)
        IconButton(
          tooltip: context.appLocalizations.hostDevices,
          onPressed: () => showExtend<void>(
            context,
            props: const ExtendProps(forceFull: true),
            builder: (_) =>
                system.isWeb ? const RemotePanelView() : const ControllerView(),
          ),
          icon: const GlyphIcon(AppGlyphs.devices),
        ),
      if (isEdit)
        ValueListenableBuilder(
          valueListenable: _addedWidgetsNotifier,
          builder: (_, addedChildren, child) {
            if (addedChildren.isEmpty) {
              return Container();
            }
            return child!;
          },
          child: IconButton(
            tooltip: context.appLocalizations.addWidget,
            onPressed: () {
              _showAddWidgetsModal();
            },
            icon: const GlyphIcon(AppGlyphs.addCircle),
          ),
        ),
      FadeRotationScaleBox(
        child: isEdit
            ? IconButton(
                tooltip: context.appLocalizations.save,
                key: const ValueKey(true),
                icon: const GlyphIcon(
                  AppGlyphs.save,
                  key: ValueKey('save-icon'),
                ),
                onPressed: _handleExitEdit,
              )
            : IconButton(
                tooltip: context.appLocalizations.edit,
                key: const ValueKey(false),
                icon: const GlyphIcon(
                  AppGlyphs.edit,
                  key: ValueKey('edit-icon'),
                ),
                onPressed: _handleEnterEdit,
              ),
      ),
    ];
  }

  void _showAddWidgetsModal() {
    showSnapSheet(
      context,
      detents: const [0.85],
      builder: (sheetContext, scrollController) {
        return ValueListenableBuilder(
          valueListenable: _addedWidgetsNotifier,
          builder: (_, value, _) {
            return CommonScaffold(
              body: _AddDashboardWidgetModal(
                items: value,
                scrollController: scrollController,
                onAdd: (gridItem, from) =>
                    _addWidget(sheetContext, gridItem, from),
              ),
              title: context.appLocalizations.add,
            );
          },
        );
      },
    );
  }

  void _addWidget(BuildContext sheetContext, GridItem item, Rect from) {
    final grid = key.currentState;
    if (grid == null) {
      return;
    }
    Navigator.of(sheetContext).pop();
    grid.addItem(item, from: from);
  }

  void _handleEnterEdit() {
    _isEditNotifier.value = true;
  }

  void _handleExitEdit() {
    _isEditNotifier.value = false;
  }

  void _saveDashboardWidgets(List<GridItem> items) {
    final dashboardWidgets = items.map(dashboardWidgetOf).toList();
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(dashboardWidgets: dashboardWidgets));
  }

  @override
  Widget build(BuildContext context) {
    final dashboardState = ref.watch(dashboardStateProvider);
    final spacing = cardSpacing;
    final children = [
      ...dashboardState.dashboardWidgets
          .where(
            (item) => item.platforms.contains(SupportPlatform.currentPlatform),
          )
          .map((item) => item.widget),
    ];
    return _buildIsEdit(
      (isEdit) => CommonScaffold(
        title: context.appLocalizations.dashboard,
        actions: _buildActions(isEdit),
        body: Builder(
          builder: (context) {
            final padding = const EdgeInsets.all(16).copyWith(
              top: context.contentTopPadding,
              bottom: 16 + BottomInsetScope.of(context),
            );
            return Align(
              alignment: Alignment.topCenter,
              // SingleChildScrollView snaps a bounce back to its edge whenever a
              // card's refresh relays it out; a sliver viewport keeps the overscroll.
              child: CustomScrollView(
                key: PageStorageKey(
                  _compact && !isEdit ? 'summary' : 'dashboard',
                ),
                slivers: [
                  if (!isEdit)
                    SliverPadding(
                      padding: _compact
                          ? padding
                          : padding.copyWith(bottom: spacing),
                      sliver: SliverToBoxAdapter(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: dashboardMaxGridWidth,
                            ),
                            child: const _SessionOverview(),
                          ),
                        ),
                      ),
                    ),
                  if (!_compact || isEdit)
                    SliverPadding(
                      padding: padding.copyWith(top: isEdit ? padding.top : 0),
                      sliver: SliverToBoxAdapter(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: dashboardMaxGridWidth,
                            ),
                            child: LayoutBuilder(
                              builder: (_, constraints) {
                                final band = DashboardGridBand.of(
                                  constraints.maxWidth,
                                );
                                final columns = band.columns;
                                final grid = SuperGrid(
                                  key: key,
                                  editing: isEdit,
                                  crossAxisCount: columns,
                                  crossAxisSpacing: spacing,
                                  mainAxisSpacing: spacing,
                                  onChanged: _saveDashboardWidgets,
                                  revealPadding: padding.copyWith(
                                    left: 0,
                                    right: 0,
                                  ),
                                  children: children,
                                );
                                return DashboardWidgetMetrics(
                                  unitHeight: dashboardUnitHeight(
                                    constraints.maxWidth,
                                  ),
                                  child: isEdit
                                      ? BackLayerScope(
                                          onBack: _handleExitEdit,
                                          child: grid,
                                        )
                                      : grid,
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SessionOverview extends ConsumerWidget {
  const _SessionOverview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final profile = ref.watch(currentProfileProvider);
    final canSelect =
        profile == null &&
        ref.watch(profilesProvider.select((items) => items.isNotEmpty));
    final groups = ref.watch(currentGroupsStateProvider).value;
    final group =
        groups.where((g) => g.name == profile?.currentGroupName).firstOrNull ??
        groups.firstOrNull;
    final node = group == null
        ? null
        : ref.watch(selectedProxyNameProvider(group.name));
    final running = ref.watch(isStartProvider);
    final suspended = running && ref.watch(suspendProvider);
    final delay = node == null
        ? null
        : ref.watch(delayProvider(proxyName: node, testUrl: group?.testUrl));
    final quota = profile?.subscriptionInfo;
    final notice = quota == null
        ? null
        : ref
              .watch(
                subscriptionNotice((
                  expires: quota.expireDate,
                  usage: quota.usage,
                )),
              )
              .value;
    final profileLabel = switch (notice) {
      'expired' => l.subscriptionExpired,
      _ when quota?.usage == 1 => l.quotaExhausted,
      'soon' => l.expiresSoon,
      'low' => l.quotaLow,
      _ => l.profile,
    };
    final pages = ref.watch(currentPageLabelProvider.notifier);
    void add() => showAddProfilePage(context);
    return ConnectionSummary(
      device: [
        l.hostLocal,
        if (running && !suspended) ...[
          if (system.isAndroid &&
              ref.watch(vpnSettingProvider.select((s) => s.enable)))
            'VPN',
          if (system.isDesktop &&
              ref.watch(networkSettingProvider.select((s) => s.systemProxy)))
            l.systemProxy,
          if (system.isDesktop && ref.watch(effectiveTunProvider)) l.tun,
        ],
      ].join(' · '),
      status: suspended
          ? l.suspended
          : running
          ? l.sessionRunning
          : l.sessionStopped,
      running: running && !suspended,
      action: running
          ? l.stop
          : canSelect
          ? l.switchProfile
          : profile == null
          ? l.addProfile
          : l.start,
      onAction: profile == null && !running
          ? (canSelect ? pages.toProfiles : add)
          : () => ref.read(commonActionProvider.notifier).toggleRunning(),
      profileLabel: profileLabel,
      profile: profile?.realLabel,
      onProfile: pages.toProfiles,
      group: group?.name,
      delay: delay != null && delay > 0 ? '$delay ms' : null,
      node: node == null || node.isEmpty ? l.proxies : node,
      onNode: () => pages.toPage(PageLabel.proxies),
    );
  }
}

typedef _AddCallback = void Function(GridItem item, Rect from);

class _AddDashboardWidgetModal extends StatelessWidget {
  final List<GridItem> items;
  final ScrollController? scrollController;
  final _AddCallback onAdd;

  const _AddDashboardWidgetModal({
    required this.items,
    required this.scrollController,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return DeferredPointerHandler(
      child: SingleChildScrollView(
        controller: scrollController,
        padding: const EdgeInsets.all(
          16,
        ).copyWith(top: context.contentTopPadding),
        child: Grid(
          crossAxisCount: 8,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
          children: items
              .map(
                (item) => item.wrap(
                  builder: (child) {
                    return _AddedContainer(
                      onAdd: (from) => onAdd(item, from),
                      child: child,
                    );
                  },
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class _AddedContainer extends StatelessWidget {
  final Widget child;
  final ValueChanged<Rect> onAdd;

  const _AddedContainer({required this.child, required this.onAdd});

  void _handleAdd(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      return;
    }
    onAdd(box.localToGlobal(Offset.zero) & box.size);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ActivateBox(child: child),
        Positioned(
          top: -8,
          right: -8,
          child: DeferPointer(
            child: ElasticButton(
              child: CornerBadgeButton(
                glyph: AppGlyphs.addCircle,
                tooltip: context.appLocalizations.add,
                onPressed: () => _handleAdd(context),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
