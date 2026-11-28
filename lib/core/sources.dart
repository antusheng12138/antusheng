/// 源仓库：内置采集站 + 远程配置 + 启停管理。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'net.dart';

const String kBuiltinSourcesAsset = 'assets/sources/sources.json';
const String _kDisabled = 'src.disabled';
const String _kRemoteSites = 'src.remote';
const String _kRemoteUrl = 'src.remote_url';

class SourceRepo extends ChangeNotifier {
  SourceRepo._();
  static final SourceRepo I = SourceRepo._();

  final List<Site> _sites = [];
  final Set<String> _disabled = <String>{};
  String _remoteUrl = '';
  bool _loaded = false;

  bool get loaded => _loaded;
  String get remoteUrl => _remoteUrl;
  List<Site> get all => List.unmodifiable(_sites);
  List<Site> get enabled => _sites.where((s) => !_disabled.contains(s.key)).toList(growable: false);
  int get enabledCount => enabled.length;

  bool isEnabled(Site s) => !_disabled.contains(s.key);

  Site? byKey(String key) {
    for (final s in _sites) {
      if (s.key == key) return s;
    }
    return null;
  }

  /// 把站内相对海报地址补全为绝对地址。
  String imageUrl(VideoItem item) {
    final pic = item.pic.trim();
    if (pic.isEmpty) return '';
    if (pic.startsWith('http')) return pic;
    final site = byKey(item.siteKey);
    if (site == null) return pic;
    final uri = Uri.tryParse(site.api);
    if (uri == null) return pic;
    if (pic.startsWith('//')) return '${uri.scheme}:$pic';
    if (pic.startsWith('/')) return '${uri.scheme}://${uri.host}$pic';
    return '${uri.scheme}://${uri.host}/$pic';
  }

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    _disabled
      ..clear()
      ..addAll(prefs.getStringList(_kDisabled) ?? const []);
    _remoteUrl = prefs.getString(_kRemoteUrl) ?? '';

    _sites.clear();
    _sites.addAll(await _loadBuiltin());
    _sites.addAll(_loadCachedRemote(prefs));
    _mergeDedupe();
    _loaded = true;
    notifyListeners();
  }

  Future<List<Site>> _loadBuiltin() async {
    try {
      final raw = await rootBundle.loadString(kBuiltinSourcesAsset);
      return _parseConfig(raw);
    } catch (e) {
      debugPrint('内置源加载失败: $e');
      return const [];
    }
  }

  List<Site> _loadCachedRemote(SharedPreferences prefs) {
    final raw = prefs.getString(_kRemoteSites);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return _parseConfig(raw);
    } catch (_) {
      return const [];
    }
  }

  Future<void> setEnabled(Site s, bool enabled) async {
    if (enabled) {
      _disabled.remove(s.key);
    } else {
      _disabled.add(s.key);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kDisabled, _disabled.toList());
  }

  /// 添加远程配置（TVBox 格式或本 App 格式均兼容）。
  Future<int> addRemoteConfig(String url) async {
    final text = await Net.text(url.trim());
    final sites = _parseConfig(text);
    if (sites.isEmpty) {
      throw Exception('配置里没有可用的苹果CMS采集源（type=1）');
    }
    _remoteUrl = url.trim();
    _sites.addAll(sites);
    _mergeDedupe();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kRemoteUrl, _remoteUrl);
    await prefs.setString(
      _kRemoteSites,
      jsonEncode({'version': 1, 'sites': sites.map((e) => e.toJson()).toList()}),
    );
    return sites.length;
  }

  Future<void> clearRemote() async {
    _remoteUrl = '';
    _sites.retainWhere((s) => !s.origin.startsWith('remote:'));
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kRemoteSites);
    await prefs.remove(_kRemoteUrl);
    notifyListeners();
  }

  void _mergeDedupe() {
    final seen = <String>{};
    final out = <Site>[];
    for (final s in _sites) {
      if (s.api.isEmpty) continue;
      final key = _normApi(s.api);
      if (!seen.add(key)) continue;
      out.add(s);
    }
    _sites
      ..clear()
      ..addAll(out);
  }

  static String _normApi(String api) {
    var a = api.trim().toLowerCase();
    a = a.replaceAll(RegExp(r'/*$'), '');
    return a;
  }

  /// 解析配置：支持
  /// - 本 App 格式 `{"sites":[{key,name,api,type}]}`
  /// - TVBox 格式 `{"sites":[...]}` 或直接数组 `[{...}]`
  /// - 多仓格式 `{"urls":[{"url":...}]}` 不展开，只取内嵌 sites
  List<Site> _parseConfig(String text) {
    dynamic data;
    try {
      data = jsonDecode(text);
    } catch (_) {
      return const [];
    }

    final raw = <dynamic>[];
    if (data is List) {
      raw.addAll(data);
    } else if (data is Map) {
      if (data['sites'] is List) raw.addAll(data['sites'] as List);
    }

    final sites = <Site>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final api = (e['api'] ?? '').toString().trim();
      if (api.isEmpty) continue;
      final type = (e['type'] as num?)?.toInt() ?? 1;
      // 只支持苹果CMS（type=1），需要 jar/spider 的源无法在纯 Dart 里跑。
      if (type != 1) continue;
      final name = (e['name'] ?? e['key'] ?? '').toString().trim();
      final key = (e['key'] ?? name).toString().trim();
      if (name.isEmpty) continue;
      if (!api.startsWith('http')) continue;
      final searchable = e['searchable'] == null ? true : e['searchable'] == 1 || e['searchable'] == true;
      sites.add(Site(
        key: key,
        name: name,
        api: api,
        type: 1,
        searchable: searchable,
        origin: 'remote:${Uri.tryParse(api)?.host ?? ''}',
      ));
    }
    return sites;
  }
}
