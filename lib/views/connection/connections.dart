import 'package:funclash/common/common.dart';
import 'package:funclash/core/controller.dart';
import 'package:funclash/core/method.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/features/features.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:funclash_controller/features/connection/connection_labels.dart'
    show connectionEndpoint;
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

  @override
  void initState() {
    super.initState();
    _scrollController =
        widget.scrollController ?? sheetScrollController(context);
  }

  @override
  Duration get pollInterval => const Duration(seconds: 1);

  bool? _readSucceeded;
  bool _closingAll = false;
  String? _closingId;

  bool get _busy => _closingAll || _closingId != null;

  @override
  Future<void> poll(PollGuard isCurrent) async {
    List<TrackerInfo>? rows;
    try {
      final read = widget.connectionsReader ?? _core.getConnections;
      rows = await read();
    } catch (error) {
      commonPrint.log(
        'updateConnections error: ${error.runtimeType}',
        logLevel: coreFailureLogLevel(error),
      );
    }
    if (!isCurrent()) return;
    updateWhenRouteSettled(() {
      if (!isCurrent()) return;
      final result = rows;
      final success = result != null;
      if (_readSucceeded != success) setState(() => _readSucceeded = success);
      if (result != null) _listController.setTrackerInfos(result);
    });
  }

  Future<void> _close([TrackerInfo? row]) async {
    if (_busy) return;
    final l = context.appLocalizations;
    setState(() {
      _closingAll = row == null;
      _closingId = row?.id;
    });
    try {
      if (row == null) {
        final confirmed = await dialogs.showMessage(
          context: context,
          title: l.closeConnections,
          message: TextSpan(text: l.closeAllConnectionsPrompt),
          confirmText: l.closeConnections,
        );
        if (!mounted || confirmed != true) return;
      }
      final success = row == null
          ? await _core.closeConnections()
          : await _core.closeConnection(row.id);
      if (!mounted) return;
      if (!success) {
        context.showNotifier(
          l.closeConnectionFailed,
          level: MessageLevel.error,
        );
      }
      restartPolling();
    } catch (_) {
      if (mounted) {
        context.showNotifier(
          l.closeConnectionFailed,
          level: MessageLevel.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _closingAll = false;
          _closingId = null;
        });
      }
    }
  }

  @override
  void dispose() {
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
      searchState: AppBarSearchState(onSearch: _listController.search),
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.clearAll,
          tooltip: appLocalizations.closeConnections,
          isLoading: _closingAll,
          onPressed: _busy ? null : () => _close(),
        ),
      ],
      body: ValueListenableBuilder<TrackerInfosState>(
        valueListenable: _listController,
        builder: (context, state, _) {
          final connections = _listController.visible;
          final failed =
              _readSucceeded == false || _listController.filterFailed;
          final ready =
              _readSucceeded == true && !failed && !_listController.filtering;
          return ActivityStatus(
            count: connections.length,
            failed: failed,
            onRetry: _listController.filterFailed
                ? _listController.retryFilter
                : restartPolling,
            child: NullStatusSwitcher(
              isEmpty: connections.isEmpty,
              isSearching: ready && state.isSearching,
              holdsArrival: true,
              nullStatus: NullStatus(
                label: ready
                    ? appLocalizations.nullTip(appLocalizations.connections)
                    : null,
                illustration: NullStatusIllustration.connections,
              ),
              child: TrackerInfoAnimatedList(
                controller: _scrollController,
                padding: EdgeInsets.only(
                  top: 8,
                  bottom: 16 + BottomInsetScope.of(context),
                ),
                trackerInfos: connections,
                detailTitle: appLocalizations.details(
                  appLocalizations.connection,
                ),
                actionBuilder: (trackerInfo) => _BlockConnectionButton(
                  target: connectionEndpoint(
                    trackerInfo.title,
                    trackerInfo.metadata.destinationPort,
                  ),
                  busy: _closingId == trackerInfo.id,
                  onPressed: _busy ? null : () => _close(trackerInfo),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BlockConnectionButton extends StatelessWidget {
  final String target;
  final bool busy;
  final VoidCallback? onPressed;

  const _BlockConnectionButton({
    required this.target,
    required this.busy,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final label = '${context.appLocalizations.blockConnection} · $target';
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        enabled: onPressed != null,
        label: label,
        child: InkWell(
          customBorder: AppShape.circle,
          onTap: onPressed,
          child: SizedBox.square(
            dimension: kMinInteractiveDimension,
            child: Center(
              child: busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : GlyphIcon(
                      AppGlyphs.block,
                      size: 18,
                      color: onPressed == null
                          ? context.colorScheme.outline
                          : context.colorScheme.onSurfaceVariant,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
