import 'package:funclash/common/common.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/views/config/tun.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' show dirname, join;

typedef _VpnUpdate<T> = VpnProps Function(VpnProps state, T value);

typedef _NetworkUpdate<T> = NetworkProps Function(NetworkProps state, T value);

typedef _TunUpdate<T> =
    PatchClashConfig Function(PatchClashConfig state, T value);

ConfigWriter<T> _vpnWriter<T>(_VpnUpdate<T> update) {
  return (ref, value) => ref
      .read(vpnSettingProvider.notifier)
      .update((state) => update(state, value));
}

ConfigWriter<T> _networkWriter<T>(_NetworkUpdate<T> update) {
  return (ref, value) => ref
      .read(networkSettingProvider.notifier)
      .update((state) => update(state, value));
}

ConfigWriter<T> _tunWriter<T>(_TunUpdate<T> update) {
  return (ref, value) => ref
      .read(patchClashConfigProvider.notifier)
      .update((state) => update(state, value));
}

ConfigToggleItem _vpnToggle({
  required ConfigLabel title,
  required bool Function(VpnProps state) select,
  required _VpnUpdate<bool> update,
}) {
  return ConfigToggleItem(
    title: title,
    selector: vpnSettingProvider.select(select),
    onChanged: _vpnWriter(update),
  );
}

ConfigToggleItem _networkToggle({
  required ConfigLabel title,
  required bool Function(NetworkProps state) select,
  required _NetworkUpdate<bool> update,
}) {
  return ConfigToggleItem(
    title: title,
    selector: networkSettingProvider.select(select),
    onChanged: _networkWriter(update),
  );
}

class VPNItem extends ConsumerWidget {
  const VPNItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _vpnToggle(
      title: (l) => 'VPN',
      select: (state) => state.enable,
      update: (state, value) => state.copyWith(enable: value),
    );
  }
}

class TUNItem extends ConsumerWidget {
  const TUNItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final denied = ref.watch(authorizedTunEnableProvider) == TunAuthorizationState.denied;
    final toggle = ConfigToggleItem(
      title: (l) => l.tun,
      selector: patchClashConfigProvider.select((state) => state.tun.enable),
      onChanged: _tunWriter(
        (state, value) => state.copyWith.tun(enable: value),
      ),
    );
    if (!denied || !ref.watch(patchClashConfigProvider.select((s) => s.tun.enable))) {
      return toggle;
    }
    final l = context.appLocalizations;
    return Column(
      children: [
        toggle,
        ListItem(
          title: Text(l.tunAuthorizationFailed),
          trailing: TextButton(
            onPressed: ref.read(setupActionProvider.notifier).retryTunAuthorization,
            child: Text(l.retry),
          ),
        ),
      ],
    );
  }
}

class AllowBypassItem extends ConsumerWidget {
  const AllowBypassItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _vpnToggle(
      title: (l) => l.allowBypass,
      select: (state) => state.allowBypass,
      update: (state, value) => state.copyWith(allowBypass: value),
    );
  }
}

class VpnSystemProxyItem extends ConsumerWidget {
  const VpnSystemProxyItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _vpnToggle(
      title: (l) => l.systemProxy,
      select: (state) => state.systemProxy,
      update: (state, value) => state.copyWith(systemProxy: value),
    );
  }
}

class SystemProxyItem extends ConsumerWidget {
  const SystemProxyItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _networkToggle(
      title: (l) => l.systemProxy,
      select: (state) => state.systemProxy,
      update: (state, value) => state.copyWith(systemProxy: value),
    );
  }
}

class Ipv6Item extends ConsumerWidget {
  const Ipv6Item({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _vpnToggle(
      title: (l) => 'IPv6',
      select: (state) => state.ipv6,
      update: (state, value) => state.copyWith(ipv6: value),
    );
  }
}

class AutoSetSystemDnsItem extends ConsumerWidget {
  const AutoSetSystemDnsItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _networkToggle(
      title: (l) => l.autoSetSystemDns,
      select: (state) => state.autoSetSystemDns,
      update: (state, value) => state.copyWith(autoSetSystemDns: value),
    );
  }
}

class DNSHijackingItem extends ConsumerWidget {
  const DNSHijackingItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _vpnToggle(
      title: (l) => l.dnsHijacking,
      select: (state) => state.dnsHijacking,
      update: (state, value) => state.copyWith(dnsHijacking: value),
    );
  }
}

class TunStackItem extends ConsumerWidget {
  const TunStackItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final options = [TunStack.mips, if (system.isLinux) ...[TunStack.system, TunStack.mixed]];
    return ConfigOptionsItem<TunStack>(
      title: (l) => l.stackMode,
      options: options,
      textBuilder: (stack) => options.contains(stack)
          ? stack.name
          : '${stack.name} · ${context.appLocalizations.hostUnsupported} → mips',
      selector: patchClashConfigProvider.select((state) => state.tun.stack),
      onChanged: _tunWriter((state, value) => state.copyWith.tun(stack: value)),
    );
  }
}

class InterfaceNameModeItem extends ConsumerWidget {
  const InterfaceNameModeItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    return ConfigOptionsItem<InterfaceNameMode>(
      title: (l) => l.interfaceNameMode,
      options: InterfaceNameMode.values,
      textBuilder: (mode) => switch (mode) {
        InterfaceNameMode.clear => appLocalizations.interfaceNameModeClear,
        InterfaceNameMode.follow => appLocalizations.interfaceNameModeFollow,
        InterfaceNameMode.custom => appLocalizations.interfaceNameModeCustom,
      },
      selector: patchClashConfigProvider.select(
        (state) => state.interfaceNameMode,
      ),
      onChanged: _tunWriter(
        (state, value) => state.copyWith(interfaceNameMode: value),
      ),
    );
  }
}

class InterfaceNameItem extends ConsumerWidget {
  const InterfaceNameItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigTextItem(
      title: (l) => l.interfaceName,
      maxLength: TextInputLimits.name,
      selector: patchClashConfigProvider.select((state) => state.interfaceName),
      onChanged: _tunWriter(
        (state, value) => state.copyWith(interfaceName: value.trim()),
      ),
    );
  }
}

class BypassPrivateRouteItem extends ConsumerWidget {
  const BypassPrivateRouteItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return _networkToggle(
      title: (l) => l.bypassPrivateRoute,
      select: (state) => state.bypassPrivateRoute,
      update: (state, value) => state.copyWith(bypassPrivateRoute: value),
    );
  }
}

class BypassDomainItem extends ConsumerWidget {
  const BypassDomainItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigListEditItem(
      title: (l) => l.bypassDomain,
      itemMaxLength: TextInputLimits.domain,
      selector: networkSettingProvider.select((state) => state.bypassDomain),
      onChanged: _networkWriter(
        (state, value) => state.copyWith(bypassDomain: value),
      ),
    );
  }
}

class RouteAddressItem extends ConsumerWidget {
  const RouteAddressItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    return ConfigListEditItem(
      title: (l) => l.routeAddress,
      itemMaxLength: TextInputLimits.cidr,
      itemValidator: validateCidr,
      selector: patchClashConfigProvider.select(
        (state) => state.tun.routeAddress,
      ),
      onChanged: _tunWriter(
        (state, value) => state.copyWith.tun(routeAddress: value),
      ),
    );
  }
}

class LoopbackItem extends StatelessWidget {
  const LoopbackItem({super.key});

  @override
  Widget build(BuildContext context) {
    return ListItem(
      title: Text(context.appLocalizations.loopback),
      onTap: () {
        windows?.runas(
          '"${join(dirname(AppPlatform.executablePath), "EnableLoopback.exe")}"',
          '',
        );
      },
    );
  }
}

const _maxUint32 = 0xFFFFFFFF;

// The congestion controls mipstack registers, cubic first as its default.
const _congestionControllers = [
  defaultCongestionController,
  'reno',
];

class _NumberItem extends ConsumerWidget {
  const _NumberItem({
    required this.title,
    required this.select,
    required this.update,
    this.isSeconds = false,
    this.min = 0,
    this.max = _maxUint32,
  });

  final ConfigLabel title;
  final int Function(PatchClashConfig state) select;
  final _TunUpdate<int> update;
  final bool isSeconds;
  final int min;
  final int max;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final label = title(appLocalizations);
    final value = ref.watch(patchClashConfigProvider.select(select));
    return ListItem.input(
      title: Text(label),
      subtitle: Text(
        isSeconds ? appLocalizations.secondsCount(value) : '$value',
      ),
      dialogTitle: label,
      value: '$value',
      resetValue: '${select(defaultClashConfig)}',
      suffixText: isSeconds ? appLocalizations.seconds : null,
      maxLength: TextInputLimits.number,
      keyboardType: TextInputType.number,
      validator: (value) {
        final number = int.tryParse(value?.trim() ?? '');
        if (number == null) {
          return appLocalizations.numberTip(label);
        }
        return number < min || number > max
            ? appLocalizations.numberRangeTip(label, '$min', '$max')
            : null;
      },
      onChanged: (value) {
        if (value == null) {
          return;
        }
        ref
            .read(patchClashConfigProvider.notifier)
            .update((state) => update(state, int.parse(value.trim())));
      },
    );
  }
}

List<Widget> tunItems({
  required bool isLinux,
  required bool isWindows,
  required bool isMipsStack,
}) {
  return [
    _NumberItem(
      title: (l) => 'MTU',
      min: minTunMtu,
      max: maxTunMtu,
      select: (state) => state.tun.mtu,
      update: (state, value) => state.copyWith.tun(mtu: value),
    ),
    if (isMipsStack)
      ConfigOptionsItem<String>(
        title: (l) => l.congestionController,
        options: _congestionControllers,
        textBuilder: (value) => _congestionControllers.contains(value)
            ? value
            : '$value · ${currentAppLocalizations.hostUnsupported} → cubic',
        selector: patchClashConfigProvider.select(
          (state) => state.tun.congestionController,
        ),
        onChanged: _tunWriter(
          (state, value) => state.copyWith.tun(congestionController: value),
        ),
      ),
    if (isLinux || isWindows)
      ConfigToggleItem(
        title: (l) => l.strictRoute,
        selector: patchClashConfigProvider.select(
          (state) => state.tun.strictRoute,
        ),
        onChanged: _tunWriter(
          (state, value) => state.copyWith.tun(strictRoute: value),
        ),
      ),
    const BypassPrivateRouteItem(),
    const RouteAddressItem(),
    ConfigListEditItem(
      title: (l) => l.routeExcludeAddress,
      itemMaxLength: TextInputLimits.cidr,
      itemValidator: validateCidr,
      selector: patchClashConfigProvider.select(
        (state) => state.tun.routeExcludeAddress,
      ),
      onChanged: _tunWriter(
        (state, value) => state.copyWith.tun(routeExcludeAddress: value),
      ),
    ),
  ];
}

class TunSection extends ConsumerWidget {
  const TunSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMipsStack = ref.watch(
      patchClashConfigProvider.select(
        (state) => state.tun.supportedStack(linux: system.isLinux) == TunStack.mips,
      ),
    );
    final appLocalizations = context.appLocalizations;
    return generateSectionV3(
      title: appLocalizations.tun,
      items: [
        ...tunItems(
          isLinux: system.isLinux,
          isWindows: system.isWindows,
          isMipsStack: isMipsStack,
        ),
        if (system.isLinux)
          if (ref.watch(currentProfileIdProvider) case final id?)
            ListItem.open(
              title: Text(appLocalizations.autoRedirect),
              subtitle: Text(appLocalizations.autoRedirectDesc),
              widget: TunView(id),
            ),
      ],
      footer: [
        if (system.isLinux || system.isWindows)
          appLocalizations.strictRouteDesc,
        appLocalizations.bypassPrivateRouteDesc,
      ].join('\n'),
    );
  }
}

List<Widget> outboundItems({required bool isDesktop, required bool isLinux}) {
  return [
    if (isDesktop) ...[
      ConfigToggleItem(
        title: (l) => l.disableKeepAlive,
        selector: patchClashConfigProvider.select(
          (state) => state.disableKeepAlive,
        ),
        onChanged: _tunWriter(
          (state, value) => state.copyWith(disableKeepAlive: value),
        ),
      ),
      _NumberItem(
        title: (l) => l.keepAliveIdle,
        isSeconds: true,
        select: (state) => state.keepAliveIdle,
        update: (state, value) => state.copyWith(keepAliveIdle: value),
      ),
      _NumberItem(
        title: (l) => l.keepAliveIntervalDesc,
        isSeconds: true,
        select: (state) => state.keepAliveInterval,
        update: (state, value) => state.copyWith(keepAliveInterval: value),
      ),
    ],
    if (isLinux)
      _NumberItem(
        title: (l) => l.routingMark,
        select: (state) => state.routingMark,
        update: (state, value) => state.copyWith(routingMark: value),
      ),
  ];
}

List<Widget> networkOptionsItems({
  required bool isDesktop,
  required bool isMacOS,
  required bool isCustomInterfaceName,
}) {
  return [
    if (isDesktop) const TUNItem(),
    if (isMacOS) const AutoSetSystemDnsItem(),
    const TunStackItem(),
    if (isDesktop) ...[
      const InterfaceNameModeItem(),
      if (isCustomInterfaceName) const InterfaceNameItem(),
    ],
  ];
}

class VpnSections extends ConsumerWidget {
  const VpnSections({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final authenticationEnable = ref.watch(
      networkSettingProvider.select((state) => state.authentication.enable),
    );
    return Column(
      children: [
        generateSectionV3(
          items: const [VPNItem()],
          footer: appLocalizations.vpnEnableDesc,
        ),
        generateSectionV3(
          title: 'VPN',
          items: const [
            VpnSystemProxyItem(),
            BypassDomainItem(),
            AllowBypassItem(),
            Ipv6Item(),
            DNSHijackingItem(),
            _VpnAddressesItem(),
          ],
          footer: [
            if (authenticationEnable)
              appLocalizations.authenticationSystemProxyDesc,
            appLocalizations.bypassDomainDesc,
            appLocalizations.ipv6InboundDesc,
          ].join('\n'),
        ),
      ],
    );
  }
}

class _VpnAddressesItem extends StatelessWidget {
  const _VpnAddressesItem();

  @override
  Widget build(BuildContext context) => ListItem.open(
    leading: const GlyphIcon(AppGlyphs.networkCheck),
    title: Text(context.appLocalizations.vpnAddresses),
    widget: const VpnAddressesView(),
  );
}

class VpnAddressesView extends ConsumerStatefulWidget {
  const VpnAddressesView({super.key});

  @override
  ConsumerState<VpnAddressesView> createState() => _VpnAddressesViewState();
}

class _VpnAddressesViewState extends ConsumerState<VpnAddressesView> {
  final _fields = {
    for (final name in ['ipv4', 'dns4', 'ipv6', 'dns6']) name: TextEditingController(),
  };
  Map<String, dynamic>? _suggestion;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _reset(ref.read(vpnSettingProvider).addresses);
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _fill(Map<String, dynamic> addresses) {
    for (final entry in _fields.entries) {
      entry.value.text = addresses[entry.key] as String? ?? '';
    }
    setState(() {
      _suggestion = null;
      _error = null;
    });
  }

  Future<void> _reset(Map<String, String> saved) async {
    setState(() => _busy = true);
    try {
      final defaults = await vpnAddressPlan({'addresses': <String, String>{}});
      if (mounted) _fill({...defaults['addresses'] as Map<String, dynamic>, ...saved});
    } catch (_) {
      if (mounted) _error = 'invalid_vpn_address';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final patch = ref.read(patchClashConfigProvider);
      final active = ref.read(currentProfileIdProvider);
      final dual = ref.read(vpnSettingProvider).ipv6;
      final applied = ref.read(isStartProvider)
          ? await ref.read(coreHandlerProvider).getAppliedConfig()
          : null;
      final result = await vpnAddressPlan({
        'addresses': _fields.map((key, field) => MapEntry(key, field.text.trim())),
        'dual': dual,
        'exclude': patch.tun.routeExcludeAddress,
        'dns': applied?['dns'] ?? patch.dns,
      });
      if (!mounted) return;
      if (active != ref.read(currentProfileIdProvider) ||
          patch != ref.read(patchClashConfigProvider) ||
          dual != ref.read(vpnSettingProvider).ipv6) {
        _error = 'stale';
        return;
      }
      if (result['error'] case final String error) {
        _error = error;
        _suggestion = result['suggestion'] as Map<String, dynamic>?;
        return;
      }
      final addresses = Map<String, String>.from(result['addresses'] as Map);
      ref.read(vpnSettingProvider.notifier).update((s) => s.copyWith(addresses: addresses));
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted) _error = 'stale';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final dual = ref.watch(vpnSettingProvider.select((s) => s.ipv6));
    final labels = {
      'ipv4': 'IPv4 · /30',
      'dns4': 'DNS · IPv4',
      if (dual) 'ipv6': 'IPv6 · /126',
      if (dual) 'dns6': 'DNS · IPv6',
    };
    return CommonScaffold(
      title: l.vpnAddresses,
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 24),
        children: [
          for (final label in labels.entries)
            TextField(
              enabled: !_busy,
              controller: _fields[label.key],
              autocorrect: false,
              maxLength: 39,
              decoration: InputDecoration(labelText: label.value),
              onChanged: (_) => setState(() {
                _error = null;
                _suggestion = null;
              }),
            ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Text(switch (_error) {
                'vpn_fake_overlap' => l.vpnFakeOverlap,
                'vpn_route_overlap' => l.vpnRouteOverlap,
                'stale' => l.retry,
                _ => l.vpnInvalidPair,
              }, style: TextStyle(color: context.colorScheme.error)),
            ),
          if (_suggestion case final suggestion?)
            TextButton(
              onPressed: _busy ? null : () => _fill(suggestion),
              child: Text('${l.vpnSuggest} · ${suggestion['ipv4']}'),
            ),
          TextButton(
            onPressed: _busy ? null : () => _reset(const {}),
            child: Text(l.vpnReset),
          ),
          FilledButton(onPressed: _busy ? null : _save, child: Text(l.save)),
        ],
      ),
    );
  }
}

class SystemProxySection extends StatelessWidget {
  const SystemProxySection({super.key});

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return generateSectionV3(
      title: appLocalizations.system,
      items: [
        const SystemProxyItem(),
        const BypassDomainItem(),
        if (system.isWindows) const LoopbackItem(),
      ],
      footer: appLocalizations.bypassDomainDesc,
    );
  }
}

class NetworkOptionsSection extends ConsumerWidget {
  const NetworkOptionsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCustomInterfaceName = ref.watch(
      patchClashConfigProvider.select(
        (state) => state.interfaceNameMode == InterfaceNameMode.custom,
      ),
    );
    final appLocalizations = context.appLocalizations;
    final footer = [
      if (system.isDesktop) ...[
        appLocalizations.tunDesc,
        if (isCustomInterfaceName) appLocalizations.interfaceNameDesc,
      ],
    ];
    return generateSectionV3(
      title: appLocalizations.options,
      items: networkOptionsItems(
        isDesktop: system.isDesktop,
        isMacOS: system.isMacOS,
        isCustomInterfaceName: isCustomInterfaceName,
      ),
      footer: footer.isEmpty ? null : footer.join('\n'),
    );
  }
}

class NetworkListView extends StatelessWidget {
  const NetworkListView({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
      ).copyWith(top: context.contentTopPadding, bottom: 16),
      children: [
        if (system.isAndroid) const VpnSections(),
        if (system.isDesktop) const SystemProxySection(),
        const NetworkOptionsSection(),
        const TunSection(),
        generateSectionV3(
          title: context.appLocalizations.outbound,
          items: outboundItems(
            isDesktop: system.isDesktop,
            isLinux: system.isLinux,
          ),
        ),
      ],
    );
  }
}
