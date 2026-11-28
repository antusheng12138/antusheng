import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/cms_api.dart';
import '../../core/models.dart';
import '../../core/sources.dart';
import '../../core/store.dart';
import '../../theme.dart';
import '../../widgets/state_views.dart';
import '../player/player_page.dart';

/// 聚合详情页：把同一部片在多个源里的线路合并成一份。
class DetailPage extends StatefulWidget {
  final VideoItem item;
  final List<VideoItem> sources;

  const DetailPage({super.key, required this.item, this.sources = const []});

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  late final List<VideoItem> _sources =
      widget.sources.isEmpty ? [widget.item] : widget.sources;

  late VideoItem _item = widget.item;
  List<PlayLine> _lines = [];
  String _content = '';
  int _lineIndex = 0;
  bool _loading = true;
  String? _error;
  bool _descExpanded = false;
  HistoryEntry? _history;

  String get _videoKey => widget.item.videoKey;

  @override
  void initState() {
    super.initState();
    _history = Store.I.historyOfVideo(_videoKey);
    // 列表里已经带了播放地址，先渲染，详情请求回来再覆盖。
    final quick = CmsClient.parsePlayUrl(
      widget.item.playUrl,
      playFrom: widget.item.playFrom,
      siteKey: widget.item.siteKey,
      siteName: widget.item.siteName,
    );
    if (quick.isNotEmpty) {
      _lines = quick;
      _content = widget.item.content;
      _loading = false;
      _pickBestLine();
    }
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final targets = _sources.take(8).toList();
    final results = await Future.wait(targets.map((v) async {
      final site = SourceRepo.I.byKey(v.siteKey);
      if (site == null) return null;
      try {
        return await CmsClient(site).detail(v.id);
      } catch (_) {
        return null;
      }
    }));

    if (!mounted) return;

    final merged = <PlayLine>[];
    String content = _content;
    for (var i = 0; i < results.length; i++) {
      final d = results[i];
      if (d == null) continue;
      for (final line in d.lines) {
        // 每条线路都打上来源站，播放器靠它取源。
        merged.add(line.siteKey.isEmpty ? line.withSite(targets[i].siteKey, targets[i].siteName) : line);
      }
      if (content.isEmpty) content = d.content;
      if (d.item.pic.isNotEmpty && _item.pic.isEmpty) {
        _item = d.item;
      }
    }

    if (merged.isEmpty) {
      final fallback = CmsClient.parsePlayUrl(
        widget.item.playUrl,
        playFrom: widget.item.playFrom,
        siteKey: widget.item.siteKey,
        siteName: widget.item.siteName,
      );
      if (fallback.isEmpty) {
        setState(() {
          _lines = [];
          _loading = false;
          _error = '这些源都没给出剧集，换个源试试';
        });
        return;
      }
      merged.addAll(fallback);
    }

    setState(() {
      _lines = _dedupe(merged);
      _content = content;
      _loading = false;
      _error = null;
    });
    _pickBestLine();
  }

  List<PlayLine> _dedupe(List<PlayLine> lines) {
    final seen = <String>{};
    final out = <PlayLine>[];
    for (final l in lines) {
      final sig = l.episodes.map((e) => e.url).join('|');
      if (seen.add(sig)) out.add(l);
    }
    return out;
  }

  /// 默认选中：有历史用历史线路，否则第一条直链线路。
  void _pickBestLine() {
    if (_lines.isEmpty) return;
    if (_history != null && _history!.lineIndex < _lines.length) {
      setState(() => _lineIndex = _history!.lineIndex);
      return;
    }
    final best = _lines.indexWhere(
      (l) => l.episodes.isNotEmpty && isDirectPlayUrl(l.episodes.first.url),
    );
    if (best > 0) setState(() => _lineIndex = best);
  }

  void _play({int? episodeIndex}) {
    if (_lines.isEmpty) return;
    final line = _lines[_lineIndex.clamp(0, _lines.length - 1)];
    if (line.episodes.isEmpty) return;
    final idx = episodeIndex ?? _history?.episodeIndex ?? 0;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerPage(
          item: _item,
          lines: _lines,
          lineIndex: _lineIndex,
          episodeIndex: idx.clamp(0, line.episodes.length - 1),
          resumePositionMs: _history?.positionMs ?? 0,
        ),
      ),
    ).then((_) {
      // 回来时刷新进度条
      setState(() => _history = Store.I.historyOfVideo(_videoKey));
    });
  }

  @override
  Widget build(BuildContext context) {
    final url = SourceRepo.I.imageUrl(_item);
    final meta = [
      if (_item.year.isNotEmpty) _item.year,
      if (_item.area.isNotEmpty) _item.area,
      if (_item.typeName.isNotEmpty) _item.typeName,
      if (_item.lang.isNotEmpty) _item.lang,
      if (_item.vodTime.isNotEmpty) '更新 ${shortDate(_item.vodTime)}',
    ].join(' · ');

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 330,
            pinned: true,
            stretch: true,
            backgroundColor: AppTheme.bg,
            leading: _roundButton(Icons.arrow_back_ios_new, () => Navigator.of(context).pop()),
            actions: [
              _roundButton(
                Store.I.isFavorite(widget.item) ? Icons.favorite : Icons.favorite_border,
                () async {
                  await Store.I.toggleFavorite(widget.item);
                  setState(() {});
                },
                color: Store.I.isFavorite(widget.item) ? AppTheme.gold : Colors.white,
              ),
              const SizedBox(width: 8),
            ],
            flexibleSpace: FlexibleSpaceBar(
              stretchModes: const [StretchMode.zoomBackground],
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (url.isNotEmpty)
                    CachedNetworkImage(imageUrl: url, fit: BoxFit.cover)
                  else
                    Container(color: AppTheme.surface),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x44000000), Color(0x00000000), AppTheme.bg],
                        stops: [0, 0.45, 1],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(child: _info(meta)),
          if (_loading)
            const SliverToBoxAdapter(
              child: SizedBox(height: 160, child: LoadingView(text: '正在合并各源线路…')),
            )
          else if (_error != null)
            SliverToBoxAdapter(
              child: SizedBox(height: 160, child: ErrorView(message: _error!, onRetry: _load)),
            )
          else ...[
            if (_lines.length > 1) SliverToBoxAdapter(child: _lineBar()),
            SliverToBoxAdapter(child: _episodeHeader()),
            _episodeGrid(),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }

  Widget _roundButton(IconData icon, VoidCallback onTap, {Color color = Colors.white}) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.35), shape: BoxShape.circle),
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
  }

  Widget _info(String meta) {
    final h = _history;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_item.name, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: Colors.white, height: 1.2)),
          const SizedBox(height: 6),
          Row(
            children: [
              if (meta.isNotEmpty)
                Flexible(child: Text(meta, style: const TextStyle(fontSize: 12.5, color: AppTheme.textDim))),
              if (_sources.length > 1) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.gold.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text('${_sources.length} 个源可看', style: const TextStyle(fontSize: 10.5, color: AppTheme.gold, fontWeight: FontWeight.w600)),
                ),
              ],
            ],
          ),
          if (_item.remarks.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: AppTheme.gold.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(6)),
              child: Text(_item.remarks, style: const TextStyle(fontSize: 11.5, color: AppTheme.gold, fontWeight: FontWeight.w600)),
            ),
          ],
          if (_content.isNotEmpty) ...[
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () => setState(() => _descExpanded = !_descExpanded),
              child: Text(
                _content,
                maxLines: _descExpanded ? 30 : 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, color: Color(0xFFB9BEC9), height: 1.55),
              ),
            ),
            if (_content.length > 60)
              GestureDetector(
                onTap: () => setState(() => _descExpanded = !_descExpanded),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_descExpanded ? '收起' : '展开', style: const TextStyle(fontSize: 12, color: AppTheme.gold)),
                ),
              ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.gold,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _lines.isEmpty ? null : () => _play(),
              icon: const Icon(Icons.play_arrow_rounded, size: 24),
              label: Text(
                h == null ? '立即播放' : '继续观看 · ${h.episodeName}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lineBar() {
    return SizedBox(
      height: 44,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _lines.length,
        itemBuilder: (_, i) {
          final selected = _lineIndex == i;
          final line = _lines[i];
          final direct = line.episodes.isNotEmpty && isDirectPlayUrl(line.episodes.first.url);
          return Padding(
            padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
            child: ChoiceChip(
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    line.label,
                    style: TextStyle(fontSize: 12, color: selected ? AppTheme.gold : Colors.white70),
                  ),
                  if (!direct) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.public, size: 11, color: selected ? AppTheme.gold : AppTheme.textDim),
                  ],
                ],
              ),
              selected: selected,
              showCheckmark: false,
              onSelected: (_) {
                if (_lineIndex == i) return;
                setState(() => _lineIndex = i);
              },
            ),
          );
        },
      ),
    );
  }

  Widget _episodeHeader() {
    if (_lines.isEmpty) return const SizedBox.shrink();
    final line = _lines[_lineIndex.clamp(0, _lines.length - 1)];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: Row(
        children: [
          const Text('选集', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
          const SizedBox(width: 8),
          Text('共 ${line.episodes.length} 集', style: const TextStyle(fontSize: 12, color: AppTheme.textDim)),
          const Spacer(),
          if (_history != null)
            GestureDetector(
              onTap: () => _play(episodeIndex: _history!.episodeIndex),
              child: Row(
                children: [
                  const Icon(Icons.play_circle_fill, size: 16, color: AppTheme.gold),
                  const SizedBox(width: 4),
                  Text('继续 ${_history!.episodeName}', style: const TextStyle(fontSize: 12, color: AppTheme.gold)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _episodeGrid() {
    if (_lines.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final line = _lines[_lineIndex.clamp(0, _lines.length - 1)];
    final watched = _history?.episodeIndex ?? -1;

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 5,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.75,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) {
            final ep = line.episodes[i];
            final isWatched = i <= watched;
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _play(episodeIndex: i),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == watched ? AppTheme.gold.withValues(alpha: 0.18) : AppTheme.surfaceHigh,
                  borderRadius: BorderRadius.circular(10),
                  border: i == watched ? Border.all(color: AppTheme.gold.withValues(alpha: 0.5)) : null,
                ),
                child: Text(
                  ep.title.length > 8 ? ep.title.substring(ep.title.length - 8) : ep.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: i == watched ? AppTheme.gold : (isWatched ? Colors.white54 : Colors.white),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            );
          },
          childCount: line.episodes.length,
        ),
      ),
    );
  }
}
