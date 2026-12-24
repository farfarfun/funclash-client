import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipEncoder;
import 'package:funclash/common/common.dart';
import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash_controller/common/api_call.dart';
import 'package:funclash_controller/common/group_order.dart';
import 'package:funclash_controller/common/proxy_snapshot.dart' show SelectionIndex;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart';

Future<Map<String, dynamic>> vpnAddressPlan(Map<String, Object?> input) async =>
    decodeJSONTask<Map<String, dynamic>>(
      await invokeApi(await encodeJSONTask({'op': 'vpnAddresses', ...input})),
    );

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
      updateGroup: (group, now, members) => members == null
          ? group.copyWith(now: now)
          : group.copyWith(now: now, all: members),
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

Future<ClashConfig> clashConfigTask(Map<String, dynamic> data) async {
  return compute((input) async {
    if (!isRustRuntimeReady) await initRustRuntime();
    return buildClashConfig(input);
  }, data);
}

@visibleForTesting
ClashConfig buildClashConfig(Map<String, dynamic> configMap) {
  final clashConfig = ClashConfig.fromJson(configMap);
  final proxyTypeMap = <String, String>{};
  for (final proxy in clashConfig.proxies) {
    proxyTypeMap[proxy.name] = proxy.type;
  }
  for (final proxyGroup in clashConfig.proxyGroups) {
    proxyTypeMap[proxyGroup.name] = proxyGroup.type.value;
  }
  return clashConfig.copyWith(proxyTypeMap: proxyTypeMap);
}

Future<({String yaml, String md5})> makeRealProfileTask(
  MakeRealProfileState data,
) async {
  final (file, md5) = await _nativeProfile(data);
  try {
    return (yaml: await file.preview(), md5: md5);
  } finally {
    file.dispose();
  }
}

Future<(PreparedProfile, String)> _nativeProfile(
  MakeRealProfileState data,
) async => prepareProfile(request: await compute(_profileRequest, data));

typedef ProfilePreview = ({String yaml, Map<String, dynamic> trace});

Future<ProfilePreview> traceProfileTask(MakeRealProfileState data) async {
  final request = await compute(_previewRequest, data);
  final result = await decodeJSONTask<Map<String, dynamic>>(await invokeApi(request));
  if (result['error'] case final String message) throw FormatException(message);
  return (yaml: result['yaml'] as String, trace: result['trace'] as Map<String, dynamic>);
}

String _previewRequest(MakeRealProfileState data) => _profileRequest(data, preview: true);

String _profileRequest(MakeRealProfileState data, {bool preview = false}) => jsonEncode({
  if (preview) 'op': 'preview',
  'profilesPath': data.profilesPath,
  'profileId': data.profileId,
  'raw': data.rawConfig,
  'script': data.scriptSource,
  'subscription': data.subscription,
  'patch': data.realPatchConfig,
  'overrides': data.overrides,
  'keepEmptyDns': data.keepEmptyDnsOverrides,
  'appendSystemDns': data.appendSystemDns,
  'proxyGroups': data.proxyGroups,
  'rules': data.rules,
  'addedRules': data.addedRules,
  'defaultUa': data.defaultUA,
  'authentication': data.authentication,
  'proxyProviders': data.injectedProxyProviders,
  'ruleProviders': data.injectedRuleProviders,
  'matchTarget': data.matchTarget,
  'panelPort': data.panelPort,
  'safeMode': data.safeMode,
});

typedef ProfileFile = ({
  String md5,
  Future<void> Function(String path) write,
  void Function()? dispose,
});

Future<ProfileFile> prepareProfileFileTask(MakeRealProfileState? data) async {
  if (data == null) {
    return (
      md5: '',
      write: (path) => writePathAsStringAtomically(path, ''),
      dispose: null,
    );
  }
  final (file, md5) = await _nativeProfile(data);
  return (
    md5: md5,
    write: (path) =>
        writePathAtomically(path, (temp) => file.writeTo(path: temp)),
    dispose: file.dispose,
  );
}

typedef ShakingStoreArgs = ({
  Iterable<int> profileIds,
  Iterable<int> scriptIds,
  Iterable<String> providerFileNames,
});

Future<List<String>> shakingProfileTask(ShakingStoreArgs data) async {
  return compute<
    ({ShakingStoreArgs args, RootIsolateToken token}),
    List<String>
  >(_shakingProfileTask, (args: data, token: RootIsolateToken.instance!));
}

Future<List<String>> _shakingProfileTask(
  ({ShakingStoreArgs args, RootIsolateToken token}) data,
) async {
  BackgroundIsolateBinaryMessenger.ensureInitialized(data.token);
  if (!isRustRuntimeReady) await initRustRuntime();
  return shakeOrphanFiles(
    profileIds: data.args.profileIds,
    scriptIds: data.args.scriptIds,
    providerFileNames: data.args.providerFileNames,
    profilesDirPath: await appPath.profilesPath,
    providersDirPath: await appPath.getProvidersRootPath(),
    providerCacheDirPath: await appPath.providerCacheRootPath,
    scriptsDirPath: await appPath.scriptsDirPath,
  );
}

@visibleForTesting
List<String> shakeOrphanFiles({
  required Iterable<int> profileIds,
  required Iterable<int> scriptIds,
  required Iterable<String> providerFileNames,
  required String profilesDirPath,
  required String providersDirPath,
  required String providerCacheDirPath,
  required String scriptsDirPath,
}) {
  final targets = <String>[];
  void scan(String path, String kind, Iterable<Object> live) {
    final entries = listPathEntriesSync(path);
    if (entries.isEmpty) return;
    final indexes = jsonDecode(profileDecision(request: jsonEncode({
      'op': 'resource',
      'action': 'orphans',
      'kind': kind,
      'live': live.toList(),
      'entries': [
        for (final entry in entries)
          [basenameWithoutExtension(entry.path), entry.isDirectory],
      ],
    }))) as List;
    targets.addAll(indexes.cast<int>().map((index) => entries[index].path));
  }

  scan(profilesDirPath, 'profile', profileIds);
  scan(providersDirPath, 'provider', profileIds);
  scan(join(providerCacheDirPath, rulesProviderDirectoryName), 'cache', providerFileNames);
  scan(scriptsDirPath, 'script', scriptIds);
  return targets;
}

Future<Uint8List> logSummaryArchive(List<Log> logs) => compute(
  _logSummary,
  [for (final entry in logs) (entry.dateTime, entry.logLevel.name)],
);

Future<Uint8List> _logSummary(List<(String, String)> logs) async {
  final rows = logs.map((entry) {
    final time = DateTime.tryParse(entry.$1);
    final minute = time == null ? '-' : time.toIso8601String().substring(0, 16);
    return (minute, entry.$2);
  });
  if (!isRustRuntimeReady) await initRustRuntime();
  final csv = await summarizeLogRows(rows);
  final archive = Archive()..addFile(ArchiveFile.string('summary.csv', csv));
  return ZipEncoder().encodeBytes(archive);
}

Future<String> encodeLogsTask(List<Log> data) async {
  return compute<List<Log>, String>(_encodeLogsTask, data);
}

Future<String> _encodeLogsTask(List<Log> data) async {
  final logsRaw = data.map((item) => item.toString());
  final logsRawString = logsRaw.join('\n');
  return logsRawString;
}

Future<MigrationData> oldToNowTask(Map<String, Object?> data) async {
  final homeDir = await appPath.homeDirPath;
  return compute<
    ({Map<String, Object?> configMap, String sourcePath, String targetPath}),
    MigrationData
  >(_oldToNowTask, (configMap: data, sourcePath: homeDir, targetPath: homeDir));
}

Future<MigrationData> _oldToNowTask(
  ({Map<String, Object?> configMap, String sourcePath, String targetPath}) data,
) {
  return migrateLegacyConfig(
    configMap: data.configMap,
    sourcePath: data.sourcePath,
    targetPath: data.targetPath,
  );
}

Future<MigrationData> migrateLegacyConfig({
  required Map<String, Object?> configMap,
  required String sourcePath,
  required String targetPath,
}) async {
  if (!isRustRuntimeReady) await initRustRuntime();
  final result = jsonDecode(await processBackup(request: jsonEncode({
    'op': 'legacy',
    'config': configMap,
    'source': sourcePath,
    'target': targetPath,
  }))) as Map<String, dynamic>;
  if (result.containsKey('error')) {
    throw const BackupException(BackupFailure.invalid);
  }
  final now = DateTime.now();
  return MigrationData(
    configMap: result['config'],
    profiles: [
      for (final row in result['profiles']) Profile.fromJson(row),
    ],
    scripts: [
      for (final row in result['scripts'])
        Script(id: row['id'], label: row['label'], lastUpdateTime: now),
    ],
    rules: [
      for (final row in result['rules'])
        Rule.fromJson(row).copyWith(profileId: row['profileId']),
    ],
    disabledRules: [
      for (final row in result['disabledRules'])
        DisabledRule(profileId: row['profileId'], ruleId: row['ruleId']),
    ],
  );
}

Future<List<T>> mapListTask<T, S>(List<S> results, T Function(S) mapper) async {
  return compute<({List<S> results, T Function(S) mapper}), List<T>>(
    _mapListTask,
    (results: results, mapper: mapper),
  );
}

Future<List<T>> _mapListTask<T, S>(
  ({List<S> results, T Function(S) mapper}) args,
) async {
  return args.results.map((item) => args.mapper(item)).toList();
}
