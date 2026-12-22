import 'package:drift/drift.dart';
// ignore: experimental_member_use, a panel runs the drift its host shipped.
import 'package:drift/remote.dart';
// ignore: implementation_imports, DriftServer requires this unexported payload.
import 'package:drift/src/remote/protocol.dart' show NotifyTablesUpdated;
import 'package:funclash/database/executor.dart';
import 'package:funclash/remote/panel_db_channel.dart';
import 'package:funclash/remote/panel_session.dart';

typedef PanelDatabaseConnect = Future<DatabaseConnection> Function();

/// Another client on the host's database, opened when a panel first arrives.
final class PanelDatabaseBridge implements PanelChannelHandler {
  PanelDatabaseBridge({PanelDatabaseConnect? connect})
    : _connect = connect ?? openSharedDatabaseConnection;

  final PanelDatabaseConnect _connect;

  Future<DriftServer>? _server;
  bool _closed = false;

  Future<DriftServer> _open() async {
    final connection = await _connect();
    final server = DriftServer(connection);
    final store = connection.streamQueries;
    var fromPanel = false;
    final local = store.updatesForSync(const TableUpdateQuery.any()).listen((
      updates,
    ) {
      if (!fromPanel) {
        server.dispatchTableUpdateNotification(
          NotifyTablesUpdated(updates.toList()),
        );
      }
    });
    final remote = server.tableUpdateNotifications.listen((notification) {
      // Drift already forwards this write to the other panels.
      fromPanel = true;
      try {
        store.handleTableUpdates(notification.updates.toSet());
      } finally {
        fromPanel = false;
      }
    });
    server.done.whenComplete(() async {
      await local.cancel();
      await remote.cancel();
    }).ignore();
    return server;
  }

  @override
  void attach(PanelSession session) {
    if (_closed) return;
    final channel = panelDatabaseChannel(session);
    (_server ??= _open()).then((server) {
      if (!_closed) server.serve(channel).ignore();
    }).ignore();
  }

  Future<void> shutdown() async {
    _closed = true;
    final server = await _server;
    await server?.shutdown();
  }
}
