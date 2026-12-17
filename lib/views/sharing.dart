import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../common/shape.dart';
import '../core/local.dart';
import '../l10n/generated/strings.dart';
import '../remote/device.dart';
import '../remote/endpoint.dart';
import '../remote/protocol.dart';
import 'forms.dart';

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
    final l = Strings.of(context)!;
    setState(() => _busy = true);
    try {
      String? selected;
      if (!enabled && !await confirm(context, l.lan, [l.stopSharing])) return;
      if (enabled) {
        final addresses = await widget.host.addresses();
        if (!mounted) return;
        selected = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
            shape: AppShape.surface,
            title: Text(widget.host.hasPanel ? l.lan : l.lanApi),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 10,
                ),
                child: Text(addresses.isEmpty ? l.noLan : l.lanHelp),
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
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.shareError)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = Strings.of(context)!;
    final link = widget.host.sharing;
    final target = link == null ? null : Endpoint.sharingAddress(link);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          title: Text(widget.host.hasPanel ? l.lan : l.lanApi),
          value: link != null,
          onChanged: _busy ? null : _toggle,
        ),
        if (target != null) ...[
          SelectableText(target.name),
          Text(l.lanHelp),
          SelectableText('SHA-256   ${target.fingerprint}'),
          if (widget.device.owner)
            Pairing(device: widget.device, address: target),
        ],
      ],
    );
  }
}

class Pairing extends StatelessWidget {
  const Pairing({super.key, required this.device, required this.address});
  final Device device;
  final Endpoint address;

  Future<void> _pair(BuildContext context) async {
    final l = Strings.of(context)!;
    final fields = await input(context, Entry.pair);
    if (fields == null || !context.mounted) return;
    final token = await device.run(Command.pair(fields.first));
    if (token is! String || !context.mounted) return;
    final link = address.withToken(token).link;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: AppShape.surface,
        title: Text(fields.first),
        scrollable: true,
        content: Text(l.privateLink),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted)
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(l.done)));
            },
            child: Text(l.copy),
          ),
        ],
      ),
    );
  }

  Future<void> _manage(BuildContext context) async {
    final l = Strings.of(context)!;
    final items = await device.run(Command.devices);
    if (items is! List || !context.mounted) return;
    final selected = await showDialog<Json>(
      context: context,
      builder: (ctx) => SimpleDialog(
        shape: AppShape.surface,
        title: Text(l.controllers),
        children: [
          if (items.isEmpty) SimpleDialogOption(child: Text(l.noControllers)),
          for (final item in items.cast<Json>())
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, item),
              child: Text('${item['name']} · ${l.revoke}'),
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
        await confirm(context, l.revoke, [selected['name'] as String]) &&
        context.mounted) {
      await device.run(Command.revoke(selected['id'] as String));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = Strings.of(context)!;
    return Wrap(
      children: [
        TextButton(
          onPressed: device.busy ? null : () => _pair(context),
          child: Text(l.pair),
        ),
        TextButton(
          onPressed: device.busy ? null : () => _manage(context),
          child: Text(l.controllers),
        ),
      ],
    );
  }
}
