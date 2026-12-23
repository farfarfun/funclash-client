const _maxExpiry = 8640000000000;

DateTime? subscriptionExpiry(int seconds) => seconds > 0 && seconds <= _maxExpiry
    ? DateTime.fromMillisecondsSinceEpoch(seconds * 1000)
    : null;
