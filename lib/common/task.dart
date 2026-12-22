import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show Int32List, Uint32List;

import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipEncoder;
import 'package:funclash/common/common.dart';
import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash_controller/common/proxy_snapshot.dart' show SelectionIndex;
import 'package:funclash_controller/common/rule_target.dart';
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
  final result = await _nativeProfile(data);
  if (result == null) return compute(_dartProfile, data);
  final (file, md5) = result;
  try {
    return (yaml: await file.preview(), md5: md5);
  } finally {
    file.dispose();
  }
}

Future<(PreparedProfile, String)?> _nativeProfile(
  MakeRealProfileState data,
) async {
  if (!isRustRuntimeReady) return null;
  final parts = await compute(_profileParts, data);
  return assembleProfile(
    before: parts.before,
    rules: parts.rules,
    ruleCount: parts.ruleCount,
    after: parts.after,
    added: parts.added,
    matchTarget: data.matchTarget,
  );
}

typedef ProfileFile = ({
  String md5,
  Future<void> Function(String path) write,
  void Function()? dispose,
});

Future<ProfileFile> prepareProfileFileTask(MakeRealProfileState? data) async {
  if (data != null) {
    final result = await _nativeProfile(data);
    if (result != null) {
      final (file, md5) = result;
      return (
        md5: md5,
        write: (path) =>
            writePathAtomically(path, (temp) => file.writeTo(path: temp)),
        dispose: file.dispose,
      );
    }
  }
  final profile = data == null
      ? (yaml: '', md5: '')
      : await compute(_dartProfile, data);
  return (
    md5: profile.md5,
    write: (path) => writePathAsStringAtomically(path, profile.yaml),
    dispose: null,
  );
}

typedef _ProfileParts = ({
  Uint8List before,
  Uint8List rules,
  int ruleCount,
  Uint8List after,
  List<(String, bool)> added,
});

_ProfileParts _profileParts(MakeRealProfileState data) {
  final custom = data.rules.isNotEmpty;
  final rules = custom
      ? [for (final rule in data.rules) rule.rawValue]
      : List<String>.from(data.rawConfig['rules'] ?? const []);
  final before = <String, dynamic>{};
  final after = <String, dynamic>{};
  var section = before;
  for (final entry in _profileConfig(data).entries) {
    if (entry.key == 'rules') {
      section = after;
    } else {
      section[entry.key] = entry.value;
    }
  }
  Uint8List encode(Map<String, dynamic> map) =>
      map.isEmpty ? Uint8List(0) : utf8.encode(yaml.encode(map));
  return (
    before: encode(before),
    rules: utf8.encode(rules.join('\n')),
    ruleCount: rules.length,
    after: encode(after),
    added: [
      if (!custom)
        for (final rule in data.addedRules)
          (rule.rawValue, _placeholder(rule)),
    ],
  );
}

({String yaml, String md5}) _dartProfile(MakeRealProfileState data) {
  final text = _profileYaml(data);
  return (yaml: text, md5: text.toMd5());
}

String _profileYaml(MakeRealProfileState data) {
  final config = _profileConfig(data);
  config['rules'] = _profileRules(data);
  return yaml.encode(config);
}

Map<String, dynamic> _profileConfig(MakeRealProfileState data) {
  final rawConfig = Map<String, dynamic>.from(data.rawConfig);
  final realPatchConfig = data.realPatchConfig;
  final profilesPath = data.profilesPath;
  final profileId = data.profileId;
  final overrides = data.overrides;
  final appendSystemDns = data.appendSystemDns;
  final defaultUA = data.defaultUA;
  String getProvidersFilePathInner(String type, String key) {
    return join(
      profilesPath,
      providersDirectoryName,
      profileId.toString(),
      type,
      key.toMd5(),
    );
  }

  void confineProviders(String section, String type) {
    final providers = rawConfig[section];
    if (providers is! Map) {
      return;
    }
    for (final name in providers.keys) {
      final provider = providers[name];
      if (provider is! Map || provider['type'] == 'inline') {
        continue;
      }
      // Two providers may share a URL and differ only by header.
      final url = provider['url'];
      final hasUrl = url is String && url.isNotEmpty;
      final path = getProvidersFilePathInner(
        type,
        hasUrl ? '$name@$url' : '$section/$name',
      );
      if (hasUrl) {
        _migrateLegacyProviderFile(
          legacyPath: getProvidersFilePathInner(type, url),
          newPath: path,
        );
      }
      provider['path'] = path;
    }
  }

  rawConfig['external-controller'] =
      data.safeMode || realPatchConfig.secret.isEmpty
      ? ''
      : realPatchConfig.externalController.value;
  rawConfig['secret'] = realPatchConfig.secret;
  // Local controllers accept connections without the TCP secret.
  rawConfig['external-controller-tls'] = '';
  rawConfig['external-controller-unix'] = '';
  rawConfig['external-controller-pipe'] = '';
  final iptables = rawConfig['iptables'];
  if (iptables is Map) {
    final inboundInterface = iptables['inbound-interface'];
    if (inboundInterface is String && inboundInterface.contains(' ')) {
      rawConfig['iptables'] = {'enable': false};
    }
  }
  rawConfig['external-ui'] = '';
  switch (realPatchConfig.interfaceNameMode) {
    case InterfaceNameMode.clear:
      rawConfig['interface-name'] = '';
    case InterfaceNameMode.follow:
      break;
    case InterfaceNameMode.custom:
      rawConfig['interface-name'] = realPatchConfig.interfaceName;
  }
  rawConfig['external-ui-url'] = '';
  rawConfig['tcp-concurrent'] = realPatchConfig.tcpConcurrent;
  rawConfig['unified-delay'] = realPatchConfig.unifiedDelay;
  rawConfig['ipv6'] = realPatchConfig.ipv6;
  rawConfig['log-level'] = realPatchConfig.logLevel.name;
  rawConfig['port'] = 0;
  rawConfig['socks-port'] = 0;
  rawConfig['keep-alive-interval'] = realPatchConfig.keepAliveInterval;
  rawConfig['keep-alive-idle'] = realPatchConfig.keepAliveIdle;
  rawConfig['disable-keep-alive'] = realPatchConfig.disableKeepAlive;
  rawConfig['routing-mark'] = realPatchConfig.routingMark;
  rawConfig['mixed-port'] = realPatchConfig.mixedPort;
  rawConfig['port'] = realPatchConfig.port;
  rawConfig['socks-port'] = realPatchConfig.socksPort;
  rawConfig['redir-port'] = realPatchConfig.redirPort;
  rawConfig['tproxy-port'] = realPatchConfig.tproxyPort;
  rawConfig['find-process-mode'] = realPatchConfig.findProcessMode.name;
  rawConfig['allow-lan'] = realPatchConfig.allowLan;
  // The app owns local inbound authentication; a profile-provided
  // skip-auth-prefixes could silently exempt loopback and defeat it.
  rawConfig['authentication'] = data.authentication;
  rawConfig['skip-auth-prefixes'] = [];
  rawConfig['mode'] = realPatchConfig.mode.name;
  rawConfig['tun'] = {
    if (rawConfig['tun'] is Map) ...rawConfig['tun'] as Map,
    ...overrides.tun.overrideJson(overrides.tunOverrideKeys),
    ...realPatchConfig.tun.toJson(),
  };
  rawConfig['geodata-loader'] = realPatchConfig.geodataLoader.name;
  rawConfig['geo-auto-update'] = realPatchConfig.geoAutoUpdate;
  rawConfig['geo-update-interval'] = realPatchConfig.geoUpdateInterval;
  final snifferOverride = overrides.sniffer.overrideJson(
    overrides.snifferOverrideKeys,
  );
  if (snifferOverride.isNotEmpty) {
    rawConfig['sniffer'] = mergeSnifferOverride(
      rawConfig['sniffer'] is Map
          ? Map<String, dynamic>.from(rawConfig['sniffer'] as Map)
          : <String, dynamic>{},
      snifferOverride,
    );
  }
  if (rawConfig['sniffer']?['sniff'] != null) {
    for (final value in (rawConfig['sniffer']?['sniff'] as Map).values) {
      if (value['ports'] != null && value['ports'] is List) {
        value['ports'] =
            value['ports']?.map((item) => item.toString()).toList() ?? [];
      }
    }
  }
  if (rawConfig['profile'] == null) {
    rawConfig['profile'] = {};
  }
  void injectUnconfinedProviders(
    String section,
    Map<String, dynamic> injected,
  ) {
    if (injected.isEmpty) {
      return;
    }
    final providers = rawConfig[section];
    rawConfig[section] = {
      ...injected,
      if (providers is Map) ...providers.cast<String, dynamic>(),
    };
  }

  confineProviders('proxy-providers', proxiesProviderDirectoryName);
  confineProviders('rule-providers', rulesProviderDirectoryName);
  injectUnconfinedProviders('proxy-providers', data.injectedProxyProviders);
  injectUnconfinedProviders('rule-providers', data.injectedRuleProviders);
  rawConfig['profile']['store-selected'] = false;
  rawConfig['geox-url'] = realPatchConfig.geoXUrl.raw;
  rawConfig['global-ua'] = realPatchConfig.globalUa ?? defaultUA;
  if (rawConfig['hosts'] == null) {
    rawConfig['hosts'] = {};
  }
  for (final host in realPatchConfig.hosts.entries) {
    rawConfig['hosts'][host.key] = host.value.splitByMultipleSeparators;
  }
  var rawDns = rawConfig['dns'] is Map
      ? Map<String, dynamic>.from(rawConfig['dns'] as Map)
      : <String, dynamic>{};
  final isEnableDns = rawDns['enable'] == true;
  const systemDns = 'system://';
  if (!isEnableDns) {
    rawDns = mergeDnsOverride(
      rawDns,
      baselineDns.overrideJson(baselineDnsOverrideKeys),
    );
  }
  rawDns = mergeDnsOverride(
    rawDns,
    overrides.dns.overrideJson(
      overrides.dnsOverrideKeys,
      keepEmpty: data.keepEmptyDnsOverrides,
    ),
  );
  rawConfig['dns'] = rawDns;
  final ntpOverride = overrides.ntp.overrideJson(overrides.ntpOverrideKeys);
  if (ntpOverride.isNotEmpty) {
    final rawNtp = rawConfig['ntp'] is Map
        ? Map<String, dynamic>.from(rawConfig['ntp'] as Map)
        : <String, dynamic>{};
    rawConfig['ntp'] = {...rawNtp, ...ntpOverride};
  }
  if (appendSystemDns) {
    final List<String> nameserver = List<String>.from(
      rawConfig['dns']['nameserver'] ?? [],
    );
    if (!nameserver.contains(systemDns)) {
      rawConfig['dns']['nameserver'] = [...nameserver, systemDns];
    }
  }
  if (data.safeMode) {
    rawConfig['listeners'] = [];
    rawConfig['tunnels'] = [];
    rawConfig['ss-config'] = '';
    rawConfig['vmess-config'] = '';
    rawConfig['tuic-server'] = {'enable': false};
    rawConfig['iptables'] = {'enable': false};
    rawConfig['dns']['listen'] = '';
    final rawNtp = rawConfig['ntp'];
    if (rawNtp is Map) {
      rawConfig['ntp'] = {
        ...Map<String, dynamic>.from(rawNtp),
        NtpOverrideKey.writeToSystem.path: false,
      };
    }
  }
  if (data.proxyGroups.isNotEmpty) {
    rawConfig['proxy-groups'] = data.proxyGroups
        .map((item) => item.definition)
        .toList();
  }
  return rawConfig;
}

bool _placeholder(Rule rule) =>
    rule.ruleAction != RuleAction.SUB_RULE &&
    rule.ruleTarget?.trim().toUpperCase() == 'MATCH';

List<String> _profileRules(MakeRealProfileState data) => mergeProfileRules<Rule>(
  custom: data.rules,
  original: data.rawConfig['rules'],
  added: data.addedRules,
  override: data.matchTarget,
  placeholder: _placeholder,
  render: (rule, target) =>
      target == null ? rule.rawValue : rule.copyWith(ruleTarget: target).rawValue,
);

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

// Best-effort: a legacy url shared by two providers, or any rename failure,
// just leaves the file to be re-downloaded under the new path.
void _migrateLegacyProviderFile({
  required String legacyPath,
  required String newPath,
}) {
  try {
    movePathSync(legacyPath, newPath);
  } catch (_) {}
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
