import 'package:funclash/common/constant.dart';
import 'package:funclash/common/service_probe.dart';
import 'package:funclash/core/controller.dart';
import 'package:funclash/core/interface.dart';
import 'package:funclash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCore extends Mock implements CoreHandlerInterface {}

void main() {
  setUpAll(() {
    registerFallbackValue(const ServiceCheckParams(timeout: 0));
    registerFallbackValue(const OutboundIpParams(timeout: 0));
  });

  late _MockCore core;
  late CoreController controller;

  setUp(() {
    core = _MockCore();
    controller = CoreController.scoped(core);
  });

  group('ServiceProbeStatus', () {
    test('maps every status the Core can report', () {
      for (final status in ServiceProbeStatus.values) {
        expect(ServiceProbeStatus.byId(status.id), status);
      }
    });

    test('an unknown status reads as a failure rather than throwing', () {
      expect(ServiceProbeStatus.byId('brand-new'), ServiceProbeStatus.failed);
    });
  });

  group('ServiceTarget', () {
    test('ids are unique', () {
      final ids = ServiceTarget.values.map((target) => target.id).toSet();
      expect(ids, hasLength(ServiceTarget.values.length));
    });

    test('resolves an id back to its target', () {
      expect(ServiceTarget.byId('disney-plus'), ServiceTarget.disneyPlus);
      expect(ServiceTarget.byId('nope'), isNull);
    });
  });

  group('orderServiceTargets', () {
    test('an empty order keeps the declared one', () {
      expect(orderServiceTargets(const []), ServiceTarget.values);
    });

    test('drops unknown and repeated ids and appends the missing', () {
      final ordered = orderServiceTargets(const [
        'netflix',
        'retired',
        'google',
        'netflix',
      ]);

      expect(ordered.take(2), [ServiceTarget.netflix, ServiceTarget.google]);
      expect(ordered.skip(2), [
        for (final target in ServiceTarget.values)
          if (target != ServiceTarget.netflix && target != ServiceTarget.google)
            target,
      ]);
    });
  });

  group('ServiceCheck.of', () {
    test('carries the region, node and check time across', () {
      final check = ServiceCheck.of(
        const ServiceCheckItem(
          name: 'netflix',
          status: 'originals-only',
          region: 'JP',
          delay: 87,
          chains: ['JP-02', 'auto'],
          checkedAt: 1700000000000,
          coreEpoch: 7,
          picksVersion: 42,
        ),
      );

      expect(check.status, ServiceProbeStatus.originalsOnly);
      expect(check.region, 'JP');
      expect(check.delay, 87);
      expect(check.node, 'JP-02');
      expect(check.chains, ['JP-02', 'auto']);
      expect(check.coreEpoch, 7);
      expect(check.picksVersion, 42);
      expect(
        check.checkedAt,
        DateTime.fromMillisecondsSinceEpoch(1700000000000),
      );
    });

    test('drops the placeholders the Core sends for absent values', () {
      final check = ServiceCheck.of(
        const ServiceCheckItem(name: 'google', status: 'failed'),
      );

      expect(check.status, ServiceProbeStatus.failed);
      expect(check.delay, isNull);
      expect(check.region, isNull);
      expect(check.node, isNull);
      expect(check.checkedAt, isNull);
    });
  });

  group('checkServices', () {
    test(
      'asks the Core for the named targets and keys the answers back',
      () async {
        late ServiceCheckParams sent;
        when(() => core.serviceCheck(any())).thenAnswer((invocation) async {
          sent = invocation.positionalArguments.single as ServiceCheckParams;
          return const [
            ServiceCheckItem(name: 'claude', status: 'available', delay: 40),
            ServiceCheckItem(name: 'gemini', status: 'unsupported-region'),
          ];
        });

        final checks = await checkServices(
          controller,
          proxyName: 'HK-01',
          targets: const [ServiceTarget.claude, ServiceTarget.gemini],
        );

        expect(sent.proxyName, 'HK-01');
        expect(sent.names, ['claude', 'gemini']);
        expect(sent.timeout, probeTimeoutDuration.inMilliseconds);
        expect(
          checks[ServiceTarget.claude]?.status,
          ServiceProbeStatus.available,
        );
        expect(
          checks[ServiceTarget.gemini]?.status,
          ServiceProbeStatus.unsupportedRegion,
        );
      },
    );

    test('an empty target list asks for every service', () async {
      late ServiceCheckParams sent;
      when(() => core.serviceCheck(any())).thenAnswer((invocation) async {
        sent = invocation.positionalArguments.single as ServiceCheckParams;
        return const [];
      });

      await checkServices(controller);

      expect(sent.names, isEmpty);
      expect(sent.proxyName, isEmpty);
    });

    test('skips a name this build does not know', () async {
      when(() => core.serviceCheck(any())).thenAnswer(
        (_) async => const [
          ServiceCheckItem(name: 'someday-tv', status: 'available'),
          ServiceCheckItem(name: 'spotify', status: 'available'),
        ],
      );

      final checks = await checkServices(controller);

      expect(checks.keys, [ServiceTarget.spotify]);
    });
  });

  test('uses the built-in outbound sources and returns only structured data', () async {
    const info = IpInfo(ip: '1.1.1.1', countryCode: 'AU');
    when(() => core.outboundIp(any())).thenAnswer(
      (_) async => const OutboundIpResult(info: info),
    );
    final answer = await lookupOutboundIp(controller, 'HK-01');
    final sent = verify(() => core.outboundIp(captureAny())).captured.single as OutboundIpParams;
    expect(sent.builtin, isTrue);
    expect(sent.urls, isEmpty);
    expect(sent.proxyName, 'HK-01');
    expect(sent.timeout, outboundIpTimeoutDuration.inMilliseconds);
    expect(answer?.info, info);
    expect(answer?.body, isEmpty);
  });
}
