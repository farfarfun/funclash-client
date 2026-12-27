import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

class DnsQueryListController
    extends ActivityListController<DnsQueriesState, DnsQuery> {
  DnsQueryListController()
    : super(const DnsQueriesState(), (state) => state.filtered);

  void search(String query) {
    changeFilter(value.copyWith(query: query));
  }

  void updateKeywords(List<String> keywords) {
    changeFilter(value.copyWith(keywords: keywords));
  }

  void setDnsQueries(List<DnsQuery> dnsQueries) {
    if (identical(dnsQueries, value.dnsQueries)) {
      return;
    }
    value = value.copyWith(
      dnsQueries: value.autoScrollToEnd
          ? dnsQueries
          : retainTrimmedHead(
              value.dnsQueries,
              dnsQueries,
              pausedMaxDnsQueriesLength,
            ),
    );
  }

  void setAutoScrollToEnd(bool autoScrollToEnd) {
    value = value.copyWith(autoScrollToEnd: autoScrollToEnd);
  }

  void resumeAutoScrollToEnd(List<DnsQuery> dnsQueries) {
    value = value.copyWith(autoScrollToEnd: true, dnsQueries: dnsQueries);
  }
}

class DnsQueriesView extends ConsumerStatefulWidget {
  final ScrollController? scrollController;

  const DnsQueriesView({super.key, this.scrollController});

  @override
  ConsumerState<DnsQueriesView> createState() => _DnsQueriesViewState();
}

class _DnsQueriesViewState extends ConsumerState<DnsQueriesView>
    with RouteMotionHoldMixin<DnsQueriesView> {
  final _listController = DnsQueryListController();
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
    _listController.setDnsQueries(ref.read(dnsQueriesProvider).list);
    ref.listenManual(dnsQueriesProvider.select((state) => state.revision), (
      _,
      _,
    ) {
      _updateDnsQueriesThrottler();
    });
  }

  @override
  void dispose() {
    _listController.dispose();
    if (widget.scrollController == null) {
      _scrollController.dispose();
    }
    super.dispose();
  }

  void _updateDnsQueriesThrottler() {
    throttler.call(FunctionTag.dnsQueries, () {
      if (!mounted) {
        return;
      }
      updateWhenRouteSettled(
        () => _listController.setDnsQueries(ref.read(dnsQueriesProvider).list),
      );
    }, duration: renderThrottleDuration);
  }

  void _resume() {
    _listController.resumeAutoScrollToEnd(ref.read(dnsQueriesProvider).list);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonScaffold(
      title: PageLabel.dns.label,
      searchState: AppBarSearchState(onSearch: _listController.search),
      onKeywordsUpdate: _listController.updateKeywords,
      body: ValueListenableBuilder<DnsQueriesState>(
        valueListenable: _listController,
        builder: (context, state, _) {
          final dnsQueries = _listController.visible;
          final failed = _listController.filterFailed;
          final ready = !failed && !_listController.filtering;
          return ActivityStatus(
            count: dnsQueries.length,
            failed: failed,
            onRetry: failed ? _listController.retryFilter : null,
            onResume: state.autoScrollToEnd ? null : _resume,
            child: NullStatusSwitcher(
              isEmpty: dnsQueries.isEmpty,
              isSearching: ready && state.isSearching,
              nullStatus: NullStatus(
                label: ready
                    ? appLocalizations.nullTip(appLocalizations.dnsQueries)
                    : null,
                illustration: NullStatusIllustration.dns,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: FloatingScrollbar(
                  controller: _scrollController,
                  hintBuilder: (fraction) {
                    final index = (fraction * (dnsQueries.length - 1)).round();
                    return dnsQueries[index].time.showFull;
                  },
                  child: ScrollToEndBox(
                    controller: _scrollController,
                    enable: state.autoScrollToEnd,
                    onCancelToEnd: () {
                      _listController.setAutoScrollToEnd(false);
                    },
                    onResumeToEnd: _resume,
                    child: SuperListView.separated(
                      reverse: true,
                      shrinkWrap: true,
                      physics: _physics,
                      controller: _scrollController,
                      padding: EdgeInsets.only(
                        bottom: 16 + BottomInsetScope.of(context),
                      ),
                      itemCount: dnsQueries.length,
                      extentEstimation: zeroDividerExtentEstimation,
                      separatorBuilder: (_, _) => const Divider(height: 0),
                      itemBuilder: (_, index) {
                        return DnsQueryItem(
                          dnsQuery: dnsQueries[index],
                          onClickKeyword: (value) {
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

class DnsQueryItem extends StatelessWidget {
  final DnsQuery dnsQuery;
  final ValueChanged<String>? onClickKeyword;

  const DnsQueryItem({super.key, required this.dnsQuery, this.onClickKeyword});

  void _showDetail(BuildContext context) {
    showInSheet<void>(
      context,
      builder: (_) {
        return CommonScaffold(
          body: DnsQueryDetailView(dnsQuery: dnsQuery),
          title: context.appLocalizations.details('DNS'),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final styles = RecordTextStyles.of(context);
    final tone = dnsQuery.isFailed ? RecordTone.error : RecordTone.neutral;
    final summary = dnsQuery.error.isNotEmpty
        ? dnsQuery.error
        : dnsQuery.answers.join(', ');
    final latency = '${dnsQuery.delay} ms';
    final onFilter = onClickKeyword;
    Widget filter(String tag, {RecordTone tone = RecordTone.neutral}) {
      return RecordLabel(
        label: tag,
        tone: tone,
        onPressed: onFilter == null ? null : () => onFilter(tag),
      );
    }

    return RecordListItem(
      tone: tone,
      onTap: () => _showDetail(context),
      header: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Text(
              dnsQuery.domain,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: styles.primary?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            latency,
            semanticsLabel: '${l.delay} $latency',
            style: context.textTheme.labelMedium?.copyWith(
              color:
                  tone.accentColor(context) ??
                  context.colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (dnsQuery.type.isNotEmpty) filter(dnsQuery.type),
              if (dnsQuery.hasFailureRcode)
                filter(dnsQuery.rcode, tone: RecordTone.error)
              else if (dnsQuery.isFailed)
                RecordLabel(label: l.error, tone: RecordTone.error)
              else if (dnsQuery.rcode.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    GlyphIcon(
                      AppGlyphs.checkCircle,
                      size: 16,
                      color: context.colorScheme.primary,
                    ),
                    Text(dnsQuery.rcode, style: styles.secondary),
                  ],
                ),
              for (final tag in dnsQuery.resultTags)
                if (tag != dnsQuery.rcode) filter(tag),
              RecordTimestamp(dnsQuery.time.showFull),
            ],
          ),
          if (summary.isNotEmpty)
            Text(
              summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: styles.secondary?.copyWith(
                color: tone.accentColor(context),
              ),
            ),
          if (dnsQuery.upstream.isNotEmpty)
            Text(
              dnsQuery.upstream,
              style: styles.muted,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }
}

class DnsQueryDetailView extends StatelessWidget {
  final DnsQuery dnsQuery;

  const DnsQueryDetailView({super.key, required this.dnsQuery});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final entries = [
      (appLocalizations.time, dnsQuery.time.showFull),
      (appLocalizations.domain, dnsQuery.domain),
      (appLocalizations.recordType, dnsQuery.type),
      (appLocalizations.initiator, dnsQuery.initiator?.label ?? ''),
      (appLocalizations.source, dnsQuery.upstream),
      (
        appLocalizations.cache,
        dnsQuery.cached ? appLocalizations.yes : appLocalizations.no,
      ),
      (appLocalizations.responseCode, dnsQuery.rcode),
      (appLocalizations.delay, '${dnsQuery.delay} ms'),
    ];
    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
      ).copyWith(bottom: 20, top: context.contentTopPadding),
      children: [
        generateSectionV3(
          title: appLocalizations.basicInfo,
          items: [
            for (final (title, value) in entries)
              if (value.isNotEmpty) DetailRow.text(title: title, value: value),
          ],
        ),
        if (dnsQuery.error.isNotEmpty)
          generateSectionV3(
            title: appLocalizations.error,
            items: [
              DetailRow(
                title: dnsQuery.error,
                titleStyle: context.textTheme.bodyMedium?.copyWith(
                  color: context.colorScheme.error,
                ),
                copyText: dnsQuery.error,
              ),
            ],
          ),
        if (dnsQuery.answers.isNotEmpty)
          generateSectionV3(
            title: appLocalizations.answers,
            items: [
              for (final answer in dnsQuery.answers)
                DetailRow(title: answer, copyText: answer),
            ],
          ),
      ],
    );
  }
}
