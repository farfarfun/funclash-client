import 'package:flutter/foundation.dart' show compute;
import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/models/clash_config.dart';
import 'package:funclash_controller/remote/panel_core_client.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'rule_list.dart';

List<Rule> _parseRules(List<String> rules) => [
  for (final (index, line) in rules.indexed) Rule.parse(line, id: -index - 1),
];

class AddedRulesView extends StatefulWidget {
  const AddedRulesView({
    super.key,
    required this.client,
    required this.profileId,
  });

  final PanelCoreClient client;
  final int profileId;

  @override
  State<AddedRulesView> createState() => _AddedRulesViewState();
}

class _AddedRulesViewState extends State<AddedRulesView> {
  var _rules = <Rule>[];
  int? _revision;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data = await globalState.safeRun(() async {
      final remote = await widget.client.addedRules(widget.profileId);
      final rules = remote.rules.length < 64
          ? _parseRules(remote.rules)
          : await compute(_parseRules, remote.rules);
      return (revision: remote.revision, rules: rules);
    });
    if (!mounted) return;
    setState(() {
      _revision = data?.revision;
      _rules = data?.rules ?? [];
      _busy = false;
    });
  }

  Future<void> _save(List<Rule> next) async {
    final revision = _revision;
    if (_busy || revision == null) return;
    setState(() => _busy = true);
    final saved = await globalState.safeRun(() async {
      await widget.client.setAddedRules(widget.profileId, revision, [
        for (final rule in next) rule.rawValue,
      ]);
      return true;
    });
    if (!mounted) return;
    if (saved != true) {
      await _load();
      return;
    }
    setState(() {
      _rules = next;
      _revision = revision + 1;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_revision == null && !_busy) {
      final l = context.appLocalizations;
      return CommonScaffold(
        title: l.addedRules,
        body: Center(
          child: TextButton(
            onPressed: () {
              setState(() => _busy = true);
              _load();
            },
            child: Text(l.retry),
          ),
        ),
      );
    }
    return AbsorbPointer(
      absorbing: _busy,
      child: RuleListView(
        rules: _rules,
        isLoading: _busy,
        put: (rule) => _save(_rules.copyAndPut(rule, (r) => r.id == rule.id)),
        putAll: (rules) => _save([...rules, ..._rules]),
        delete: (ids) =>
            _save(_rules.where((r) => !ids.contains(r.id)).toList()),
        order: (from, to) => _save(_rules.copyAndReorder(from, to)),
      ),
    );
  }
}
