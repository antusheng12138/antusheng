/// 苹果CMS V10 采集协议客户端：JSON / XML 双兼容。
library;

import 'dart:convert';

import 'package:xml/xml.dart';

import 'models.dart';
import 'net.dart';

class CmsClient {
  final Site site;
  CmsClient(this.site);

  String get _base {
    var api = site.api.trim();
    while (api.endsWith('/')) {
      api = api.substring(0, api.length - 1);
    }
    return api;
  }

  Uri _uri(Map<String, String> params) {
    final sep = _base.contains('?') ? '&' : '?';
    final qs = params.entries
        .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return Uri.parse('$_base$sep$qs');
  }

  Future<String> _get(Uri uri) => Net.text(uri.toString(), referer: Net.refererOf(uri.toString()));

  /// 分类 + 最新列表。优先 `ac=videolist`（含封面与播放地址），不行再退 `ac=list`。
  Future<CmsPage> list({int page = 1, String? tid}) async {
    final text = await _get(_uri({
      'ac': 'videolist',
      'pg': '$page',
      if (tid != null && tid.isNotEmpty) 't': tid,
    }));
    final page1 = _parse(text, page: page);
    if (page1.items.isNotEmpty) return page1;

    final text2 = await _get(_uri({
      'ac': 'list',
      'pg': '$page',
      if (tid != null && tid.isNotEmpty) 't': tid,
    }));
    return _parse(text2, page: page);
  }

  /// 搜索。`ac=videolist&wd=`。
  Future<CmsPage> search(String wd, {int page = 1}) async {
    final text = await _get(_uri({
      'ac': 'videolist',
      'wd': wd,
      'pg': '$page',
    }));
    return _parse(text, page: page);
  }

  /// 详情。`ac=videolist&ids=`。
  Future<VideoDetail?> detail(String id) async {
    final text = await _get(_uri({'ac': 'videolist', 'ids': id}));
    final page = _parse(text);
    if (page.items.isEmpty) return null;
    final raw = page.items.first;
    final item = raw.copyWith();
    final lines = parsePlayUrl(item.playUrl, playFrom: item.playFrom, siteKey: site.key, siteName: site.name);
    return VideoDetail(item: item, content: item.content, lines: lines);
  }

  CmsPage _parse(String text, {int page = 1}) {
    final t = text.trim();
    if (t.isEmpty) return const CmsPage(items: []);
    if (t.startsWith('<')) return _parseXml(t, page: page);
    return _parseJson(t, page: page);
  }

  // ---------------- JSON ----------------

  CmsPage _parseJson(String text, {int page = 1}) {
    dynamic data;
    try {
      data = jsonDecode(text);
    } catch (_) {
      // 有些站返回 JSONP 或前后有杂字符，尝试截取首尾花括号。
      final l = text.indexOf('{');
      final r = text.lastIndexOf('}');
      if (l >= 0 && r > l) {
        try {
          data = jsonDecode(text.substring(l, r + 1));
        } catch (_) {
          return const CmsPage(items: []);
        }
      } else {
        return const CmsPage(items: []);
      }
    }
    if (data is! Map) return const CmsPage(items: []);

    final list = (data['list'] is List) ? data['list'] as List : const [];
    final classes = (data['class'] is List)
        ? (data['class'] as List)
            .whereType<Map>()
            .map((e) => VodClass(
                  id: '${e['type_id'] ?? e['id'] ?? ''}',
                  name: '${e['type_name'] ?? e['name'] ?? ''}',
                  pid: _int(e['type_pid'], 0),
                ))
            .where((e) => e.name.isNotEmpty)
            .toList()
        : const <VodClass>[];

    final items = list.whereType<Map>().map((e) => _fromJsonItem(e)).toList();

    return CmsPage(
      items: items,
      classes: classes,
      page: _int(data['page'], page),
      pageCount: _int(data['pagecount'], 1),
      total: _int(data['total'], items.length),
    );
  }

  VideoItem _fromJsonItem(Map e) {
    return VideoItem(
      siteKey: site.key,
      siteName: site.name,
      id: '${e['vod_id'] ?? e['id'] ?? ''}',
      name: '${e['vod_name'] ?? e['name'] ?? ''}',
      pic: '${e['vod_pic'] ?? e['pic'] ?? ''}',
      remarks: '${e['vod_remarks'] ?? e['note'] ?? ''}',
      year: '${e['vod_year'] ?? e['year'] ?? ''}',
      area: '${e['vod_area'] ?? e['area'] ?? ''}',
      typeName: '${e['type_name'] ?? e['type'] ?? ''}',
      playUrl: '${e['vod_play_url'] ?? e['play_url'] ?? ''}',
      playFrom: '${e['vod_play_from'] ?? e['play_from'] ?? ''}',
      vodTime: '${e['vod_time'] ?? e['vod_pubdate'] ?? ''}',
      content: _stripHtml('${e['vod_content'] ?? e['content'] ?? e['des'] ?? ''}'),
      lang: '${e['vod_lang'] ?? e['lang'] ?? ''}',
    );
  }

  // ---------------- XML ----------------

  CmsPage _parseXml(String text, {int page = 1}) {
    XmlDocument doc;
    try {
      doc = XmlDocument.parse(text);
    } catch (_) {
      return const CmsPage(items: []);
    }

    final listEl = doc.findAllElements('list').isEmpty ? null : doc.findAllElements('list').first;
    final videos = doc.findAllElements('video');
    final items = <VideoItem>[];
    for (final v in videos) {
      String pick(String tag) {
        final els = v.findElements(tag);
        return els.isEmpty ? '' : (els.first.innerText).trim();
      }

      // <dl><dd flag="线路名">第1集$url#第2集$url</dd></dl>
      final dds = v.findAllElements('dd');
      final playUrl = dds.map((d) => '${d.getAttribute('flag') ?? ''}\$__TAG__\$${d.innerText}').join('\$\$\$');

      items.add(VideoItem(
        siteKey: site.key,
        siteName: site.name,
        id: pick('id'),
        name: pick('name'),
        pic: pick('pic'),
        remarks: pick('note'),
        year: pick('year'),
        area: pick('area'),
        typeName: pick('type'),
        playUrl: playUrl,
        content: _stripHtml(pick('des')),
        lang: pick('lang'),
        vodTime: pick('last'),
      ));
    }

    final classes = <VodClass>[];
    for (final t in doc.findAllElements('class')) {
      final id = t.findElements('id').isEmpty ? '' : t.findElements('id').first.innerText.trim();
      final name = t.findElements('name').isEmpty ? '' : t.findElements('name').first.innerText.trim();
      if (name.isNotEmpty) classes.add(VodClass(id: id, name: name));
    }

    return CmsPage(
      items: items,
      classes: classes,
      page: _int(listEl?.getAttribute('page'), page),
      pageCount: _int(listEl?.getAttribute('pagecount'), 1),
      total: _int(listEl?.getAttribute('recordcount'), items.length),
    );
  }

  // ---------------- 播放地址解析 ----------------

  /// `vod_play_url` -> 线路列表。
  /// 格式：`线路1剧集#线路2剧集`，线路间 `$$$`；XML 里用 `$__TAG__$` 携带线路名。
  static List<PlayLine> parsePlayUrl(String raw, {String playFrom = '', String siteKey = '', String siteName = ''}) {
    final text = raw.trim();
    if (text.isEmpty) return const [];

    final fromNames = playFrom.trim().isEmpty ? const <String>[] : playFrom.split(r'$$$');
    final groups = text.split(r'$$$');
    final lines = <PlayLine>[];
    for (var gi = 0; gi < groups.length; gi++) {
      final group = groups[gi].trim();
      if (group.isEmpty) continue;

      String lineName = gi < fromNames.length && fromNames[gi].trim().isNotEmpty
          ? fromNames[gi].trim()
          : '线路${gi + 1}';
      var body = group;
      final tagIdx = group.indexOf(r'$__TAG__$');
      if (tagIdx >= 0) {
        lineName = group.substring(0, tagIdx).trim();
        body = group.substring(tagIdx + r'$__TAG__$'.length);
        if (lineName.isEmpty) lineName = '线路${gi + 1}';
      }

      final episodes = <Episode>[];
      for (final seg in body.split('#')) {
        final s = seg.trim();
        if (s.isEmpty) continue;
        final dollar = s.lastIndexOf(r'$');
        String name;
        String url;
        if (dollar > 0) {
          name = s.substring(0, dollar).trim();
          url = s.substring(dollar + 1).trim();
        } else {
          name = '第${episodes.length + 1}集';
          url = s;
        }
        if (url.isEmpty || url.startsWith('http') == false) {
          // 相对地址补全（极少见）
          if (url.startsWith('/')) url = url;
        }
        if (url.isEmpty) continue;
        episodes.add(Episode(name: name.isEmpty ? '第${episodes.length + 1}集' : name, url: url));
      }

      if (episodes.isNotEmpty) {
        lines.add(PlayLine(name: lineName, episodes: episodes, siteKey: siteKey, siteName: siteName));
      }
    }
    return lines;
  }

  // ---------------- 工具 ----------------

  static int _int(dynamic v, int fallback) {
    if (v == null) return fallback;
    if (v is int) return v;
    return int.tryParse('$v') ?? fallback;
  }

  static String _stripHtml(String s) {
    if (s.isEmpty) return '';
    var out = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    out = out.replaceAll(RegExp(r'<[^>]+>'), '');
    out = out.replaceAll('&nbsp;', ' ').replaceAll('&amp;', '&').replaceAll('&lt;', '<').replaceAll('&gt;', '>');
    return out.trim();
  }
}
