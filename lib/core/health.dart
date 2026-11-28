/// 源健康度：记录每个采集接口最近一次成功/失败与延迟，支持手动测活。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cms_api.dart';
import 'models.dart';

class SiteHealth {
  final String siteKey;
  final int lastOkAt;
  final int lastFailAt;
  final int latencyMs;
  final int okCount;
  final int failCount;

  const SiteHealth({
    required this.siteKey,
    this.lastOkAt = 0,
    this.lastFailAt = 0,
    this.latencyMs = 0,
    this.okCount = 0,
    this.failCount = 0,
  });

  bool get neverChecked => lastOkAt == 0 && lastFailAt == 0;

  /// 最近一次是成功。
  bool get healthy => lastOkAt > lastFailAt;

  Map<String, dynamic> toJson() => {
        'siteKey': siteKey,
        'lastOkAt': lastOkAt,
        'lastFailAt': lastFailAt,
        'latencyMs': latencyMs,
        'okCount': okCount,
        'failCount': failCount,
      };

  factory SiteHealth.fromJson(Map<String, dynamic> j) => SiteHealth(
        siteKey: '${j['siteKey'] ?? ''}',
        lastOkAt: (j['lastOkAt'] as num?)?.toInt() ?? 0,
        lastFailAt: (j['lastFailAt'] as num?)?.toInt() ?? 0,
        latencyMs: (j['latencyMs'] as num?)?.toInt() ?? 0,
        okCount: (j['okCount'] as num?)?.toInt() ?? 0,
        failCount: (j['failCount'] as num?)?.toInt() ?? 0,
      );
}

class HealthStore extends ChangeNotifier {
  HealthStore._();
  static final HealthStore I = HealthStore._();

  static const _kHealth = 'health.map';

  final Map<String, SiteHealth> _map = {};
  SharedPreferences? _prefs;
  bool _checking = false;

  bool get checking => _checking;
  Map<String, SiteHealth> get all => Map.unmodifiable(_map);

  SiteHealth? of(String siteKey) => _map[siteKey];

  Future<void> init() async {
    if (_prefs != null) return;
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    final raw = prefs.getString(_kHealth);
    if (raw != null && raw.isNotEmpty) {
      try {
        final data = jsonDecode(raw);
        if (data is Map) {
          data.forEach((k, v) {
            if (v is Map) _map['$k'] = SiteHealth.fromJson(Map<String, dynamic>.from(v));
          });
        }
      } catch (e) {
        debugPrint('健康度解析失败: $e');
      }
    }
    notifyListeners();
  }

  Future<void> _save() async {
    await _prefs?.setString(
      _kHealth,
      jsonEncode(_map.map((k, v) => MapEntry(k, v.toJson()))),
    );
    notifyListeners();
  }

  Future<void> markOk(String siteKey, int latencyMs) async {
    final old = _map[siteKey];
    _map[siteKey] = SiteHealth(
      siteKey: siteKey,
      lastOkAt: DateTime.now().millisecondsSinceEpoch,
      lastFailAt: old?.lastFailAt ?? 0,
      latencyMs: latencyMs > 0 ? latencyMs : (old?.latencyMs ?? 0),
      okCount: (old?.okCount ?? 0) + 1,
      failCount: old?.failCount ?? 0,
    );
    await _save();
  }

  Future<void> markFail(String siteKey) async {
    final old = _map[siteKey];
    _map[siteKey] = SiteHealth(
      siteKey: siteKey,
      lastOkAt: old?.lastOkAt ?? 0,
      lastFailAt: DateTime.now().millisecondsSinceEpoch,
      latencyMs: old?.latencyMs ?? 0,
      okCount: old?.okCount ?? 0,
      failCount: (old?.failCount ?? 0) + 1,
    );
    await _save();
  }

  /// 手动测活一个源。
  Future<bool> check(Site site) async {
    final sw = Stopwatch()..start();
    try {
      final page = await CmsClient(site).list();
      sw.stop();
      if (page.items.isEmpty) {
        await markFail(site.key);
        return false;
      }
      await markOk(site.key, sw.elapsedMilliseconds);
      return true;
    } catch (_) {
      await markFail(site.key);
      return false;
    }
  }

  /// 批量测活（并发 6）。
  Future<void> checkAll(List<Site> sites) async {
    if (_checking || sites.isEmpty) return;
    _checking = true;
    notifyListeners();
    final queue = [...sites];
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final s = queue.removeAt(0);
        await check(s);
      }
    }
    await Future.wait(List.generate(6, (_) => worker()));
    _checking = false;
    notifyListeners();
  }

  /// 给源管理页用的一句话状态。
  static String describe(SiteHealth? h) {
    if (h == null || h.neverChecked) return '还没测过';
    final last = h.lastOkAt > h.lastFailAt ? h.lastOkAt : h.lastFailAt;
    final ago = _ago(last);
    if (h.healthy) {
      return h.latencyMs > 0 ? '上次成功 $ago · ${h.latencyMs}ms' : '上次成功 $ago';
    }
    return '上次失败 $ago';
  }

  static String _ago(int ts) {
    final d = DateTime.now().millisecondsSinceEpoch - ts;
    if (d < 60 * 1000) return '刚刚';
    if (d < 3600 * 1000) return '${d ~/ 60000} 分钟前';
    if (d < 86400 * 1000) return '${d ~/ 3600000} 小时前';
    return '${d ~/ 86400000} 天前';
  }
}
