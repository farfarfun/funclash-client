import 'dart:convert';

import 'package:funclash/common/rust_runtime.dart';

class Indexing {
  const Indexing();

  static const integerZero = 'a0';

  String? generateKeyBetween(String? a, String? b) =>
      generateNKeysBetween(a, b, 1).single;

  List<String?> generateNKeysBetween(String? a, String? b, int n) {
    if (n <= 0) return const [];
    final keys = jsonDecode(profileDecision(request: jsonEncode({
      'op': 'keys',
      'count': n,
      'a': a,
      'b': b,
    })));
    if (keys is! List) throw const FormatException('Invalid order key bounds');
    return keys.cast<String?>();
  }

  List<String?> generateNKeys(int n) => generateNKeysBetween(null, null, n);
}

const indexing = Indexing();
