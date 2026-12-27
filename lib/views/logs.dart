import 'dart:async';

import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/state.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

class LogListController extends ActivityListController<LogsState, Log> {
  LogListController() : super(const LogsState(), (state) => state.filtered);

  void search(String query) {
    changeFilter(value.copyWith(query: query));
  }

  void updateKeywords(List<String> keywords) {
    changeFilter(value.copyWith(keywords: keywords));
  }

  void setLogs(List<Log> logs) {
    if (identical(logs, value.logs)) {
      return;
    }
    value = value.copyWith(
      logs: value.autoScrollToEnd
          ? logs
          : retainTrimmedHead(value.logs, logs, pausedMaxLogsLength),
    );
  }

  void setAutoScrollToEnd(bool autoScrollToEnd) {
    value = value.copyWith(autoScrollToEnd: autoScrollToEnd);
  }

  void resumeAutoScrollToEnd(List<Log> logs) {
    value = value.copyWith(autoScrollToEnd: true, logs: logs);
  }
}

class LogsView extends ConsumerStatefulWidget {
  const LogsView({super.key});

  @override
  ConsumerState<LogsView> createState() => _LogsViewState();
}

class _LogsViewState extends ConsumerState<LogsView>
    with RouteMotionHoldMixin<LogsView> {
  final _listController = LogListController();
  late final ScrollController _scrollController;
  late final _physics = FollowEndScrollPhysics(
    isFollowing: () => _listController.value.autoScrollToEnd,
  );

  @override
  void initState() {
    super.initState();
    _scrollController = sheetScrollController(
      context,
      initialScrollOffset: double.maxFinite,
    );
    _listController.setLogs(ref.read(logsProvider).list);
    ref.listenManual(logsProvider.select((state) => state.revision), (_, _) {
      updateLogsThrottler();
    });
  }

  List<IconButtonData> _buildActions() {
    return [
      IconButtonData(
        glyph: AppGlyphs.export,
        tooltip: context.appLocalizations.exportLogs,
        onPressed: _handleExport,
      ),
    ];
  }

  @override
  void dispose() {
    _listController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _handleExport() async {
    final appLocalizations = context.appLocalizations;
    final summary = await dialogs.showMessage(
      title: appLocalizations.exportLogs,
      message: TextSpan(text: appLocalizations.logSummarySafe),
      confirmText: appLocalizations.logSummary,
      cancelText: appLocalizations.logFull,
    );
    if (!mounted || summary == null) return;
    if (!summary) {
      final confirmed = await dialogs.showMessage(
        title: appLocalizations.logFull,
        message: TextSpan(text: appLocalizations.logSummarySafe),
        confirmText: appLocalizations.exportLogs,
      );
      if (!mounted || confirmed != true) return;
    }
    final snapshot = _listController.value;
    final res = await globalState.safeRun<bool>(() async {
      final logs = await snapshot.filtered;
      if (!mounted) return false;
      return ref.read(logsProvider.notifier).exportLogs(logs, summary: summary);
    }, title: appLocalizations.exportLogs);
    if (res != true) return;
    unawaited(
      dialogs.showMessage(
        title: appLocalizations.tip,
        message: TextSpan(text: appLocalizations.exportSuccess),
      ),
    );
  }

  void updateLogsThrottler() {
    throttler.call(FunctionTag.logs, () {
      if (!mounted) {
        return;
      }
      updateWhenRouteSettled(
        () => _listController.setLogs(ref.read(logsProvider).list),
      );
    }, duration: renderThrottleDuration);
  }

  void _resume() {
    _listController.resumeAutoScrollToEnd(ref.read(logsProvider).list);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonScaffold(
      iconActions: _buildActions(),
      onKeywordsUpdate: _listController.updateKeywords,
      searchState: AppBarSearchState(onSearch: _listController.search),
      title: appLocalizations.logs,
      body: ValueListenableBuilder<LogsState>(
        valueListenable: _listController,
        builder: (context, state, _) {
          final logs = _listController.visible;
          final failed = _listController.filterFailed;
          final ready = !failed && !_listController.filtering;
          return ActivityStatus(
            count: logs.length,
            failed: failed,
            onRetry: failed ? _listController.retryFilter : null,
            onResume: state.autoScrollToEnd ? null : _resume,
            child: NullStatusSwitcher(
              isEmpty: logs.isEmpty,
              isSearching: ready && state.isSearching,
              nullStatus: NullStatus(
                illustration: NullStatusIllustration.logs,
                label: ready
                    ? appLocalizations.nullTip(appLocalizations.logs)
                    : null,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: FloatingScrollbar(
                  controller: _scrollController,
                  hintBuilder: (fraction) {
                    final index = (fraction * (logs.length - 1)).round();
                    return logs[index].dateTime;
                  },
                  child: ScrollToEndBox(
                    onCancelToEnd: () {
                      _listController.setAutoScrollToEnd(false);
                    },
                    onResumeToEnd: _resume,
                    controller: _scrollController,
                    enable: state.autoScrollToEnd,
                    child: SuperListView.separated(
                      physics: _physics,
                      reverse: true,
                      shrinkWrap: true,
                      controller: _scrollController,
                      padding: EdgeInsets.only(
                        bottom: 16 + BottomInsetScope.of(context),
                      ),
                      itemCount: logs.length,
                      extentEstimation: zeroDividerExtentEstimation,
                      separatorBuilder: (_, _) => const Divider(height: 0),
                      itemBuilder: (_, index) {
                        final log = logs[index];
                        return LogItem(
                          log: log,
                          onClick: (value) {
                            context.commonScaffoldState?.addKeyword(value);
                          },
                        );
                      },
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

class LogItem extends StatelessWidget {
  final Log log;
  final Function(String)? onClick;

  const LogItem({super.key, required this.log, this.onClick});

  @override
  Widget build(BuildContext context) {
    final tone = switch (log.logLevel) {
      LogLevel.warning => RecordTone.warning,
      LogLevel.error => RecordTone.error,
      LogLevel.info => RecordTone.neutral,
      LogLevel.debug || LogLevel.silent => RecordTone.muted,
    };
    final payload = LogPayload.parse(log.payload);
    void showDetail() {
      showInSheet<void>(
        context,
        builder: (_) => _LogDetailView(log: log, payload: payload),
      );
    }

    return RecordListItem(
      tone: tone,
      onTap: showDetail,
      header: RecordHeader(
        trailing: const GlyphIcon(AppGlyphs.chevronForward, size: 16),
        children: [
          RecordTimestamp(log.dateTime),
          RecordLabel(
            label: log.logLevel.name,
            tone: tone,
            onPressed: onClick == null
                ? null
                : () => onClick!(log.logLevel.name),
          ),
        ],
      ),
      body: _LogBody(
        payload: payload,
        errorColor: tone.accentColor(context),
        onTap: showDetail,
      ),
    );
  }
}

class _LogBody extends StatelessWidget {
  final LogPayload payload;
  final Color? errorColor;
  final VoidCallback onTap;

  const _LogBody({required this.payload, this.errorColor, required this.onTap});

  String get _sourceText => [
    payload.tag,
    if (payload.route case final route?) ...[route.source, route.sourceDetail],
  ].where((text) => text.isNotEmpty).join('  ·  ');

  @override
  Widget build(BuildContext context) {
    final styles = RecordTextStyles.of(context);
    final route = payload.route;
    if (route == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(payload.message, style: styles.primary, onTap: onTap),
          if (payload.tag.isNotEmpty) Text(payload.tag, style: styles.muted),
        ],
      );
    }
    return SelectableText.rich(
      TextSpan(
        children: [
          TextSpan(
            text: route.destination,
            style: styles.primary?.copyWith(fontWeight: FontWeight.w500),
          ),
          if (route.error.isNotEmpty)
            TextSpan(
              text: '\n${route.error}',
              style: styles.secondary?.copyWith(color: errorColor),
            ),
          const TextSpan(text: '\n'),
          if (route.rule.isNotEmpty) ...[
            TextSpan(text: route.rule, style: styles.secondary),
            TextSpan(text: ' \u2192 ', style: styles.muted?.toJetBrainsMono),
          ],
          TextSpan(
            text: route.proxy,
            style: styles.secondary?.copyWith(
              color: context.colorScheme.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
          TextSpan(text: '\n$_sourceText', style: styles.muted),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _LogDetailView extends StatelessWidget {
  const _LogDetailView({required this.log, required this.payload});

  final Log log;
  final LogPayload payload;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final entries = [
      (l.time, log.dateTime),
      (l.logLevel, log.logLevel.name),
      if (payload.route case final route?) ...[
        (l.destination, route.destination),
        (
          l.source,
          [
            route.source,
            route.sourceDetail,
          ].where((s) => s.isNotEmpty).join(' · '),
        ),
        (l.rule, route.rule),
        (l.outbound, route.proxy),
        (l.error, route.error),
      ],
    ];
    return CommonScaffold(
      title: l.details(l.log),
      body: ListView(
        padding: const EdgeInsets.symmetric(
          horizontal: 16,
        ).copyWith(top: context.contentTopPadding, bottom: 20),
        children: [
          if (log.payload.isNotEmpty)
            generateSectionV3(
              title: l.log,
              items: [DetailRow(title: log.payload, copyText: log.payload)],
            ),
          generateSectionV3(
            title: l.basicInfo,
            items: [
              for (final (title, value) in entries)
                if (value.isNotEmpty)
                  DetailRow.text(title: title, value: value),
            ],
          ),
        ],
      ),
    );
  }
}
