import 'package:flutter/foundation.dart' show listEquals;
import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/core/controller.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/features/features.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/providers/providers.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/remote/panel_core_client.dart'
    show liveQueryTooLong;
import 'package:funclash_controller/views/panel_activity.dart';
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
        RouteMotionHoldMixin<ConnectionsView>,
        PanelActivity<ConnectionsView, TrackerInfo> {
  CoreController get _core => ref.read(coreHandlerProvider);

  final _listController = TrackerInfoListController();

  late final ScrollController _scrollController;
  int _pages = 1;

  void _keywords(List<String> keywords) {
    if (!mounted || listEquals(keywords, _listController.value.keywords)) {
      return;
    }
    _pages = 1;
    _listController.changeFilter(
      _listController.value.copyWith(
        keywords: keywords,
        trackerInfos: const [],
      ),
    );
    reloadActivity();
  }

  String get _query {
    final state = _listController.value;
    return [...state.keywords, state.query].join(' ').trim();
  }

  void _search(String query) {
    if (query == _listController.value.query) return;
    _pages = 1;
    _listController.changeFilter(
      _listController.value.copyWith(query: query, trackerInfos: const []),
    );
    reloadActivity();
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
  Duration get pollInterval => Duration(seconds: _pages.clamp(1, 5));

  @override
  bool get usesDevice => widget.connectionsReader == null;

  @override
  void clearActivity() {
    _pages = 1;
    _listController.setTrackerInfos(const []);
  }

  @override
  Future<List<TrackerInfo>?> readActivity(PollGuard current) async {
    final reader = widget.connectionsReader;
    if (reader != null) return reader();
    final client = panelCoreClient;
    if (client.service?.supportsLiveSearch != true) {
      return _core.getConnections();
    }
    return client.liveConnections(
      query: _query,
      pages: _pages,
      current: current,
    );
  }

  @override
  void applyActivity(List<TrackerInfo> rows) {
    if (_pages > 1 && rows.length <= (_pages - 1) * 200) {
      _pages = rows.isEmpty ? 1 : (rows.length + 199) ~/ 200;
    }
    _listController.setTrackerInfos(rows);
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
      onKeywordsUpdate: _keywords,
      searchState: AppBarSearchState(onSearch: _search),
      body: ValueListenableBuilder<TrackerInfosState>(
        valueListenable: _listController,
        builder: (context, state, _) {
          final tooLong =
              widget.connectionsReader == null &&
              panelCoreClient.service?.supportsLiveSearch == true &&
              liveQueryTooLong(_query);
          final connections = tooLong
              ? const <TrackerInfo>[]
              : _listController.visible;
          final failed =
              !tooLong && (activityFailed || _listController.filterFailed);
          final ready = activityReady && !failed && !_listController.filtering;
          return ActivityStatus(
            count: connections.length,
            failed: failed,
            onRetry: _listController.filterFailed
                ? _listController.retryFilter
                : restartPolling,
            child: NullStatusSwitcher(
              isEmpty: connections.isEmpty,
              isSearching: !tooLong && ready && state.isSearching,
              holdsArrival: true,
              nullStatus: NullStatus(
                label: tooLong
                    ? appLocalizations.liveSearchLimit
                    : ready
                    ? appLocalizations.nullTip(appLocalizations.connections)
                    : null,
                illustration: NullStatusIllustration.connections,
              ),
              child: TrackerInfoList(
                isLive: true,
                controller: _scrollController,
                padding: EdgeInsets.only(
                  top: 8,
                  bottom: 16 + BottomInsetScope.of(context),
                ),
                trackerInfos: connections,
                detailTitle: appLocalizations.details(
                  appLocalizations.connection,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
