import 'package:funclash_controller/icons/icons.dart';
import 'package:material_ui/material_ui.dart';

String _hostLabel(String host, String port) {
  if (port.isNotEmpty && host.contains(':') && !host.startsWith('[')) {
    return '[$host]';
  }
  return host;
}

String connectionEndpoint(String host, String port) {
  if (host.isEmpty || port.isEmpty) return host;
  return '${_hostLabel(host, port)}:$port';
}

class ConnectionTarget extends StatelessWidget {
  const ConnectionTarget({
    super.key,
    required this.host,
    required this.port,
    required this.address,
    required this.style,
    required this.addressStyle,
  });

  final String host;
  final String port;
  final String address;
  final TextStyle? style;
  final TextStyle? addressStyle;

  @override
  Widget build(BuildContext context) {
    final endpoint = connectionEndpoint(host, port);
    return Semantics(
      label: address.isEmpty ? endpoint : '$endpoint  $address',
      excludeSemantics: true,
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  _hostLabel(host, port),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
              if (port.isNotEmpty) Text(':$port', style: style),
            ],
          ),
          if (address.isNotEmpty) Text(address, style: addressStyle),
        ],
      ),
    );
  }
}

class ConnectionRates extends StatelessWidget {
  const ConnectionRates({
    super.key,
    required this.uploadSpeed,
    required this.downloadSpeed,
    required this.uploadLabel,
    required this.downloadLabel,
    this.action,
  });

  final String? uploadSpeed;
  final String? downloadSpeed;
  final String uploadLabel;
  final String downloadLabel;
  final Widget? action;

  Widget _rate(String speed, String label, Glyph icon, Color color) {
    final value = '$speed/s';
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        GlyphIcon(icon, size: 14, color: color),
        Flexible(child: Text(value, semanticsLabel: '$label $value')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (uploadSpeed case final speed?)
          _rate(speed, uploadLabel, AppGlyphs.arrowUp, colors.tertiary),
        if (downloadSpeed case final speed?)
          _rate(speed, downloadLabel, AppGlyphs.arrowDown, colors.primary),
        ?action,
      ],
    );
  }
}
