import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

class NetworkReview extends ConsumerStatefulWidget {
  const NetworkReview({super.key});

  @override
  ConsumerState<NetworkReview> createState() => _NetworkReviewState();
}

class _NetworkReviewState extends ConsumerState<NetworkReview> {
  List<String> _results = const [];
  bool _checking = false;

  Future<void> _check() async {
    if (_checking) return;
    final core = ref.read(coreHandlerProvider);
    final profile = ref.read(currentProfileIdProvider);
    final l = context.appLocalizations;
    setState(() {
      _results = const [];
      _checking = true;
    });
    try {
      final results = await Future.wait([
        for (final (name, target) in [(l.direct, 'DIRECT'), (l.outboundMode, '')])
          () async {
            try {
              final probe = await core.probe(ProbeParams(
                url: 'https://www.gstatic.com/generate_204',
                proxyName: target,
                timeout: 8000,
                maxBody: 1024,
              ));
              if (probe != null && probe.statusCode > 0) {
                return '$name · HTTP ${probe.statusCode} · ${probe.delay} ms';
              }
              if (probe?.error == 'timeout') return '$name · ${l.timeout}';
            } catch (_) {
              return '$name · ${l.serviceFailed}';
            }
            return '$name · ${l.serviceFailed}';
          }(),
      ]);
      if (!mounted || profile != ref.read(currentProfileIdProvider)) return;
      setState(() => _results = results);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final running = ref.watch(isStartProvider) && !ref.watch(suspendProvider);
    final proxy = ref.watch(networkSettingProvider.select((s) => s.systemProxy));
    final tun = ref.watch(patchClashConfigProvider.select((s) => s.tun.enable));
    final vpn = ref.watch(vpnSettingProvider.select((s) => s.enable));
    final rows = [
      '${l.core} · ${running ? l.sessionRunning : l.sessionStopped}',
      if (system.isAndroid)
        'VPN · ${vpn ? l.enabled : l.disabled}'
      else ...[
        '${l.systemProxy} · ${proxy ? l.enabled : l.disabled}',
        '${l.tun} · ${tun ? l.enabled : l.disabled}',
      ],
    ];
    ref.listen(currentProfileIdProvider, (_, _) => setState(() => _results = const []));
    return CommonScaffold(
      title: l.networkDetection,
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 24),
        children: [
          generateSectionV3(
            title: l.settings,
            items: [for (final row in rows) ListItem(title: Text(row))],
          ),
          Text(l.routeCheckHint),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _checking || !running ? null : _check,
            child: Text(_checking ? l.hostConnecting : l.serviceCheck),
          ),
          for (final result in _results) ListItem(title: Text(result)),
          if (_results.isNotEmpty)
            TextButton.icon(
              onPressed: () async {
                final report = [l.settings, ...rows, ..._results].join('\n');
                try {
                  await Clipboard.setData(ClipboardData(text: report));
                  if (mounted) dialogs.showNotifier(l.copySuccess);
                } catch (_) {
                  if (mounted) dialogs.showNotifier(l.clipboardWriteFailed);
                }
              },
              icon: const GlyphIcon(AppGlyphs.copy),
              label: Text(l.copy),
            ),
        ],
      ),
    );
  }
}

class TrafficHistoryView extends ConsumerStatefulWidget {
  const TrafficHistoryView({super.key});

  @override
  ConsumerState<TrafficHistoryView> createState() => _TrafficHistoryViewState();
}

class _TrafficHistoryViewState extends ConsumerState<TrafficHistoryView> {
  late final _proxyOnly = ref.read(appSettingProvider).onlyStatisticsProxy;
  late Future<List<Map<String, dynamic>>> _history = _read();

  Future<List<Map<String, dynamic>>> _read() =>
      ref.read(coreHandlerProvider).trafficHistory(_proxyOnly);

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return CommonScaffold(
      title: l.trafficHistoryTitle,
      actions: [
        IconButton(
          tooltip: l.update,
          icon: const GlyphIcon(AppGlyphs.sync),
          onPressed: () => setState(() => _history = _read()),
        ),
      ],
      body: FutureBuilder(
        future: _history,
        builder: (_, snapshot) {
          final rows = snapshot.data;
          return ListView(
            padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 24),
            children: [
              Text(l.trafficHistoryNote),
              if (_proxyOnly) Text(l.onlyStatisticsProxy),
              if (snapshot.hasError)
                Text(l.serviceFailed)
              else if (rows == null)
                const LinearProgressIndicator()
              else if (rows.isEmpty)
                Text(l.unknown)
              else
                for (final row in rows)
                  ListItem(
                    title: Text(DateTime.fromMillisecondsSinceEpoch(
                      (row['hour'] as int) * 3600000,
                    ).toString().substring(0, 16)),
                    subtitle: Text(
                      '${l.upload} ${(row['up'] as int).traffic.show} · '
                      '${l.download} ${(row['down'] as int).traffic.show}',
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}
