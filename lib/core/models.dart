/// 数据模型：站点、影片、剧集、播放线路、聚合卡片。
///
/// 顶层还提供 [isDirectPlayUrl] 和 [videoKeyOf]。
library;

/// 判断播放地址是否为 mpv 能直接播的直链（而不是网页播放页）。
bool isDirectPlayUrl(String url) {
  final u = url.trim().toLowerCase();
  if (u.isEmpty) return false;
  return u.contains('.m3u8') ||
      u.contains('.mp4') ||
      u.contains('.flv') ||
      u.contains('.ts') ||
      u.contains('.mkv') ||
      u.startsWith('rtmp://') ||
      u.startsWith('rtsp://');
}

/// 片名归一化：同一部片在不同源里的叫法可能差个空格/标点/年份。
///
/// 返回用于聚合与进度记忆的 key，例如 `无双|2024`。
String videoKeyOf(String name, String year) {
  var n = name.trim().toLowerCase();
  n = n.replaceAll(RegExp(r'[\s·・:：!！?？,，.。\[\]【】()（）]'), '');
  // 片名里常见的画质/状态尾巴，聚合时不该影响判断
  n = n.replaceAll(RegExp(r'(hd|bd|tc|ts|2160p|1080p|720p|4k)$'), '');
  final y = year.trim();
  return y.isEmpty ? n : '$n|$y';
}

/// 把 `2026-11-28 13:06:03` 这类时间裁成 `11-28`。
String shortDate(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '';
  final m = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  if (m != null) {
    return '${int.parse(m.group(2)!)}月${int.parse(m.group(3)!)}日';
  }
  return s.length > 10 ? s.substring(0, 10) : s;
}

/// 采集站（苹果CMS V10 接口）。
class Site {
  final String key;
  final String name;
  final String api;
  final int type;
  final bool searchable;
  final String origin;
  final bool live;

  const Site({
    required this.key,
    required this.name,
    required this.api,
    this.type = 1,
    this.searchable = true,
    this.origin = '',
    this.live = true,
  });

  factory Site.fromJson(Map<String, dynamic> json) {
    return Site(
      key: (json['key'] ?? json['name'] ?? '').toString(),
      name: (json['name'] ?? json['key'] ?? '').toString(),
      api: (json['api'] ?? '').toString().trim(),
      type: (json['type'] as num?)?.toInt() ?? 1,
      searchable: json['searchable'] == null ? true : json['searchable'] == 1 || json['searchable'] == true,
      origin: (json['origin'] ?? '').toString(),
      live: json['live'] == null ? true : json['live'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'name': name,
        'api': api,
        'type': type,
        'searchable': searchable ? 1 : 0,
        'origin': origin,
        'live': live,
      };

  Site copyWith({bool? live}) => Site(
        key: key,
        name: name,
        api: api,
        type: type,
        searchable: searchable,
        origin: origin,
        live: live ?? this.live,
      );
}

/// 站内分类（pid=0 为一级分类）。
class VodClass {
  final String id;
  final String name;
  final int pid;

  const VodClass({required this.id, required this.name, this.pid = 0});

  bool get isTop => pid == 0;
}

/// 影片条目（列表/搜索结果）。
class VideoItem {
  final String siteKey;
  final String siteName;
  final String id;
  final String name;
  final String pic;
  final String remarks;
  final String year;
  final String area;
  final String typeName;
  final String playUrl;
  final String content;
  final String lang;
  final String playFrom;
  final String vodTime;

  const VideoItem({
    required this.siteKey,
    required this.siteName,
    required this.id,
    required this.name,
    required this.pic,
    this.remarks = '',
    this.year = '',
    this.area = '',
    this.typeName = '',
    this.playUrl = '',
    this.content = '',
    this.lang = '',
    this.playFrom = '',
    this.vodTime = '',
  });

  bool get hasPlayUrl => playUrl.trim().isNotEmpty;

  /// 聚合与进度用的唯一 key。
  String get videoKey => videoKeyOf(name, year);

  Map<String, dynamic> toJson() => {
        'siteKey': siteKey,
        'siteName': siteName,
        'id': id,
        'name': name,
        'pic': pic,
        'remarks': remarks,
        'year': year,
        'area': area,
        'typeName': typeName,
        'playUrl': playUrl,
        'content': content,
        'lang': lang,
        'playFrom': playFrom,
        'vodTime': vodTime,
      };

  factory VideoItem.fromJson(Map<String, dynamic> j) => VideoItem(
        siteKey: '${j['siteKey'] ?? ''}',
        siteName: '${j['siteName'] ?? ''}',
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        pic: '${j['pic'] ?? ''}',
        remarks: '${j['remarks'] ?? ''}',
        year: '${j['year'] ?? ''}',
        area: '${j['area'] ?? ''}',
        typeName: '${j['typeName'] ?? ''}',
        playUrl: '${j['playUrl'] ?? ''}',
        content: '${j['content'] ?? ''}',
        lang: '${j['lang'] ?? ''}',
        playFrom: '${j['playFrom'] ?? ''}',
        vodTime: '${j['vodTime'] ?? ''}',
      );

  VideoItem copyWith({String? playUrl, String? content}) => VideoItem(
        siteKey: siteKey,
        siteName: siteName,
        id: id,
        name: name,
        pic: pic,
        remarks: remarks,
        year: year,
        area: area,
        typeName: typeName,
        playUrl: playUrl ?? this.playUrl,
        content: content ?? this.content,
        lang: lang,
        playFrom: playFrom,
        vodTime: vodTime,
      );
}

/// 单集。
class Episode {
  final String name;
  final String url;
  const Episode({required this.name, required this.url});

  String get title => name.trim().isEmpty ? '正片' : name.trim();
}

/// 播放线路（多源的线路合并后，每条带上来源站）。
class PlayLine {
  final String name;
  final List<Episode> episodes;
  final String siteKey;
  final String siteName;

  const PlayLine({
    required this.name,
    required this.episodes,
    this.siteKey = '',
    this.siteName = '',
  });

  int get length => episodes.length;

  PlayLine withSite(String key, String site) => PlayLine(
        name: name,
        episodes: episodes,
        siteKey: key,
        siteName: site,
      );

  /// 展示名：`茅台 · 线路1`
  String get label => siteName.isEmpty ? name : '$siteName · $name';
}

/// 详情页聚合结果。
class VideoDetail {
  final VideoItem item;
  final String content;
  final List<PlayLine> lines;

  const VideoDetail({required this.item, required this.content, required this.lines});

  /// 去重后的线路（有些源重复返回相同剧集）。
  List<PlayLine> get uniqueLines {
    final seen = <String>{};
    final out = <PlayLine>[];
    for (final line in lines) {
      final sig = line.episodes.map((e) => e.url).join('|');
      if (seen.add(sig)) out.add(line);
    }
    return out;
  }
}

/// 搜索/列表接口返回。
class CmsPage {
  final List<VideoItem> items;
  final List<VodClass> classes;
  final int page;
  final int pageCount;
  final int total;

  const CmsPage({
    required this.items,
    this.classes = const [],
    this.page = 1,
    this.pageCount = 1,
    this.total = 0,
  });

  bool get isEmpty => items.isEmpty;
}

/// 聚合卡片：同一部片在多个源里的条目合并成一张。
class AggregateItem {
  final String name;
  final String year;
  final String pic;
  final List<VideoItem> sources;

  const AggregateItem({
    required this.name,
    required this.year,
    required this.pic,
    required this.sources,
  });

  String get key => videoKeyOf(name, year);
  int get sourceCount => sources.length;
}
