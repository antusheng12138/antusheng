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

/// 数据模型：站点、影片、剧集、播放线路。
///
/// 顶层还提供 [isDirectPlayUrl]，判断地址能不能交给 mpv。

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

/// 站内分类。
class VodClass {
  final String id;
  final String name;
  const VodClass({required this.id, required this.name});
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
  });

  bool get hasPlayUrl => playUrl.trim().isNotEmpty;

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
      );
}

/// 单集。
class Episode {
  final String name;
  final String url;
  const Episode({required this.name, required this.url});

  String get title => name.trim().isEmpty ? '正片' : name.trim();
}

/// 播放线路（`$$$` 分隔的多条线路之一）。
class PlayLine {
  final String name;
  final List<Episode> episodes;
  const PlayLine({required this.name, required this.episodes});

  int get length => episodes.length;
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
