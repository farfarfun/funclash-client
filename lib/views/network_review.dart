import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash_controller/l10n/l10n.dart' as panel;
import 'package:funclash_controller/widgets/traffic_statistics.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/views/config/dns.dart';
import 'package:funclash/views/config/general.dart';
import 'package:funclash/views/config/network.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

class NetworkReview extends ConsumerStatefulWidget {
  const NetworkReview({super.key});

  @override
  ConsumerState<NetworkReview> createState() => _NetworkReviewState();
}

class _NetworkReviewState extends ConsumerState<NetworkReview> {
  List<String> _results = const [];
  Map<String, dynamic>? _state;
  int? _record;
  int _revision = 0;
  bool _checking = false;

  void _clear(Object? previous, Object? next) {
    setState(() {
      _revision++;
      _state = null;
      _record = null;
      _results = const [];
      _checking = false;
    });
  }

  Future<void> _check() async {
    if (_checking) return;
    final core = ref.read(coreHandlerProvider);
    final patch = ref.read(patchClashConfigProvider);
    final vpn = ref.read(vpnSettingProvider);
    final l = context.appLocalizations;
    _clear(null, null);
    final revision = _revision;
    _checking = true;
    try {
      final state = await core.networkState({
        'port': patch.mixedPort,
        'allow-lan': patch.allowLan,
        'vpn': system.isAndroid && vpn.enable,
        'addresses': vpn.addresses,
        'dual': vpn.ipv6,
        'exclude': patch.tun.routeExcludeAddress,
      });
      final record = await recordedProxyPort();
      if (!mounted || revision != _revision) return;
      setState(() {
        _state = state;
        _record = record;
      });
      if (state['running'] != true) return;
      final review = await core.networkReview();
      if (!mounted || revision != _revision) return;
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
      if (mounted && revision == _revision) setState(() => _results = [l.serviceFailed]);
    } finally {
      if (mounted && revision == _revision) setState(() => _checking = false);
    }
  }

  Future<void> _recover(int port) async {
    final revision = _revision;
    final l = context.appLocalizations;
    if (await dialogs.showMessage(
      title: l.networkProxyRecord,
      message: TextSpan(text: l.networkProxyCleanup),
    ) != true) return;
    bool current() {
      if (!mounted || revision != _revision) return false;
      final proxy = ref.read(proxyStateProvider);
      return !proxy.isStart || !proxy.systemProxy;
    }
    if (!current()) return;
    try {
      if (await recoverSystemProxy(port, current)) {
        if (current()) await _check();
        return;
      }
    } catch (_) {
      // The diagnostic report must never include a platform command or its arguments.
    }
    if (current()) dialogs.showNotifier(l.serviceFailed, level: MessageLevel.error);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    ref.listen<Profile?>(currentProfileProvider, _clear);
    final overrides = ref.watch(currentProfileProvider)?.overrides;
    final redirect = overrides != null &&
            overrides.tunOverrideKeys.contains(TunOverrideKey.autoRedirect)
        ? overrides.tun.autoRedirect
        : null;
    ref.listen(coreHandlerProvider, _clear);
    ref.listen(proxyStateProvider, _clear);
    ref.listen(patchClashConfigProvider, _clear);
    ref.listen(vpnSettingProvider, _clear);
    ref.listen(authorizedTunEnableProvider, _clear);
    final proxy = ref.watch(proxyStateProvider);
    final patch = ref.watch(patchClashConfigProvider);
    final android = system.isAndroid;
    final desired = android ? ref.watch(vpnSettingProvider).enable : patch.tun.enable;
    final active = android ? ref.watch(runningVpnOptionsProvider)?.effective : null;
    final saved = android ? ref.watch(vpnOptionsProvider).value?.effective : null;
    final denied = system.isDesktop && desired &&
        ref.watch(authorizedTunEnableProvider) == TunAuthorizationState.denied;
    final state = _state;
    final running = state?['running'] == true;
    final pending = running && (state?['tun'] != desired ||
        state?['port'] != patch.mixedPort ||
        state?['allowLan'] != patch.allowLan ||
        (android && saved != null && active != null && saved != active) ||
        (system.isLinux && desired && redirect != null && redirect != state?['redirect']));
    final tunnel = android ? 'VPN' : l.tun;
    String status(bool value) => value ? l.enabled : l.disabled;
    final rows = [
      '${l.networkSaved} · ${l.port} ${patch.mixedPort} · $tunnel ${status(desired)}',
      if (system.isDesktop) '${l.networkSaved} · ${l.systemProxy} ${status(proxy.systemProxy)}',
      if (state != null) ...[
        '${l.core} · ${running ? l.sessionRunning : l.sessionStopped}',
        if (running) '${l.trialCurrent} · ${l.port} ${state['port'] ?? l.unknown} · $tunnel ${status(state['tun'] == true)}',
        if (running && system.isLinux) '${l.autoRedirect} · ${status(state['redirect'] == true)}',
        if (_record != null) '${l.networkProxyOwned} · $_record',
      ],
      if (running) '${l.allowLan} · ${l.networkSaved} ${status(patch.allowLan)} · '
          '${l.trialCurrent} ${status(state?['allowLan'] == true)}',
      if (pending) l.networkPending,
      if (denied) l.tunAuthorizationFailed,
      if (state?['portBusy'] == true) l.networkPortBusy,
      if (state?['dnsLoop'] == true) l.networkDnsLoop,
      if (state?['addressError'] != null) switch (state?['addressError']) {
        'vpn_fake_overlap' => l.vpnFakeOverlap,
        'vpn_route_overlap' => l.vpnRouteOverlap,
        _ => l.vpnInvalidPair,
      },
    ];
    return CommonScaffold(
      title: l.networkDetection,
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 24),
        children: [
          Text(l.routeCheckHint),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _checking ? null : _check,
            child: Text(_checking ? l.hostConnecting : l.serviceCheck),
          ),
          for (final result in _results) ListItem(title: Text(result)),
          generateSectionV3(
            title: l.settings,
            items: [for (final row in rows) ListItem(title: Text(row))],
          ),
          if (denied) const TUNItem(),
          if (pending && android)
            TextButton(
              onPressed: ref.read(setupActionProvider.notifier).restartVpn,
              child: Text(l.restart),
            ),
          if (state?['portBusy'] == true || pending) const PortItem(),
          if (state?['dnsLoop'] == true)
            ListItem.open(title: const Text('DNS'), widget: const DnsView()),
          if (state?['addressError'] != null)
            ListItem.open(title: Text(l.vpnAddresses), widget: const VpnAddressesView()),
          if (_record != null && (!proxy.isStart || !proxy.systemProxy))
            TextButton(
              onPressed: _checking ? null : () => _recover(_record!),
              child: Text(l.networkProxyRecord),
            ),
          if (state != null || _results.isNotEmpty)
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
