import 'package:flutter/material.dart';

import '../../core/cms_api.dart';
import '../../core/health.dart';
import '../../core/models.dart';
import '../../core/sources.dart';
import '../../core/store.dart';
import '../../theme.dart';
import '../../widgets/poster_card.dart';
import '../../widgets/state_views.dart';
import '../detail/detail_page.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();

  String _keyword = '';
  bool _searching = false;
  int _done = 0;
  int _total = 0;
  final Map<String, List<VideoItem>> _results = {};
  final Map<String, String> _failed = {};
  int _searchToken = 0;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _search([String? kw]) async {
    final keyword = (kw ?? _controller.text).trim();
    if (keyword.isEmpty) return;
    _focus.unfocus();
    _controller.text = keyword;
    Store.I.addSearchHistory(keyword);

    final token = ++_searchToken;
    final sites = SourceRepo.I.enabled.where((s) => s.searchable).toList()
      ..sort((a, b) => (b.live ? 1 : 0).compareTo(a.live ? 1 : 0));
    final targets = sites.take(20).toList();

    setState(() {
      _keyword = keyword;
      _searching = true;
      _results.clear();
      _failed.clear();
      _done = 0;
      _total = targets.length;
    });

    final queue = [...targets];
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final site = queue.removeAt(0);
        if (token != _searchToken) return;
        try {
          final page = await CmsClient(site).search(keyword);
          HealthStore.I.markOk(site.key, 0);
          if (!mounted || token != _searchToken) return;
          setState(() {
            if (page.items.isNotEmpty) _results[site.key] = page.items;
            _done++;
          });
        } catch (_) {
          HealthStore.I.markFail(site.key);
          if (!mounted || token != _searchToken) return;
          setState(() {
            _failed[site.key] = '请求失败';
            _done++;
          });
        }
      }
    }

    await Future.wait(List.generate(6, (_) => worker()));
    if (!mounted || token != _searchToken) return;
    setState(() => _searching = false);
  }

  /// 按片名+年份把各源结果合并成聚合卡片。
  List<AggregateItem> _aggregate() {
    final map = <String, List<VideoItem>>{};
    for (final list in _results.values) {
      for (final v in list) {
        map.putIfAbsent(v.videoKey, () => []).add(v);
      }
    }
    final items = map.values.map((group) {
      final first = group.first;
      final pic = group.map((e) => e.pic).firstWhere(
            (p) => p.trim().isNotEmpty,
            orElse: () => '',
          );
      return AggregateItem(
        name: first.name,
        year: first.year,
        pic: pic,
        sources: group,
      );
    }).toList()
      ..sort((a, b) => b.sourceCount.compareTo(a.sourceCount));
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final aggs = _aggregate();
    final totalHits = _results.values.fold<int>(0, (sum, e) => sum + e.length);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focus,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _search(),
                      decoration: InputDecoration(
                        hintText: '搜片名·演员·关键词',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20, color: AppTheme.textDim),
                        suffixIcon: _controller.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => setState(_controller.clear),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.gold,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                    onPressed: _searching ? null : _search,
                    child: const Text('搜索'),
                  ),
                ],
              ),
            ),
            if (_searching) _progressBar(),
            if (_searching || totalHits > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
                child: Row(
                  children: [
                    Text('「$_keyword」', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 6),
                    Text(
                      _searching
                          ? '已搜 $_done/$_total 个源'
                          : '${aggs.length} 部片 · 来自 ${_results.length} 个源',
                      style: const TextStyle(color: AppTheme.textDim, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            Expanded(child: _body(aggs, totalHits)),
          ],
        ),
      ),
    );
  }

  Widget _progressBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: _total == 0 ? null : _done / _total,
          minHeight: 2.5,
          backgroundColor: Colors.white12,
          valueColor: const AlwaysStoppedAnimation(AppTheme.gold),
        ),
      ),
    );
  }

  Widget _body(List<AggregateItem> aggs, int totalHits) {
    if (_keyword.isEmpty) {
      return _suggestions();
    }
    if (totalHits == 0 && !_searching) {
      return EmptyView(
        text: '所有源都没搜到「$_keyword」',
        hint: '换个名字试试，或者到「设置 → 源管理」多开几个源',
        action: FilledButton.tonal(onPressed: () => _search(), child: const Text('再搜一次')),
      );
    }

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 14,
              crossAxisSpacing: 11,
              childAspectRatio: 0.52,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                final agg = aggs[i];
                return Stack(
                  children: [
                    PosterCard(
                      item: agg.sources.first,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => DetailPage(item: agg.sources.first, sources: agg.sources),
                        ),
                      ),
                    ),
                    if (agg.sourceCount > 1)
                      Positioned(
                        right: 6,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppTheme.gold.withValues(alpha: 0.5)),
                          ),
                          child: Text(
                            '${agg.sourceCount} 源',
                            style: const TextStyle(fontSize: 9.5, color: AppTheme.gold, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                );
              },
              childCount: aggs.length,
            ),
          ),
        ),
        if (_failed.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
              child: Text(
                '${_failed.length} 个源没响应（可能挂了，可在源管理里测活）',
                style: const TextStyle(fontSize: 11, color: AppTheme.textDim),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 90)),
      ],
    );
  }

  Widget _suggestions() {
    const hot = ['无双', '庆余年', '漫长的季节', '狂飙', '三体', '周处除三害', '流浪地球', '隐入尘烟'];
    final history = Store.I.searchHistory;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 40),
      children: [
        if (history.isNotEmpty) ...[
          Row(
            children: [
              const Text('搜索历史', style: TextStyle(color: AppTheme.textDim, fontSize: 12)),
              const Spacer(),
              GestureDetector(
                onTap: () => Store.I.clearSearchHistory(),
                child: const Text('清空', style: TextStyle(color: AppTheme.textDim, fontSize: 11)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: history
                .map((k) => InputChip(
                      label: Text(k, style: const TextStyle(fontSize: 12)),
                      deleteIcon: const Icon(Icons.close, size: 13),
                      deleteIconColor: AppTheme.textDim,
                      onDeleted: () => Store.I.removeSearchHistory(k),
                      onPressed: () => _search(k),
                    ))
                .toList(),
          ),
          const SizedBox(height: 24),
        ],
        const Text('不知道看什么？试试这些', style: TextStyle(color: AppTheme.textDim, fontSize: 12)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 9,
          runSpacing: 9,
          children: hot
              .map((e) => ActionChip(
                    label: Text(e),
                    onPressed: () => _search(e),
                  ))
              .toList(),
        ),
        const SizedBox(height: 30),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(14)),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('小提示', style: TextStyle(color: AppTheme.gold, fontSize: 12.5, fontWeight: FontWeight.w700)),
              SizedBox(height: 6),
              Text(
                '搜索会同时问多个采集源，同名影片会合并成一张卡；点进去能看到所有源的线路，换源不丢进度。',
                style: TextStyle(color: AppTheme.textDim, fontSize: 11.5, height: 1.6),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
