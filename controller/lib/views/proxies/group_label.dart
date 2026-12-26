import 'package:funclash_controller/widgets/chip.dart';
import 'package:funclash_controller/widgets/emoji_text.dart';
import 'package:material_ui/material_ui.dart';

class ProxyGroupLabel extends StatelessWidget {
  const ProxyGroupLabel({
    super.key,
    required this.name,
    required this.count,
    required this.selected,
    required this.selectionLabel,
    this.kind,
    this.style,
  });

  final String name;
  final int count;
  final String? selected;
  final String selectionLabel;
  final String? kind;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final node = selected?.isNotEmpty == true ? selected : null;
    final detail = [?kind, ?node].join(' · ');
    return Tooltip(
      excludeFromSemantics: true,
      message: [
        name,
        ?kind,
        if (node != null) '$selectionLabel · $node',
      ].join('\n'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Flexible(
                child: EmojiText(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style ?? DefaultTextStyle.of(context).style,
                ),
              ),
              TonalChip(
                label: '$count',
                color: theme.colorScheme.secondaryContainer,
                foregroundColor: theme.colorScheme.onSecondaryContainer,
              ),
            ],
          ),
          if (detail.isNotEmpty)
            Flexible(
              child: Semantics(
                label: node == null ? null : selectionLabel,
                child: EmojiText(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
