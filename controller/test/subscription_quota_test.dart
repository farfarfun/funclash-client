import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/subscription_quota.dart';

void main() {
  test('expiration respects the platform date limit', () {
    expect(subscriptionExpiry(8640000000000), isNotNull);
    expect(subscriptionExpiry(8640000000001), isNull);
  });
}
