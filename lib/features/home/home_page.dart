import 'package:flutter/material.dart';

import '../../core/cms_api.dart';
import '../../core/health.dart';
import '../../core/models.dart';
import '../../core/sources.dart';
import '../../theme.dart';
import '../../widgets/poster_card.dart';
import '../../widgets/state_views.dart';
import '../category/category_page.dart';
import '../detail/detail_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final ScrollController _scroll = ScrollController();

  Site? _site;
  List<VideoItem> _items = [];
  List<VodClass> _classes = [];
  int _page = 1;
  int _pageCount = 1;
  bool _loading = true;
  bool _loadingMore = false;
  bool _showTop = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    SourceRepo.I.addListener(_onSourcesChanged);
    _bootstrap();
  }

  @override
  void dispose() {
    SourceRepo.I.removeListener(_onSourcesChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _onSourcesChanged() {
    if (!mounted) return;
    final cur = _site;
    if (cur == null || !SourceRepo.I.isEnabled(cur)) {
      setState(() => _site = null);
      _bootstrap();
    }
  }

  Future<void> _bootstrap() async {
    if (SourceRepo.I.enabled.isEmpty) {
      setState(() {
        _loading = false;
        _error = '还没有可用的源，去「设置 → 源管理」看看';
      });
      return;
    }
    final site = _site ?? _pickDefaultSite();
    setState(() => _site = site);
    await _load(reset: true);
  }

  Site _pickDefaultSite() {
    final enabled = SourceRepo.I.enabled;
    // 优先可用、可搜索、非代理的直连站。
    final direct = enabled.where((s) => s.live && !s.api.contains('cfkua')).toList();
    if (direct.isNotEmpty) return direct.first;
    final live = enabled.where((s) => s.live).toList();
    if (live.isNotEmpty) return live.first;
    return enabled.first;
  }

  Future<void> _load({required bool reset}) async {
    final site = _site;
    if (site == null) return;

    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _items = [];
        _page = 1;
        _pageCount = 1;
        _classes = [];
      });
    } else {
      if (_loadingMore || _page >= _pageCount) return;
      setState(() => _loadingMore = true);
    }

    try {
      final page = await CmsClient(site).list(page: reset ? 1 : _page + 1);
      if (!mounted) return;
      HealthStore.I.markOk(site.key, 0);
      setState(() {
        if (reset) {
          _items = page.items;
          _classes = page.classes;
        } else {
          _items = [..._items, ...page.items];
        }
        _page = page.page;
        _pageCount = page.pageCount <= 0 ? 1 : page.pageCount;
        _loading = false;
        _loadingMore = false;
        _error = page.items.isEmpty ? '「${site.name}」没有返回数据，换个源试试' : null;
      });
    } catch (e) {
      if (!mounted) return;
      HealthStore.I.markFail(site.key);
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = '「${site.name}」接口不可用，换个源试试';
      });
    }
  }

  void _onScroll() {
    final offset = _scroll.position.pixels;
    final shouldShow = offset > 600;
    if (shouldShow != _showTop) setState(() => _showTop = shouldShow);
    if (offset > _scroll.position.maxScrollExtent - 400) {
      if (!_loading && !_loadingMore) _load(reset: false);
    }
  }

  Future<void> _switchSite() async {
    final picked = await showModalBottomSheet<Site>(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => const _SitePickerSheet(),
    );
    if (picked != null && mounted) {
      setState(() {
        _site = picked;
      });
      await _load(reset: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            RefreshIndicator(
          color: AppTheme.gold,
          backgroundColor: AppTheme.surface,
          onRefresh: () => _load(reset: true),
          child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            slivers: [
              SliverToBoxAdapter(child: _header()),
              if (_classes.isNotEmpty) SliverToBoxAdapter(child: _classBar()),
              if (_loading)
                const SliverFillRemaining(hasScrollBody: false, child: LoadingView(text: '正在从源站取片单…'))
              else if (_error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: ErrorView(message: _error!, onRetry: () => _load(reset: true)),
                )
              else
                _grid(),
              const SliverToBoxAdapter(child: SizedBox(height: 90)),
            ],
          ),
            ),
            if (_showTop)
              Positioned(
                right: 16,
                bottom: 24,
                child: FloatingActionButton.small(
                  backgroundColor: AppTheme.surfaceHigh,
                  foregroundColor: AppTheme.gold,
                  onPressed: () => _scroll.animateTo(0, duration: const Duration(milliseconds: 320), curve: Curves.easeOut),
                  child: const Icon(Icons.vertical_align_top_rounded),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _today() {
    final now = DateTime.now();
    const wd = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return '${now.month}月${now.day}日 ${wd[now.weekday - 1]} · 在好多源里找一部好片';
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('安徒生', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 1, color: Colors.white)),
                const SizedBox(height: 2),
                Text(_today(), style: const TextStyle(fontSize: 12, color: AppTheme.textDim)),
              ],
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: _switchSite,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.surfaceHigh,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  const Icon(Icons.dns_outlined, size: 15, color: AppTheme.gold),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: Text(
                      _site?.name ?? '选源',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: Colors.white),
                    ),
                  ),
                  const Icon(Icons.unfold_more, size: 15, color: AppTheme.textDim),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _classBar() {
    final tops = _classes.where((c) => c.isTop).toList();
    final list = (tops.isEmpty ? _classes : tops).take(14).toList();
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: list.map((c) => _classChip(c)).toList(),
      ),
    );
  }

  Widget _classChip(VodClass c) {
    return Padding(
      padding: const EdgeInsets.only(right: 8, top: 6, bottom: 6),
      child: ActionChip(
        label: Text(c.name),
        onPressed: () {
          final site = _site;
          if (site == null) return;
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => CategoryPage(site: site, category: c)),
          );
        },
      ),
    );
  }

  Widget _grid() {
    if (_items.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyView(
          text: '这里空空的',
          hint: '当前源没给数据，右上角换个源',
          action: FilledButton.tonal(onPressed: _switchSite, child: const Text('换个源')),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 14,
          crossAxisSpacing: 11,
          childAspectRatio: 0.52,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) {
            final item = _items[i];
            return PosterCard(
              item: item,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => DetailPage(item: item)),
              ),
            );
          },
          childCount: _items.length,
        ),
      ),
    );
  }
}

class _SitePickerSheet extends StatefulWidget {
  const _SitePickerSheet();

  @override
  State<_SitePickerSheet> createState() => _SitePickerSheetState();
}

class _SitePickerSheetState extends State<_SitePickerSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final sites = SourceRepo.I.enabled.where((s) {
      if (_q.isEmpty) return true;
      return s.name.toLowerCase().contains(_q.toLowerCase());
    }).toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.62,
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.symmetric(vertical: 10),
              width: 36,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                onChanged: (v) => setState(() => _q = v),
                decoration: const InputDecoration(
                  hintText: '搜索源名称',
                  prefixIcon: Icon(Icons.search, size: 20),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ListView.separated(
                itemCount: sites.length,
                separatorBuilder: (_, __) => const Divider(height: 1, indent: 16, endIndent: 16),
                itemBuilder: (_, i) {
                  final s = sites[i];
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      s.live ? Icons.check_circle : Icons.help_outline,
                      size: 18,
                      color: s.live ? AppTheme.gold : AppTheme.textDim,
                    ),
                    title: Text(s.name, style: const TextStyle(fontSize: 14)),
                    subtitle: Text(
                      s.api.replaceFirst(RegExp(r'^https?://'), ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppTheme.textDim),
                    ),
                    onTap: () => Navigator.of(context).pop(s),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
