import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class TailnetView extends ConsumerWidget {
  const TailnetView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final l = context.appLocalizations;
    return CommonScaffold(
      title: 'Tailscale',
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 24),
        children: [
          Text(l.tailnetScope),
          if (system.isLinux && !system.isWeb && !safeModeBuild)
            if (profile == null)
              ListItem(title: Text(l.nullProfileDesc))
            else ...[
              ListItem(title: Text(l.profile), subtitle: Text(profile.realLabel)),
              _Session(
                key: ValueKey((profile.id, ref.watch(isStartProvider), ref.watch(coreHandlerProvider))),
                profile: profile.id,
              ),
            ],
        ],
      ),
    );
  }
}

class _Session extends ConsumerStatefulWidget {
  const _Session({required super.key, required this.profile});
  final int profile;

  @override
  ConsumerState<_Session> createState() => _SessionState();
}

class _SessionState extends ConsumerState<_Session> with WidgetsBindingObserver {
  Map<String, dynamic> _data = const {};
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_request('status'));
  }

  bool _current = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (current == _current) return;
    _current = current;
    _refreshIfVisible();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _refreshIfVisible();

  void _refreshIfVisible() {
    _timer?.cancel();
    if (_current && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      unawaited(_request('status'));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _request(String action) async {
    if (_busy || !mounted) return;
    _timer?.cancel();
    setState(() => _busy = true);
    try {
      final data = await ref.read(coreHandlerProvider).tailnet(widget.profile, action);
      if (!mounted) return;
      _data = data;
    } catch (_) {
      if (!mounted) return;
      _data = const {'state': 'error'};
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (const {'connecting', 'login', 'online', 'offline'}.contains(_data['state'])) {
      _timer = Timer(
        Duration(seconds: _data['state'] == 'connecting' ? 2 : 10),
        _refreshIfVisible,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final state = _data['state'];
    final label = switch (state) {
      'missing' => l.tailnetMissing,
      'conflict' => l.tailnetConflict,
      'stopped' => l.sessionStopped,
      'off' => l.disabled,
      'login' => l.tailnetLogin,
      'online' => l.tailnetOnline,
      'offline' => l.tailnetOffline,
      'error' => l.serviceFailed,
      _ => l.connecting,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(liveRegion: true, child: ListItem(title: Text(label))),
        if (state == 'off')
          FilledButton(onPressed: _busy ? null : () => _request('start'), child: Text(l.start)),
        if (_data['url'] case final String link)
          FilledButton(
            onPressed: _busy ? null : () async {
              try {
                if (await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication)) return;
              } catch (_) {}
              if (context.mounted) context.showNotifier(l.serviceFailed);
            },
            child: Text(l.tailnetLogin),
          ),
        if (const {'connecting', 'login', 'online', 'offline', 'error'}.contains(state))
          OutlinedButton(
            onPressed: _busy ? null : () => _request('logout'),
            child: Text(l.tailnetLogout),
          ),
        TextButton(onPressed: _busy ? null : () => _request('status'), child: Text(l.serviceCheck)),
        if (_data['peers'] case final List peers)
          for (final peer in peers.whereType<Map>())
            DetailRow.text(
              title: peer['online'] == true ? l.tailnetOnline : l.tailnetOffline,
              value: peer['ip'] as String,
            ),
      ],
    );
  }
}
