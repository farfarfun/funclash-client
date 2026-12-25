import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/api_worker_native.dart';
import 'package:funclash_controller/core/local.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/remote/endpoint.dart';

typedef Json = Map<String, dynamic>;

class _Local extends LocalHost {
  late Endpoint endpoint;
  final savedLinks = <String>[];
  bool locked = false;

  @override
  Future<List<Endpoint>> saved() async {
    if (locked) throw StateError('locked');
    return savedLinks.map((link) => Endpoint.parse(link)!).toList();
  }

  @override
  bool get supported => true;
  @override
  bool get canSave => true;
  @override
  Future<Endpoint> start() async => endpoint;

  @override
  Future<void> save(List<Endpoint> devices) async {
    if (locked) throw StateError('locked');
    savedLinks
      ..clear()
      ..addAll(devices.map((device) => device.link));
  }
}

const _welcome =
    '{"welcome":{"protocol":2,"config":{"service":{"mode":"rule","profiles":[]}}}}';

void main() {
  late Process worker;
  setUpAll(() async {
    worker = await Process.start('node', ['test/helpers/worker.mjs']);
    unawaited(worker.stderr.drain<void>());
    final waiting = <int, Completer<String>>{};
    var sequence = 0;
    worker.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(
      (line) {
        final reply = jsonDecode(line) as List;
        final call = waiting.remove(reply.first)!;
        if (reply.last case final String response) {
          call.complete(response);
        } else {
          call.completeError(const FormatException('Invalid worker response'));
        }
      },
      onDone: () {
        for (final call in waiting.values) {
          call.completeError(StateError('Worker stopped'));
        }
      },
    );
    invokeApi = (request) {
      final id = sequence++;
      final call = waiting[id] = Completer<String>();
      worker.stdin.writeln(jsonEncode([id, request]));
      return call.future.timeout(const Duration(seconds: 5));
    };
  });
  tearDownAll(() async {
    await worker.stdin.close();
    expect(await worker.exitCode, 0);
  });


  test('an embedded directory never starts a second local service', () async {
    final directory = DeviceDirectory(host: _Local(), embedded: true);
    addTearDown(directory.dispose);
    await directory.initialize();
    await directory.startLocal();
    expect(directory.supportsLocal, isFalse);
    expect(directory.localError, isFalse);
    expect(directory.all, isEmpty);
  });

  test('a locked device store is merged before the next write', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      await for (final text in socket) {
        if ((jsonDecode(text as String) as Json).containsKey('hello')) {
          socket.add(_welcome);
        }
      }
    });
    final first = Endpoint.parse('http://localhost:${server.port}/#token=a')!;
    final second = Endpoint.parse('http://127.0.0.1:${server.port}/#token=b')!;
    final host = _Local()
      ..savedLinks.add(first.link)
      ..locked = true;
    final directory = DeviceDirectory(host: host, embedded: true);
    addTearDown(directory.dispose);
    await directory.initialize();
    await directory.add(second);
    await directory.syncStorage();
    expect(directory.storageError, isTrue);
    expect(host.savedLinks, [first.link]);
    host.locked = false;
    await directory.syncStorage();
    expect(directory.storageError, isFalse);
    expect(host.savedLinks, unorderedEquals([first.link, second.link]));
    expect(directory.active?.endpoint, second);
  });

  test('only verified replacements survive retry and restart', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final old = Endpoint.parse('http://127.0.0.1:${server.port}/#token=old')!;
    final waiting = Completer<void>();
    final resume = Completer<void>();
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      await for (final text in socket) {
        final hello = (jsonDecode(text as String) as Json)['hello'];
        if (hello == null) continue;
        if (hello['token'] == 'late') {
          waiting.complete();
          await resume.future;
        }
        socket.add(
          hello['token'] == 'bad'
              ? '{"reject":{"reason":"badToken"}}'
              : _welcome,
        );
      }
    });
    final host = _Local()..savedLinks.add(old.link);
    final directory = DeviceDirectory(host: host, embedded: true);
    addTearDown(directory.dispose);
    await directory.initialize();
    final original = directory[old.name]!;
    final denied = await directory.add(old.withToken('bad'));
    expect(denied.rejected, isTrue);
    expect(directory[old.name], same(original));
    expect(host.savedLinks, [old.link]);

    final next = old.withToken('new');
    host.locked = true;
    final updated = await directory.add(next);
    await directory.syncStorage();
    expect(updated.online, isTrue);
    expect(updated.lastSeen, isNotNull);
    expect(directory.storageError, isTrue);
    expect(host.savedLinks, [old.link]);
    host.locked = false;
    await directory.syncStorage();
    expect(host.savedLinks, [next.link]);

    final restarted = DeviceDirectory(host: host, embedded: true);
    addTearDown(restarted.dispose);
    await restarted.initialize();
    final restored = restarted[next.name]!;
    expect(restored.endpoint.link, next.link);
    final replacement = restarted.add(next.withToken('late'));
    await waiting.future.timeout(const Duration(seconds: 5));
    restarted.forget(restored);
    resume.complete();
    await replacement;
    await restarted.syncStorage();
    expect(restarted.all, isEmpty);
    expect(host.savedLinks, isEmpty);
  });

  test('an unverified link cannot shadow a locked record', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) => request.response.close());
    final old = Endpoint.parse('http://localhost:${server.port}/#token=old')!;
    final host = _Local()
      ..savedLinks.add(old.link)
      ..locked = true;
    final directory = DeviceDirectory(host: host, embedded: true);
    addTearDown(directory.dispose);
    await directory.initialize();
    await directory.add(old.withToken('bad'));
    host.locked = false;
    await directory.syncStorage();
    expect(directory[old.name]?.endpoint.link, old.link);
    expect(host.savedLinks, [old.link]);
  });

  test('only visible consumers subscribe and resume once per host', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final events = StreamController<String>();
    final changes = StreamIterator(events.stream);
    addTearDown(changes.cancel);
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      await for (final text in socket) {
        final data = jsonDecode(text as String) as Json;
        if (data.containsKey('hello')) {
          socket.add(_welcome);
        } else if (data['p']['watchTraffic'] case final bool value) {
          events.add('${request.headers.host}:$value');
        }
      }
    });
    final directory = DeviceDirectory(host: _Local(), embedded: true);
    addTearDown(directory.dispose);
    Future<Device> connect(String host) => directory.add(
      Endpoint.parse('http://$host:${server.port}/#token=fixture')!,
    );
    Future<void> expectWatch(bool enabled) async {
      expect(await changes.moveNext().timeout(const Duration(seconds: 3)), isTrue);
      expect(changes.current, '127.0.0.1:$enabled');
    }
    final other = await connect('localhost');
    final active = await connect('127.0.0.1');
    final first = active.client.traffic.listen((_) {});
    final second = active.client.traffic.listen((_) {});
    await expectWatch(true);
    await first.cancel();
    directory.setVisible(false);
    await expectWatch(false);
    expect(other.online && active.online, isTrue);
    directory.setVisible(true);
    directory.setVisible(true);
    await expectWatch(true);
    await second.cancel();
    await expectWatch(false);
  });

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
                        'service': {
                          'mode': 'rule',
                          'profiles': [],
                          'active': '12',
                          'supportsDelayDetails': accept,
                          'tunEnabled': accept,
                          'tunAuthorization': accept ? 'authorized' : 'denied',
                          'serviceVersion': accept ? '3.0.22' : '3.0.21',
                          'supportsProviders': accept,
                          'supportsAddedRules': accept,
                          'supportsDnsOverrides': accept,
                        },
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
              } else if (frame['p']['method'] == 'panel.updateSubscription') {
                socket.add(jsonEncode({
                  'c': 'core',
                  'p': {'id': frame['p']['id'], 'result': accept},
                }));
              } else if (frame['p']['method'] == 'panel.delays') {
                expect(frame['p']['arguments'], {
                  'profileId': '12',
                  'nodes': ['A', 'B'],
                  if (accept) ...{'details': true, 'timeout': 8000},
                });
                socket.add(jsonEncode({
                  'c': 'core',
                  'p': {
                    'id': frame['p']['id'],
                    'result': {'A': 11, 'B': accept ? -2 : null},
                  },
                }));
              } else if (frame['p']['method'] == 'panel.getAddedRules' ||
                  frame['p']['method'] == 'panel.getDnsOverrides') {
                expect(frame['p']['arguments'], '12');
                socket.add(
                  jsonEncode({
                    'c': 'core',
                    'p': {
                      'id': frame['p']['id'],
                      'result': {
                        'revision': 7,
                        if (frame['p']['method'] == 'panel.getDnsOverrides')
                          'dns': {'ipv6': true}
                        else
                          'rules': ['DOMAIN,example.org,MATCH'],
                      },
                    },
                  }),
                );
              } else {
                if (frame['p']['method'] == 'panel.setDnsOverrides') {
                  expect(accept, isTrue);
                  expect(frame['p']['arguments'], {
                    'profileId': '12',
                    'revision': 7,
                    'dns': {'ipv6': false},
                  });
                }
                if (frame['p']['method'] == 'panel.setAddedRules') {
                  expect(accept, isTrue);
                  expect(frame['p']['arguments'], {
                    'profileId': '12',
                    'revision': 7,
                    'rules': ['DOMAIN,example.org,REJECT'],
                  });
                }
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
      await hosts.first.client.updateSubscription(12);
      await expectLater(hosts.last.client.updateSubscription(12), throwsA(anything));
      for (final host in hosts) {
        final delays = await Future.wait([
          for (final name in ['A', 'B']) host.client.asyncTestDelay('', name),
        ]);
        expect(delays.map((d) => d?.value), [11, host.local ? -2 : -1]);
      }
      expect(hosts.first.local, isTrue);
      expect(local.savedLinks, [hosts.last.endpoint.link]);
      directory.select(hosts.first);
      expect(directory.active, hosts.first);
      expect(hosts.first.client.service!.tunEnabled, isTrue);
      expect(hosts.last.client.service!.tunAuthorization, 'denied');
      expect(hosts.last.client.service!.canRetryTun, isFalse);
      final traffic = hosts.first.client.traffic.first;
      final firstSession = hosts.first.client.sessionGuard();
      final secondSession = hosts.last.client.sessionGuard();
      final first = hosts.first.client.restoreSubscriptions();
      directory.select(hosts.last);
      expect(directory.active, hosts.last);
      await expectLater(
        hosts.last.client.restoreSubscriptions(),
        throwsA(anything),
      );
      expect(await first, 3);
      expect(firstSession(), isTrue);
      expect(hosts.first.client.service!.supportsProviders, isTrue);
      expect(hosts.last.client.service!.supportsProviders, isFalse);
      expect(hosts.first.client.service!.supportsAddedRules, isTrue);
      expect(hosts.last.client.service!.supportsAddedRules, isFalse);
      expect(hosts.first.client.service!.supportsDnsOverrides, isTrue);
      expect(hosts.last.client.service!.supportsDnsOverrides, isFalse);
      final dns = await hosts.first.client.dnsOverrides(12);
      expect(dns.dns, {'ipv6': true});
      await hosts.first.client.setDnsOverrides(12, dns.revision, {
        'ipv6': false,
      });
      final rules = await hosts.first.client.addedRules(12);
      expect(rules.rules, ['DOMAIN,example.org,MATCH']);
      await hosts.first.client.setAddedRules(12, rules.revision, [
        'DOMAIN,example.org,REJECT',
      ]);
      expect((await traffic.timeout(const Duration(seconds: 3))).total.down, 4);
      expect(hosts.first.online, isTrue);
      final addresses = hosts.map((d) => d.endpoint.name).toList();
      final batch = DeviceBatch(directory, [...addresses, 'offline']);
      final results = <String, String>{};
      final attempts = <String>[];
      Future<void> runBatch() => batch.run(
        (client) async {
          attempts.add(client == hosts.first.client ? 'first' : 'second');
          await client.restoreSubscriptions();
          return null;
        },
        pending: <String>{},
        report: (address, result) => results[address] = result,
        done: 'done',
        error: 'failed',
        skipped: 'skipped',
      );
      await runBatch();
      expect(results, {
        addresses.first: 'done',
        addresses.last: 'failed',
        'offline': 'skipped',
      });
      expect(batch.remaining, [addresses.last]);
      await runBatch();
      expect(attempts, ['first', 'second', 'second']);
      final pending = hosts.last.client.restoreSubscriptions();
      final rejected = expectLater(pending, throwsA(anything));
      directory.forget(hosts.last);
      await rejected;
      expect(hosts.last.client.pendingCount, 0);
      await runBatch();
      expect(batch.remaining, isEmpty);
      expect(results[addresses.last], 'skipped');
      expect(attempts, hasLength(3));
      expect(directory.all.single, hosts.first);
      await Future<void>.delayed(Duration.zero);
      expect(local.savedLinks, isEmpty);
      expect(secondSession(), isFalse);
      expect(hosts.last.client.service, isNull);
      expect(hosts.first.client.service!.version, '3.0.22');
      expect(firstSession(), isTrue);
      expect(directory.active, isNull);
    },
  );

  test('restored devices recover on resume without stealing focus', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final directory = DeviceDirectory(host: _Local(), embedded: true);
    addTearDown(directory.dispose);
    var offline = true;
    var calls = 0;
    server.listen((request) async {
      calls++;
      if (offline) {
        request.response.statusCode = HttpStatus.serviceUnavailable;
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      await for (final text in socket) {
        if (!(jsonDecode(text as String) as Json).containsKey('hello')) {
          continue;
        }
        socket.add(
          jsonEncode({
            'welcome': {
              'protocol': 2,
              'config': {
                'owner': true,
                'service': {'mode': 'rule', 'profiles': []},
              },
            },
          }),
        );
      }
    });
    Future<Device> restore(String host) => directory.add(
      Endpoint.parse('http://$host:${server.port}/#token=test')!,
      restored: true,
    );

    final first = await restore('127.0.0.1');
    expect(directory.active, isNull);
    offline = false;
    final recovered = Completer<void>();
    directory.addListener(() {
      if (first.online && !first.connecting && !recovered.isCompleted) {
        recovered.complete();
      }
    });
    directory.retryOffline();
    expect(first.connecting, isTrue);
    directory.retryOffline();
    await recovered.future.timeout(const Duration(seconds: 5));
    expect(directory.active, first);
    expect(first.owner, isTrue);
    final second = await restore('localhost');
    expect(second.online, isTrue);
    expect(directory.active, first);
    directory.select(second);
    await first.client.disconnect();
    await Future<void>.delayed(Duration.zero);
    expect(first.owner, isFalse);
    await first.open();
    expect(first.online, isTrue);
    expect(directory.active, second);
    expect(calls, 4);
  });

  test(
    'transient loss retries once, rejection stops and forgetting cancels pending retries',
    () async {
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
          if (calls == 3) {
            socket.add(jsonEncode({
              'welcome': {'protocol': 99, 'config': {}},
            }));
          } else if (calls == 2) {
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
      final directory = DeviceDirectory(host: _Local(), embedded: true);
      addTearDown(directory.dispose);
      final first = await directory.add(endpoint);
      final rejected = Completer<void>();
      first.addListener(() {
        if (first.rejected && !rejected.isCompleted) rejected.complete();
      });
      await rejected.future.timeout(const Duration(seconds: 6));
      directory.retryOffline();
      expect(first.connecting, isFalse);
      expect(first.incompatible, isFalse);
      await first.open();
      expect(first.incompatible, isTrue);
      expect(first.rejected, isFalse);
      directory.retryOffline();
      expect(first.connecting, isFalse);
      final second = Device(endpoint);
      await second.open();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(second.online, isFalse);
      second.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(calls, 4);
    },
  );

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
