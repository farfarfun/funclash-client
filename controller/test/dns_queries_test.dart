import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/views/dns_queries.dart';

DnsQuery query(String domain) => DnsQuery(
  domain: domain,
  type: 'AAAA',
  time: DateTime.fromMillisecondsSinceEpoch(0),
);

void main() {
  test('pausing freezes rows and resuming keeps genuine duplicate queries', () {
    final controller = DnsQueryListController();
    addTearDown(controller.dispose);
    final initial = [query('a.test'), query('a.test')];
    controller.setDnsQueries(initial);
    controller.pause();
    for (var i = 0; i < 5; i++) {
      controller.setDnsQueries([query('a.test'), query('a.test')]);
    }
    expect(controller.visible, initial);
    final latest = [query('b.test'), query('b.test'), query('a.test')];
    controller.setDnsQueries(latest);
    expect(controller.visible, initial);
    controller.resume();
    expect(controller.visible, latest);
    expect(controller.value.autoScrollToEnd, isTrue);
  });

  test('a new search discards both frozen and pending rows', () {
    final controller = DnsQueryListController();
    addTearDown(controller.dispose);
    controller.setDnsQueries([query('old.test')]);
    controller.pause();
    controller.setDnsQueries([query('newer.test')]);
    controller.resetSnapshot('next');
    controller.resume();
    expect(controller.value.query, 'next');
    expect(controller.visible, isEmpty);
    expect(controller.value.dnsQueries, isEmpty);
  });
}
