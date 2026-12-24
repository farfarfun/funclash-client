import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash_controller/l10n/l10n.dart' as panel;
import 'package:funclash_controller/widgets/traffic_statistics.dart';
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
      final review = await core.networkReview();
      if (!mounted || profile != ref.read(currentProfileIdProvider)) return;
      String label(ProbeResult? result) => switch (result) {
        ProbeResult(error: 'timeout') => l.timeout,
        ProbeResult(statusCode: > 0) => 'HTTP ${result.statusCode} · ${result.delay} ms',
        _ => l.serviceFailed,
      };
      setState(() => _results = [
        '${l.direct} · ${label(review['direct'])}',
        '${l.outboundMode} · ${label(review['routed'])}',
      ]);
    } catch (_) {
      if (mounted && profile == ref.read(currentProfileIdProvider)) {
        setState(() => _results = [l.serviceFailed]);
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final running = ref.watch(isStartProvider) && !ref.watch(suspendProvider);
    final proxy = ref.watch(networkSettingProvider.select((s) => s.systemProxy));
    final tun = ref.watch(effectiveTunProvider);
    final denied = ref.watch(authorizedTunEnableProvider) == TunAuthorizationState.denied;
    final vpn = ref.watch(vpnSettingProvider.select((s) => s.enable));
    final rows = [
      '${l.core} · ${running ? l.sessionRunning : l.sessionStopped}',
      if (system.isAndroid)
        'VPN · ${vpn ? l.enabled : l.disabled}'
      else ...[
        '${l.systemProxy} · ${proxy ? l.enabled : l.disabled}',
        '${l.tun} · ${running && tun ? l.enabled : l.disabled}',
      if (system.isDesktop && denied) l.tunAuthorizationFailed,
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

class TrafficHistoryView extends ConsumerWidget {
  const TrafficHistoryView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(coreHandlerProvider);
    return CommonScaffold(
      title: context.appLocalizations.trafficHistoryTitle,
      body: Localizations.override(
        context: context,
        delegates: const [panel.AppLocalizations.delegate],
        child: TrafficStatistics(
          key: ObjectKey(core),
          read: core.trafficReport,
          configure: core.trafficSettings,
          padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 24),
        ),
      ),
    );
  }
}
