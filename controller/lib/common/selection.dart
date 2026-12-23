import 'dart:convert';

import 'package:flutter/foundation.dart' show compute;

import 'api_call.dart';

abstract interface class SelectionNode {
  String get name;
  String get type;
}

abstract interface class SelectionGroup {
  String get name;
  Enum get type;
  String? get now;
  String? get testUrl;
  List<SelectionNode> get all;
}

typedef ProbeInput = ({List<SelectionNode> proxies, String? testUrl});
typedef ProbeTarget = ({String proxyName, String testUrl, String key});
typedef NodeChoice = ({String child, String leaf, String? testUrl});

String delayTestKey(String testUrl, String proxyName) =>
    '$testUrl\u0000$proxyName';

class SelectionPlan {
  const SelectionPlan(this.choices, this.hidden);

  final Map<String, NodeChoice> choices;
  final Map<String, Set<String>> hidden;
}

typedef _SelectionRequest = ({
  ApiCall invoke,
  List<SelectionGroup> groups,
  Map<String, String> selected,
  String defaultUrl,
  Map<String, Map<String, int?>>? delays,
  List<ProbeInput>? batches,
});

Future<Map<String, dynamic>> _request(_SelectionRequest input) async {
  final request = jsonEncode({
    'op': 'selection',
    'selected': input.selected,
    'defaultUrl': input.defaultUrl,
    'groups': {
      for (final group in input.groups)
        group.name: {
          'type': group.type.name,
          'now': group.now,
          'testUrl': group.testUrl,
          'all': input.delays == null && !input.selected.containsKey(group.name)
              ? const <String>[]
              : [for (final node in group.all) node.name],
        },
    },
    if (input.delays != null) ...{
      'delays': input.delays,
      'types': {
        for (final group in input.groups)
          for (final node in group.all) node.name: node.type,
      },
    },
    if (input.batches case final batches?)
      'batches': [
        for (final batch in batches)
          {
            'testUrl': batch.testUrl,
            'names': [for (final node in batch.proxies) node.name],
          },
      ],
  });
  return jsonDecode(await input.invoke(request)) as Map<String, dynamic>;
}

Future<SelectionPlan> planSelection({
  required ApiCall invoke,
  required List<SelectionGroup> groups,
  required Map<String, String> selected,
  required String defaultUrl,
  Map<String, Map<String, int?>>? delays,
}) => compute(_selection, (
  invoke: invoke,
  groups: groups,
  selected: selected,
  defaultUrl: defaultUrl,
  delays: delays,
  batches: null,
));

Future<SelectionPlan> _selection(_SelectionRequest input) async {
  final result = await _request(input);
  final choices = (result['selections'] as Map).cast<String, List>();
  final hidden = (result['hidden'] as Map).cast<String, List>();
  return SelectionPlan(
    choices.map((name, row) => MapEntry(name, (
      child: row[0] as String,
      leaf: row[1] as String,
      testUrl: row[2] as String?,
    ))),
    hidden.map((name, nodes) => MapEntry(name, nodes.cast<String>().toSet())),
  );
}

typedef ProbePlan = ({List<ProbeTarget> targets, int concurrency});

Future<ProbePlan> planProbes({
  required ApiCall invoke,
  required List<SelectionGroup> groups,
  required Map<String, String> selected,
  required String defaultUrl,
  required List<ProbeInput> batches,
}) => compute(_probes, (
  invoke: invoke,
  groups: groups,
  selected: selected,
  defaultUrl: defaultUrl,
  delays: null,
  batches: batches,
));

Future<ProbePlan> _probes(_SelectionRequest input) async {
  final result = await _request(input);
  final targets = <ProbeTarget>[];
  for (final row in (result['probes'] as List).cast<List>()) {
    final name = row[0] as String;
    final url = row[1] as String;
    targets.add((proxyName: name, testUrl: url, key: delayTestKey(url, name)));
  }
  return (targets: targets, concurrency: result['concurrency'] as int);
}
