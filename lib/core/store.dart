/// 本地存储：历史、收藏、设置、搜索历史。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

class HistoryEntry {
  final String siteKey;
  final String siteName;
  final String videoId;
  final String name;
  final String pic;
  final int lineIndex;
  final int episodeIndex;
  final String episodeName;
  final int positionMs;
  final int durationMs;
  final int updatedAt;
  final String videoKey;
  final String year;

  const HistoryEntry({
    required this.siteKey,
    required this.siteName,
    required this.videoId,
    required this.name,
    required this.pic,
    required this.lineIndex,
    required this.episodeIndex,
    required this.episodeName,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAt,
    this.videoKey = '',
    this.year = '',
  });

  double get progress =>
      durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);

  String get label => episodeName.isEmpty ? '继续观看' : '看到 $episodeName';

  Map<String, dynamic> toJson() => {
        'siteKey': siteKey,
        'siteName': siteName,
        'videoId': videoId,
        'name': name,
        'pic': pic,
        'lineIndex': lineIndex,
        'episodeIndex': episodeIndex,
        'episodeName': episodeName,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'updatedAt': updatedAt,
        'videoKey': videoKey,
        'year': year,
      };

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
        siteKey: '${j['siteKey'] ?? ''}',
        siteName: '${j['siteName'] ?? ''}',
        videoId: '${j['videoId'] ?? ''}',
        name: '${j['name'] ?? ''}',
        pic: '${j['pic'] ?? ''}',
        lineIndex: (j['lineIndex'] as num?)?.toInt() ?? 0,
        episodeIndex: (j['episodeIndex'] as num?)?.toInt() ?? 0,
        episodeName: '${j['episodeName'] ?? ''}',
        positionMs: (j['positionMs'] as num?)?.toInt() ?? 0,
        durationMs: (j['durationMs'] as num?)?.toInt() ?? 0,
        updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
        videoKey: '${j['videoKey'] ?? ''}',
        year: '${j['year'] ?? ''}',
      );
}

class Store extends ChangeNotifier {
  Store._();
  static final Store I = Store._();

  static const _kHistory = 'app.history';
  static const _kFavorites = 'app.favorites';
  static const _kSearchHistory = 'app.search_history';
  static const _kAutoNext = 'set.auto_next';
  static const _kRemember = 'set.remember';
  static const _kSpeed = 'set.speed';
  static const _kQuality = 'set.quality';

  final List<HistoryEntry> _history = [];
  final List<VideoItem> _favorites = [];
  final List<String> _searchHistory = [];

  bool autoNext = true;
  bool rememberPosition = true;
  double speed = 1.0;
  String quality = '自动';

  List<HistoryEntry> get history => List.unmodifiable(_history);
  List<VideoItem> get favorites => List.unmodifiable(_favorites);
  List<String> get searchHistory => List.unmodifiable(_searchHistory);

  SharedPreferences? _prefs;

  Future<void> init() async {
    if (_prefs != null) return;
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;

    autoNext = prefs.getBool(_kAutoNext) ?? true;
    rememberPosition = prefs.getBool(_kRemember) ?? true;
    speed = prefs.getDouble(_kSpeed) ?? 1.0;
    quality = prefs.getString(_kQuality) ?? '自动';

    _loadJsonList(prefs.getString(_kHistory), (m) => _history.add(HistoryEntry.fromJson(m)));
    _loadJsonList(prefs.getString(_kFavorites), (m) => _favorites.add(VideoItem.fromJson(m)));
    _searchHistory
      ..clear()
      ..addAll(prefs.getStringList(_kSearchHistory) ?? const []);
    notifyListeners();
  }

  void _loadJsonList(String? raw, void Function(Map<String, dynamic>) add) {
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        for (final e in list) {
          if (e is Map) add(Map<String, dynamic>.from(e));
        }
      }
    } catch (e) {
      debugPrint('存储解析失败: $e');
    }
  }

  Future<void> _save() async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(_kHistory, jsonEncode(_history.map((e) => e.toJson()).toList()));
    await prefs.setString(_kFavorites, jsonEncode(_favorites.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  // ---------------- 历史 ----------------

  Future<void> upsertHistory(HistoryEntry e) async {
    _history.removeWhere((h) =>
        (e.videoKey.isNotEmpty && h.videoKey == e.videoKey) ||
        (h.siteKey == e.siteKey && h.videoId == e.videoId));
    _history.insert(0, e);
    if (_history.length > 100) _history.removeRange(100, _history.length);
    await _save();
  }

  HistoryEntry? historyOf(String siteKey, String videoId) {
    for (final h in _history) {
      if (h.siteKey == siteKey && h.videoId == videoId) return h;
    }
    return null;
  }

  /// 按聚合 key 取进度（换源不丢）。
  HistoryEntry? historyOfVideo(String videoKey) {
    if (videoKey.isEmpty) return null;
    for (final h in _history) {
      if (h.videoKey == videoKey) return h;
    }
    return null;
  }

  Future<void> removeHistory(String siteKey, String videoId) async {
    _history.removeWhere((h) => h.siteKey == siteKey && h.videoId == videoId);
    await _save();
  }

  Future<void> clearHistory() async {
    _history.clear();
    await _save();
  }

  // ---------------- 收藏 ----------------

  bool isFavorite(VideoItem item) =>
      _favorites.any((f) => f.siteKey == item.siteKey && f.id == item.id);

  Future<void> toggleFavorite(VideoItem item) async {
    if (isFavorite(item)) {
      _favorites.removeWhere((f) => f.siteKey == item.siteKey && f.id == item.id);
    } else {
      _favorites.insert(0, item);
    }
    await _save();
  }

  // ---------------- 搜索历史 ----------------

  Future<void> addSearchHistory(String keyword) async {
    final k = keyword.trim();
    if (k.isEmpty) return;
    _searchHistory.remove(k);
    _searchHistory.insert(0, k);
    if (_searchHistory.length > 10) {
      _searchHistory.removeRange(10, _searchHistory.length);
    }
    notifyListeners();
    await _prefs?.setStringList(_kSearchHistory, _searchHistory);
  }

  Future<void> removeSearchHistory(String keyword) async {
    _searchHistory.remove(keyword);
    notifyListeners();
    await _prefs?.setStringList(_kSearchHistory, _searchHistory);
  }

  Future<void> clearSearchHistory() async {
    _searchHistory.clear();
    notifyListeners();
    await _prefs?.setStringList(_kSearchHistory, _searchHistory);
  }

  // ---------------- 设置 ----------------

  Future<void> setAutoNext(bool v) async {
    autoNext = v;
    await _prefs?.setBool(_kAutoNext, v);
    notifyListeners();
  }

  Future<void> setRememberPosition(bool v) async {
    rememberPosition = v;
    await _prefs?.setBool(_kRemember, v);
    notifyListeners();
  }

  Future<void> setSpeed(double v) async {
    speed = v;
    await _prefs?.setDouble(_kSpeed, v);
    notifyListeners();
  }

  Future<void> setQuality(String v) async {
    quality = v;
    await _prefs?.setString(_kQuality, v);
    notifyListeners();
  }
}
