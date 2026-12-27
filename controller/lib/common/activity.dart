import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'api_call.dart';

typedef _FilterInput = ({ApiCall invoke, Map<String, Object> request});

Future<List<int>> _indices(_FilterInput input) async {
  final result = await input.invoke(jsonEncode(input.request));
  return (jsonDecode(result) as List).cast<int>();
}

Future<List<T>> filterActivity<T>({
  required ApiCall invoke,
  required String kind,
  required List<T> rows,
  required String query,
  required List<String> keywords,
  Map<String, String>? labels,
}) async {
  final indices = await compute(_indices, (
    invoke: invoke,
    request: <String, Object>{
      'op': 'activity',
      'kind': kind,
      'query': query,
      'keywords': keywords,
      'rows': rows,
      if (labels != null) 'labels': labels,
    },
  ));
  return [for (final index in indices) rows[index]];
}

class ActivityListController<S, T> extends ValueNotifier<S> {
  ActivityListController(super.value, this._filter);

  final FutureOr<List<T>> Function(S) _filter;
  List<T> visible = [];
  int _revision = 0;
  bool filtering = false;
  bool filterFailed = false;

  void changeFilter(S next) {
    if (next == value) return;
    visible = [];
    value = next;
  }

  @override
  set value(S next) {
    if (next == value) return;
    _applyFilter(next);
    super.value = next;
  }

  void retryFilter() {
    if (!filterFailed) return;
    _applyFilter(value);
    notifyListeners();
  }

  void _applyFilter(S next) {
    final revision = ++_revision;
    final result = _filter(next);
    filterFailed = false;
    filtering = visible.isEmpty && result is Future<List<T>>;
    if (result is Future<List<T>>) {
      unawaited(_show(result, revision));
    } else {
      visible = result;
    }
  }

  Future<void> _show(Future<List<T>> result, int revision) async {
    try {
      final rows = await result;
      if (revision != _revision) return;
      visible = rows;
    } catch (_) {
      if (revision != _revision) return;
      filterFailed = true;
    }
    filtering = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _revision++;
    super.dispose();
  }
}
