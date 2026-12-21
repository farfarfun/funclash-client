import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/subscription_quota.dart';

void main() {
  test('matches host quota parsing and portable limits', () {
    expect(
      parseSubscriptionQuota(
        'Upload =1.5;download=2.4e3; total=3; TOTAL=1.073741824E10;expire=200;other=1',
      ),
      {'upload': 1, 'download': 2400, 'total': 10737418240, 'expire': 200},
    );
    expect(
      parseSubscriptionQuota(
        'bad;upload=Infinity;total=9007199254740991;expire=8640000000000',
      ),
      {'total': 9007199254740991, 'expire': 8640000000000},
    );
    expect(subscriptionExpiry(8640000000000), isNotNull);
    expect(subscriptionExpiry(8640000000001), isNull);
  });
}
