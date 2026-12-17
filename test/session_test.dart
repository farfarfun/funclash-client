import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/core/local.dart';
import 'package:funclash/remote/device.dart';
import 'package:funclash/remote/endpoint.dart';

typedef Json = Map<String, dynamic>;

class _Local extends LocalHost {
  late Endpoint endpoint;
  final savedLinks = <String>[];

  @override
  bool get supported => true;
  @override
  bool get canSave => true;
  @override
  Future<Endpoint> start() async => endpoint;

  @override
  Future<void> save(List<Endpoint> devices) async {
    savedLinks
      ..clear()
      ..addAll(devices.map((device) => device.link));
  }
}

void main() {
  test(
    'two devices keep traffic, errors and command results separate',
    () async {
      final local = _Local();
      final directory = DeviceDirectory(host: local);
      addTearDown(directory.dispose);
      Future<Device> host(bool accept) async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final endpoint = Endpoint.parse(
          'http://127.0.0.1:${server.port}/#token=test',
        )!;
        server.listen((request) async {
          expect(request.headers.value('origin'), endpoint.name);
          final socket = await WebSocketTransformer.upgrade(request);
          try {
            await for (final text in socket) {
              final frame = jsonDecode(text as String) as Json;
              if (frame.containsKey('hello')) {
                expect(frame['hello'], {'protocol': 2, 'token': 'test'});
                socket.add(
                  jsonEncode({
                    'welcome': {
                      'protocol': 2,
                      'config': {
                        'service': {'mode': 'rule', 'profiles': []},
                      },
                    },
                  }),
                );
              } else if (frame['p']['watchTraffic'] == true) {
                socket.add(
                  jsonEncode({
                    'c': 'core',
                    'p': {
                      'traffic': {
                        'rate': {'up': 1, 'down': 2},
                        'total': {'up': 3, 'down': 4},
                      },
                    },
                  }),
                );
              } else {
                socket.add(
                  jsonEncode({
                    'c': 'core',
                    'p': {
                      'id': frame['p']['id'],
                      if (accept)
                        'result': 3
                      else
                        'error': {'code': 'core_error', 'message': 'failed'},
                    },
                  }),
                );
              }
            }
          } finally {
            await socket.close();
          }
        });
        if (accept) {
          local.endpoint = endpoint;
          await directory.startLocal();
        } else {
          await directory.add(endpoint, focus: false);
        }
        final device = directory[endpoint.name]!;
        expect(device.online, isTrue);
        return device;
      }

      final hosts = await Future.wait([host(true), host(false)]);
      expect(hosts.first.local, isTrue);
      expect(local.savedLinks, [hosts.last.endpoint.link]);
      directory.select(hosts.first);
      expect(directory.active, hosts.first);
      final traffic = hosts.first.client.traffic.first;
      hosts.first.client.watchTraffic(true);
      final first = hosts.first.client.restoreSubscriptions();
      directory.select(hosts.last);
      expect(directory.active, hosts.last);
      await expectLater(
        hosts.last.client.restoreSubscriptions(),
        throwsA(anything),
      );
      expect(await first, 3);
      expect((await traffic.timeout(const Duration(seconds: 3))).total.down, 4);
      expect(hosts.first.online, isTrue);
      directory.forget(hosts.last);
      expect(directory.all.single, hosts.first);
      await Future<void>.delayed(Duration.zero);
      expect(local.savedLinks, isEmpty);
      expect(directory.active, isNull);
    },
  );

  test('transient loss retries once, rejection stops and forgetting cancels pending retries', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final endpoint = Endpoint.parse(
      'http://127.0.0.1:${server.port}/#token=test',
    )!;
    var calls = 0;
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      await for (final text in socket) {
        if (!(jsonDecode(text as String) as Json).containsKey('hello')) {
          continue;
        }
        calls++;
        if (calls == 2) {
          socket.add(
            jsonEncode({
              'reject': {'reason': 'badToken'},
            }),
          );
        } else {
          socket.add(
            jsonEncode({
              'welcome': {
                'protocol': 2,
                'config': {
                  'service': {'mode': 'rule', 'profiles': []},
                },
              },
            }),
          );
          await socket.close();
        }
      }
    });
    final first = Device(endpoint);
    addTearDown(first.dispose);
    final rejected = Completer<void>();
    first.addListener(() {
      if (first.rejected && !rejected.isCompleted) rejected.complete();
    });
    await first.open();
    await rejected.future.timeout(const Duration(seconds: 6));
    final second = Device(endpoint);
    await second.open();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(second.online, isFalse);
    second.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(calls, 3);
  });

  test(
    'a rotated TLS certificate blocks the connection before hello',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final cert = '${dir.path}/server.pem';
      final key = '${dir.path}/server.key';
      final generated = await Process.run('openssl', [
        'req',
        '-x509',
        '-newkey',
        'rsa:2048',
        '-nodes',
        '-keyout',
        key,
        '-out',
        cert,
        '-days',
        '1',
        '-subj',
        '/CN=localhost',
      ]);
      expect(generated.exitCode, 0);
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        SecurityContext()
          ..useCertificateChain(cert)
          ..usePrivateKey(key),
      );
      addTearDown(() => server.close(force: true));
      server.listen(
        (_) => fail('request reached a host with the wrong certificate'),
        onError: (Object _) {},
      );
      final endpoint = Endpoint.parse(
        'https://127.0.0.1:${server.port}/#token=test&sha256=${'aa' * 32}',
      )!;
      final device = Device(endpoint);
      addTearDown(device.dispose);
      await device.open();
      expect(device.online, isFalse);
      expect(device.fingerprintChanged, isTrue);
    },
  );
}
