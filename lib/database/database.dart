import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:funclash/common/common.dart';
import 'package:funclash/database/executor.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';

part 'codec.dart';
part 'queries.dart';

typedef IconRecord = ({String url, int lastAccessed});
typedef RefreshResult = ({Profile profile, String apply, Set<int> history});
typedef ProfileChanges = List<(Profile, Profile)>;

class DraftConflict implements Exception {}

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
  late final customProxiesDao = Records<CustomProxy>(this, 'CustomProxies');
  late final clashProvidersDao = ClashProvidersDao(this);
  late final proxyDialersDao = ProxyDialersDao(this);
  late final iconSetsDao = Records<IconSet>(this, 'IconSets');
  late final disabledRules = Records<DisabledRule>(this, 'DisabledRules');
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
  Future<void> holdWrites(Future<void> gate) => _serial(() => gate);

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
    final encoded = request['op'] == 'preview' || request['op'] == 'previewCustom'
        ? await compute(_encodeRequest, request)
        : jsonEncode(request);
    return store.request(request: encoded);
  });

  Future<String> revision() async => jsonDecode(await _read({'op': 'revision'}));

  Future<dynamic> _write(_Row request, {bool large = false, bool Function()? authorized}) => _serial(() async {
    final store = await _store;
    final encoded = large
        ? await compute(_encodeRequest, request)
        : _encodeRequest(request);
    if (authorized?.call() == false) throw StateError('Session revoked');
    final result = jsonDecode(await store.request(request: encoded));
    _events.add(Set<String>.from(result['changes'] as List));
    return result['result'];
  });

  Future<({Profile profile, Object? previous, bool download, String? fileRevision})> draftSubscription(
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
      fileRevision: result['fileRevision'] as String?,
    );
  }

  Future<({String revision, String text})> draftFile(int id, {bool text = false}) async {
    final result = await decodeJSONTask<Map<String, dynamic>>(await _read({
      'op': 'draftFile', 'id': id, 'text': text,
    }));
    return (revision: result['revision'] as String, text: result['text'] as String);
  }

  Future<Object?> editBase(Profile original) async {
    final rows = jsonDecode(await _read({
      'op': 'listProfiles', 'filter': 'id', 'arg': original.id,
    })) as List;
    if (rows.isEmpty) return null;
    final saved = _profile(rows.single);
    if (_seconds(saved.lastUpdateDate) != _seconds(original.lastUpdateDate) ||
        saved.url != original.url || saved.ageSecretKey != original.ageSecretKey ||
        saved.label != original.label || saved.autoUpdate != original.autoUpdate ||
        saved.autoUpdateDuration != original.autoUpdateDuration ||
        saved.airportUrl != original.airportUrl) {
      return null;
    }
    return rows.single;
  }

  Future<bool> saveSubscription(
    Profile profile,
    Object? previous,
    String? staged,
    bool Function()? authorized, {
    String? fileRevision,
  }) async {
    final result = await _write({
      'op': 'saveSubscription',
      if (fileRevision != null) 'fileRevision': fileRevision,
      'profile': profile,
      'previous': previous,
      if (staged != null) ...{
        'staged': staged,
        'home': await appPath.homeDirPath,
      },
    }, authorized: authorized);
    if (result == null) throw DraftConflict();
    return result['reload'] as bool;
  }

  Future<ProfileChanges> _save(
    String operation,
    Iterable<Object> values, {
    String? icon,
  }) async {
    final rows = values.toList();
    final result = await _write({
      'op': operation,
      'rows': rows,
      if (icon != null) 'icon': icon,
    }, large: rows.length > 100);
    return [
      for (final pair in result['profiles'] ?? const [])
        (_profile(pair[0]), _profile(pair[1])),
    ];
  }

  Future<void> renameReferences(Map<String, dynamic> edit) =>
      _write({...edit, 'op': 'renameReferences'});

  Future<void> confirmSelection(
    int id, String group, String proxy, bool Function() current,
  ) => _write({
    'op': 'confirmSelection', 'id': id, 'active': current() ? id : null,
    'group': group, 'proxy': proxy,
  }, authorized: current);

  Future<Map<String, dynamic>> loadSettings() async =>
      jsonDecode(await _read({'op': 'loadSettings'}));

  Future<void> saveSettings(
    Config config, {bool validateOnly = false, bool Function()? authorized}
  ) => _serial(() async {
    final store = await _store;
    final encoded = await compute(_encodeRequest, {
      'op': validateOnly ? 'validateSettings' : 'saveSettings',
      'settings': config.businessSettings,
    });
    if (authorized?.call() == false) throw StateError('Session revoked');
    await store.request(request: encoded);
  });

  Future<Object?> readSubscriptionPolicy(String method, String id) async =>
      jsonDecode(await _read({
        'op': 'readSubscriptionPolicy', 'method': method, 'data': id,
      }));

  Future<bool> editSubscriptionPolicy(
    String method, Object? data, bool Function()? authorized,
  ) async {
    final result = await _write({
      'op': 'editSubscriptionPolicy', 'method': method, 'data': data,
    }, large: true, authorized: authorized);
    return result['reload'] == true;
  }

  Future<Map<String, dynamic>?> previewCustom(
    int id, Uint8List bytes, Map<String, Object> capabilities,
  ) async => jsonDecode(await _read({
    'op': 'previewCustom', 'id': id,
    'data': await compute(base64Encode, bytes),
    'capabilities': capabilities,
  }));

  Future<List<({int id, String kind, String label})>> importCustom(
    int id, int token,
  ) async {
    final result = await _write({'op': 'importCustom', 'id': id, 'token': token});
    return [
      for (final job in result as List)
        (id: job['id'] as int, kind: job['kind'] as String, label: job['label'] as String),
    ];
  }

  Future<({int ticket, String? etag})> beginRefresh(Profile profile) async {
    final result = jsonDecode(await _read({
      'op': 'beginRefresh',
      'id': profile.id,
      'url': profile.url,
      'key': profile.ageSecretKey,
      'conditional': true,
    })) as Map;
    return (ticket: result['ticket'] as int, etag: result['etag'] as String?);
  }

  Future<void> endRefresh(int id, int ticket) async {
    await _read({'op': 'endRefresh', 'id': id, 'ticket': ticket});
  }

  Future<void> stageRollback(Profile profile, String staged) async {
    await _read({
      'op': 'stageRollback',
      'id': profile.id,
      'expected': _seconds(profile.lastUpdateDate),
      'staged': staged,
    });
  }

  Future<RefreshResult?> commitRefresh(
    Profile profile,
    String staged, {
    required int? ticket,
    String? etag,
    required int? active,
    required bool apply,
    required bool Function() authorized,
  }) async {
    final result = await _write({
      'op': ticket == null ? 'commitRollback' : 'commitRefresh',
      'notModified': staged.isEmpty,
      'etag': etag,
      'id': profile.id,
      'ticket': ticket,
      'active': active,
      'apply': apply,
      'staged': staged,
      'expected': _seconds(profile.lastUpdateDate),
      'updated': _seconds(profile.lastUpdateDate),
      'quota': profile.subscriptionInfo,
    }, authorized: authorized);
    if (result == null) return null;
    return (
      profile: _profile(result['profile']),
      apply: result['apply'] as String,
      history: Set<int>.from(result['history']),
    );
  }

  Future<int?> resumeSubscriptions(int? active, {bool reset = false}) async {
    final result = await _write({
      'op': 'resumeSubscriptions', 'active': active, 'reset': reset,
    });
    return result['active'] as int?;
  }

  Future<({int? active, bool stop})> transitionSubscription(
    int id, int? active, {required bool remove, bool Function()? authorized}
  ) async {
    final result = await _write({
      'op': remove ? 'deleteSubscription' : 'activateSubscription',
      'id': id, 'active': active,
    }, authorized: authorized);
    return (active: result['active'] as int?, stop: result['stop'] as bool);
  }

  Future<void> deleteProfile(int id) async {
    await transitionSubscription(id, null, remove: true);
  }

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

  Future<_Row> subscriptionBackup(
    String command, {
    String? method,
    Object? data,
    String? file,
    bool Function()? authorized,
  }) => _serial(() async {
    final store = await _store;
    final request = {'op': command, 'method': method, 'data': data, 'file': file};
    final encoded = file == null
        ? jsonEncode(request)
        : await compute(_encodeRequest, request);
    if (authorized?.call() == false) throw StateError('Session revoked');
    final result = await store.request(request: encoded);
    return result.length > 65536
        ? await compute(_decodeBackup, result)
        : _decodeBackup(result);
  });

  static _Row _decodeBackup(String result) => jsonDecode(result);

  Future<({List<Profile> profiles, String revision})> subscriptionPlan(
    String method, Object? data, String file,
  ) async {
    final plan = await subscriptionBackup(
      'webDavPlan', method: method, data: data, file: file,
    );
    return (
      profiles: [for (final row in plan['profiles']) _profile(row)],
      revision: plan['revision'] as String,
    );
  }

  Future<int?> importProfiles(
    List<Profile> profiles,
    String revision,
    String staging, {
    bool fromWebDav = false,
    bool Function()? authorized,
  }) async {
    final result = await _write({
      'op': 'import',
      'fromWebDav': fromWebDav,
      'rows': profiles,
      'revision': revision,
      'staging': staging,
      'home': await appPath.homeDirPath,
    }, large: profiles.length > 100, authorized: authorized);
    return result is Map ? result['active'] as int? : null;
  }

  Future<int?> restore(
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
    Config? settings,
    Future<void> Function()? beforeWrite,
  }) async {
    final empty = profiles.isEmpty && scripts.isEmpty && rules.isEmpty &&
        disabledRules.isEmpty && proxyGroups.isEmpty && clashProviders.isEmpty &&
        customProxies.isEmpty && proxyDialers.isEmpty && iconSets == null;
    if (empty && settings == null) {
      await beforeWrite?.call();
      return null;
    }
    final expected = expectedRevision ?? await revision();
    await beforeWrite?.call();
    final result = await _write({
      'op': 'restore',
      if (settings != null) ...{
        'settings': settings.businessSettings,
        'active': settings.currentProfileId,
      },
      'staging': staging,
      if (staging != null) 'home': await appPath.homeDirPath,
      'revision': expected,
      'overwrite': isOverride && !empty,
      'Profiles': profiles,
      'Scripts': scripts,
      'Rules': rules,
      'DisabledRules': disabledRules,
      'ProxyGroups': proxyGroups,
      'RuleProviders': clashProviders,
      'CustomProxies': customProxies,
      'ProxyDialers': proxyDialers,
      'IconSets': iconSets,
    }, large: true);
    return result['active'] as int?;
  }
}

Database _database = Database();

Database get database => _database;

@visibleForTesting
set database(Database value) => _database = value;
