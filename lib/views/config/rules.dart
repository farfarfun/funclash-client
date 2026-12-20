import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/views/config/rule_list.dart';
import 'package:material_ui/material_ui.dart';

class AddedRulesView extends ConsumerWidget {
  const AddedRulesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(globalRulesProvider);
    final actions = ref.read(globalRulesProvider.notifier);
    return RuleListView(
      rules: state.value ?? const [],
      isLoading: state.isLoading,
      put: actions.put,
      putAll: actions.putAll,
      delete: actions.delAll,
      order: actions.order,
    );
  }
}
