import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/cms_api.dart';
import '../../core/models.dart';
import '../../core/sources.dart';
import '../../core/store.dart';
import '../../theme.dart';
import '../../widgets/state_views.dart';
import '../player/player_page.dart';

class DetailPage extends StatefulWidget {
  final VideoItem item;
  const DetailPage({super.key, required this.item});

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  late VideoItem _item = widget.item;
  List<PlayLine> _lines = [];
  String _content = '';
  int _lineIndex = 0;
  bool _loading = true;
  String? _error;
  bool _descExpanded = false;

  @override
  void initState() {
    super.initState();
    // 列表接口已经带了播放地址的话，先渲染剧集，详情请求回来再覆盖。
    final fallback = CmsClient.parsePlayUrl(widget.item.playUrl, playFrom: widget.item.playFrom);
    if (fallback.isNotEmpty) {
      _lines = fallback;
      _content = widget.item.content;
      _loading = false;
      _restoreHistory();
    }
    _load();
  }

  Future<void> _load() async {
    final site = SourceRepo.I.byKey(_item.siteKey);
    if (site == null) {
      setState(() {
        _loading = false;
        _error = '找不到这个源，可能已被关闭';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final detail = await CmsClient(site).detail(_item.id);
      final lines = detail?.lines ?? const <PlayLine>[];
      if (lines.isEmpty) {
        // 回退：有的站详情接口不给播放地址，用列表里带的。
        final fallback = CmsClient.parsePlayUrl(_item.playUrl, playFrom: _item.playFrom);
        if (fallback.isEmpty) throw Exception('空数据');
        if (!mounted) return;
        setState(() {
          _lines = fallback;
          _content = _item.content;
          _loading = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _item = detail!.item;
          _lines = detail.uniqueLines;
          _content = detail.content;
          _loading = false;
        });
      }
      _restoreHistory();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '详情加载失败，这个源可能挂了';
      });
    }
  }

  void _restoreHistory() {
    if (_lines.isEmpty) return;
    final h = Store.I.historyOf(_item.siteKey, _item.id);
    if (h != null && h.lineIndex < _lines.length) {
      setState(() => _lineIndex = h.lineIndex);
      return;
    }
    // 没有历史时，默认选第一条直链线路，避开网页播放页。
    final best = _lines.indexWhere(
      (l) => l.episodes.isNotEmpty && isDirectPlayUrl(l.episodes.first.url),
    );
    if (best > 0) setState(() => _lineIndex = best);
  }

  void _play({int? episodeIndex}) {
    if (_lines.isEmpty) return;
    final line = _lines[_lineIndex.clamp(0, _lines.length - 1)];
    if (line.episodes.isEmpty) return;
    final h = Store.I.historyOf(_item.siteKey, _item.id);
    final idx = episodeIndex ?? h?.episodeIndex ?? 0;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerPage(
          item: _item,
          lines: _lines,
          lineIndex: _lineIndex,
          episodeIndex: idx.clamp(0, line.episodes.length - 1),
          resumePositionMs: h == null || h.lineIndex != _lineIndex ? 0 : h.positionMs,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = SourceRepo.I.imageUrl(_item);
    final history = Store.I.historyOf(_item.siteKey, _item.id);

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
                Store.I.isFavorite(_item) ? Icons.favorite : Icons.favorite_border,
                () async {
                  await Store.I.toggleFavorite(_item);
                  setState(() {});
                },
                color: Store.I.isFavorite(_item) ? AppTheme.gold : Colors.white,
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
          SliverToBoxAdapter(child: _info(context, history)),
          if (_loading)
            const SliverToBoxAdapter(
              child: SizedBox(height: 160, child: LoadingView(text: '正在取剧集…')),
            )
          else if (_error != null)
            SliverToBoxAdapter(
              child: SizedBox(height: 160, child: ErrorView(message: _error!, onRetry: _load)),
            )
          else ...[
            if (_lines.length > 1) SliverToBoxAdapter(child: _lineBar()),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                child: Row(
                  children: [
                    const Text('选集', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                    const SizedBox(width: 8),
                    Text(
                      _lines.isEmpty ? '' : '共 ${_lines[_lineIndex.clamp(0, _lines.length - 1)].episodes.length} 集',
                      style: const TextStyle(fontSize: 12, color: AppTheme.textDim),
                    ),
                    const Spacer(),
                    if (history != null)
                      GestureDetector(
                        onTap: () => _play(episodeIndex: history.episodeIndex),
                        child: Row(
                          children: [
                            const Icon(Icons.play_circle_fill, size: 16, color: AppTheme.gold),
                            const SizedBox(width: 4),
                            Text('继续 ${history.episodeName}', style: const TextStyle(fontSize: 12, color: AppTheme.gold)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            _episodeGrid(history),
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

  Widget _info(BuildContext context, HistoryEntry? history) {
    final meta = [
      if (_item.year.isNotEmpty) _item.year,
      if (_item.area.isNotEmpty) _item.area,
      if (_item.typeName.isNotEmpty) _item.typeName,
      if (_item.lang.isNotEmpty) _item.lang,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _item.name,
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: Colors.white, height: 1.2),
          ),
          const SizedBox(height: 6),
          if (meta.isNotEmpty)
            Text(meta, style: const TextStyle(fontSize: 12.5, color: AppTheme.textDim)),
          if (_item.remarks.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppTheme.gold.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(6),
              ),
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
                  child: Text(
                    _descExpanded ? '收起' : '展开',
                    style: const TextStyle(fontSize: 12, color: AppTheme.gold),
                  ),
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
                history == null ? '立即播放' : '继续观看 · ${history.episodeName}',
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
                  Text(line.name, style: TextStyle(fontSize: 12, color: selected ? AppTheme.gold : Colors.white70)),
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
                setState(() {
                  _lineIndex = i;
                });
              },
            ),
          );
        },
      ),
    );
  }

  Widget _episodeGrid(HistoryEntry? history) {
    if (_lines.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final line = _lines[_lineIndex.clamp(0, _lines.length - 1)];
    final watched = history?.lineIndex == _lineIndex ? history?.episodeIndex ?? -1 : -1;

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
