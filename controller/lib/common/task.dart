import 'dart:convert';

import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/common/api_call.dart';
import 'package:funclash_controller/common/group_order.dart';
import 'package:funclash_controller/common/proxy_snapshot.dart' show SelectionIndex;
import 'package:flutter/foundation.dart';

import 'api_worker_native.dart'
    if (dart.library.js_interop) 'api_worker_web.dart';

Future<Map<String, dynamic>> dnsOverrides(Dns dns, Set<DnsOverrideKey> keys) async {
  final response = await invokeApi(jsonEncode({
    'op': 'editor',
    'action': 'overrides',
    'value': dns,
    'keys': [for (final key in keys) key.path],
    'order': [for (final key in DnsOverrideKey.values) key.path],
    'keepEmpty': true,
  }));
  return (jsonDecode(response) as Map)['data'] as Map<String, dynamic>;
}

Future<List<Rule>> parseRules(List<String> lines, {bool stored = false}) async {
  final response = await invokeApi(jsonEncode({
    'op': 'rules',
    'action': 'parse',
    'lines': lines,
  }));
  final items = (jsonDecode(response) as List).cast<Map<String, dynamic>>();
  return [
    for (final (index, item) in items.indexed)
      Rule.fromJson(item..['id'] = stored ? -index - 1 : snowflake.id),
  ];
}

Future<List<String>> renderRules(List<Rule> rules) async {
  final response = await invokeApi(jsonEncode({
    'op': 'rules',
    'action': 'render',
    'rules': rules,
  }));
  return (jsonDecode(response) as List).cast<String>();
}

Future<T> decodeJSONTask<T>(String data) async {
  return compute<String, T>(_decodeJSON, data);
}

Future<T> _decodeJSON<T>(String content) async {
  return json.decode(content);
}

Future<String> encodeJSONTask<T>(T data) async {
  return compute<T, String>(_encodeJSON, data);
}

Future<String> _encodeJSON<T>(T content) async {
  return json.encode(content);
}

Future<String> encodeYamlTask<T>(T data) async {
  final request = await encodeJSONTask({
    'op': 'editor',
    'action': 'yaml',
    'value': data,
  });
  final result = await decodeJSONTask<Map<String, dynamic>>(await invokeApi(request));
  return result['data'] as String;
}

Future<String> encodeMD5Task(String data) async {
  return compute<String, String>(_encodeMD5, data);
}

Future<String> _encodeMD5<T>(String content) async {
  return content.toMd5();
}

/// Throws [FormatException] when the file is not UTF-8.
Future<String?> readTextFileTask(String path) {
  return compute(_readTextFile, path);
}

Future<String?> _readTextFile(String path) async {
  final bytes = await readPathAsBytesOrNull(path);
  return bytes == null ? null : utf8.decode(bytes);
}

Future<List<Group>> toGroupsTask(ComputeGroupsState data) async {
  return (await indexedGroupsTask(data)).groups;
}

Future<IndexedGroups> indexedGroupsTask(ComputeGroupsState data) =>
    compute(_indexGroups, (data, invokeApi));

Future<IndexedGroups> _indexGroups(
  (ComputeGroupsState, ApiCall) input,
) async {
  final (state, plan) = input;
  final groups = await buildGroups(state, plan);
  final index = SelectionIndex([
    if (state.sortType != ProxiesSortType.delay)
      for (final group in groups)
        (name: group.name, members: group.all.map((member) => member.name)),
  ]);
  return IndexedGroups(groups, index);
}

final class IndexedGroups {
  final List<Group> groups;
  final SelectionIndex index;

  const IndexedGroups(this.groups, this.index);

  IndexedGroups select(ProxiesData data) => IndexedGroups(
    index.select<Group, Proxy>(
      groups: groups,
      nodes: data.proxies,
      name: (group) => group.name,
      selected: (group) => group.now,
      members: (group) => group.all,
      memberName: (member) => member.name,
      updateMember: (member, now) => member.copyWith(now: now),
      changedStatus: (group, node) => node['smart'] != null,
      updateGroup: (group, now, members) => group.copyWith(
        now: now,
        all: members ?? group.all,
        smart: data.proxies[group.name]['smart'] as Map<String, dynamic>?,
      ),
    ),
    index,
  );
}

@visibleForTesting
Future<List<Group>> buildGroups(ComputeGroupsState state, ApiCall plan) =>
    orderedGroups<Group, Proxy>(
      plan: plan,
      all: state.proxiesData.all,
      proxies: state.proxiesData.proxies,
      sort: state.sortType.name,
      delays: state.delayMap,
      selected: state.selectedMap,
      defaultUrl: state.defaultTestUrl,
      proxy: Proxy.fromJson,
      group: (data, members) => Group.fromJson(data).copyWith(all: members),
    );
