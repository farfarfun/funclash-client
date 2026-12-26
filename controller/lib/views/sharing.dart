import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/local.dart';
import '../common/common.dart';
import '../widgets/widgets.dart' show InputDialog;
import '../remote/device.dart';
import '../remote/endpoint.dart';

class Sharing extends StatefulWidget {
  const Sharing({super.key, required this.host, required this.device});
  final Device device;
  final LocalHost host;
  @override
  State<Sharing> createState() => _SharingState();
}

class _SharingState extends State<Sharing> {
  bool _busy = false;

  Future<void> _toggle(bool enabled) async {
    final l = context.appLocalizations;
    setState(() => _busy = true);
    try {
      String? selected;
      if (!enabled &&
          await dialogs.showMessage(
                title: l.hostLan,
                message: TextSpan(text: l.hostStopSharing),
              ) !=
              true) {
        return;
      }
      if (enabled) {
        final addresses = await widget.host.addresses();
        if (!mounted) return;
        selected = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
            shape: AppShape.xxl,
            title: Text(widget.host.hasPanel ? l.hostLan : l.hostLanApi),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 10,
                ),
                child: Text(addresses.isEmpty ? l.hostNoLan : l.hostLanHelp),
              ),
              for (final ip in addresses)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, ip),
                  child: Text(ip),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l.cancel),
              ),
            ],
          ),
        );
        if (!mounted || selected == null) return;
      }
      await widget.host.share(selected);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.hostShareError)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final link = widget.host.sharing;
    final target = link == null ? null : Endpoint.sharingAddress(link);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          title: Text(widget.host.hasPanel ? l.hostLan : l.hostLanApi),
          value: link != null,
          onChanged: _busy ? null : _toggle,
        ),
        if (target != null) ...[
          SelectableText(target.name),
          Text(l.hostLanHelp),
          SelectableText('SHA-256   ${target.fingerprint}'),
          if (widget.device.owner)
            Pairing(device: widget.device, address: target),
        ],
      ],
    );
  }
}

class Pairing extends StatefulWidget {
  const Pairing({super.key, required this.device, required this.address});
  final Device device;
  final Endpoint address;

  @override
  State<Pairing> createState() => _PairingState();
}

class _PairingState extends State<Pairing> {
  bool _busy = false;

  Future<void> _run(Future<void> Function(BuildContext) action) async {
    setState(() => _busy = true);
    try {
      await action(context);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.appLocalizations.error)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pair(BuildContext context) async {
    final l = context.appLocalizations;
    final name = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: l.hostPair,
        value: '',
        labelText: l.hostDeviceName,
        validator: (text) =>
            text == null || text.trim().isEmpty ? l.hostDeviceName : null,
      ),
    );
    if (name == null || !context.mounted) return;
    final token = await widget.device.client.pair(name.trim());
    if (!context.mounted) return;
    final link = widget.address.withToken(token).link;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: AppShape.xxl,
        title: Text(name),
        scrollable: true,
        content: Text(l.hostPrivateLink),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(l.hostDone)));
              }
            },
            child: Text(l.hostCopy),
          ),
        ],
      ),
    );
  }

  Future<void> _manage(BuildContext context) async {
    final l = context.appLocalizations;
    final items = await widget.device.client.controllers();
    if (!context.mounted) return;
    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => SimpleDialog(
        shape: AppShape.xxl,
        title: Text(l.hostControllers),
        children: [
          if (items.isEmpty)
            SimpleDialogOption(child: Text(l.hostNoControllers)),
          for (final item in items)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, item),
              child: Text('${item['name']} · ${l.hostRevoke}'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l.cancel),
          ),
        ],
      ),
    );
    if (selected != null &&
        context.mounted &&
        await dialogs.showMessage(
              title: l.hostRevoke,
              message: TextSpan(text: selected['name'] as String),
            ) ==
            true &&
        context.mounted) {
      await widget.device.client.revoke(selected['id'] as String);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return Wrap(
      children: [
        TextButton(
          onPressed: _busy ? null : () => _run(_pair),
          child: Text(l.hostPair),
        ),
        TextButton(
          onPressed: _busy ? null : () => _run(_manage),
          child: Text(l.hostControllers),
        ),
      ],
    );
  }
}
