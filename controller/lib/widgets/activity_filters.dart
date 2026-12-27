import 'package:funclash_controller/common/shape.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:material_ui/material_ui.dart';

class ActivityFilters extends StatelessWidget {
  const ActivityFilters({
    super.key,
    required this.keywords,
    required this.onChanged,
    required this.removeLabel,
    required this.clearLabel,
  });

  final List<String> keywords;
  final ValueChanged<List<String>> onChanged;
  final String Function(String) removeLabel;
  final String clearLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                spacing: 8,
                children: [
                  for (final key in keywords.reversed)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: (constraints.maxWidth - 32)
                            .clamp(72, 360)
                            .toDouble(),
                      ),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: colors.secondaryContainer,
                          foregroundColor: colors.onSecondaryContainer,
                          minimumSize: const Size(48, 44),
                          shape: AppShape.md,
                        ),
                        onPressed: () => onChanged([...keywords]..remove(key)),
                        child: Semantics(
                          label: removeLabel(key),
                          excludeSemantics: true,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              Flexible(
                                child: Text(
                                  key,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const GlyphIcon(AppGlyphs.close, size: 16),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (keywords.length > 1)
          IconButton(
            tooltip: clearLabel,
            onPressed: () => onChanged(const []),
            icon: const GlyphIcon(AppGlyphs.clearAll),
          ),
      ],
    );
  }
}
