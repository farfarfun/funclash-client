import 'package:funclash_controller/common/search.dart';
import 'package:material_ui/material_ui.dart';

typedef ToolEntry = ({String title, String? subtitle, Widget tile});

class ToolSection {
  const ToolSection(this.title, this.entries, {this.secondary = false});

  final String title;
  final List<ToolEntry> entries;
  final bool secondary;
}

List<Widget> buildToolSections({
  required List<ToolSection> sections,
  required SearchQuery query,
  required bool wide,
  required Widget Function({required String title, required List<Widget> items})
  sectionBuilder,
}) {
  final primary = <Widget>[];
  final secondary = <Widget>[];
  for (final section in sections) {
    final items = [
      for (final entry in section.entries)
        if (query.matches([section.title, entry.title, entry.subtitle]))
          entry.tile,
    ];
    if (items.isEmpty) continue;
    final column = wide && section.secondary ? secondary : primary;
    column.add(sectionBuilder(title: section.title, items: items));
  }
  if (primary.isEmpty) return secondary;
  if (secondary.isEmpty) return primary;
  return [
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 20,
      children: [
        Expanded(flex: 3, child: Column(children: primary)),
        Expanded(flex: 2, child: Column(children: secondary)),
      ],
    ),
  ];
}
