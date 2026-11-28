import 'package:flutter/material.dart';

import '../../core/health.dart';
import '../../core/sources.dart';
import '../../theme.dart';
import '../../widgets/state_views.dart';

class SourceManagePage extends StatefulWidget {
  const SourceManagePage({super.key});

  @override
  State<SourceManagePage> createState() => _SourceManagePageState();
}

class _SourceManagePageState extends State<SourceManagePage> {
  String _q = '';
  bool _busy = false;

  Future<void> _checkAll() async {
    setState(() => _busy = true);
    await HealthStore.I.checkAll(SourceRepo.I.enabled);
    if (mounted) setState(() => _busy = false);
  }

  String _healthLine(String siteKey) {
    final h = HealthStore.I.of(siteKey);
    if (h == null || h.neverChecked) return '没测过';
    return HealthStore.describe(h);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new, size: 18), onPressed: () => Navigator.pop(context)),
        title: const Text('源管理', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: '全部测活',
            onPressed: _busy ? null : _checkAll,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.gold))
                : const Icon(Icons.network_check, size: 20),
          ),
          IconButton(
            tooltip: '从配置地址导入',
            onPressed: _busy ? null : () => _importRemote(context),
            icon: const Icon(Icons.add_link, size: 20),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([SourceRepo.I, HealthStore.I]),
        builder: (context, _) {
          final all = SourceRepo.I.all.where((s) {
            if (_q.isEmpty) return true;
            return s.name.toLowerCase().contains(_q.toLowerCase()) || s.api.toLowerCase().contains(_q.toLowerCase());
          }).toList()
            ..sort((a, b) {
              final la = SourceRepo.I.isEnabled(a) ? 1 : 0;
              final lb = SourceRepo.I.isEnabled(b) ? 1 : 0;
              if (la != lb) return lb - la;
              return a.name.compareTo(b.name);
            });

          final enabled = SourceRepo.I.enabledCount;
          final total = SourceRepo.I.all.length;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  onChanged: (v) => setState(() => _q = v),
                  decoration: const InputDecoration(hintText: '搜索源名称或域名', prefixIcon: Icon(Icons.search, size: 20)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Text('启用 $enabled / $total', style: const TextStyle(fontSize: 12, color: AppTheme.textDim)),
                    const Spacer(),
                    TextButton(
                      onPressed: () async {
                        for (final s in SourceRepo.I.all) {
                          if (!SourceRepo.I.isEnabled(s)) await SourceRepo.I.setEnabled(s, true);
                        }
                      },
                      child: const Text('全部开启', style: TextStyle(fontSize: 12)),
                    ),
                    TextButton(
                      onPressed: () async {
                        for (final s in SourceRepo.I.all) {
                          if (SourceRepo.I.isEnabled(s)) await SourceRepo.I.setEnabled(s, false);
                        }
                      },
                      child: const Text('全部关闭', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: all.isEmpty
                    ? const EmptyView(text: '没有匹配的源')
                    : ListView.builder(
                        itemCount: all.length,
                        itemBuilder: (context, i) {
                          final site = all[i];
                          final enabled = SourceRepo.I.isEnabled(site);
                          final isRemote = SourceRepo.I.isRemote(site);
                          return SwitchListTile(
                            value: enabled,
                            activeColor: AppTheme.gold,
                            onChanged: (v) => SourceRepo.I.setEnabled(site, v),
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    site.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 13.5, color: enabled ? Colors.white : Colors.white38),
                                  ),
                                ),
                                if (isRemote)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(color: AppTheme.gold.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(4)),
                                      child: const Text('远程', style: TextStyle(fontSize: 9, color: AppTheme.gold)),
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  site.api.replaceFirst(RegExp(r'^https?://'), ''),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 10.5, color: AppTheme.textDim),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Icon(
                                      HealthStore.I.of(site.key)?.healthy == true
                                          ? Icons.circle
                                          : (HealthStore.I.of(site.key)?.neverChecked ?? true ? Icons.circle_outlined : Icons.circle),
                                      size: 7,
                                      color: HealthStore.I.of(site.key)?.healthy == true
                                          ? const Color(0xFF5BC98C)
                                          : (HealthStore.I.of(site.key)?.neverChecked ?? true ? AppTheme.textDim : AppTheme.danger),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(_healthLine(site.key), style: const TextStyle(fontSize: 10, color: AppTheme.textDim)),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _importRemote(BuildContext context) async {
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('配置地址', style: TextStyle(fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(hintText: 'https://raw.githubusercontent.com/.../zytvbox.json'),
            ),
            const SizedBox(height: 10),
            const Text(
              '支持 TVBox / LibreTV / 追影 配置，或直接贴 GitHub 文件页链接（会自动转 Raw）。'
              '需要每项带 api 或 url 字段，会导入其中的苹果CMS采集源。',
              style: TextStyle(fontSize: 11, color: AppTheme.textDim, height: 1.5),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.gold, foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (url == null || url.isEmpty || !mounted) return;
    FocusScope.of(context).unfocus();

    setState(() => _busy = true);
    try {
      final n = await SourceRepo.I.addRemoteConfig(url);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(n > 0 ? '导入成功，新增 $n 个源' : '这些源都已经在列表里了，没有新增')),
      );
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败：$msg'), duration: const Duration(seconds: 5)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
