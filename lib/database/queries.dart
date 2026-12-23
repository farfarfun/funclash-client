part of 'database.dart';

class StoreQuery<T extends Object> {
  StoreQuery(this.db, this.table, this.get);

  final Database db;
  final String table;
  final Future<List<T>> Function() get;

  Future<T> getSingle() async => (await get()).single;

  Future<T?> getSingleOrNull() async {
    final values = await get();
    return values.isEmpty ? null : values.single;
  }

  Stream<List<T>> watch() => Stream.multi((sink) {
    var pending = false;
    var dirty = false;
    Future<void> refresh() async {
      dirty = true;
      if (pending) return;
      pending = true;
      while (dirty && !sink.isClosed) {
        dirty = false;
        try {
          final rows = await get();
          if (!dirty && !sink.isClosed) sink.add(rows);
        } catch (error, stack) {
          if (!sink.isClosed) sink.addError(error, stack);
        }
      }
      pending = false;
    }

    final subscription = db._events.stream.listen((tables) {
      if (tables.contains('*') || tables.contains(table) ||
          table == 'rules' && tables.contains('disabled_rules')) {
        unawaited(refresh());
      }
    }, onDone: sink.close);
    sink.onCancel = subscription.cancel;
    unawaited(refresh());
  });

  Stream<T> watchSingle() => watch().map((rows) => rows.single);
}

class Records<T extends Object> {
  Records(this.db, this.table);

  final Database db;
  final String table;

  StoreQuery<T> query([int? owner]) =>
      _rows(owner == null ? '' : 'owner', owner);

  StoreQuery<T> _rows(String filter, Object? arg) => StoreQuery(db, table, () async {
    final source = await db._read({
      'op': 'query', 'table': table, 'filter': filter, 'arg': arg,
    });
    final input = (table, source);
    final rows = source.length > 65536
        ? await compute(_readRows, input)
        : _readRows(input);
    return rows.cast<T>();
  });

  StoreQuery<V> _values<V extends Object>(String op, [_Row? fields]) =>
      StoreQuery(db, table, () async {
        final result = await db._read({'op': op, 'table': table, ...?fields});
        return (jsonDecode(result) as List).cast<V>();
      });

  StoreQuery<int> ids() => _values('ids');

  StoreQuery<int> count(int owner) => _values('count', {'owner': owner});

  Future<void> put(T value) => putAll([value]);

  Future<void> putAll(Iterable<T> rows) => db.save(table, rows);

  Future<void> setAll(Iterable<T> items, {int? owner}) {
    final rows = items.toList();
    return db._write({
      'op': 'replace', 'table': table, 'owner': owner, 'rows': rows,
    }, large: rows.length > 100);
  }

  Future<void> delAll(Iterable<int> ids) => db._write({
    'op': 'remove', 'table': table, 'ids': ids.toList(),
  }, large: ids.length > 100);

  Future<Map<int, Set<String>>> targetsNaming(Set<String> names) async {
    final result = <int, Set<String>>{};
    final rows = await _values<List>('targets', {'names': names.toList()}).get();
    for (final row in rows) {
      result.putIfAbsent(row[0], () => {}).add(row[1]);
    }
    return result;
  }

  Future<void> renameTarget(
    int owner, {required String oldName, required String newName}
  ) => db._write({
    'op': 'renameTarget', 'table': table, 'owner': owner,
    'old': oldName, 'new': newName,
  });
}

class ProfilesDao extends Records<Profile> {
  ProfilesDao(Database db) : super(db, 'profiles');

  Future<Profile?> get(int id) => _rows('id', id).getSingleOrNull();
}

class ScriptsDao extends Records<Script> {
  ScriptsDao(Database db) : super(db, 'scripts');

  StoreQuery<Script> get(int id) => _rows('id', id);
}

class ClashProvidersDao extends Records<ClashProvider> {
  ClashProvidersDao(Database db) : super(db, 'clash_providers');

  Future<ClashProvider?> get(int id) => _rows('id', id).getSingleOrNull();

  StoreQuery<String> fileNames() => _values('providerFiles');
}

class RulesDao extends Records<Rule> {
  RulesDao(Database db) : super(db, 'rules');

  StoreQuery<Rule> queryGlobalRules() => _rows('owner', null);

  StoreQuery<Rule> queryProfileRules(int id) => query(id);

  StoreQuery<Rule> queryAddedRules(int id) => _rows('added', id);

  StoreQuery<int> queryDisabledRuleIds(int id) =>
      StoreQuery(db, 'disabled_rules', () async => [
        for (final row in await db.disabledRules.query(id).get()) row.ruleId,
      ]);

  Future<void> putRule(Rule rule, {int? profileId}) =>
      put(profileId == null ? rule : rule.copyWith(profileId: profileId));

  Future<void> order({required int ruleId, required String order}) =>
      db._write({'op': 'order', 'table': table, 'id': ruleId, 'order': order});

  Future<void> putDisabled(int profileId, int ruleId) =>
      db.disabledRules.put(DisabledRule(profileId: profileId, ruleId: ruleId));

  Future<int> delDisabled(int profileId, int ruleId) async =>
      (await db._write({
        'op': 'enable', 'table': 'disabled_rules', 'owner': profileId, 'id': ruleId,
      }))['affected'];

  Future<Set<int>> profileIdsUsingRuleProvider(String provider) async =>
      (await _values<int>('using', {'kind': 'rule', 'name': provider}).get()).toSet();
}

class ProxyGroupsDao extends Records<ProxyGroup> {
  ProxyGroupsDao(Database db) : super(db, 'proxy_groups');

  StoreQuery<String> names({int? except}) => _values('names', {'except': except});

  Future<Set<int>> profileIdsUsing(String provider) async =>
      (await _values<int>('using', {'kind': 'proxy', 'name': provider}).get()).toSet();
}

class ProxyDialersDao extends Records<ProxyDialer> {
  ProxyDialersDao(Database db) : super(db, 'proxy_dialers');

  Future<void> set(int profileId, int proxyId, String? target) =>
      target == null
          ? db._write({
              'op': 'clearDialer', 'table': table, 'owner': profileId, 'id': proxyId,
            })
          : put(ProxyDialer(profileId: profileId, proxyId: proxyId, target: target));
}

class IconRecordsDao {
  IconRecordsDao(this.db);

  final Database db;

  Future<IconRecord?> get(String url) async {
    final result = await db._write({'op': 'icon', 'url': url});
    return result.isEmpty ? null : _decode('icon_records', result.single) as IconRecord;
  }

  Future<void> put(String url) =>
      db._write({'op': 'icon', 'url': url, 'put': true});

  Future<void> del(String url) => db._write({'op': 'forget', 'url': url});

  Future<List<IconRecord>> query(String query) =>
      Records<IconRecord>(db, 'icon_records')._rows('search', query).get();
}
