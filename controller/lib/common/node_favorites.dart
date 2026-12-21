import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef FavoriteState = ({Set<String> names, bool only});

final nodeFavorites = NotifierProvider.autoDispose.family<NodeFavorites, FavoriteState, String>(
  NodeFavorites.new,
);

class NodeFavorites extends Notifier<FavoriteState> {
  NodeFavorites(String scope)
      : _key = 'favorites.${sha256.convert(utf8.encode(scope))}';

  final String _key;
  late final Future<SharedPreferences?> _storage;
  Future<void> _writing = Future.value();

  @override
  FavoriteState build() {
    _storage = _load();
    return (names: const <String>{}, only: false);
  }

  Future<SharedPreferences?> _load() async {
    try {
      final storage = await SharedPreferences.getInstance();
      final saved = storage.getStringList(_key);
      if (ref.mounted && saved != null) {
        state = (names: saved.toSet(), only: state.only);
      }
      return storage;
    } catch (_) {
      return null;
    }
  }

  void filter() {
    state = (names: state.names, only: !state.only);
  }

  Future<bool> toggle(String name) async {
    final storage = await _storage;
    if (!ref.mounted) return false;
    final next = {...state.names};
    if (!next.remove(name)) next.add(name);
    state = (names: next, only: state.only && next.isNotEmpty);
    if (storage == null) return false;
    final saved = _writing.then((_) => storage.setStringList(_key, next.toList()));
    _writing = saved.then<void>((_) {}, onError: (Object _) {});
    return saved.catchError((Object _) => false);
  }
}
