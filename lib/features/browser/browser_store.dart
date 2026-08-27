import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BrowsePlace {
  final String url;
  final String title;
  final int ts;
  const BrowsePlace(this.url, this.title, this.ts);

  Map<String, dynamic> toJson() => {'u': url, 't': title, 's': ts};
  factory BrowsePlace.fromJson(Map<String, dynamic> j) =>
      BrowsePlace(j['u'] as String, (j['t'] as String?) ?? j['u'] as String,
          (j['s'] as num?)?.toInt() ?? 0);
}

/// Historique + favoris du navigateur intégré, persistés localement.
class BrowserStore extends ChangeNotifier {
  BrowserStore._(this._prefs) {
    _history = _read('browser_history');
    _favorites = _read('browser_favorites');
  }

  final SharedPreferences _prefs;
  static const _maxHistory = 300;

  List<BrowsePlace> _history = [];
  List<BrowsePlace> _favorites = [];

  List<BrowsePlace> get history => List.unmodifiable(_history);
  List<BrowsePlace> get favorites => List.unmodifiable(_favorites);

  static Future<BrowserStore> load() async =>
      BrowserStore._(await SharedPreferences.getInstance());

  List<BrowsePlace> _read(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => BrowsePlace.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return [];
    }
  }

  void _save(String key, List<BrowsePlace> v) =>
      _prefs.setString(key, jsonEncode(v.map((e) => e.toJson()).toList()));

  void addVisit(String url, String title) {
    if (url.isEmpty || url == 'about:blank') return;
    _history.removeWhere((p) => p.url == url);
    _history.insert(
        0, BrowsePlace(url, title, DateTime.now().millisecondsSinceEpoch));
    if (_history.length > _maxHistory) {
      _history = _history.sublist(0, _maxHistory);
    }
    _save('browser_history', _history);
    notifyListeners();
  }

  void clearHistory() {
    _history = [];
    _save('browser_history', _history);
    notifyListeners();
  }

  bool isFavorite(String url) => _favorites.any((p) => p.url == url);

  void toggleFavorite(String url, String title) {
    if (isFavorite(url)) {
      _favorites.removeWhere((p) => p.url == url);
    } else {
      _favorites.insert(
          0, BrowsePlace(url, title, DateTime.now().millisecondsSinceEpoch));
    }
    _save('browser_favorites', _favorites);
    notifyListeners();
  }

  void removeFavorite(String url) {
    _favorites.removeWhere((p) => p.url == url);
    _save('browser_favorites', _favorites);
    notifyListeners();
  }
}
