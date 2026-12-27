import 'dart:convert';
import 'dart:io';

import 'package:funclash/core/event.dart';
import 'package:funclash/core/desktop/model.dart';
import 'package:funclash/core/interface.dart';
import 'package:funclash/core/method.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingCoreHandler extends CoreHandlerInterface {
  final Map<CoreMethod, Object?> calls = {};
  final Map<CoreMethod, Object?> responses = {};

  @override
  Future<CoreLifecycleResult> start() async => const CoreLifecycleResult(
    revision: 1,
    outcome: CoreLifecycleOutcome.applied,
  );

  @override
  Future<CoreLifecycleResult> restart() => start();

  @override
  Future<CoreLifecycleResult> stop() => start();

  @override
  Future<CoreLifecycleResult> close() => start();

  @override
  Future<T?> invokeMethod<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
  }) async {
    calls[method] = arguments;
    if (responses.containsKey(method)) return responses[method] as T?;
    final result = switch (method) {
      CoreMethod.initClash => true as T,
      CoreMethod.getTrafficSnapshot => {
        'rate': {'up': 12, 'down': 34},
        'total': {'up': 123, 'down': 345},
      },
      CoreMethod.getTraffic ||
      CoreMethod.getTotalTraffic => {'up': 12, 'down': 34},
      CoreMethod.asyncTestDelay when arguments is Map && arguments['nodes'] != null =>
        {'A': 22, 'B': -2},
      CoreMethod.asyncTestDelay => {
        'name': 'DIRECT',
        'url': 'https://example.com',
        'value': 42,
      },
      CoreMethod.networkReview => {
        'direct': {'status-code': 204, 'delay': 17},
        'routed': {'error': 'timeout'},
      },
      CoreMethod.outboundIp => {
        'info': {'ip': '1.1.1.1', 'countryCode': 'AU'},
        'chains': ['DIRECT'],
        'core-epoch': 21,
        'picks-version': 12,
      },
      CoreMethod.probe => {
        'status-code': 204,
        'delay': 17,
        'body': '',
        'url': 'https://example.com/',
        'chains': ['DIRECT'],
        'rule': 'Match',
        'rule-payload': '',
      },
      CoreMethod.getConnections => {
        'connections': [
          {
            'id': 'connection-1',
            'uploadSpeed': 30,
            'downloadSpeed': 70,
            'metadata': {'network': 'tcp'},
            'upload': 0,
            'download': 0,
            'start': '2024-01-01',
            'chains': ['DIRECT'],
            'rule': 'DIRECT',
            'rulePayload': '',
          },
        ],
      },
      CoreMethod.getExternalProviders => [
        {
          'name': 'provider-1',
          'type': 'Proxy',
          'count': 1,
          'vehicle-type': 'HTTP',
          'update-at': '2024-01-01T00:00:00.000Z',
        },
      ],
      CoreMethod.getExternalProvider => {
        'name': 'provider-1',
        'type': 'Proxy',
        'count': 1,
        'vehicle-type': 'HTTP',
        'update-at': '2024-01-01T00:00:00.000Z',
      },
      CoreMethod.getConfig => {
        'mode': 'rule',
        'rule': ['MATCH,DIRECT'],
      },
      CoreMethod.getMemoryStats => {
        'rss': 2048,
        'heapInuse': 1024,
        'heapIdle': 256,
        'stackInuse': 64,
        'runtimeOther': 32,
      },
      CoreMethod.changeProxy => {'message': '', 'changed': true},
      CoreMethod.compileRuleSet => {'behavior': 'ipcidr', 'format': 'text'},
      CoreMethod.getConnectionCount => 3,
      CoreMethod.validateFilters => ['', 'missing closing )'],
      CoreMethod.watchRoute => {
        'core-epoch': 1,
        'picks-version': 0,
        'picks': <String, String>{},
      },
      _ => '',
    };
    return result as T;
  }
}

class _FailingConfigCoreHandler extends _RecordingCoreHandler {
  @override
  Future<T?> invokeMethod<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
  }) async {
    if (method == CoreMethod.getConfig) {
      throw const CoreMethodException(
        code: 'core_error',
        message: 'config not found',
        details: {'path': '/missing.yaml'},
      );
    }
    return super.invokeMethod(
      method: method,
      arguments: arguments,
      timeout: timeout,
    );
  }
}

class _EmptyConfigCoreHandler extends _RecordingCoreHandler {
  @override
  Future<T?> invokeMethod<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
  }) async {
    if (method == CoreMethod.getConfig) {
      return null;
    }
    return super.invokeMethod(
      method: method,
      arguments: arguments,
      timeout: timeout,
    );
  }
}

void main() {
  test('method call keeps structured arguments', () async {
    final fixture =
        json.decode(
              await File('test/fixtures/core_protocol.json').readAsString(),
            )
            as Map<String, dynamic>;
    final call = CoreMethodCall.fromJson(
      Map<String, Object?>.from(fixture['methodCall'] as Map),
    );

    expect(call.method, CoreMethod.updateConfig);
    expect(call.arguments, isA<Map<String, dynamic>>());
    expect((call.arguments as Map)['mixed-port'], 7890);
    expect(call.toJson(), containsPair('arguments', call.arguments));
    expect(call.toJson(), isNot(contains('data')));
  });

  test('core interface sends structured request parameters', () async {
    final handler = _RecordingCoreHandler();

    await handler.init(const InitParams(homeDir: '/tmp/funclash', version: 35));
    await handler.setupConfig(
      const SetupParams(selectedMap: {'GLOBAL': 'DIRECT'}, testUrl: 'test'),
    );
    final switched = await handler.changeProxy(
      const ChangeProxyParams(groupName: 'GLOBAL', proxyName: 'DIRECT'),
    );
    expect(switched, const ChangeProxyResult(changed: true));
    final route = await handler.watchRoute(true);
    expect(route, const RouteSnapshot(coreEpoch: 1));
    expect(handler.calls[CoreMethod.watchRoute], isTrue);
    await handler.sideLoadExternalProvider(providerName: 'provider', data: 'x');
    await handler.asyncTestDelay('https://example.com', 'DIRECT');
    await handler.probe(
      const ProbeParams(
        url: 'https://example.com',
        proxyName: 'DIRECT',
        timeout: 1000,
        maxBody: 64,
      ),
    );
    await handler.clearEffect(42);

    for (final method in [
      CoreMethod.initClash,
      CoreMethod.setupConfig,
      CoreMethod.changeProxy,
      CoreMethod.sideLoadExternalProvider,
      CoreMethod.asyncTestDelay,
      CoreMethod.probe,
    ]) {
      expect(handler.calls[method], isA<Map>());
    }
    expect(handler.calls[CoreMethod.probe], {
      'url': 'https://example.com',
      'proxy-name': 'DIRECT',
      'headers': <String, String>{},
      'timeout': 1000,
      'max-body': 64,
    });
    expect(handler.calls[CoreMethod.clearEffect], 42);
  });

  test('passes switch preferences and decodes structured route checks', () async {
    final handler = _RecordingCoreHandler();
    await handler.changeProxy(
      const ChangeProxyParams(groupName: 'G', proxyName: 'n'),
    );
    expect(handler.calls[CoreMethod.changeProxy], {
      'group-name': 'G',
      'proxy-name': 'n',
    });
    await handler.changeProxy(
      const ChangeProxyParams(groupName: 'G', proxyName: 'n', closeConnections: false),
    );
    expect(handler.calls[CoreMethod.changeProxy], {
      'group-name': 'G',
      'proxy-name': 'n',
      'close-connections': false,
    });
    final review = await handler.networkReview();
    expect(review['direct']?.statusCode, 204);
    expect(review['routed']?.error, 'timeout');
    final address = await handler.outboundIp(
      const OutboundIpParams(builtin: true, timeout: 6000),
    );
    expect(address?.info?.countryCode, 'AU');
    expect(address?.coreEpoch, 21);
    expect(address?.picksVersion, 12);
    expect(address?.chains, ['DIRECT']);
  });

  test('validateFilters sends the filters and reads one error each', () async {
    final handler = _RecordingCoreHandler();

    final errors = await handler.validateFilters(['hk`jp', '(hk']);

    expect(handler.calls[CoreMethod.validateFilters], ['hk`jp', '(hk']);
    expect(errors, ['', 'missing closing )']);
  });

  test('dumpRuleSet sends the rule set path', () async {
    final handler = _RecordingCoreHandler();

    await handler.dumpRuleSet('/rules.mrs');

    expect(handler.calls[CoreMethod.dumpRuleSet], '/rules.mrs');
  });

  test('decryptConfig sends the path and the age key', () async {
    final handler = _RecordingCoreHandler();

    await handler.decryptConfig('/profile.yaml', 'AGE-SECRET-KEY-1A');

    expect(handler.calls[CoreMethod.decryptConfig], {
      'path': '/profile.yaml',
      'age-secret-key': 'AGE-SECRET-KEY-1A',
    });
  });

  test(
    'compileRuleSet names a cached file and reads what the Core found',
    () async {
      final handler = _RecordingCoreHandler();

      final info = await handler.compileRuleSet(
        'abc',
        url: 'https://example.com/r.list',
      );

      expect(handler.calls[CoreMethod.compileRuleSet], {
        'name': 'abc',
        'url': 'https://example.com/r.list',
      });
      expect(info, (
        behavior: RuleProviderBehavior.ipcidr,
        format: RuleProviderFormat.text,
      ));
    },
  );

  test('event contract accepts batches and legacy single events', () async {
    final fixture =
        json.decode(
              await File('test/fixtures/core_protocol.json').readAsString(),
            )
            as Map<String, dynamic>;
    final call = CoreMethodCall.fromJson(
      Map<String, Object?>.from(fixture['eventCall'] as Map),
    );

    final events = coreEventsFromData(call.arguments);
    expect(events, hasLength(2));
    expect(events.first.type, CoreEventType.loaded);
    expect(events.last.type, CoreEventType.delay);

    final legacy = coreEventsFromData({'type': 'loaded', 'data': 'provider-b'});
    expect(legacy.single.data, 'provider-b');
  });

  test('event contract decodes the dns query the Core sends', () {
    final events = coreEventsFromData([
      {
        'type': 'dns',
        'data': {
          'domain': 'www.example.com',
          'type': 'A',
          'initiator': 'app',
          'answers': ['93.184.216.34'],
          'rcode': 'NOERROR',
          'delay': 0,
          'time': '2026-09-18T12:30:01.123456789+08:00',
        },
      },
      {
        'type': 'dns',
        'data': {
          'domain': 'missing.test',
          'type': 'AAAA',
          'initiator': 'unknown-initiator',
          'upstream': 'tls://1.1.1.1:853',
          'cached': true,
          'answers': <String>[],
          'error': 'i/o timeout',
          'delay': 5000,
          'time': '2026-09-18T04:30:02Z',
        },
      },
    ]);

    expect(events.map((event) => event.type), [
      CoreEventType.dns,
      CoreEventType.dns,
    ]);
    final queries = [
      for (final event in events)
        DnsQuery.fromJson(Map<String, Object?>.from(event.data as Map)),
    ];
    expect(queries.first.initiator, DnsQueryInitiator.app);
    expect(queries.first.upstream, isEmpty);
    expect(queries.first.cached, isFalse);
    expect(queries.first.answers, ['93.184.216.34']);
    expect(
      queries.first.time.toUtc(),
      DateTime.utc(2026, 9, 18, 4, 30, 1, 123, 456),
    );
    expect(queries.first.isFailed, isFalse);
    expect(queries.last.initiator, isNull);
    expect(queries.last.upstream, 'tls://1.1.1.1:853');
    expect(queries.last.cached, isTrue);
    expect(queries.last.rcode, isEmpty);
    expect(queries.last.isFailed, isTrue);
  });

  test('event contract skips malformed entries without dropping the batch', () {
    final events = coreEventsFromData([
      {'type': 'loaded', 'data': 'provider-a'},
      {'type': 'invalid-event', 'data': null},
      {'type': 'loaded', 'data': 'provider-b'},
    ]);

    expect(events.map((event) => event.data), ['provider-a', 'provider-b']);
  });

  test('core interface converts structured method results', () async {
    final handler = _RecordingCoreHandler();

    final sample = await handler.getTrafficSnapshot(true);
    expect(sample.rate, const Traffic(up: 12, down: 34));
    expect(sample.total, const Traffic(up: 123, down: 345));
    expect(handler.calls[CoreMethod.getTrafficSnapshot], true);
    expect(await handler.getTraffic(false), const Traffic(up: 12, down: 34));
    expect(
      await handler.getTotalTraffic(false),
      const Traffic(up: 12, down: 34),
    );
    expect(
      await handler.asyncTestDelay('https://example.com', 'DIRECT'),
      const Delay(name: 'DIRECT', url: 'https://example.com', value: 42),
    );
    final pair = await Future.wait([
      for (final node in ['A', 'B']) handler.asyncTestDelay('https://example.com', node),
    ]);
    expect(pair.map((d) => d?.value), [22, -2]);
    expect((handler.calls[CoreMethod.asyncTestDelay] as Map)['nodes'], ['A', 'B']);
    expect(
      await handler.probe(
        const ProbeParams(url: 'https://example.com', timeout: 1000),
      ),
      const ProbeResult(
        statusCode: 204,
        delay: 17,
        url: 'https://example.com/',
        chains: ['DIRECT'],
        rule: 'Match',
      ),
    );
    final connection = (await handler.getConnections()).single;
    expect(handler.calls[CoreMethod.getConnections], {'ranked': true});
    expect(connection.id, 'connection-1');
    expect(connection.uploadSpeed, 30);
    expect(connection.downloadSpeed, 70);
    expect(await handler.getConnectionCount(), 3);
    expect((await handler.getExternalProviders()).single.name, 'provider-1');
    expect(
      (await handler.getExternalProvider('provider-1'))?.name,
      'provider-1',
    );
    expect(await handler.getConfig('/config.yaml'), {
      'mode': 'rule',
      'rule': ['MATCH,DIRECT'],
    });
    final memory = await handler.getMemoryStats();
    expect(memory?.rss, 2048);
    expect(memory?.runtimeTotal, 1024 + 256 + 64 + 32);
  });

  test('getConnections distinguishes missing and empty lists', () async {
    final handler = _RecordingCoreHandler();
    for (final reply in <Map<String, dynamic>?>[
      null,
      {},
      {'connections': null},
    ]) {
      handler.responses[CoreMethod.getConnections] = reply;
      await expectLater(
        handler.getConnections(),
        throwsA(
          isA<CoreMethodException>().having(
            (error) => error.code,
            'code',
            'no_response',
          ),
        ),
      );
    }
    handler.responses[CoreMethod.getConnections] = {'connections': []};
    expect(await handler.getConnections(), isEmpty);
  });

  test('getConfig preserves structured core errors', () async {
    final handler = _FailingConfigCoreHandler();

    await expectLater(
      handler.getConfig('/missing.yaml'),
      throwsA(
        isA<CoreMethodException>()
            .having((error) => error.code, 'code', 'core_error')
            .having((error) => error.details, 'details', {
              'path': '/missing.yaml',
            }),
      ),
    );
  });

  test('getConfig rejects empty transport results', () async {
    final handler = _EmptyConfigCoreHandler();

    await expectLater(
      handler.getConfig('/config.yaml'),
      throwsA(
        isA<CoreMethodException>().having(
          (error) => error.code,
          'code',
          'empty_result',
        ),
      ),
    );
  });

  test('method response separates result and structured errors', () async {
    final fixture =
        json.decode(
              await File('test/fixtures/core_protocol.json').readAsString(),
            )
            as Map<String, dynamic>;
    final success = CoreMethodResponse.fromJson(
      Map<String, Object?>.from(fixture['successResponse'] as Map),
    );
    final structured = CoreMethodResponse.fromJson(
      Map<String, Object?>.from(fixture['structuredResponse'] as Map),
    );
    final failure = CoreMethodResponse.fromJson(
      Map<String, Object?>.from(fixture['errorResponse'] as Map),
    );

    expect(success.unwrap<String>(), '');
    expect(success.toJson(), containsPair('result', ''));
    expect(structured.result, isA<Map>());
    expect(structured.result, isNot(isA<String>()));
    expect(structured.unwrap<Map<String, dynamic>>()?['up'], 12);
    expect(
      () => failure.unwrap<Object?>(),
      throwsA(
        isA<CoreMethodException>()
            .having((error) => error.code, 'code', 'core_error')
            .having((error) => error.message, 'message', 'config not found'),
      ),
    );
    expect(failure.toJson(), contains('error'));
    expect(failure.toJson(), isNot(contains('code')));
  });
}
