import 'dart:async';

import 'package:funclash_controller/common/proxy_snapshot.dart';

import 'package:funclash/common/common.dart';
import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash/core/core.dart';
import 'package:funclash/core/interface.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path/path.dart';

class CoreController {
  static CoreController? _instance;
  late CoreHandlerInterface _interface;

  CoreController._internal() {
    if (system.isAndroid) {
      _interface = coreLib!;
    } else {
      _interface = coreService!;
    }
  }

  @visibleForTesting
  CoreController.test(this._interface) {
    _instance = this;
  }

  @visibleForTesting
  CoreController.scoped(this._interface);

  @visibleForTesting
  static void resetInstance() {
    _instance = null;
  }

  factory CoreController() {
    _instance ??= CoreController._internal();
    return _instance!;
  }

  Future<CoreLifecycleResult> start() => _interface.start();

  Future<CoreLifecycleResult> restart() => _interface.restart();

  Future<CoreLifecycleResult> stop() => _interface.stop();

  Future<CoreLifecycleResult> close() => _interface.close();

  static Future<void> ensureHomeDir() async {
    final homePath = await appPath.homeDirPath;
    await ensurePathDir(homePath);
    await SystemShell.grantHomeDirAccess(homePath);
  }

  static Future<void> initGeo() async {
    final homePath = await appPath.homeDirPath;
    const geoFileNameList = [MMDB, GEOIP, GEOSITE, ASN];
    try {
      for (final geoFileName in geoFileNameList) {
        final geoPath = join(homePath, geoFileName);
        if (await pathExists(geoPath)) {
          continue;
        }
        final data = await rootBundle.load('assets/data/$geoFileName');
        final List<int> bytes = data.buffer.asUint8List();
        await safeWritePathAsBytes(geoPath, bytes, flush: true);
      }
    } catch (e) {
      commonPrint.log(
        'Failed to initialize geo data: $e',
        logLevel: LogLevel.error,
      );
      rethrow;
    }
  }

  Future<bool> init(int version) async {
    if (system.isWeb) {
      return _interface.isInit;
    }
    await ensureHomeDir();
    await initGeo();
    final homeDirPath = await appPath.homeDirPath;
    return _interface.init(InitParams(homeDir: homeDirPath, version: version));
  }

  FutureOr<bool> get isInit => _interface.isInit;

  Future<SubscriptionInfo> parseSubscriptionQuota(String? header) async {
    if (header == null || header.isEmpty) return const SubscriptionInfo();
    if (!system.isWeb) {
      try {
        final quota = await _interface.invokeMethod<Map<String, dynamic>>(
          method: CoreMethod.parseSubscriptionQuota,
          arguments: header,
        );
        if (quota != null) return SubscriptionInfo.fromJson(quota);
      } on CoreMethodException {
        return SubscriptionInfo.formHString(header);
      }
    }
    return SubscriptionInfo.formHString(header);
  }

  Future<String> validateConfig(String path, {bool syntaxOnly = false, bool runtime = false}) async {
    if (!syntaxOnly && !runtime) return _interface.validateConfig(path);
    final result = await _interface.invokeMethod<String>(
      method: CoreMethod.validateConfig,
      arguments: {'path': path, if (syntaxOnly) 'syntaxOnly': true, if (runtime) 'runtime': true},
    );
    if (result == null) throw StateError('Missing validation result');
    return result;
  }

  /// An age-encrypted config is rewritten in place into its plaintext, and a
  /// share-link list into a config of its proxies.
  Future<String> validateProfile(
    String path, [
    String ageSecretKey = '',
    bool syntaxOnly = false,
  ]) async {
    Future<String> check() => validateConfig(path, syntaxOnly: syntaxOnly);
    if (await isPathAgeEncrypted(path)) {
      if (ageSecretKey.isEmpty) {
        throw const AgeSecretKeyRequiredException();
      }
      await safeWritePathAsString(
        path,
        await _interface.decryptConfig(path, ageSecretKey),
      );
    }
    final message = await check();
    if (message.isEmpty) {
      return message;
    }
    if (isRustRuntimeReady) {
      final yaml = await convertSubscription(path: path);
      if (yaml != null) {
        await safeWritePathAsBytes(path, yaml);
        return check();
      }
    }
    final List<Map<String, dynamic>> proxies;
    try {
      proxies = await _interface.convertProxies(path);
    } on Exception {
      return message;
    }
    if (proxies.isEmpty) {
      return message;
    }
    await safeWritePathAsString(
      path,
      await encodeYamlTask({'proxies': proxies}),
    );
    return check();
  }

  Future<List<String>> validateProxies(List<Map<String, dynamic>> proxies) {
    if (proxies.isEmpty) {
      return Future.value(const []);
    }
    return _interface.validateProxies(proxies);
  }

  Future<List<String>> validateFilters(List<String> filters) {
    if (filters.isEmpty) {
      return Future.value(const []);
    }
    return _interface.validateFilters(filters);
  }

  Future<List<String>> encodeShareLinks(List<Map<String, dynamic>> proxies) {
    if (proxies.isEmpty) {
      return Future.value(const []);
    }
    return _interface.encodeShareLinks(proxies);
  }

  Future<List<List<Map<String, dynamic>>>> decodeShareLinks(
    List<String> lines,
  ) {
    if (lines.isEmpty) {
      return Future.value(const []);
    }
    return _interface.decodeShareLinks(lines);
  }

  Future<String> updateConfig(UpdateParams updateParams) async {
    return _interface.updateConfig(updateParams);
  }

  Future<String> setupConfig({
    required SetupParams params,
    Future<void> Function()? preloadInvoke,
  }) async {
    if (preloadInvoke == null) {
      return _interface.setupConfig(params);
    }
    try {
      final (result, _) = await (
        _interface.setupConfig(params),
        preloadInvoke(),
      ).wait;
      return result;
    } on ParallelWaitError<Object?, (AsyncError?, AsyncError?)> catch (e) {
      final failure = e.errors.$1 ?? e.errors.$2!;
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
  }

  final _groups = GroupCache<IndexedGroups>();

  Future<List<Group>> getProxiesGroups({
    required ProxiesSortType sortType,
    required DelayMap delayMap,
    required Map<String, String> selectedMap,
    required String defaultTestUrl,
  }) async {
    final proxiesData = await _interface.getProxies();
    final byDelay = sortType == ProxiesSortType.delay;
    final result = await _groups.resolve(
      data: proxiesData,
      sort: sortType,
      delays: byDelay ? delayMap : null,
      url: byDelay ? defaultTestUrl : '',
      selected: byDelay ? selectedMap : const {},
      patch: byDelay ? null : (previous) => previous.select(proxiesData),
      build: () => indexedGroupsTask(
        ComputeGroupsState(
          proxiesData: proxiesData,
          sortType: sortType,
          delayMap: delayMap,
          selectedMap: selectedMap,
          defaultTestUrl: defaultTestUrl,
        ),
      ),
    );
    return result.groups;
  }

  Future<ChangeProxyResult> changeProxy(ChangeProxyParams changeProxyParams) {
    return _interface.changeProxy(changeProxyParams);
  }

  Future<RouteSnapshot?> watchRoute(bool watch) {
    return _interface.watchRoute(watch);
  }

  Future<Object> panelActivity(Object query) async {
    final result = await _interface.invokeMethod<Map<String, dynamic>>(
      method: CoreMethod.getConnections,
      arguments: {'activity': query},
    );
    if (result?['activityVersion'] != 1 || result?['page'] == null) {
      throw StateError('Unsupported activity version');
    }
    return result!['page'] as Object;
  }

  Future<List<TrackerInfo>> getConnections() async {
    return _interface.getConnections();
  }

  Future<int> getConnectionCount() async {
    return _interface.getConnectionCount();
  }

  Future<bool> closeConnection(String id) async {
    return _interface.closeConnection(id);
  }

  Future<bool> closeConnections() async {
    return _interface.closeConnections();
  }

  Future<void> resetConnections() async {
    await _interface.resetConnections();
  }

  Future<List<ExternalProvider>> getExternalProviders() async {
    return _interface.getExternalProviders();
  }

  Future<ExternalProvider?> getExternalProvider(
    String externalProviderName,
  ) async {
    return _interface.getExternalProvider(externalProviderName);
  }

  Future<String> updateGeoData(String type) {
    return _interface.updateGeoData(type);
  }

  Future<String> sideLoadExternalProvider({
    required String providerName,
    required String data,
  }) {
    return _interface.sideLoadExternalProvider(
      providerName: providerName,
      data: data,
    );
  }

  Future<String> dumpRuleSet(String path) {
    return _interface.dumpRuleSet(path);
  }

  Future<RuleSetInfo> compileRuleSet(String name, {String url = ''}) {
    return _interface.compileRuleSet(name, url: url);
  }

  Future<String> updateExternalProvider({required String providerName}) async {
    return _interface.updateExternalProvider(providerName);
  }

  Future<bool> startListener() async {
    return _interface.startListener();
  }

  Future<bool> stopListener() async {
    return _interface.stopListener();
  }

  Future<Delay?> getDelay(String url, String proxyName) async {
    return _interface.asyncTestDelay(url, proxyName);
  }

  Future<Map<String, dynamic>?> tryRules(Map<String, dynamic> request) =>
      _interface.invokeMethod<Map<String, dynamic>>(
        method: CoreMethod.tryRules,
        arguments: request,
      );

  Future<Map<String, dynamic>> tailnet(int profile, String action) async =>
      (await _interface.invokeMethod<Map<String, dynamic>>(
        method: CoreMethod.tailnet,
        arguments: {'profile': profile, 'action': action},
      ))!;

  Future<Map<String, dynamic>> networkState(Map<String, dynamic> settings) async =>
      (await _interface.invokeMethod<Map<String, dynamic>>(
        method: CoreMethod.networkReview,
        arguments: {'action': 'state', ...settings},
      ))!;

  Future<Map<String, ProbeResult>> networkReview() => _interface.networkReview();

  Future<ProbeResult?> probe(ProbeParams params) => _interface.probe(params);

  Future<OutboundIpResult?> outboundIp(OutboundIpParams params) =>
      _interface.outboundIp(params);

  Future<List<ServiceCheckItem>> serviceCheck(ServiceCheckParams params) =>
      _interface.serviceCheck(params);

  Future<Map<String, dynamic>> getConfig(int id) async {
    return readConfigFile(await appPath.getProfilePath(id.toString()));
  }

  Future<Map<String, dynamic>> getAppliedConfig() async {
    return readConfigFile(await appPath.configFilePath);
  }

  Future<Map<String, dynamic>> readConfigFile(String path) async {
    final data = Map<String, dynamic>.from(await _interface.getConfig(path));
    final legacyRules = data.remove('rule');
    if (legacyRules != null) data['rules'] ??= legacyRules;
    return data;
  }

  Future<TrafficSnapshot> getTrafficSnapshot(bool onlyStatisticsProxy) =>
      _interface.getTrafficSnapshot(onlyStatisticsProxy);

  Future<Traffic> getTraffic(bool onlyStatisticsProxy) async {
    return _interface.getTraffic(onlyStatisticsProxy);
  }

  Future<Traffic> getTotalTraffic(bool onlyStatisticsProxy) async {
    return _interface.getTotalTraffic(onlyStatisticsProxy);
  }

  Future<Map<String, dynamic>> trafficReport(Map<String, dynamic> request) async =>
      (await _interface.invokeMethod<Map<String, dynamic>>(
        method: CoreMethod.trafficReport,
        arguments: request,
      ))!;

  Future<bool> trafficSettings(Map<String, dynamic> request) async =>
      await _interface.invokeMethod<bool>(
        method: CoreMethod.trafficSettings,
        arguments: request,
      ) == true;

  Future<CoreMemoryStats?> getMemoryStats() async {
    return _interface.getMemoryStats();
  }

  void resetTraffic() {
    _interface.resetTraffic();
  }

  void startLog() {
    _interface.startLog();
  }

  void stopLog() {
    _interface.stopLog();
  }

  Future<void> requestGc() async {
    await _interface.forceGc();
  }

  Future<void> crash() async {
    await _interface.crash();
  }

  Future<String> clearEffect(int profileId) async {
    return _interface.clearEffect(profileId);
  }
}

final coreController = CoreController();
