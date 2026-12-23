import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show Int32List, Uint32List;

import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipEncoder;
import 'package:funclash/common/common.dart';
import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash_controller/common/proxy_snapshot.dart' show SelectionIndex;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart';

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

Future<String> encodeYamlTask<T>(T data) => compute(yaml.encode, data);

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
    compute(_indexGroups, (data, isRustRuntimeReady));

Future<IndexedGroups> _indexGroups((ComputeGroupsState, bool) input) async {
  final (state, native) = input;
  final groups = await buildGroups(state, native: native);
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
Future<List<Group>> buildGroups(
  ComputeGroupsState state, {
  bool native = false,
}) async {
  final proxiesData = state.proxiesData;
  final all = proxiesData.all;
  final sortType = state.sortType;
  final delayMap = state.delayMap;
  final selectedMap = state.selectedMap;
  final defaultTestUrl = state.defaultTestUrl;
  final proxies = proxiesData.proxies;
  if (proxies.isEmpty) return [];
  final groups = <Group>[];
  final members = <String, Proxy>{};
  for (final groupName in all) {
    final raw = proxies[groupName];
    if (raw is! Map) continue;
    if (!GroupTypeExtension.valueList.contains(raw['type'])) continue;
    final memberNames = raw['all'];
    final group = Map<String, dynamic>.from(raw);
    group.remove('all');
    groups.add(Group.fromJson(group).copyWith(all: [
      if (memberNames is List)
        for (final name in memberNames.whereType<String>())
          if (proxies[name] case final Map<String, dynamic> proxy)
            members.putIfAbsent(name, () => Proxy.fromJson(proxy)),
    ]));
  }
  if (native && sortType == ProxiesSortType.delay) {
    final sorted = await _sortDelays(groups, state);
    if (sorted != null) return sorted;
  }
  return computeSort(
    groups: groups,
    sortType: sortType,
    delayMap: delayMap,
    selectedMap: selectedMap,
    defaultTestUrl: defaultTestUrl,
  );
}

Future<List<Group>?> _sortDelays(
  List<Group> groups,
  ComputeGroupsState state,
) async {
  final sizes = Uint32List.fromList([
    for (final group in groups) group.all.length,
  ]);
  final count = sizes.fold<int>(0, (total, size) => total + size);
  if (count < 5000) return null;
  final resolver = SelectedProxyResolver(
    groups: groups,
    selectedMap: state.selectedMap,
  );
  final delays = Int32List(count);
  final flags = Uint8List(count);
  var offset = 0;
  for (final group in groups) {
    final url = group.testUrl.takeFirstValid([state.defaultTestUrl]);
    for (final proxy in group.all) {
      final value = resolver.delayStateOf(
        proxy.name,
        testUrl: url,
        delayMap: state.delayMap,
      );
      if (value.delay < -0x80000000 || value.delay > 0x7fffffff) return null;
      delays[offset] = value.delay;
      flags[offset++] = value.group ? 1 : 0;
    }
  }
  if (!isRustRuntimeReady) await initRustRuntime();
  final order = await delayOrder(delays: delays, groups: flags, sizes: sizes);
  if (order == null || order.length != count) return null;
  offset = 0;
  return groups.map((group) {
    final members = group.all;
    return group.copyWith(
      all: List.generate(members.length, (_) => members[order[offset++]], growable: false),
    );
  }).toList();
}

Future<ClashConfig> clashConfigTask(Map<String, dynamic> data) async {
  return compute<Map<String, dynamic>, ClashConfig>(buildClashConfig, data);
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

String _profileRequest(MakeRealProfileState data) => jsonEncode({
  'profilesPath': data.profilesPath,
  'profileId': data.profileId,
  'raw': data.rawConfig,
  'patch': data.realPatchConfig,
  'overrides': data.overrides,
  'keepEmptyDns': data.keepEmptyDnsOverrides,
  'appendSystemDns': data.appendSystemDns,
  'proxyGroups': [for (final group in data.proxyGroups) group.definition],
  'rules': [for (final rule in data.rules) rule.rawValue],
  'addedRules': [for (final rule in data.addedRules) rule.rawValue],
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
  final List<String> targets = [];
  void scanDirectory(
    String dirPath,
    bool Function(String baseName) isLive, {
    bool includeDirectories = false,
  }) {
    for (final entry in listPathEntriesSync(dirPath)) {
      if (entry.isDirectory && !includeDirectories) {
        continue;
      }
      if (!isLive(basenameWithoutExtension(entry.path))) {
        targets.add(entry.path);
      }
    }
  }

  final profiles = profileIds.toSet();
  final scripts = scriptIds.toSet();
  bool isProfile(String name) => profiles.contains(int.tryParse(name));

  scanDirectory(profilesDirPath, isProfile);
  scanDirectory(
    providersDirPath,
    isProfile,
    includeDirectories: true,
  );
  scanDirectory(
    join(providerCacheDirPath, rulesProviderDirectoryName),
    providerFileNames.toSet().contains,
  );
  scanDirectory(scriptsDirPath, (name) => scripts.contains(int.tryParse(name)));
  return targets;
}

Future<Uint8List> logSummaryArchive(List<Log> logs) => compute(_logSummary, (
  [for (final entry in logs) (entry.dateTime, entry.logLevel.name)],
  isRustRuntimeReady,
));

Future<Uint8List> _logSummary((List<(String, String)>, bool) input) async {
  final (logs, native) = input;
  final rows = logs.map((entry) {
    final time = DateTime.tryParse(entry.$1);
    final minute = time == null ? '-' : time.toIso8601String().substring(0, 16);
    return (minute, entry.$2);
  });
  if (native && !isRustRuntimeReady) await initRustRuntime();
  final csv = native ? summarizeLogRows(rows) : _summaryCsv(rows);
  final archive = Archive()..addFile(ArchiveFile.string('summary.csv', csv));
  return ZipEncoder().encodeBytes(archive);
}

String _summaryCsv(Iterable<(String, String)> rows) {
  final counts = <String, int>{};
  for (final (minute, level) in rows) {
    final key = '$minute,$level';
    counts[key] = (counts[key] ?? 0) + 1;
  }
  return [
    'minute,level,count',
    for (final row in counts.entries) '${row.key},${row.value}',
  ].join('\n');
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
  configMap = Map.of(configMap);
  for (final key in ['vpnProps', 'accessControl', 'appSetting']) {
    if (configMap[key] case final Map value) {
      configMap[key] = Map<String, dynamic>.from(value);
    }
  }
  final accessControlMap = configMap['accessControl'];
  final isAccessControl = configMap['isAccessControl'];
  if (accessControlMap != null) {
    (accessControlMap as Map)['enable'] = isAccessControl;
    if (configMap['vpnProps'] != null) {
      final vpnPropsRaw = configMap['vpnProps'] as Map;
      vpnPropsRaw['accessControl'] = accessControlMap;
    }
  }
  if (configMap['vpnProps'] != null) {
    final vpnPropsRaw = configMap['vpnProps'] as Map;
    vpnPropsRaw['accessControlProps'] = vpnPropsRaw['accessControl'];
  }
  configMap['davProps'] = configMap['dav'];
  final appSettingProps =
      configMap['appSetting'] as Map<String, dynamic>? ?? {};
  appSettingProps['restoreStrategy'] = appSettingProps['recoveryStrategy'];
  configMap['appSettingProps'] = appSettingProps;
  configMap['proxiesStyleProps'] = configMap['proxiesStyle'];
  List rawScripts = configMap['scripts'] as List<dynamic>? ?? [];
  if (rawScripts.isEmpty) {
    final scriptPropsJson = configMap['scriptProps'] as Map<String, dynamic>?;
    if (scriptPropsJson != null) {
      rawScripts = scriptPropsJson['scripts'] as List<dynamic>? ?? [];
    }
  }
  final scriptIds = <String, int>{};
  final ruleIds = <String, int>{};
  final profileIds = <String, int>{};
  final List<Script> scripts = [];
  for (final rawScript in rawScripts) {
    final id = rawScript['id'] as String?;
    final content = rawScript['content'] as String?;
    final label = rawScript['label'] as String?;
    if (id == null || content == null || label == null) {
      continue;
    }
    final newId = scriptIds.updateCacheValue(id, () => snowflake.id);
    final path = BackupEntries.resolve(targetPath, BackupEntries.script(newId));
    await safeWritePathAsString(path, content);
    scripts.add(
      Script(id: newId, label: label, lastUpdateTime: DateTime.now()),
    );
  }
  final List rawRules = configMap['rules'] as List<dynamic>? ?? [];
  final List<Rule> rules = [];
  final List<DisabledRule> disabledRules = [];
  for (final rawRule in rawRules) {
    final id = ruleIds.updateCacheValue(rawRule['id'], () => snowflake.id);
    final value = rawRule['value'] ?? '';
    rules.add(Rule.parse(value, id: id));
  }
  final List rawProfiles = configMap['profiles'] as List<dynamic>? ?? [];
  final List<Profile> profiles = [];
  for (final entry in rawProfiles) {
    final rawProfile = Map<String, dynamic>.from(entry as Map);
    final rawId = rawProfile['id'] as String?;
    if (rawId == null) {
      continue;
    }
    final profileId = profileIds.updateCacheValue(rawId, () => snowflake.id);
    rawProfile['id'] = profileId;
    final overwrite = rawProfile['overwrite'] as Map?;
    if (overwrite != null) {
      final standardOverwrite = overwrite['standardOverwrite'] as Map?;
      if (standardOverwrite != null) {
        final addedRules = standardOverwrite['addedRules'] as List? ?? [];
        final localIds = <String, int>{};
        for (final addRule in addedRules) {
          final id = localIds.updateCacheValue(addRule['id'], () => snowflake.id);
          final value = addRule['value'] ?? '';
          rules.add(Rule.parse(value, id: id).copyWith(profileId: profileId));
        }
        final disabledRuleIds = standardOverwrite['disabledRuleIds'] as List?;
        if (disabledRuleIds != null) {
          for (final disabledRuleId in disabledRuleIds) {
            final newDisabledRuleId = localIds[disabledRuleId] ?? ruleIds[disabledRuleId];
            if (newDisabledRuleId != null) {
              disabledRules.add(
                DisabledRule(profileId: profileId, ruleId: newDisabledRuleId),
              );
            }
          }
        }
      }
      final scriptOverwrite = overwrite['scriptOverwrite'] as Map?;
      if (scriptOverwrite != null) {
        final scriptId = scriptOverwrite['scriptId'] as String?;
        rawProfile['scriptId'] = scriptId != null ? scriptIds[scriptId] : null;
      }
      rawProfile['extendType'] = overwrite['type'] == ExtendType.script.name
          ? ExtendType.script.name
          : ExtendType.standard.name;
    }
    final rawUrl = rawProfile['url'];
    rawProfile['type'] = rawUrl is String && rawUrl.isNotEmpty ? 'url' : 'file';

    final sourceFilePath = BackupEntries.resolve(
      sourcePath,
      BackupEntries.profile(rawId),
    );
    final targetFilePath = BackupEntries.resolve(
      targetPath,
      BackupEntries.profile(profileId),
    );
    if (await pathExists(sourceFilePath)) {
      await safeCopyPath(sourceFilePath, targetFilePath);
    }
    profiles.add(Profile.fromJson(rawProfile));
  }
  final currentProfileId = configMap['currentProfileId'];
  configMap['currentProfileId'] = currentProfileId != null
      ? profileIds[currentProfileId]
      : null;
  return MigrationData(
    configMap: configMap,
    profiles: profiles,
    rules: rules,
    scripts: scripts,
    disabledRules: disabledRules,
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
