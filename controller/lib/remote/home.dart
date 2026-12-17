import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/pages/home.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/state.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'panel_address.dart';
import 'panel_core_client.dart';
import 'panel_linker.dart';
import 'panel_service.dart';
import 'panel_session.dart';

class ServiceHome extends ConsumerStatefulWidget {
  const ServiceHome({super.key});

  @override
  ConsumerState<ServiceHome> createState() => _ServiceHomeState();
}

class _ServiceHomeState extends ConsumerState<ServiceHome> {
  final _client = panelCoreClient;
  late final StreamSubscription<PanelService?> _services;
  Uri? _page;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _services = _client.services.listen(_follow);
    if (kIsWeb) {
      final page = serviceAddress(Uri.base.toString());
      if (page != null) unawaited(_connect(page));
    }
    ref.listenManual(needUpdateGroupsProvider, (_, _) {
      ref.read(proxiesActionProvider.notifier).updateGroupsDebounce();
    });
  }

  Future<void> _enterLink() async {
    final l = context.appLocalizations;
    final value = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: l.remotePanel,
        value: '',
        labelText: l.link,
        obscureText: true,
        hintText: 'https://nas.example/#token=…',
        validator: (text) =>
            serviceAddress(text ?? '') == null ? l.urlTip(l.link) : null,
      ),
    );
    if (!mounted || value == null) return;
    final page = serviceAddress(value);
    if (page != null) await _connect(page);
  }

  Future<void> _connect(Uri page) async {
    if (_busy || _client.isLinked) return;
    _page = page;
    setState(() => _busy = true);
    try {
      final result = await PanelLinker(
        _client,
        page: page,
      ).link(requireService: true);
      if (result is! PanelLinked) throw StateError('rejected');
    } catch (_) {
      if (mounted) {
        dialogs.showNotifier(
          context.appLocalizations.disconnected,
          level: MessageLevel.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _follow(PanelService? service) {
    if (!mounted) return;
    final setup = ref.read(setupActionProvider.notifier);
    if (service == null ||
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
    ref.read(localIpProvider.notifier).value = _page?.host;
    if (service != null) {
      ref
          .read(patchClashConfigProvider.notifier)
          .update((v) => v.copyWith(mode: service.mode));
      ref.read(proxiesActionProvider.notifier).updateGroupsDebounce();
    } else {
      globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    setup.followHost(service?.startedAt);
    setState(() {});
  }

  @override
  void dispose() {
    unawaited(_services.cancel());
    unawaited(_client.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_client.isLinked) return const HomePage();
    final l = context.appLocalizations;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/images/icon.png', width: 88, height: 88),
            const SizedBox(height: 20),
            Text(l.remotePanel, style: context.textTheme.titleLarge),
            if (_page != null) Text(_page!.origin),
            const SizedBox(height: 20),
            if (_busy)
              const CircularProgressIndicator()
            else ...[
              if (_page != null)
                FilledButton(
                  onPressed: () => _connect(_page!),
                  child: Text(l.retry),
                ),
              TextButton.icon(
                onPressed: _enterLink,
                icon: const GlyphIcon(AppGlyphs.link),
                label: Text(l.link),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
