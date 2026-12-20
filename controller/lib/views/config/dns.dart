import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/l10n/l10n.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/remote/panel_core_client.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/views/config/override.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'dns_fields.dart';

final _editableKeys = {
  DnsOverrideKey.enable,
  ...DnsOverrideKey.normalProfileKeys,
}..remove(DnsOverrideKey.listen);

class _Draft extends Notifier<_DnsState> {
  _Draft(this.initial);

  final _DnsState initial;

  @override
  _DnsState build() => initial;

  void change(_DnsState next) => state = next;
}

class _DnsTarget extends OverrideTarget<DnsOverrideKey, Dns> {
  _DnsTarget(_DnsState initial)
    : provider = NotifierProvider.autoDispose<_Draft, _DnsState>(
        () => _Draft(initial),
      );

  final NotifierProvider<_Draft, _DnsState> provider;

  @override
  ConfigLabel get description =>
      (l) => l.profileSettingsDesc;

  @override
  ConfigLabel get entries =>
      (l) => l.settingEntries;

  @override
  ConfigLabel get addEntry =>
      (l) => l.addSettingEntry;

  @override
  ProviderListenable<T> select<T>(T Function(_DnsState) select) =>
      provider.select(select);

  @override
  _DnsState read(WidgetRef ref) => ref.read(provider);

  @override
  void update(WidgetRef ref, _DnsState Function(_DnsState) update) =>
      ref.read(provider.notifier).change(update(read(ref)));
}

class DnsView extends ConsumerStatefulWidget {
  const DnsView({super.key, required this.client, required this.profileId});

  final PanelCoreClient client;
  final int profileId;

  @override
  ConsumerState<DnsView> createState() => _DnsViewState();
}

class _DnsViewState extends ConsumerState<DnsView> {
  _DnsTarget? _target;
  late int _revision;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final target = await globalState.safeRun(() async {
      final remote = await widget.client.dnsOverrides(widget.profileId);
      final keys = _editableKeys
          .where((k) => remote.dns.containsKey(k.path))
          .toSet();
      if (keys.length != remote.dns.length) {
        throw const FormatException('Unsupported DNS override');
      }
      _revision = remote.revision;
      return _DnsTarget((model: Dns.fromJson(remote.dns), keys: keys));
    });
    if (!mounted) return;
    setState(() {
      _target = target;
      _busy = false;
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    final draft = _target!.read(ref);
    setState(() => _busy = true);
    final ok = await globalState.safeRun(() async {
      await widget.client.setDnsOverrides(
        widget.profileId,
        _revision,
        draft.model.overrideJson(draft.keys, keepEmpty: true),
      );
      return true;
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok == true && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    if (target == null) {
      return CommonScaffold(
        title: 'DNS',
        body: Center(
          child: _busy
              ? const CircularProgressIndicator()
              : TextButton(
                  onPressed: () {
                    setState(() => _busy = true);
                    _load();
                  },
                  child: Text(context.appLocalizations.retry),
                ),
        ),
      );
    }
    return AbsorbPointer(
      absorbing: _busy,
      child: OverrideView(
        spec: _DnsOverrideSpec(target, keys: _editableKeys),
        onSave: _save,
      ),
    );
  }
}
