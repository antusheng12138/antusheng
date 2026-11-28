import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/sources.dart';
import '../../core/store.dart';
import '../../theme.dart';
import '../../widgets/poster_card.dart';
import '../../widgets/state_views.dart';
import '../detail/detail_page.dart';

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Store.I,
          builder: (context, _) {
            final history = Store.I.history;
            final favorites = Store.I.favorites;

            return CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Row(
                      children: [
                        const Text('片库', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
                        const Spacer(),
                        if (history.isNotEmpty)
                          TextButton(
                            onPressed: () => _confirmClear(context),
                            child: const Text('清空历史', style: TextStyle(fontSize: 12, color: AppTheme.textDim)),
                          ),
                      ],
                    ),
                  ),
                ),
                if (history.isNotEmpty) ...[
                  const SliverToBoxAdapter(child: SectionTitle('继续观看')),
                  SliverToBoxAdapter(child: _historyList(context, history)),
                ],
                const SliverToBoxAdapter(child: SectionTitle('我的收藏')),
                if (favorites.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: EmptyView(text: '还没有收藏', hint: '详情页右上角的心形按钮\n看到喜欢的片就收一下'),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: (MediaQuery.of(context).size.width / 118).floor().clamp(3, 6),
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 11,
                        childAspectRatio: 0.52,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, i) {
                          final item = favorites[i];
                          return PosterCard(
                            item: item,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => DetailPage(item: item)),
                            ),
                          );
                        },
                        childCount: favorites.length,
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 90)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _historyList(BuildContext context, List<HistoryEntry> history) {
    return SizedBox(
      height: 118,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: history.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          final h = history[i];
          final pic = SourceRepo.I.imageUrl(VideoItem(
            siteKey: h.siteKey,
            siteName: h.siteName,
            id: h.videoId,
            name: h.name,
            pic: h.pic,
          ));

          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DetailPage(
                  item: VideoItem(
                    siteKey: h.siteKey,
                    siteName: h.siteName,
                    id: h.videoId,
                    name: h.name,
                    pic: h.pic,
                  ),
                ),
              ),
            ),
            child: Container(
              width: 250,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 64,
                      height: 96,
                      child: pic.isEmpty
                          ? Container(color: AppTheme.surfaceHigh)
                          : CachedNetworkImage(imageUrl: pic, fit: BoxFit.cover, errorWidget: (_, __, ___) => Container(color: AppTheme.surfaceHigh)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(h.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white)),
                        const SizedBox(height: 4),
                        Text(h.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppTheme.textDim)),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: h.progress,
                            minHeight: 3,
                            backgroundColor: Colors.white12,
                            valueColor: const AlwaysStoppedAnimation(AppTheme.gold),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '已看 ${(h.progress * 100).toStringAsFixed(0)}%',
                          style: const TextStyle(fontSize: 10, color: AppTheme.textDim),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('清空观看历史？', style: TextStyle(fontSize: 16)),
        content: const Text('只删除本机的记录，收藏不受影响。', style: TextStyle(fontSize: 13, color: AppTheme.textDim)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('清空', style: TextStyle(color: AppTheme.danger))),
        ],
      ),
    );
    if (ok == true) await Store.I.clearHistory();
  }
}
