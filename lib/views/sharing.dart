import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../common/shape.dart';
import '../core/local.dart';
import '../l10n/generated/strings.dart';
import '../remote/endpoint.dart';

class Sharing extends StatefulWidget {
  const Sharing({super.key, required this.host});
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
    final target = link == null ? null : Endpoint.parse(link);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          title: Text(widget.host.hasPanel ? l.lan : l.lanApi),
          value: link != null,
          onChanged: _busy ? null : _toggle,
        ),
        if (target != null && link != null) ...[
          SelectableText(target.name),
          Text(l.lanHelp),
          SelectableText('SHA-256   ${target.fingerprint}'),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (context.mounted)
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(l.done)));
            },
            child: Text(l.copy),
          ),
        ],
      ],
    );
  }
}
