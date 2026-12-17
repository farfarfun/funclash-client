import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/local.dart';
import '../remote/device.dart';
import '../remote/protocol.dart';
import 'chrome.dart';

class Overview extends StatefulWidget {
  const Overview({
    super.key,
    required this.device,
    required this.host,
    required this.go,
    required this.toggle,
  });
  final Device device;
  final LocalHost host;
  final void Function(Section, [String]) go;
  final VoidCallback toggle;
  @override
  State<Overview> createState() => _OverviewState();
}

class _OverviewState extends State<Overview> {
  late final Future<List<String>> addresses;
  @override
  void initState() {
    super.initState();
    addresses = widget.device.local
        ? widget.host.addresses()
        : Future.value([widget.device.endpoint.address.host]);
  }

  @override
  Widget build(BuildContext context) {
    final l = Strings.of(context)!;
    final d = widget.device;
    final s = d.status!;
    final c = Theme.of(context).colorScheme;
    final active = s.profiles.where((item) => item.id == s.active).firstOrNull;
    final go = widget.go;
    final mobile = d.local && !widget.host.desktop;
    return PanelPage(
      title: l.dashboard,
      actions: [
        IconButton(
          onPressed: () => go(Section.devices),
          tooltip: l.devices,
          icon: const GlyphIcon(AppGlyphs.devices),
        ),
        IconButton(
          onPressed: () => go(Section.profiles),
          tooltip: l.profiles,
          icon: const GlyphIcon(AppGlyphs.edit),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, box) {
          final width = math.min(box.maxWidth, 1120.0);
          final count = width > 840
              ? 4
              : width >= 480
              ? 3
              : 2;
          final gap = count == 4 ? 14.0 : 10.0;
          final cell = (width - (count - 1) * gap) / count;
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final height =
              (94 + ((width - 600) / 520).clamp(0.0, 1.0) * 22) *
              math.max(1.0, scale);
          final inset = cell < 190 ? 12.0 : 20.0;
          Widget tile(
            String title,
            AppGlyphs icon,
            Widget body, {
            VoidCallback? tap,
            bool bleed = false,
          }) => TileSurface(
            onTap: tap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(inset, inset - 2, inset, 6),
                  child: Row(
                    children: [
                      GlyphIcon(icon, size: 17, color: c.primary),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.onSurfaceVariant,
                            fontSize: cell < 190 ? 13 : 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: bleed
                        ? EdgeInsets.zero
                        : EdgeInsets.fromLTRB(inset, 0, inset, inset - 3),
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: cell < 190 ? 15 : 18,
                      ),
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: body,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
          Widget value(String text) =>
              FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1));
          Widget metric(
            String title,
            AppGlyphs icon,
            String tab,
            int Function() number,
          ) => tile(
            title,
            icon,
            ValueListenableBuilder(
              valueListenable: d.usage,
              builder: (_, sample, child) => value(number().toString()),
            ),
            tap: () => go(Section.connections, tab),
          );
          Widget mode(Routing mode, AppGlyphs icon, String label) {
            final selected = mode == s.mode;
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Material(
                  shape: AppShape.card,
                  color: selected ? c.primaryContainer : Colors.transparent,
                  child: InkWell(
                    customBorder: AppShape.card,
                    onTap: d.busy ? null : () => d.run(Command.mode(mode)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          GlyphIcon(icon, size: 16),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              label,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          final cards = <Widget>[
            tile(l.speed, AppGlyphs.speed, _Speed(d), bleed: true),
            tile(
              mobile ? l.tunnel : l.service,
              mobile ? AppGlyphs.vpn : AppGlyphs.shuffle,
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.running ? l.running : l.stopped,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: s.running ? c.primary : c.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Transform.scale(
                    scale: cell < 190 ? 0.86 : 1,
                    child: Switch(
                      value: s.running,
                      onChanged: d.busy ? null : (_) => widget.toggle(),
                    ),
                  ),
                ],
              ),
              bleed: false,
            ),
            metric(l.connections, AppGlyphs.connections, 'live', () => d.live),
            tile(
              l.mode,
              AppGlyphs.route,
              Column(
                children: [
                  mode(Routing.rule, AppGlyphs.rules, l.rule),
                  mode(Routing.global, AppGlyphs.proxies, l.global),
                  mode(Routing.direct, AppGlyphs.direct, l.direct),
                  const SizedBox(height: 4),
                ],
              ),
              bleed: true,
            ),
            tile(l.traffic, AppGlyphs.traffic, _Traffic(d), bleed: true),
            tile(
              l.ip,
              AppGlyphs.ip,
              FutureBuilder<List<String>>(
                future: addresses,
                builder: (_, snapshot) =>
                    value(snapshot.data?.firstOrNull ?? '—'),
              ),
              tap: () => go(Section.devices),
            ),
            tile(
              l.runtime,
              AppGlyphs.timer,
              s.started == null
                  ? value('00:00:00')
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: RunTime(s.started!),
                    ),
            ),
            tile(
              l.groups,
              AppGlyphs.proxies,
              Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Material(
                    color: c.surfaceContainerLow,
                    shape: AppShape.card,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 14,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(s.group, style: const TextStyle(fontSize: 15)),
                          Text(
                            d.selector?.current ?? '—',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: c.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              tap: () => go(Section.proxies),
              bleed: true,
            ),
            tile(
              l.profiles,
              AppGlyphs.profiles,
              Text(
                active?.label ?? l.addConfig,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              tap: () => go(Section.profiles),
            ),
            metric(l.requests, AppGlyphs.clock, 'requests', () => d.requests),
            metric(l.dns, AppGlyphs.dns, 'dns', () => d.dns),
          ];
          final slots = switch (count) {
            4 => [
              (0, 0, 2, 2),
              (2, 0, 1, 1),
              (3, 0, 1, 1),
              (2, 1, 1, 2),
              (3, 1, 1, 2),
              (0, 2, 1, 1),
              (1, 2, 1, 1),
              (0, 3, 1, 2),
              (1, 3, 1, 1),
              (2, 3, 1, 1),
              (3, 3, 1, 1),
            ],
            3 => [
              (0, 0, 2, 2),
              (2, 0, 1, 1),
              (2, 1, 1, 1),
              (0, 2, 1, 2),
              (1, 2, 1, 2),
              (2, 2, 1, 1),
              (2, 3, 1, 1),
              (0, 4, 1, 2),
              (1, 4, 1, 1),
              (2, 4, 1, 1),
              (1, 5, 1, 1),
            ],
            _ => [
              (0, 0, 2, 2),
              (0, 2, 1, 1),
              (1, 2, 1, 1),
              (0, 3, 1, 2),
              (1, 3, 1, 2),
              (0, 5, 1, 1),
              (1, 5, 1, 1),
              (0, 6, 1, 2),
              (1, 6, 1, 1),
              (1, 7, 1, 1),
              (0, 8, 2, 1),
            ],
          };
          final rows = count == 4
              ? 5
              : count == 3
              ? 6
              : 9;
          return SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 18),
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: width,
                height: rows * (height + gap) - gap,
                child: Stack(
                  children: [
                    for (final (index, (x, y, w, h)) in slots.indexed)
                      Positioned(
                        left: x * (cell + gap),
                        top: y * (height + gap),
                        width: w * (cell + gap) - gap,
                        height: h * (height + gap) - gap,
                        child: cards[index],
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

Color _uploadColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xffffb3ad)
    : const Color(0xff913636);

class _Speed extends StatelessWidget {
  const _Speed(this.device);
  final Device device;
  @override
  Widget build(BuildContext context) {
    final l = Strings.of(context)!;
    final c = Theme.of(context).colorScheme;
    Widget rate(String label, AppGlyphs icon, int n, Color color) {
      final parts = bytes(n).split(' ');
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GlyphIcon(icon, color: color, size: 15),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: color,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(
                TextSpan(
                  text: parts.first,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                  children: [
                    TextSpan(
                      text: ' ${parts.last}/s',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w400,
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ValueListenableBuilder(
      valueListenable: device.usage,
      builder: (_, sample, child) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 3, 12, 5),
            child: Row(
              children: [
                rate(l.download, AppGlyphs.down, sample?.down ?? 0, c.primary),
                rate(
                  l.upload,
                  AppGlyphs.up,
                  sample?.up ?? 0,
                  _uploadColor(context),
                ),
              ],
            ),
          ),
          Expanded(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _Trend(List.of(device.samples), c.primary),
                size: Size.infinite,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Trend extends CustomPainter {
  _Trend(this.values, this.color);
  final List<int> values;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final high = values.fold<int>(1, math.max);
    final path = Path();
    double last = size.height - 2;
    for (var i = 0; i < 60; i++) {
      final index = values.length - 60 + i;
      final value = index < 0 ? 0 : values[index];
      final x = i * size.width / 59;
      final y = size.height - 2 - (size.height - 6) * value / high;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        final mid = x - size.width / 118;
        path.cubicTo(mid, last, mid, y, x, y);
      }
      last = y;
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color,
    );
    path
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.2), color.withValues(alpha: 0.03)],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_Trend old) => old.color != color || old.values != values;
}

class _Traffic extends StatelessWidget {
  const _Traffic(this.device);
  final Device device;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final l = Strings.of(context)!;
    Widget line(String title, AppGlyphs icon, int value, Color color) => Row(
      children: [
        GlyphIcon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400),
          ),
        ),
        Text(bytes(value), style: const TextStyle(fontSize: 14)),
      ],
    );
    return ValueListenableBuilder(
      valueListenable: device.usage,
      builder: (_, sample, child) {
        final rx = sample?.received ?? 0;
        final tx = sample?.sent ?? 0;
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(7),
                          child: CircularProgressIndicator(
                            value: rx + tx == 0 ? 0 : rx / (rx + tx),
                            color: c.primary,
                            backgroundColor: rx + tx == 0
                                ? c.secondaryContainer
                                : _uploadColor(context),
                            strokeWidth: 12,
                            strokeCap: StrokeCap.round,
                            trackGap: 6,
                          ),
                        ),
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                bytes(rx + tx),
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              line(l.download, AppGlyphs.down, rx, c.primary),
              line(l.upload, AppGlyphs.up, tx, _uploadColor(context)),
            ],
          ),
        );
      },
    );
  }
}
