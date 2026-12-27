import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/views/proxies/list.dart';
import 'package:funclash/views/proxies/providers.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:funclash_controller/common/node_favorites.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'setting.dart';
import 'tab.dart';

class ProxiesView extends ConsumerStatefulWidget {
  const ProxiesView({super.key});

  @override
  ConsumerState<ProxiesView> createState() => _ProxiesViewState();
}

class _ProxiesViewState extends ConsumerState<ProxiesView> {
  final GlobalKey<ProxiesTabViewState> _proxiesTabKey = GlobalKey();
  bool _hasProviders = false;
  bool _isTab = false;

  List<CommonPopupMenuItem> _buildMenuItems(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final favorites = nodeFavorites(ref.watch(favoriteScopeProvider));
    final only = ref.watch(favorites.select((s) => s.only));
    return [
      CommonPopupMenuItem(
        glyph: AppGlyphs.sliders,
        label: appLocalizations.settings,
        onPressed: () {
          showSheet(
            context: context,
            builder: (_) {
              return CommonScaffold(
                body: const ProxiesSetting(),
                title: appLocalizations.settings,
              );
            },
          );
        },
      ),
      if (_hasProviders)
        CommonPopupMenuItem(
          glyph: AppGlyphs.layers,
          label: appLocalizations.providers,
          onPressed: () {
            showExtend(
              context,
              builder: (_) {
                return const ProvidersView();
              },
            );
          },
        ),
      CommonPopupMenuItem(
        glyph: AppGlyphs.star,
        label: only ? appLocalizations.allNodes : appLocalizations.favoriteNodes,
        onPressed: () {
          if (ref.read(favorites).names.isEmpty && !only) {
            dialogs.showNotifier(appLocalizations.favoriteHint);
            return;
          }
          ref.read(favorites.notifier).filter();
        },
      ),
    ];
  }

  IconButtonData? _buildPrimaryAction() {
    if (!_isTab) {
      return null;
    }
    final currentGroupName = ref.watch(
      proxiesTabControllerStateProvider.select(
        (state) => state.currentGroupName,
      ),
    );
    final isDelayTesting = ref.watch(
      delayTestingGroupsProvider.select(
        (state) => state.contains(currentGroupName),
      ),
    );
    return IconButtonData(
      glyph: AppGlyphs.bolt,
      onPressed: () {
        _proxiesTabKey.currentState?.delayTestCurrentGroup();
      },
      tooltip: context.appLocalizations.delayTest,
      isLoading: isDelayTesting,
    );
  }

  void _onSearch(String value) {
    ref.read(queryProvider(QueryTag.proxies).notifier).value = value;
  }

  @override
  void initState() {
    super.initState();
    ref.listenManual(providersProvider.select((state) => state.isNotEmpty), (
      prev,
      next,
    ) {
      if (prev != next) {
        setState(() {
          _hasProviders = next;
        });
      }
    }, fireImmediately: true);
    ref.listenManual(
      proxiesStyleSettingProvider.select(
        (state) => state.type == ProxiesType.tab,
      ),
      (prev, next) {
        if (prev != next) {
          setState(() {
            _isTab = next;
          });
        }
      },
      fireImmediately: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final proxiesType = ref.watch(
      proxiesStyleSettingProvider.select((state) => state.type),
    );
    final isLoading = ref.watch(loadingProvider(LoadingTag.proxies));
    return CommonScaffold(
      isLoading: isLoading,
      resizeToAvoidBottomInset: false,
      primaryAction: _buildPrimaryAction(),
      iconActions: [
        if (_isTab)
          IconButtonData(
            glyph: AppGlyphs.locate,
            onPressed: () {
              _proxiesTabKey.currentState?.scrollToGroupSelected();
            },
            tooltip: context.appLocalizations.scrollToSelected,
          ),
      ],
      menuItems: _buildMenuItems(context),
      title: context.appLocalizations.proxies,
      searchState: AppBarSearchState(onSearch: _onSearch),
      body: RefreshIndicator(
        edgeOffset: context.appBarInset,
        notificationPredicate: (event) => event.metrics.axis == Axis.vertical,
        onRefresh: () async {
          final result = await ref.read(proxiesActionProvider.notifier).updateGroups();
          if (!mounted) return;
          final l = context.appLocalizations;
          final status = switch (result) {
            true => l.hostDone,
            false => l.delayFailed,
            null => l.networkCancelledError,
          };
          context.showNotifier(
            '${l.update} · $status',
            level: result == false ? MessageLevel.error : MessageLevel.info,
          );
        },
        child: _ProxyResults(
          child: switch (proxiesType) {
            ProxiesType.tab => ProxiesTabView(key: _proxiesTabKey),
            ProxiesType.list => const ProxiesListView(),
          },
        ),
      ),
    );
  }
}

class _ProxyResults extends ConsumerWidget {
  const _ProxyResults({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(favoriteFilterProvider) == null) return child;
    final query = ref.watch(queryProvider(QueryTag.proxies));
    final count = ref.watch(
      filterGroupsStateProvider(query).select(
        (state) => {
          for (final group in state.value)
            for (final node in group.all) node.name,
        }.length,
      ),
    );
    final l = context.appLocalizations;
    final favorites = nodeFavorites(ref.watch(favoriteScopeProvider));
    return AppBarClearance(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Tooltip(
              message: l.allNodes,
              child: FilledButton.tonal(
                onPressed: () => ref.read(favorites.notifier).filter(),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    const GlyphIcon(AppGlyphs.star, size: 18, fill: 1),
                    Flexible(
                      child: Text(
                        l.favoriteNodes,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text('$count'),
                    const GlyphIcon(AppGlyphs.close, size: 16, fill: 1),
                  ],
                ),
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
