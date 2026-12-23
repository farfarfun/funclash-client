import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/core/method.dart';
import 'package:funclash/remote/panel_core_bridge.dart';
import 'package:funclash/remote/panel_protocol.dart';
import 'package:funclash/remote/panel_session.dart';

import '../plugins/code_forge/support.dart' show initEditorNative;
import 'fakes.dart';

const _token = 'EJ4nVwqkqUJb4v0Wn0kcBp2ZptMXAOO8gN1MbcG2Mcc';

final class _FakeSocket implements PanelSocket {
  final _incoming = StreamController<String>();
  final sent = <Object?>[];

  @override
  Stream<String> get messages => _incoming.stream;

  @override
  void send(String message) => sent.add(json.decode(message));

  @override
  Future<void> close() async {
    if (!_incoming.isClosed) {
      await _incoming.close();
    }
  }

  void receive(Object? message) => _incoming.add(json.encode(message));

  Iterable<PanelReply> get replies => sent
      .map(PanelFrame.fromJson)
      .nonNulls
      .where((frame) => frame.channel == PanelChannel.core)
      .map((frame) => PanelReply.fromJson(frame.payload))
      .nonNulls;
}

Future<_FakeSocket> _attached(PanelCoreBridge bridge) async {
  final socket = _FakeSocket();
  socket.receive(
    const PanelHello(protocol: panelProtocolVersion, token: _token).toJson(),
  );
  final session = await acceptPanel(socket, token: _token, config: const {});
  addTearDown(session!.close);
  bridge.attach(session);
  return socket;
}

void _call(
  _FakeSocket socket,
  String method, {
  String id = '1',
  Object? arguments,
}) {
  socket.receive(
    PanelFrame(
      PanelChannel.core,
      PanelCall(id: id, method: method, arguments: arguments).toJson(),
    ).toJson(),
  );
}

void main() {
  setUpAll(initEditorNative);
  group('PanelCoreBridge', () {
    test('forwards a method and answers with what the Core gave', () async {
      final core = FakeCore(answer: (_, _) => {'now': 1});
      final socket = await _attached(PanelCoreBridge(core: core));

      _call(socket, 'getTraffic');
      await pumpEventQueue();

      expect(core.calls, [CoreMethod.getTraffic]);
      final reply = socket.replies.single;
      expect(reply.id, '1');
      expect(reply.result, {'now': 1});
      expect(reply.error, isNull);
    });

    test('forwards the proxy-only flag for traffic snapshots', () async {
      final core = FakeCore();
      final socket = await _attached(PanelCoreBridge(core: core));

      _call(socket, 'getTrafficSnapshot', arguments: true);
      await pumpEventQueue();

      expect(core.calls, [CoreMethod.getTrafficSnapshot]);
      expect(core.lastArguments, true);
      expect(socket.replies.single.error, isNull);
    });

    test('hands the arguments and the timeout straight through', () async {
      final core = FakeCore();
      const timeout = Duration(seconds: 7);
      final socket = await _attached(
        PanelCoreBridge(core: core, timeout: timeout),
      );

      _call(socket, 'getProxies', arguments: {'group': 'a', 'name': 'b'});
      await pumpEventQueue();

      expect(core.lastArguments, {'group': 'a', 'name': 'b'});
      expect(core.lastTimeout, timeout);
    });

    test('answers null results without calling them a failure', () async {
      final core = FakeCore();
      final socket = await _attached(PanelCoreBridge(core: core));

      _call(socket, 'getProxies');
      await pumpEventQueue();

      final reply = socket.replies.single;
      expect(reply.result, isNull);
      expect(reply.error, isNull);
    });

    test('refuses the methods that own the host Core', () async {
      final core = FakeCore();
      final socket = await _attached(PanelCoreBridge(core: core));

      const refusedPanelCoreMethods = {
        CoreMethod.initClash,
        CoreMethod.getConfig,
        CoreMethod.validateConfig,
        CoreMethod.decryptConfig,
        CoreMethod.compileRuleSet,
        CoreMethod.dumpRuleSet,
        CoreMethod.sideLoadExternalProvider,
        CoreMethod.clearEffect,
        CoreMethod.getConnections,
        CoreMethod.probe,
        CoreMethod.shutdown,
        CoreMethod.crash,
        CoreMethod.message,
        CoreMethod.setupConfig,
        CoreMethod.updateConfig,
        CoreMethod.startListener,
        CoreMethod.stopListener,
        CoreMethod.changeProxy,
        CoreMethod.startLog,
        CoreMethod.stopLog,
        CoreMethod.resetTraffic,
      };
      for (final method in refusedPanelCoreMethods) {
        _call(socket, method.name, id: method.name);
      }
      await pumpEventQueue();

      expect(core.calls, isEmpty);
      expect(socket.replies.map((reply) => reply.error?.code).toSet(), {
        'panel_method_refused',
      });
      expect(
        socket.replies.map((reply) => reply.id).toSet(),
        refusedPanelCoreMethods.map((method) => method.name).toSet(),
      );
    });

    test('rejects service-only calls before invoking a desktop action', () async {
      var called = false;
      final socket = await _attached(
        PanelCoreBridge(hostAction: (_, _, _) async => called = true),
      );

      _call(socket, 'panel.revoke', arguments: 'private');
      await pumpEventQueue();

      expect(called, isFalse);
      expect(socket.replies.single.error?.code, 'panel_method_refused');
    });

    test('names a method the Core does not have', () async {
      final core = FakeCore();
      final socket = await _attached(PanelCoreBridge(core: core));

      _call(socket, 'nosuchmethod');
      await pumpEventQueue();

      expect(core.calls, isEmpty);
      expect(socket.replies.single.error?.code, 'panel_unknown_method');
    });

    test('answers for a host that holds no Core', () async {
      final socket = await _attached(PanelCoreBridge());

      _call(socket, 'getTraffic');
      await pumpEventQueue();

      expect(socket.replies.single.error?.code, 'panel_core_unavailable');
    });

    test("keeps failure codes without host details", () async {
      final core = FakeCore(
        failure: const CoreMethodException(
          code: 'transport_disconnected',
          message: 'no core',
          details: {'tries': 2},
        ),
      );
      final socket = await _attached(PanelCoreBridge(core: core));

      _call(socket, 'getTraffic');
      await pumpEventQueue();

      final error = socket.replies.single.error;
      expect(error?.code, 'transport_disconnected');
      expect(error?.message, isNot(contains('no core')));
      expect(error?.details, isNull);
    });

    test('wraps a failure that is not the Core speaking', () async {
      final core = FakeCore(failure: StateError('broken'));
      final socket = await _attached(PanelCoreBridge(core: core));

      _call(socket, 'getTraffic');
      await pumpEventQueue();

      final error = socket.replies.single.error;
      expect(error?.code, 'panel_call_failed');
      expect(error?.message, isNot(contains('broken')));
    });

    test('says nothing to a frame it cannot read as a call', () async {
      final core = FakeCore();
      final socket = await _attached(PanelCoreBridge(core: core));

      socket.receive(const PanelFrame(PanelChannel.core, 'text').toJson());
      socket.receive(
        const PanelFrame(PanelChannel.core, {'method': 'getTraffic'}).toJson(),
      );
      await pumpEventQueue();

      expect(core.calls, isEmpty);
      expect(socket.replies, isEmpty);
    });

    test('legacy paths and config cannot reach any host action', () async {
      final core = FakeCore();
      var called = false;
      final socket = await _attached(
        PanelCoreBridge(core: core, hostAction: (_, _, _) async => called = true),
      );
      for (final method in [
        'resolveSupportDir', 'readPathAsBytes', 'safeWritePathAsString',
        'safeWritePathAsBytes', 'safeCopyPath', 'renamePath', 'safeDeletePath',
      ]) {
        socket.receive({
          'c': 'fs',
          'p': {'id': method, 'method': method, 'arguments': {'path': 'config.yaml'}},
        });
      }
      socket.receive({'c': 'config', 'p': {'currentProfileId': 9}});
      await pumpEventQueue();
      final errors = socket.sent.map(PanelFrame.fromJson).nonNulls.map(
        (frame) => PanelReply.fromJson(frame.payload)?.error?.code,
      );
      expect(errors, hasLength(8));
      expect(errors, everyElement('panel_protocol_mismatch'));
      expect(core.calls, isEmpty);
      expect(called, isFalse);
    });

    test('a pending action observes revocation before committing', () async {
      final resumed = Completer<void>();
      final committed = Completer<bool>();
      final socket = await _attached(
        PanelCoreBridge(hostAction: (_, _, authorized) async {
          await resumed.future;
          committed.complete(authorized());
          return true;
        }),
      );
      _call(socket, 'panel.importSubscription');
      await pumpEventQueue();
      await socket.close();
      resumed.complete();
      expect(await committed.future, isFalse);
    });

    test('answers each of several calls on its own id', () async {
      final core = FakeCore(answer: (_, arguments) => arguments);
      final socket = await _attached(PanelCoreBridge(core: core));

      for (var i = 0; i < 3; i++) {
        _call(socket, 'getTraffic', id: 'call-$i', arguments: i);
      }
      await pumpEventQueue();

      expect(
        {for (final reply in socket.replies) reply.id: reply.result},
        {'call-0': 0, 'call-1': 1, 'call-2': 2},
      );
    });
  });
}
