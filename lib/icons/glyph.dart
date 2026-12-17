import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

enum AppGlyphs {
  dashboard(
    CupertinoIcons.square_grid_2x2,
    CupertinoIcons.square_grid_2x2_fill,
  ),
  proxies(CupertinoIcons.globe),
  profiles(CupertinoIcons.doc_text, CupertinoIcons.doc_text_fill),
  connections(CupertinoIcons.antenna_radiowaves_left_right),
  tools(CupertinoIcons.briefcase, CupertinoIcons.briefcase_fill),
  sidebar(CupertinoIcons.sidebar_left),
  devices(CupertinoIcons.device_laptop),
  play(CupertinoIcons.play_fill),
  pause(CupertinoIcons.pause_fill),
  next(CupertinoIcons.chevron_right),
  speed(CupertinoIcons.speedometer),
  route(CupertinoIcons.arrow_branch),
  shuffle(CupertinoIcons.shuffle),
  traffic(CupertinoIcons.chart_pie),
  ip(CupertinoIcons.wifi),
  timer(CupertinoIcons.timer),
  clock(CupertinoIcons.clock),
  dns(CupertinoIcons.tray_2),
  vpn(CupertinoIcons.shield),
  rules(CupertinoIcons.list_bullet),
  direct(CupertinoIcons.compass),
  up(CupertinoIcons.arrow_up),
  down(CupertinoIcons.arrow_down),
  add(CupertinoIcons.plus_circle),
  refresh(CupertinoIcons.arrow_clockwise),
  check(CupertinoIcons.check_mark),
  delay(CupertinoIcons.bolt_fill),
  search(CupertinoIcons.search),
  ellipsis(CupertinoIcons.ellipsis_vertical),
  sort(CupertinoIcons.line_horizontal_3_decrease),
  cloud(CupertinoIcons.cloud_fill),
  webdav(CupertinoIcons.cloud_upload),
  theme(CupertinoIcons.paintbrush),
  language(CupertinoIcons.textformat),
  about(CupertinoIcons.info_circle),
  settings(CupertinoIcons.gear),
  edit(CupertinoIcons.pencil),
  close(CupertinoIcons.xmark),
  center(CupertinoIcons.scope);

  const AppGlyphs(this.outline, [this.filled]);
  final IconData outline;
  final IconData? filled;
}

class GlyphIcon extends StatelessWidget {
  const GlyphIcon(
    this.glyph, {
    super.key,
    this.size = 20,
    this.color,
    this.selected = false,
  });
  final AppGlyphs glyph;
  final double size;
  final Color? color;
  final bool selected;
  @override
  Widget build(BuildContext context) => Icon(
    selected ? glyph.filled ?? glyph.outline : glyph.outline,
    size: size,
    color: color,
  );
}
