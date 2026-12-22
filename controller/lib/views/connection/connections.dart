import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/core/controller.dart';
import 'package:funclash_controller/core/method.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/features/features.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/providers/providers.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ConnectionsView extends ConsumerStatefulWidget {
  final ScrollController? scrollController;
  final Future<List<TrackerInfo>> Function()? connectionsReader;

  const ConnectionsView({
    super.key,
    this.scrollController,
    @visibleForTesting this.connectionsReader,
  });

  @override
  ConsumerState<ConnectionsView> createState() => _ConnectionsViewState();
}

class _ConnectionsViewState extends ConsumerState<ConnectionsView>
    with
        WidgetsBindingObserver,
        ActivePollingMixin<ConnectionsView>,
        RouteMotionHoldMixin<ConnectionsView> {
  CoreController get _core => ref.read(coreHandlerProvider);

  final _listController = TrackerInfoListController();

  late final ScrollController _scrollController;
  int _pages = 1;

  void _search(String query) {
    if (query == _listController.value.query) return;
    _pages = 1;
    _listController.search(query);
    restartPolling();
  }

  void _loadMore() {
    if (_scrollController.positions.length != 1 ||
        _scrollController.position.extentAfter > 400 ||
        _listController.value.trackerInfos.length < _pages * 200 ||
        widget.connectionsReader != null ||
        panelCoreClient.service?.supportsLiveSearch != true) {
      return;
    }
    _pages++;
    restartPolling();
  }

  @override
  void initState() {
    super.initState();
    _scrollController =
        widget.scrollController ?? sheetScrollController(context);
    _scrollController.addListener(_loadMore);
  }

  @override
  Duration get pollInterval => const Duration(seconds: 1);

  @override
  Future<void> poll(PollGuard isCurrent) async {
    final reader = widget.connectionsReader;
    final client = reader == null ? panelCoreClient : null;
    final session = client?.sessionGuard();
    final query = _listController.value.query;
    bool current() =>
        isCurrent() &&
        query == _listController.value.query &&
        (client == null || (client == panelCoreClient && session!()));
    try {
      final rows = reader != null
          ? await reader()
          : client!.service?.supportsLiveSearch == true
          ? await client.liveConnections(
              query: query,
              pages: _pages,
              current: current,
            )
          : await _core.getConnections();
      if (rows == null || !current()) return;
      updateWhenRouteSettled(() {
        if (current()) _listController.setTrackerInfos(rows);
      });
    } catch (error) {
      commonPrint.log(
        'updateConnections error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_loadMore);
    _listController.dispose();
    if (widget.scrollController == null) {
      _scrollController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonScaffold(
      title: PageLabel.connections.label,
      onKeywordsUpdate: _listController.updateKeywords,
      searchState: AppBarSearchState(onSearch: _search),

      body: ValueListenableBuilder<TrackerInfosState>(
        valueListenable: _listController,
        builder: (context, state, _) {
          final connections = state.list;
          return NullStatusSwitcher(
            isEmpty: connections.isEmpty,
            isSearching: state.isSearching,
            holdsArrival: true,
            nullStatus: NullStatus(
              label: appLocalizations.nullTip(appLocalizations.connections),
              illustration: NullStatusIllustration.connections,
            ),
            child: TrackerInfoList(
              controller: _scrollController,
              padding: EdgeInsets.only(
                top: context.contentTopPadding,
                bottom: 16 + BottomInsetScope.of(context),
              ),
              trackerInfos: connections,
              detailTitle: appLocalizations.details(
                appLocalizations.connection,
              ),
            ),
          );
        },
      ),
    );
  }
}
