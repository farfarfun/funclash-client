final _termSeparator = RegExp(r'\s+');

class SearchQuery {
  final List<String> terms;

  SearchQuery(String text)
    : terms = text
          .toLowerCase()
          .split(_termSeparator)
          .where((term) => term.isNotEmpty)
          .toSet()
          .toList(growable: false);

  bool get isEmpty => terms.isEmpty;

  bool get isNotEmpty => terms.isNotEmpty;

  // Terms hold no whitespace, so the newline keeps one from spanning fields.
  static String textOf(Iterable<String?> fields) {
    return fields.nonNulls.join('\n').toLowerCase();
  }

  bool matches(Iterable<String?> fields) {
    if (terms.isEmpty) {
      return true;
    }
    return matchesText(textOf(fields));
  }

  bool matchesText(String text) {
    for (final term in terms) {
      if (!text.contains(term)) return false;
    }
    return true;
  }
}

extension SearchIterableExt<T> on Iterable<T> {
  /// [texts] caches each item's text by identity, so it serves one [fieldsOf].
  Iterable<T> whereMatches(
    SearchQuery query,
    Iterable<String?> Function(T item) fieldsOf, {
    Expando<String>? texts,
  }) {
    if (query.isEmpty) {
      return this;
    }
    return where((item) {
      if (texts == null || !_isExpandoKey(item)) {
        return query.matches(fieldsOf(item));
      }
      return query.matchesText(
        texts[item as Object] ??= SearchQuery.textOf(fieldsOf(item)),
      );
    });
  }
}

bool _isExpandoKey(Object? item) {
  return item != null &&
      item is! String &&
      item is! num &&
      item is! bool &&
      item is! Record;
}

final class SearchRefinement<T extends Object> {
  final _texts = Expando<String>();
  final _last = Expando<({String query, List<T> rows})>();
  final Iterable<String?> Function(T) fields;

  SearchRefinement(this.fields);

  List<T> filter(Object owner, List<T> rows, SearchQuery query) {
    if (query.isEmpty) return rows;
    final previous = _last[owner];
    final text = query.terms.join(' ');
    if (previous != null && previous.query == text) return previous.rows;
    final source = previous != null && text.startsWith(previous.query)
        ? previous.rows
        : rows;
    final result = source
        .whereMatches(query, fields, texts: _texts)
        .toList(growable: false);
    _last[owner] = (query: text, rows: result);
    return result;
  }
}
