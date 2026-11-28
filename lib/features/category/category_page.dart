import 'package:flutter/material.dart';

import '../../core/cms_api.dart';
import '../../core/models.dart';
import '../../theme.dart';
import '../../widgets/poster_card.dart';
import '../../widgets/state_views.dart';
import '../detail/detail_page.dart';

/// 分类浏览页：按站内分类翻片单，支持二级分类。
class CategoryPage extends StatefulWidget {
  final Site site;
  final VodClass category;

  const CategoryPage({super.key, required this.site, required this.category});

  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  final ScrollController _scroll = ScrollController();

  List<VideoItem> _items = [];
  List<VodClass> _subs = [];
  String? _tid;
  int _page = 1;
  int _pageCount = 1;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({required bool reset}) async {
    if (!reset && (_loadingMore || _page >= _pageCount)) return;
    setState(() {
      if (reset) {
        _loading = true;
        _error = null;
        _items = [];
        _page = 1;
        _pageCount = 1;
      } else {
        _loadingMore = true;
      }
    });

    try {
      final page = await CmsClient(widget.site).list(
        page: reset ? 1 : _page + 1,
        tid: _tid ?? widget.category.id,
      );
      if (!mounted) return;
      setState(() {
        if (reset) {
          _items = page.items;
          // 二级分类：pid 指向当前分类
          _subs = page.classes.where((c) => c.pid.toString() == widget.category.id).toList();
        } else {
          _items = [..._items, ...page.items];
        }
        _page = page.page;
        _pageCount = page.pageCount <= 0 ? 1 : page.pageCount;
        _loading = false;
        _loadingMore = false;
        _error = page.items.isEmpty ? '这个分类暂时没片，换个分类试试' : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = '「${widget.site.name}」这个分类加载失败';
      });
    }
  }

  void _onScroll() {
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 500) {
      if (!_loading && !_loadingMore) _load(reset: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new, size: 18), onPressed: () => Navigator.pop(context)),
        title: Text(widget.category.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      ),
      body: Column(
        children: [
          if (_subs.isNotEmpty)
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _subChip(null, '全部'),
                  ..._subs.map((c) => _subChip(c.id, c.name)),
                ],
              ),
            ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _subChip(String? id, String name) {
    final selected = _tid == id;
    return Padding(
      padding: const EdgeInsets.only(right: 8, top: 6, bottom: 6),
      child: ChoiceChip(
        label: Text(name),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) {
          if (_tid == id) return;
          setState(() => _tid = id);
          _load(reset: true);
        },
      ),
    );
  }

  Widget _body() {
    if (_loading) return const LoadingView(text: '正在取分类片单…');
    if (_error != null) {
      return ErrorView(message: _error!, onRetry: () => _load(reset: true));
    }
    if (_items.isEmpty) return const EmptyView(text: '这个分类空空的');

    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 14,
        crossAxisSpacing: 11,
        childAspectRatio: 0.52,
      ),
      itemCount: _items.length + (_loadingMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= _items.length) {
          return const Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.gold)));
        }
        final item = _items[i];
        return PosterCard(
          item: item,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => DetailPage(item: item)),
          ),
        );
      },
    );
  }
}
