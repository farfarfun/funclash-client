import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/database/database.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

Database storeFixture() {
  final root = Directory.systemTemp.createTempSync('funclash-local-');
  final store = _Fixture('${root.path}/database.sqlite');
  addTearDown(() async {
    await store.close();
    await root.delete(recursive: true);
  });
  return store;
}

class _Fixture extends Database {
  _Fixture(super.path);

  Future<void>? gate;

  @override
  Future<ProfileChanges> save(
    String table,
    Iterable<Object> values, {
    Map<String, dynamic>? rename,
    bool followReferences = false,
    String? icon,
  }) async {
    if (gate case final pending?) await pending;
    return super.save(
      table,
      values,
      rename: rename,
      followReferences: followReferences,
      icon: icon,
    );
  }
}

extension FixtureOperations on Database {
  Future<void> holdWrites(Future<void> gate) {
    (this as _Fixture).gate = gate;
    return gate;
  }

  Future<T> _raw<T>(T Function(sql.Database) run) async {
    await revision();
    final connection = sql.sqlite3.open(path!);
    try {
      return run(connection);
    } finally {
      connection.close();
    }
  }

  Future<void> customStatement(String statement) =>
      _raw((db) => db.execute(statement));

  Future<String> readDefinition(int id) => _raw((db) => db.select(
    'SELECT definition FROM proxy_groups WHERE id = ?', [id],
  ).single['definition'] as String);
}
