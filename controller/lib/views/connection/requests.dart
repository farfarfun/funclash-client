import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/features/features.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/views/panel_activity.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class RequestsView extends ConsumerStatefulWidget {
  final ScrollController? scrollController;

  const RequestsView({super.key, this.scrollController});

  @override
  ConsumerState<RequestsView> createState() => _RequestsViewState();
}

class _RequestsViewState extends ConsumerState<RequestsView>
    with
        WidgetsBindingObserver,
        ActivePollingMixin<RequestsView>,
        RouteMotionHoldMixin<RequestsView>,
        PanelActivity<RequestsView, TrackerInfo> {
  final _listController = TrackerInfoListController();
  late final ScrollController _scrollController;
  late final _physics = FollowEndScrollPhysics(
    isFollowing: () => _listController.value.autoScrollToEnd,
  );

  @override
  void initState() {
    super.initState();
    _scrollController =
        widget.scrollController ??
        sheetScrollController(context, initialScrollOffset: double.maxFinite);
  }

  List<TrackerInfo> _latest = const [];

  @override
  Duration get pollInterval => const Duration(seconds: 2);

  @override
  Future<List<TrackerInfo>> readActivity(PollGuard current) =>
      panelCoreClient.connections('requests');

  @override
  void clearActivity() {
    _latest = const [];
    _resume();
  }

  @override
  void applyActivity(List<TrackerInfo> rows) {
    _latest = rows.reversed.toList();
    _listController.setTrackerInfos(_latest);
  }

  @override
  void dispose() {
    _listController.dispose();
    if (widget.scrollController == null) {
      _scrollController.dispose();
    }
    super.dispose();
  }

  void _resume() => _listController.resumeAutoScrollToEnd(_latest);

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonScaffold(
      title: PageLabel.requests.label,
      searchState: AppBarSearchState(onSearch: _listController.search),
      onKeywordsUpdate: _listController.updateKeywords,
      body: ValueListenableBuilder<TrackerInfosState>(
        valueListenable: _listController,
        builder: (context, state, _) {
          final requests = _listController.visible;
          final failed = activityFailed || _listController.filterFailed;
          final ready = activityReady && !failed && !_listController.filtering;
          return ActivityStatus(
            count: requests.length,
            failed: failed,
            onRetry: _listController.filterFailed
                ? _listController.retryFilter
                : restartPolling,
            onResume: state.autoScrollToEnd ? null : _resume,
            child: NullStatusSwitcher(
              isEmpty: requests.isEmpty,
              isSearching: ready && state.isSearching,
              nullStatus: NullStatus(
                label: ready
                    ? appLocalizations.nullTip(appLocalizations.requests)
                    : null,
                illustration: NullStatusIllustration.requests,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: FloatingScrollbar(
                  controller: _scrollController,
                  hintBuilder: (fraction) {
                    final index = (fraction * (requests.length - 1)).round();
                    return requests[index].metadata.host;
                  },
                  child: ScrollToEndBox(
                    controller: _scrollController,
                    enable: state.autoScrollToEnd,
                    onCancelToEnd: () {
                      _listController.setAutoScrollToEnd(false);
                    },
                    onResumeToEnd: _resume,
                    child: TrackerInfoList(
                      reverse: true,
                      shrinkWrap: true,
                      physics: _physics,
                      controller: _scrollController,
                      padding: EdgeInsets.only(
                        top: 8,
                        bottom: 16 + BottomInsetScope.of(context),
                      ),
                      trackerInfos: requests,
                      detailTitle: appLocalizations.details(
                        appLocalizations.request,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
