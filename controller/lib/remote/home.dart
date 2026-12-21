import 'dart:async';

import 'package:funclash_controller/views/remote_panel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/pages/home.dart';
import 'package:funclash_controller/providers/providers.dart';
import 'package:funclash_controller/state.dart';
import 'package:material_ui/material_ui.dart';

import 'device.dart';
import 'panel_service.dart';

class ServiceHome extends ConsumerStatefulWidget {
  const ServiceHome({super.key});

  @override
  ConsumerState<ServiceHome> createState() => _ServiceHomeState();
}

class _ServiceHomeState extends ConsumerState<ServiceHome> {
  late final AppLifecycleListener _lifecycle;
  late final SetupAction _setup;
  Device? _device;
  PanelService? _service;

  @override
  void initState() {
    super.initState();
    _setup = ref.read(setupActionProvider.notifier);
    _lifecycle = AppLifecycleListener(
      onResume: devices.retryOffline,
      onStateChange: _visibility,
    );
    devices.addListener(_follow);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _visibility(WidgetsBinding.instance.lifecycleState);
      if (devices.embedded) {
        _follow();
      } else {
        unawaited(devices.initialize());
      }
    });
    ref.listenManual(needUpdateGroupsProvider, (_, _) {
      ref.read(proxiesActionProvider.notifier).updateGroupsDebounce();
    });
  }

  void _visibility(AppLifecycleState? state) {
    final visible = state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    devices.setVisible(visible);
    ref.read(appVisibleProvider.notifier).value = visible;
  }

  void _follow() {
    if (!mounted) return;
    final device = devices.active;
    final service = device?.client.service;
    final changed = _device != device;
    if (!changed && identical(_service, service)) return;
    _device = device;
    _service = service;
    final setup = ref.read(setupActionProvider.notifier);
    if (changed) {
      setup.resetHost();
      ref.invalidate(favoriteScopeProvider);
      ref.read(currentPageLabelProvider.notifier).toPage(PageLabel.dashboard);
    }
    if (changed ||
        service == null ||
        ref.read(currentProfileIdProvider) != service.active) {
      setup.clearProfileHistory();
      ref.read(groupsProvider.notifier).value = [];
    }
    ref.read(initProvider.notifier).value = service != null;
    ref.read(coreStatusProvider.notifier).value = service == null
        ? CoreStatus.disconnected
        : CoreStatus.connected;
    ref.read(profilesProvider.notifier).sync(service?.profiles ?? []);
    ref.read(currentProfileIdProvider.notifier).value = service?.active;
    ref.read(localIpProvider.notifier).value = device?.endpoint.address.host;
    if (service != null) {
      ref
          .read(patchClashConfigProvider.notifier)
          .update((v) => v.copyWith(mode: service.mode));
      ref.read(proxiesActionProvider.notifier).updateGroupsDebounce();
    }
    if (service == null || changed) {
      globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    setup.followHost(service?.startedAt);
    setState(() {});
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    devices.setVisible(false);
    _setup.stopRuntimeTicker();
    devices.removeListener(_follow);
    if (!devices.embedded) devices.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_service == null &&
        (!devices.supportsLocal || _device?.local == false)) {
      return const RemotePanelView();
    }
    return HomePage(key: ObjectKey(_device));
  }
}
