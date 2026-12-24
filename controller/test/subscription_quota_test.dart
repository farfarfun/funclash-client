import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/models/profile.dart';
import 'package:funclash_controller/common/subscription_quota.dart';

void main() {
  test('provider estimates survive the panel codec and expire on time', () {
    const sample = {
      'at': 4600, 'baseAt': 1000, 'baseUsed': 100,
      'estimate': 33400, 'until': 33400,
    };
    final info = SubscriptionInfo.fromJson({'sample': sample});
    expect(info.toJson()['sample'], sample);
    expect(const SubscriptionInfo().toJson(), isNot(contains('sample')));
    QuotaEstimate? read(int at) =>
        quotaEstimate(info.sample, 200, subscriptionExpiry(at)!);
    expect(read(4599), isNull);
    expect(read(4600)?.delta, 100);
    expect(read(33400), isNull);
  });

  test('expiration respects the platform date limit', () {
    expect(subscriptionExpiry(8640000000000), isNotNull);
    expect(subscriptionExpiry(8640000000001), isNull);
  });
}
