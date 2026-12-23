import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:funclash/common/common.dart';
import 'package:funclash/database/executor.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';

part 'codec.dart';
part 'queries.dart';

typedef IconRecord = ({String url, int lastAccessed});
typedef ProfileChanges = List<(Profile, Profile)>;

class Database {
  Database([this.path]);

  final String? path;
  Future<LocalStore>? _opening;
  Future<void> _tail = Future.value();
  final _events = StreamController<Set<String>>.broadcast(sync: true);

  late final profilesDao = ProfilesDao(this);
  late final scriptsDao = ScriptsDao(this);
  late final rulesDao = RulesDao(this);
  late final proxyGroupsDao = ProxyGroupsDao(this);
  late final customProxiesDao = Records<CustomProxy>(this, 'custom_proxies');
  late final clashProvidersDao = ClashProvidersDao(this);
  late final proxyDialersDao = ProxyDialersDao(this);
  late final iconSetsDao = Records<IconSet>(this, 'icon_sets');
  late final disabledRules = Records<DisabledRule>(this, 'disabled_rules');
  late final iconRecordsDao = IconRecordsDao(this);

  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _tail.then((_) async {
      try {
        return await action();
      } on String catch (message, stack) {
        Error.throwWithStackTrace(Exception(message), stack);
      }
    });
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  @visibleForTesting
  Future<void> waitForIdle() async {
    Future<void> pending;
    do {
      pending = _tail;
      await pending;
      await Future<void>.delayed(Duration.zero);
    } while (!identical(pending, _tail));
  }

  Future<LocalStore> get _store {
    if (_events.isClosed) throw StateError('Database closed');
    return _opening ??= openLocalStore(path);
  }

  Future<void> close() => _serial(() async {
    if (_events.isClosed) return;
    unawaited(_events.close());
    (await _opening)?.dispose();
  });

  Future<void> snapshot(String path) =>
      _serial(() async => (await _store).snapshot(path: path));

  Future<String> _read(_Row request) => _serial(() async {
    final store = await _store;
    final encoded = request['op'] == 'preview'
        ? await compute(_encodeRequest, request)
        : jsonEncode(request);
    return store.request(request: encoded);
  });

  Future<String> revision() async => jsonDecode(await _read({'op': 'revision'}));

  Future<dynamic> _write(_Row command, {bool large = false, bool Function()? authorized}) => _serial(() async {
    final store = await _store;
    final request = {'write': command};
    final encoded = large
        ? await compute(_encodeRequest, request)
        : _encodeRequest(request);
    if (authorized?.call() == false) throw StateError('Session revoked');
    final result = jsonDecode(await store.request(request: encoded));
    final table = command['table'];
    _events.add({
      if (command['op'] == 'restore' || (result is Map && result['profiles'] != null))
        '*'
      else if (table is String)
        table,
      if (table == 'profiles' && command['op'] != 'save') ...{
        'rules', 'disabled_rules', 'proxy_groups', 'proxy_dialers',
      },
      if (table == 'rules') 'disabled_rules',
      if (table == 'custom_proxies') 'proxy_dialers',
    });
    return result;
  });

  Future<({Profile profile, Object? previous, bool download})> draftSubscription(
    String method,
    Map<String, dynamic> data,
  ) async {
    final result = jsonDecode(await _read({
      'op': 'draftSubscription',
      'method': method,
      'data': data,
    }));
    return (
      profile: _profile(result['profile']),
      previous: result['previous'],
      download: result['download'] as bool,
    );
  }

  Future<bool> saveSubscription(
    Profile profile,
    Object? previous,
    String? staged,
    bool Function()? authorized,
  ) async {
    final result = await _write({
      'op': 'saveSubscription',
      'profile': profile,
      'previous': previous,
      if (staged != null) ...{
        'staged': staged,
        'home': await appPath.homeDirPath,
      },
    }, authorized: authorized);
    return result['reload'] as bool;
  }

  Future<ProfileChanges> save(
    String table,
    Iterable<Object> values, {
    Map<String, dynamic>? rename,
    bool followReferences = false,
    String? icon,
  }) async {
    final rows = values.toList();
    final result = await _write({
      'op': 'save',
      'table': table,
      'rows': rows,
      'rename': rename,
      if (followReferences) 'followReferences': true,
      'icon': icon,
    }, large: rows.length > 100);
    return [
      for (final pair in result['profiles'] ?? const [])
        (_profile(pair[0]), _profile(pair[1])),
    ];
  }

  Future<void> confirmSelection(
    int id, String group, String proxy, bool Function() current,
  ) => _write({
    'op': 'confirmSelection', 'id': id, 'active': current() ? id : null,
    'group': group, 'proxy': proxy, 'table': 'profiles',
  }, authorized: current);

  Future<void> deleteProfile(int id) => profilesDao.delAll([id]);

  Future<({int added, int replaced, int local})> restorePreview(
    List<Profile> profiles,
  ) async {
    final data = jsonDecode(await _read({'op': 'preview', 'profiles': profiles}));
    return (
      added: data['added'] as int,
      replaced: data['replaced'] as int,
      local: data['local'] as int,
    );
  }

  Future<({List<int> added, List<int> conflicts, List<int> skipped, List<Profile> rows})>
      importPreview(List<Profile> profiles, String staging) async {
    final data = jsonDecode(await _read({
      'op': 'preview',
      'profiles': profiles,
      'subscriptions': true,
      'staging': staging,
      'home': await appPath.homeDirPath,
    }));
    return (
      added: List<int>.from(data['added']),
      conflicts: List<int>.from(data['conflicts']),
      skipped: List<int>.from(data['skipped']),
      rows: [for (final row in data['rows']) _profile(row)],
    );
  }

  Future<void> importProfiles(
    List<Profile> profiles,
    String revision,
    String staging,
  ) async {
    await _write({
      'op': 'import',
      'table': 'profiles',
      'rows': profiles,
      'revision': revision,
      'staging': staging,
      'home': await appPath.homeDirPath,
    }, large: profiles.length > 100);
  }

  Future<void> restore(
    List<Profile> profiles,
    List<Script> scripts,
    List<Rule> rules,
    List<DisabledRule> disabledRules,
    List<ProxyGroup> proxyGroups, {
    List<ClashProvider> clashProviders = const [],
    List<CustomProxy> customProxies = const [],
    List<ProxyDialer> proxyDialers = const [],
    List<IconSet>? iconSets,
    bool isOverride = false,
    String? expectedRevision,
    String? staging,
    Future<void> Function()? beforeWrite,
  }) async {
    if (profiles.isEmpty && scripts.isEmpty && rules.isEmpty &&
        disabledRules.isEmpty && proxyGroups.isEmpty && clashProviders.isEmpty &&
        customProxies.isEmpty && proxyDialers.isEmpty && iconSets == null) {
      await beforeWrite?.call();
      return;
    }
    final expected = expectedRevision ?? await revision();
    await beforeWrite?.call();
    await _write({
      'op': 'restore',
      'staging': staging,
      if (staging != null) 'home': await appPath.homeDirPath,
      'revision': expected,
      'overwrite': isOverride,
      'profiles': profiles,
      'scripts': scripts,
      'rules': rules,
      'disabled_rules': disabledRules,
      'proxy_groups': proxyGroups,
      'clash_providers': clashProviders,
      'custom_proxies': customProxies,
      'proxy_dialers': proxyDialers,
      'icon_sets': iconSets,
    }, large: true);
  }
}

Database _database = Database();

Database get database => _database;

@visibleForTesting
set database(Database value) => _database = value;
