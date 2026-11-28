import 'package:flutter/material.dart';

import '../../core/sources.dart';
import '../../core/store.dart';
import '../../theme.dart';
import 'source_manage_page.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([Store.I, SourceRepo.I]),
          builder: (context, _) {
            return ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 90),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 2),
                  child: Text('设置', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
                const SizedBox(height: 8),
                _group('源'),
                _tile(
                  context,
                  icon: Icons.dns_outlined,
                  title: '源管理',
                  subtitle: '已启用 ${SourceRepo.I.enabledCount} / ${SourceRepo.I.all.length} 个采集源',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SourceManagePage())),
                ),
                _group('播放'),
                SwitchListTile(
                  value: Store.I.autoNext,
                  onChanged: (v) => Store.I.setAutoNext(v),
                  title: const Text('自动连播', style: TextStyle(fontSize: 14)),
                  subtitle: const Text('一集播完自动下一集', style: TextStyle(fontSize: 11.5, color: AppTheme.textDim)),
                  activeColor: AppTheme.gold,
                ),
                SwitchListTile(
                  value: Store.I.rememberPosition,
                  onChanged: (v) => Store.I.setRememberPosition(v),
                  title: const Text('记住播放进度', style: TextStyle(fontSize: 14)),
                  subtitle: const Text('下次打开从上次看到的地方继续', style: TextStyle(fontSize: 11.5, color: AppTheme.textDim)),
                  activeColor: AppTheme.gold,
                ),
                ListTile(
                  leading: const Icon(Icons.speed, size: 20),
                  title: const Text('默认倍速', style: TextStyle(fontSize: 14)),
                  subtitle: Text('${Store.I.speed}x', style: const TextStyle(fontSize: 11.5, color: AppTheme.textDim)),
                  trailing: const Icon(Icons.chevron_right, size: 18, color: AppTheme.textDim),
                  onTap: () => _pickSpeed(context),
                ),
                _group('本机数据'),
                ListTile(
                  leading: const Icon(Icons.history, size: 20),
                  title: const Text('清空观看历史', style: TextStyle(fontSize: 14)),
                  onTap: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (_) => AlertDialog(
                        backgroundColor: AppTheme.surface,
                        title: const Text('清空观看历史？', style: TextStyle(fontSize: 16)),
                        content: const Text('只删除本机的进度记录，收藏不受影响。', style: TextStyle(fontSize: 13, color: AppTheme.textDim)),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('清空', style: TextStyle(color: AppTheme.danger))),
                        ],
                      ),
                    );
                    if (ok != true) return;
                    await Store.I.clearHistory();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('历史已清空')));
                    }
                  },
                ),
                _group('关于'),
                const ListTile(
                  leading: Icon(Icons.info_outline, size: 20),
                  title: Text('版本', style: TextStyle(fontSize: 14)),
                  trailing: Text('1.0.0', style: TextStyle(fontSize: 12, color: AppTheme.textDim)),
                ),
                ListTile(
                  leading: const Icon(Icons.gavel_outlined, size: 20),
                  title: const Text('免责声明', style: TextStyle(fontSize: 14)),
                  trailing: const Icon(Icons.chevron_right, size: 18, color: AppTheme.textDim),
                  onTap: () => _showDisclaimer(context),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 26, 20, 0),
                  child: Text(
                    '安徒生 · 聚合公开采集接口\n内容版权归各源站所有，本 App 不存储任何视频资源',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 10.5, height: 1.7, color: AppTheme.textDim),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _group(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
      child: Text(title, style: const TextStyle(fontSize: 11.5, color: AppTheme.gold, fontWeight: FontWeight.w700, letterSpacing: 1)),
    );
  }

  Widget _tile(BuildContext context,
      {required IconData icon, required String title, String? subtitle, VoidCallback? onTap}) {
    return ListTile(
      leading: Icon(icon, size: 20),
      title: Text(title, style: const TextStyle(fontSize: 14)),
      subtitle: subtitle == null ? null : Text(subtitle, style: const TextStyle(fontSize: 11.5, color: AppTheme.textDim)),
      trailing: const Icon(Icons.chevron_right, size: 18, color: AppTheme.textDim),
      onTap: onTap,
    );
  }

  Future<void> _pickSpeed(BuildContext context) async {
    const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(padding: EdgeInsets.all(14), child: Text('默认倍速', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600))),
            ...speeds.map((s) => ListTile(
                  dense: true,
                  title: Text('${s}x'),
                  trailing: Store.I.speed == s ? const Icon(Icons.check, color: AppTheme.gold, size: 18) : null,
                  onTap: () async {
                    await Store.I.setSpeed(s);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                )),
          ],
        ),
      ),
    );
  }

  void _showDisclaimer(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('免责声明', style: TextStyle(fontSize: 16)),
        content: const Text(
          '本 App 本身不提供、不存储任何影视内容，只把公开的苹果CMS采集接口聚合起来做展示与播放。\n\n'
          '所有视频的版权归原站方所有。请仅用于个人学习与测试，不要传播或商用。\n\n'
          '如某个源侵犯了你的权益，在「源管理」里关掉它即可。',
          style: TextStyle(fontSize: 12.5, height: 1.7, color: AppTheme.textDim),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('知道了'))],
      ),
    );
  }
}
