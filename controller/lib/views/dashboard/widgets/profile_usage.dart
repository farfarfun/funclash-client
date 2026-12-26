import 'package:material_ui/material_ui.dart';

class ProfileUsage extends StatelessWidget {
  const ProfileUsage({
    super.key,
    required this.usage,
    required this.label,
    required this.amount,
  });

  final double usage;
  final String label;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final full = usage >= 1;
    final color = full ? colors.error : colors.primary;
    final percent = full ? '100%' : '${(usage * 100).round().clamp(0, 99)}%';
    return Tooltip(
      message: amount,
      excludeFromSemantics: true,
      child: Semantics(
        label: '$label $percent, $amount',
        excludeSemantics: true,
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: LinearProgressIndicator(
                value: usage,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
              ),
            ),
            Text(
              percent,
              maxLines: 1,
              style: theme.textTheme.labelMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
