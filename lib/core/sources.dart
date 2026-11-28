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

  bool isRemote(Site s) => s.origin.startsWith('remote:');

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
      return _parseConfig(raw, remote: false);
    } catch (e) {
      debugPrint('内置源加载失败: $e');
      return const [];
    }
  }

  List<Site> _loadCachedRemote(SharedPreferences prefs) {
    final raw = prefs.getString(_kRemoteSites);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return _parseConfig(raw, remote: true);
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

  /// 规范用户输入的配置地址：允许省略协议、允许直接贴 GitHub 文件页链接。
  static String normalizeConfigUrl(String input) {
    var u = input.trim();
    if (u.isEmpty) return u;
    if (u.startsWith('github.com/')) u = 'https://$u';
    if (u.contains('github.com') && u.contains('/blob/')) {
      u = u.replaceFirst('github.com', 'raw.githubusercontent.com').replaceFirst('/blob/', '/');
    }
    if (u.contains('raw.githubusercontent.com') == false && u.contains('gitee.com') && u.contains('/blob/')) {
      u = u.replaceFirst('/blob/', '/raw/');
    }
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'https://$u';
    return u;
  }

  /// 添加远程配置（TVBox / LibreTV / 本 App 格式均兼容）。
  Future<int> addRemoteConfig(String input) async {
    final url = normalizeConfigUrl(input);
    final text = await Net.text(url);
    final trimmed = text.trim();

    if (trimmed.startsWith('<') || trimmed.toLowerCase().startsWith('<html')) {
      throw Exception('这个地址返回的是网页，不是配置。去 GitHub 点文件右上角 Raw，复制原始链接再试');
    }

    try {
      jsonDecode(trimmed);
    } catch (_) {
      throw Exception('这个地址不是 JSON 配置');
    }

    final sites = _parseConfig(trimmed, remote: true);
    if (sites.isEmpty) {
      throw Exception('解析到 0 个采集接口：需要 sites/nodes 列表，且每项带 api 或 url 字段（type=0/1 的苹果CMS）');
    }

    _remoteUrl = url;
    final before = _sites.length;
    _sites.addAll(sites);
    _mergeDedupe();
    final added = _sites.length - before;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kRemoteUrl, _remoteUrl);
    await prefs.setString(
      _kRemoteSites,
      jsonEncode({'version': 1, 'sites': sites.map((e) => e.toJson()).toList()}),
    );
    return added;
  }

  Future<void> clearRemote() async {
    _remoteUrl = '';
    _sites.retainWhere((s) => !isRemote(s));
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

  static String _pick(Map e, List<String> keys) {
    for (final k in keys) {
      final v = e[k];
      if (v == null) continue;
      final s = v.toString().trim();
      if (s.isNotEmpty) return s;
    }
    return '';
  }

  /// 已知成人/违规源（按域名），来自 jgcj 源清单的人工核验结果。
  static const Set<String> kBlockedHosts = {
    'xyezy.com', 'f-1.cc', 'www.heiliaozyapi.com', 'aosikazy.com', 'naixxzy.com',
    'apiyutu.com', 'dadiapi.com', '99reapi.com', 'api.huosuapi.cc', 'api.heiapi.cc',
    'jipinvip1.com', 'heiliaozyapi.com', 'jp98.vip', 'www.hlzyapi.vip', 'yuanlib.com',
    'hsckzy888.com', 'xingba111.com', 'jkunzyapi.com', 'ckzy.me', 'thzy1.me',
    'apidanaizi.com', 'api.souavzyw.net', 'api.douapi.cc', 'lbapi9.com',
    'apilsbzy1.com', 'fhapi9.com', 'aosikazy1.com',
  };

  static const List<String> kBlockedNameKeywords = [
    '黑料', '红楼', '麻豆', '成人', '色情', '擦边', '福利', '约炮', '抖阴',
    '探花', '偷拍', '乱伦', '强奸', '无码', '有码', '女优', '番号', '伦理', '91',
  ];

  static bool _isBlocked(String name, String host) {
    final h = host.toLowerCase();
    for (final b in kBlockedHosts) {
      if (h == b || h.endsWith('.$b') || h.contains(b)) return true;
    }
    final n = name.toLowerCase();
    for (final k in kBlockedNameKeywords) {
      if (n.contains(k)) return true;
    }
    return false;
  }

  /// 取真实站点域名：兼容 `https://cfkua.host/https://target/...` 代理形态。
  static String _realHost(String api) {
    final matches = RegExp(r'https?://([^/]+)').allMatches(api).toList();
    if (matches.isEmpty) return '';
    final raw = matches.length >= 2 ? matches[1].group(1)! : matches[0].group(1)!;
    return raw.split(':').first.toLowerCase();
  }

  static bool _looksLikeCms(String api) {
    final a = api.toLowerCase();
    return a.contains('provide/vod') ||
        a.contains('api.php') ||
        a.contains('/api/provide') ||
        a.contains('provider/vod');
  }

  /// 解析配置。兼容：
  /// - 本 App 格式 `{"sites":[{key,name,api,type}]}`
  /// - TVBox `{"sites":[...]}` / 直接数组
  /// - 追影 `{"sites":[{name,api,...}]}`
  /// - 短剧 `sites:[{name,url,rule,type:"json"}]`（hongguo）
  /// - 影视大全 `{"tbl_site":[...]}`（zypcbox）
  /// - LibreTV `{"api_site":{id:{name,api}}}`（map 形态）
  List<Site> _parseConfig(String text, {required bool remote}) {
    dynamic data;
    try {
      data = jsonDecode(text);
    } catch (_) {
      return const [];
    }

    final raw = <dynamic>[];
    void addFrom(dynamic v) {
      if (v is List) {
        raw.addAll(v);
      } else if (v is Map) {
        raw.addAll(v.values);
      }
    }

    if (data is List) {
      raw.addAll(data);
    } else if (data is Map) {
      var found = false;
      for (final k in const ['sites', 'nodes', 'list', 'tbl_site', 'api_site']) {
        if (data[k] != null) {
          addFrom(data[k]);
          found = true;
        }
      }
      if (!found) {
        // 兜底：找第一个看起来像站点列表的值
        for (final v in data.values) {
          if (v is List && v.isNotEmpty && v.first is Map) {
            raw.addAll(v);
            break;
          }
          if (v is Map && v.isNotEmpty && v.values.first is Map) {
            raw.addAll(v.values);
            break;
          }
        }
      }
    }

    final sites = <Site>[];
    for (final e in raw) {
      if (e is! Map) continue;

      final api = _pick(e, ['api', 'apiUrl', 'api_url', 'apiurl', 'url']);
      if (api.isEmpty) continue;
      if (!(api.startsWith('http://') || api.startsWith('https://'))) continue;

      // 需要 jar/spider/js 的规则型源，纯 Dart 跑不了，直接跳过。
      final typeStr = (e['type'] ?? '').toString().toLowerCase().trim();
      if (typeStr.contains('spider') ||
          typeStr.contains('jar') ||
          typeStr == 'js' ||
          typeStr.contains('javascript') ||
          typeStr.contains('python') ||
          typeStr.contains('csp')) {
        continue;
      }
      if (!_looksLikeCms(api) && typeStr != '1') continue;

      final host = _realHost(api);
      var name = _pick(e, ['name', 'name_raw', 'key', 'sourceName', 'source_name', 'title']);
      if (name.isEmpty) name = host;
      if (name.isEmpty) continue;
      if (_isBlocked(name, host)) continue;

      final key = _pick(e, ['key', 'id']);
      final searchableRaw = e['searchable'] ?? e['useInSearchAll'] ?? e['search'];
      final searchable = searchableRaw == null
          ? true
          : (searchableRaw == true || searchableRaw == 1 || searchableRaw.toString() == '1');

      sites.add(Site(
        key: key.isEmpty ? name : key,
        name: name,
        api: api,
        type: 1,
        searchable: searchable,
        origin: remote
            ? 'remote:$host'
            : (e['origin']?.toString().trim().isNotEmpty == true
                ? e['origin'].toString()
                : 'builtin'),
        live: true,
      ));
    }
    return sites;
  }
}
