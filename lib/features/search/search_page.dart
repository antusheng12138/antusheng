import 'package:flutter/material.dart';

import '../../core/cms_api.dart';
import '../../core/models.dart';
import '../../core/sources.dart';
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
          if (!mounted || token != _searchToken) return;
          setState(() {
            if (page.items.isNotEmpty) _results[site.key] = page.items;
            _done++;
          });
        } catch (_) {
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

  @override
  Widget build(BuildContext context) {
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
                    Text(
                      '「$_keyword」',
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _searching ? '已搜 $_done/$_total 个源' : '$totalHits 个结果 · 来自 ${_results.length} 个源',
                      style: const TextStyle(color: AppTheme.textDim, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            Expanded(child: _body(totalHits)),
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

  Widget _body(int totalHits) {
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

    final keys = _results.keys.toList();
    return ListView.builder(
      padding: const EdgeInsets.only(top: 6, bottom: 80),
      itemCount: keys.length + 1,
      itemBuilder: (context, i) {
        if (i == keys.length) {
          return _failed.isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                  child: Text(
                    '${_failed.length} 个源没响应（可能挂了，可在设置里关掉）',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textDim),
                  ),
                );
        }
        final key = keys[i];
        final items = _results[key]!;
        final site = SourceRepo.I.byKey(key);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
              child: Row(
                children: [
                  Container(width: 3, height: 13, color: AppTheme.gold, margin: const EdgeInsets.only(right: 7)),
                  Text(site?.name ?? key, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Colors.white)),
                  const SizedBox(width: 6),
                  Text('${items.length} 条', style: const TextStyle(fontSize: 11, color: AppTheme.textDim)),
                ],
              ),
            ),
            SizedBox(
              height: 208,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 11),
                itemBuilder: (_, j) {
                  final item = items[j];
                  return SizedBox(
                    width: 108,
                    child: PosterCard(
                      item: item,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => DetailPage(item: item)),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _suggestions() {
    const hot = ['无双', '庆余年', '漫长的季节', '狂飙', '三体', '隐入尘烟', '流浪地球', '周处除三害'];
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 40),
      children: [
        const SizedBox(height: 4),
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
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('小提示', style: TextStyle(color: AppTheme.gold, fontSize: 12.5, fontWeight: FontWeight.w700)),
              SizedBox(height: 6),
              Text(
                '搜索会同时问多个采集源，每个源的片源质量不一样，点进去看到剧集列表后可以换线路。',
                style: TextStyle(color: AppTheme.textDim, fontSize: 11.5, height: 1.6),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
