import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/providers/config.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:funclash_controller/common/connection_timeline.dart';
import 'package:funclash_controller/features/connection/connection_labels.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String _ruleText(TrackerInfo trackerInfo) {
  final rule = trackerInfo.rule;
  final rulePayload = trackerInfo.rulePayload;
  if (rulePayload.isNotEmpty) {
    return '$rule($rulePayload)';
  }
  return rule;
}

class TrackerInfoItem extends ConsumerWidget {
  final TrackerInfo trackerInfo;
  final bool isLive;
  final ValueChanged<String>? onClickKeyword;
  final Widget? action;
  final String detailTitle;

  const TrackerInfoItem({
    super.key,
    required this.trackerInfo,
    this.isLive = false,
    this.onClickKeyword,
    this.action,
    required this.detailTitle,
  });

  @override
  Widget build(BuildContext context, ref) {
    final showIcon = ref.watch(
      patchClashConfigProvider.select(
        (state) =>
            state.findProcessMode == FindProcessMode.always && system.isAndroid,
      ),
    );
    return RecordListItem(
      onTap: () {
        showInSheet<void>(
          context,
          builder: (_) {
            return CommonScaffold(
              body: TrackerInfoDetailView(trackerInfo: trackerInfo),
              title: detailTitle,
            );
          },
        );
      },
      header: _buildHeader(context),
      body: _TrackerInfoBody(
        trackerInfo: trackerInfo,
        showIcon: showIcon,
        onClickKeyword: onClickKeyword,
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final l = context.appLocalizations;
    final start = trackerInfo.start;
    final network = trackerInfo.metadata.network;
    final showRates =
        isLive &&
        (trackerInfo.uploadSpeed != null || trackerInfo.downloadSpeed != null);
    return RecordHeader(
      trailing: showRates
          ? ConnectionRates(
              uploadSpeed: trackerInfo.uploadSpeed?.traffic.show,
              downloadSpeed: trackerInfo.downloadSpeed?.traffic.show,
              uploadLabel: l.upload,
              downloadLabel: l.download,
              action: action,
            )
          : action,
      children: [
        if (start.millisecondsSinceEpoch > 0)
          isLive
              ? Text(start.getLastUpdateTimeDesc(context, compact: true))
              : RecordTimestamp(start.showFull),
        if (network.isNotEmpty)
          Text(
            network.toUpperCase(),
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
      ],
    );
  }
}

class _TrackerInfoBody extends StatelessWidget {
  final TrackerInfo trackerInfo;
  final bool showIcon;
  final ValueChanged<String>? onClickKeyword;

  const _TrackerInfoBody({
    required this.trackerInfo,
    required this.showIcon,
    this.onClickKeyword,
  });

  VoidCallback? _filter(String keyword) {
    final onClick = onClickKeyword;
    return onClick == null ? null : () => onClick(keyword);
  }

  Widget _buildTitle(RecordTextStyles styles) {
    final metadata = trackerInfo.metadata;
    final title = ConnectionTarget(
      host: trackerInfo.title,
      port: metadata.destinationPort,
      address: metadata.host.isEmpty ? '' : metadata.destinationIP,
      style: styles.primary?.copyWith(fontWeight: FontWeight.w500),
      addressStyle: styles.muted,
    );
    final process = metadata.process;
    if (!showIcon || process.isEmpty) {
      return title;
    }
    return Row(
      spacing: 8,
      children: [
        RecordFilter(
          label: process,
          onPressed: _filter(process),
          child: PackageIcon(packageName: process, size: 24),
        ),
        Flexible(child: title),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final styles = RecordTextStyles.of(context);
    final metadata = trackerInfo.metadata;
    final rule = _ruleText(trackerInfo);
    final chains = trackerInfo.chains.reversed.where((name) => name.isNotEmpty);
    final source = [
      trackerInfo.progressText,
      connectionEndpoint(metadata.sourceIP, metadata.sourcePort),
    ].where((text) => text.isNotEmpty).join('  ·  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        if (trackerInfo.title.isNotEmpty ||
            (showIcon && metadata.process.isNotEmpty))
          _buildTitle(styles),
        if (trackerInfo.failureStage case final stage?)
          Text(
            '${context.appLocalizations.failedStage} · ${stage.toUpperCase()}',
            style: TextStyle(color: colorScheme.error),
          ),
        if (rule.isNotEmpty || chains.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (rule.isNotEmpty) Text(rule, style: styles.secondary),
              for (final (index, chain) in chains.indexed)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    if (index > 0 || rule.isNotEmpty) const RecordArrow(),
                    Flexible(
                      child: RecordFilter(
                        label: chain,
                        onPressed: _filter(chain),
                        child: TonalChip(
                          label: chain,
                          color: colorScheme.secondaryContainer,
                          foregroundColor: colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        if (source.isNotEmpty) Text(source, style: styles.muted),
      ],
    );
  }
}

class TrackerInfoDetailView extends StatelessWidget {
  final TrackerInfo trackerInfo;

  const TrackerInfoDetailView({super.key, required this.trackerInfo});

  Widget _buildChains(BuildContext context, List<String> chains) {
    return DetailRow(
      title: context.appLocalizations.proxyChains,
      copyText: chains.join(' → '),
      value: Wrap(
        spacing: 6,
        runSpacing: 4,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (index, chain) in chains.indexed)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (index > 0) const RecordArrow(),
                Flexible(child: MetaChip(label: chain)),
              ],
            ),
        ],
      ),
    );
  }

  List<Widget> _buildRows(List<(String, String)> entries) {
    return [
      for (final (title, value) in entries)
        if (value.isNotEmpty) DetailRow.text(title: title, value: value),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final metadata = trackerInfo.metadata;
    final chains = trackerInfo.chains.reversed
        .where((name) => name.isNotEmpty)
        .toList();
    final timeline = connectionTimeline(
      trackerInfo.timings,
      trackerInfo.failureStage,
      tls: appLocalizations.proxyHandshake,
      firstByte: appLocalizations.firstResponse,
      failed: appLocalizations.failedStage,
      dial: appLocalizations.connection,
    );
    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
      ).copyWith(bottom: 20, top: context.contentTopPadding),
      children: [
        generateSectionV3(
          title: appLocalizations.basicInfo,
          items: _buildRows([
            if (trackerInfo.start.millisecondsSinceEpoch > 0)
              (appLocalizations.creationTime, trackerInfo.start.showFull),
            (appLocalizations.networkType, metadata.network),
            (appLocalizations.process, trackerInfo.progressText),
            (appLocalizations.rule, _ruleText(trackerInfo)),
            (appLocalizations.upload, trackerInfo.upload.traffic.show),
            (appLocalizations.download, trackerInfo.download.traffic.show),
          ]),
        ),
        generateSectionV3(
          title: appLocalizations.proxies,
          items: [
            if (chains.length > 1) _buildChains(context, chains),
            if (chains.length == 1)
              DetailRow.text(
                title: appLocalizations.outbound,
                value: chains.single,
              ),
          ],
        ),
        if (timeline.isNotEmpty)
          generateSectionV3(
            title: appLocalizations.requestTimeline,
            items: [
              ..._buildRows(timeline),
              DetailRow(
                title: appLocalizations.copyTimings,
                copyText: timeline
                    .map((row) => '${row.$1} · ${row.$2}')
                    .join('\n'),
              ),
            ],
          ),
        generateSectionV3(
          title: appLocalizations.address,
          items: _buildRows([
            (
              appLocalizations.host,
              metadata.destinationIP.isEmpty
                  ? connectionEndpoint(metadata.host, metadata.destinationPort)
                  : metadata.host,
            ),
            (
              appLocalizations.source,
              connectionEndpoint(metadata.sourceIP, metadata.sourcePort),
            ),
            (
              appLocalizations.destination,
              connectionEndpoint(
                metadata.destinationIP,
                metadata.destinationPort,
              ),
            ),
            (
              appLocalizations.destinationGeoIP,
              metadata.destinationGeoIP.join(' '),
            ),
            (appLocalizations.destinationIPASN, metadata.destinationIPASN),
            (appLocalizations.remoteDestination, metadata.remoteDestination),
          ]),
        ),
        generateSectionV3(
          title: appLocalizations.network,
          items: [
            ..._buildRows([
              (appLocalizations.specialProxy, metadata.specialProxy),
              (appLocalizations.specialRules, metadata.specialRules),
              (appLocalizations.dnsMode, metadata.dnsMode?.name ?? ''),
            ]),
          ],
        ),
      ],
    );
  }
}
