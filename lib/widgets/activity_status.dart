import 'package:funclash/common/common.dart';
import 'package:funclash_controller/widgets/activity_status.dart'
    show ActivityBody;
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
