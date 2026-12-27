import 'dart:async';
import 'dart:ui';

import 'package:funclash/enum/enum.dart';
import 'package:funclash/l10n/l10n.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash_controller/common/activity.dart';
import 'package:test/test.dart';

void main() {
  test('late searches cannot overwrite new results or disposed lists', () async {
    final first = Completer<List<String>>();
    final last = Completer<List<String>>();
    final controller = ActivityListController<int, String>(
      0,
      (id) => switch (id) {
        1 => first.future,
        2 => ['second'],
        _ => last.future,
      },
    );
    controller.changeFilter(1);
    controller.changeFilter(2);
    first.complete(['first']);
    await Future<void>.delayed(Duration.zero);
    expect(controller.visible, ['second']);
    controller.changeFilter(3);
    controller.dispose();
    last.complete(['third']);
    await Future<void>.delayed(Duration.zero);
    expect(controller.visible, isEmpty);
  });

  test('a failed filter can be retried without retyping the query', () async {
    var attempts = 0;
    final controller = ActivityListController<int, String>(0, (id) async {
      if (++attempts == 1) throw StateError('unavailable');
      return ['match'];
    });
    addTearDown(controller.dispose);
    controller.changeFilter(1);
    expect(controller.filtering, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(controller.filterFailed, isTrue);
    controller.retryFilter();
    await Future<void>.delayed(Duration.zero);
    expect(controller.filterFailed, isFalse);
    expect(controller.filtering, isFalse);
    expect(controller.visible, ['match']);
  });

  group('DnsQueriesState.filtered', () {
    setUpAll(() => AppLocalizations.load(const Locale('en')));

    DnsQuery dnsQuery(
      String domain, {
      String type = 'A',
      DnsQueryInitiator? initiator,
      bool cached = false,
      List<String> answers = const [],
      String rcode = 'NOERROR',
    }) => DnsQuery(
      domain: domain,
      type: type,
      initiator: initiator,
      cached: cached,
      answers: answers,
      rcode: rcode,
      time: DateTime.utc(2026),
    );

    final state = DnsQueriesState(
      dnsQueries: [
        dnsQuery('a.test', initiator: DnsQueryInitiator.app),
        dnsQuery('b.test', type: 'AAAA', answers: ['2001:DB8::1']),
        dnsQuery('c.test', rcode: 'NXDOMAIN'),
        dnsQuery('d.test', initiator: DnsQueryInitiator.direct, cached: true),
      ],
    );

    Future<List<String>> domains(DnsQueriesState state) async =>
        (await state.filtered).map((dnsQuery) => dnsQuery.domain).toList();

    test('keywords match the chips a query shows', () async {
      expect(await domains(state.copyWith(keywords: ['App'])), ['a.test']);
      expect(await domains(state.copyWith(keywords: ['AAAA'])), ['b.test']);
      expect(await domains(state.copyWith(keywords: ['NXDOMAIN'])), ['c.test']);
      expect(await domains(state.copyWith(keywords: ['NOERROR'])), isEmpty);
      expect(await domains(state.copyWith(keywords: ['Direct'])), ['d.test']);
      expect(await domains(state.copyWith(keywords: ['Cache'])), ['d.test']);
    });

    test('the initiator and a cache hit are chips', () {
      expect(state.dnsQueries[3].tags, ['A', 'Direct', 'Cache']);
    });

    test('an unknown initiator and a clean rcode are not chips', () {
      expect(state.dnsQueries[1].tags, ['AAAA']);
    });

    test('query matches the domain or an answer, case-insensitively', () async {
      expect(await domains(state.copyWith(query: 'C.TEST')), ['c.test']);
      expect(await domains(state.copyWith(query: '2001:db8')), ['b.test']);
    });

    test('query matches the upstream, the error and the chips', () async {
      final state = DnsQueriesState(
        dnsQueries: [
          DnsQuery(
            domain: 'a.test',
            type: 'A',
            upstream: 'https://dns.example/dns-query',
            time: DateTime.utc(2026),
          ),
          DnsQuery(
            domain: 'b.test',
            type: 'AAAA',
            error: 'i/o timeout',
            time: DateTime.utc(2026),
          ),
        ],
      );
      expect(await domains(state.copyWith(query: 'dns.example')), ['a.test']);
      expect(await domains(state.copyWith(query: 'timeout')), ['b.test']);
      expect(await domains(state.copyWith(query: 'aaaa')), ['b.test']);
    });

    test('every query term has to match', () async {
      expect(await domains(state.copyWith(query: 'test app')), ['a.test']);
      expect(await domains(state.copyWith(query: 'a.test aaaa')), isEmpty);
    });

    test('is searching once a query or a keyword is set', () {
      expect(state.isSearching, isFalse);
      expect(state.copyWith(query: '  ').isSearching, isFalse);
      expect(state.copyWith(query: 'a').isSearching, isTrue);
      expect(state.copyWith(keywords: ['A']).isSearching, isTrue);
    });
  });

  group('LogsState.filtered', () {
    Log log(LogLevel level, String payload) =>
        Log(logLevel: level, payload: payload, dateTime: '2024-01-01');

    test('returns all logs when no keywords and empty query', () async {
      final state = LogsState(
        logs: [
          log(LogLevel.info, 'test message'),
          log(LogLevel.error, 'error occurred'),
        ],
      );
      expect((await state.filtered).length, 2);
    });

    test('multiple levels combine with the text filter', () async {
      final state = LogsState(
        logs: [
          log(LogLevel.info, 'dial'), log(LogLevel.warning, 'dial'),
          log(LogLevel.error, 'dial'), log(LogLevel.error, 'other'),
        ],
        keywords: ['warning', 'error'],
        query: 'dial',
      );
      expect((await state.filtered).map((item) => item.logLevel), [LogLevel.warning, LogLevel.error]);
    });

    test('filters by keyword matching log level', () async {
      final state = LogsState(
        logs: [
          log(LogLevel.info, 'info msg'),
          log(LogLevel.error, 'error msg'),
        ],
        keywords: ['error'],
      );
      expect((await state.filtered).length, 1);
      expect((await state.filtered)[0].logLevel, LogLevel.error);
    });

    test('filters by query matching payload', () async {
      final state = LogsState(
        logs: [
          log(LogLevel.info, 'connection established'),
          log(LogLevel.info, 'timeout error'),
        ],
        query: 'timeout',
      );
      expect((await state.filtered).length, 1);
      expect((await state.filtered)[0].payload, 'timeout error');
    });

    test('query is case insensitive', () async {
      final state = LogsState(
        logs: [log(LogLevel.info, 'Connection Established')],
        query: 'connection',
      );
      expect((await state.filtered).length, 1);
    });

    test('query also matches log level name', () async {
      final state = LogsState(
        logs: [log(LogLevel.info, 'test'), log(LogLevel.error, 'test')],
        query: 'error',
      );
      expect((await state.filtered).length, 1);
      expect((await state.filtered)[0].logLevel, LogLevel.error);
    });

    test('empty result when no match', () async {
      final state = LogsState(
        logs: [log(LogLevel.info, 'hello')],
        query: 'nonexistent',
      );
      expect((await state.filtered), isEmpty);
    });

    test('query terms match in any order and across fields', () async {
      final state = LogsState(
        logs: [
          log(LogLevel.error, 'dial tcp timeout'),
          log(LogLevel.info, 'dial tcp ok'),
        ],
        query: 'TIMEOUT dial',
      );
      expect((await state.filtered).single.payload, 'dial tcp timeout');
      expect(
        (await state.copyWith(query: 'error dial').filtered).single.payload,
        'dial tcp timeout',
      );
    });
  });

  group('TrackerInfosState.filtered', () {
    Metadata meta({
      String network = 'tcp',
      String host = 'example.com',
      String destinationIP = '1.2.3.4',
      String process = 'chrome',
    }) => Metadata(
      network: network,
      host: host,
      destinationIP: destinationIP,
      process: process,
    );

    TrackerInfo tracker(
      String id, {
      List<String> chains = const ['proxy-a'],
      Metadata? metadata,
      String rule = 'MATCH',
      String rulePayload = '',
    }) => TrackerInfo(
      id: id,
      start: DateTime(2024),
      metadata: metadata ?? meta(),
      chains: chains,
      rule: rule,
      rulePayload: rulePayload,
    );

    test('returns all when no keywords and empty query', () async {
      final state = TrackerInfosState(trackerInfos: [tracker('1')]);
      expect((await state.filtered).length, 1);
    });

    test('filters by keyword matching chain name', () async {
      final state = TrackerInfosState(
        trackerInfos: [
          tracker('1', chains: ['proxy-a', 'proxy-b']),
          tracker('2', chains: ['proxy-c']),
        ],
        keywords: ['proxy-a'],
      );
      expect((await state.filtered).length, 1);
      expect((await state.filtered)[0].id, '1');
    });

    test('filters by keyword matching process', () async {
      final state = TrackerInfosState(
        trackerInfos: [
          tracker('1', metadata: meta(process: 'chrome')),
          tracker('2', metadata: meta(process: 'firefox')),
        ],
        keywords: ['firefox'],
      );
      expect((await state.filtered).length, 1);
      expect((await state.filtered)[0].id, '2');
    });

    test('query matches host', () async {
      final state = TrackerInfosState(
        trackerInfos: [
          tracker('1', metadata: meta(host: 'google.com')),
          tracker('2', metadata: meta(host: 'github.com')),
        ],
        query: 'github',
      );
      expect((await state.filtered).length, 1);
      expect((await state.filtered)[0].id, '2');
    });

    test('query matches network', () async {
      final state = TrackerInfosState(
        trackerInfos: [
          tracker('1', metadata: meta(network: 'tcp')),
          tracker('2', metadata: meta(network: 'udp')),
        ],
        query: 'udp',
      );
      expect((await state.filtered).length, 1);
      expect((await state.filtered)[0].id, '2');
    });

    test('query matches destinationIP', () async {
      final state = TrackerInfosState(
        trackerInfos: [
          tracker('1', metadata: meta(destinationIP: '10.0.0.1')),
          tracker('2', metadata: meta(destinationIP: '192.168.1.1')),
        ],
        query: '192.168',
      );
      expect((await state.filtered).length, 1);
      expect((await state.filtered)[0].id, '2');
    });

    test('query matches chains text', () async {
      final state = TrackerInfosState(
        trackerInfos: [
          tracker('1', chains: ['proxy-a']),
          tracker('2', chains: ['proxy-b']),
        ],
        query: 'proxy-b',
      );
      expect((await state.filtered).length, 1);
      expect((await state.filtered)[0].id, '2');
    });

    test('query matches the rule and its payload', () async {
      final state = TrackerInfosState(
        trackerInfos: [
          tracker('1'),
          tracker('2', rule: 'DomainSuffix', rulePayload: 'googleapis.com'),
        ],
      );
      expect((await state.copyWith(query: 'domainsuffix').filtered).single.id, '2');
      expect((await state.copyWith(query: 'googleapis').filtered).single.id, '2');
    });

    test('query matches the source address and the process path', () async {
      final state = TrackerInfosState(
        trackerInfos: [
          tracker('1'),
          tracker(
            '2',
            metadata: const Metadata(
              sourceIP: '198.18.0.1',
              sourcePort: '53211',
              processPath: '/usr/bin/curl',
            ),
          ),
        ],
      );
      expect((await state.copyWith(query: '198.18.0.1').filtered).single.id, '2');
      expect((await state.copyWith(query: '53211').filtered).single.id, '2');
      expect((await state.copyWith(query: '/usr/bin').filtered).single.id, '2');
    });

    test('every query term has to match', () async {
      final state = TrackerInfosState(
        trackerInfos: [
          tracker('1', metadata: meta(host: 'github.com')),
          tracker(
            '2',
            chains: ['proxy-b'],
            metadata: meta(host: 'github.com'),
          ),
        ],
        query: 'GitHub proxy-b',
      );
      expect((await state.filtered).single.id, '2');
    });
  });
}
