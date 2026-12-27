import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:material_ui/material_ui.dart';

import 'inherited.dart';
import 'scaffold.dart';

class ActivityStatus extends StatelessWidget {
  const ActivityStatus({
    super.key,
    required this.count,
    this.failed = false,
    this.onRetry,
    this.onResume,
    required this.child,
  });

  final int count;
  final bool failed;
  final VoidCallback? onRetry;
  final VoidCallback? onResume;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return AppBarClearance(
      child: TopInsetScope(
        inset: 0,
        child: ActivityBody(
          status: switch ((failed, count)) {
            (true, 0) => l.activityRetry,
            (true, _) => l.activityStale,
            (false, 0) => '',
            _ => l.activityShown(count),
          },
          retry: l.retry,
          onRetry: failed ? onRetry : null,
          resume: l.activityResume,
          onResume: onResume,
          child: child,
        ),
      ),
    );
  }
}

class ActivityBody extends StatelessWidget {
  const ActivityBody({
    super.key,
    required this.status,
    required this.retry,
    required this.onRetry,
    required this.resume,
    required this.onResume,
    required this.child,
  });

  final String status;
  final String retry;
  final VoidCallback? onRetry;
  final String resume;
  final VoidCallback? onResume;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        if (status.isNotEmpty || onResume != null)
          Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: onRetry != null,
                    child: Text(
                      status,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: onRetry != null
                            ? colors.error
                            : colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                if (onRetry != null)
                  IconButton(
                    tooltip: retry,
                    onPressed: onRetry,
                    icon: const GlyphIcon(AppGlyphs.refresh),
                  ),
                if (onResume != null)
                  if (onRetry != null)
                    IconButton(
                      tooltip: resume,
                      onPressed: onResume,
                      icon: const GlyphIcon(AppGlyphs.arrowDown),
                    )
                  else
                    Flexible(
                      child: TextButton(
                        onPressed: onResume,
                        child: Text(resume, textAlign: TextAlign.center),
                      ),
                    ),
              ],
            ),
          ),
        Expanded(child: child),
      ],
    );
  }
}
