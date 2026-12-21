import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/config/ai_config.dart';
import '../../core/constants/app_constants.dart';
import '../../core/responsive/app_layout.dart';
import '../../data/services/ai_service.dart';
import '../../providers/auth_provider.dart';
import '../../providers/document_provider.dart';
import '../../providers/theme_provider.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: AppLayout.isPhone(context)
          ? const EdgeInsets.fromLTRB(16, 12, 16, 16)
          : const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('设置',
              style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface)),
          const SizedBox(height: 16),
          Expanded(
            child: ListView(
              children: [
                _section(context, '外观'),
                const _AppearanceSettings(),
                const SizedBox(height: 20),
                _section(context, '文稿分类'),
                const _CategorySettings(),
                const SizedBox(height: 20),
                _section(context, '标签'),
                const _TagSettings(),
                const SizedBox(height: 20),
                _section(context, '账号'),
                const _AccountSettings(),
                const SizedBox(height: 20),
                _section(context, 'AI 写作助手'),
                const _AiSettingsCard(),
                const SizedBox(height: 24),
                Center(
                  child: Text('Write · 智能写作助手  v${AppConstants.version}',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 2),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 15,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(title,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface)),
        ],
      ),
    );
  }
}

class _AppearanceSettings extends StatelessWidget {
  const _AppearanceSettings();

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: theme.isDark,
              onChanged: (_) => theme.toggleDark(),
              title: const Text('深色模式'),
              subtitle: const Text('夜间写作更护眼'),
              secondary: Icon(
                  theme.isDark ? Icons.dark_mode : Icons.light_mode),
            ),
            const Divider(),
            const SizedBox(height: 8),
            const Text('主题色',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: AppColors.presets.map((p) {
                final selected = theme.seed.toARGB32() == p.color.toARGB32();
                return Tooltip(
                  message: p.name,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => theme.setSeed(p.color),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: p.color,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected
                              ? scheme.onSurface
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: selected
                          ? const Icon(Icons.check,
                              color: Colors.white, size: 20)
                          : null,
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Text('自定义',
                    style: TextStyle(fontSize: 13)),
                Expanded(
                  child: Slider(
                    value: HSLColor.fromColor(theme.seed).hue,
                    min: 0,
                    max: 360,
                    onChanged: (h) {
                      final s = HSLColor.fromColor(theme.seed).saturation;
                      final l = HSLColor.fromColor(theme.seed).lightness;
                      theme.setSeed(
                          HSLColor.fromAHSL(1, h, s, l).toColor());
                    },
                  ),
                ),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: theme.seed,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CategorySettings extends StatelessWidget {
  const _CategorySettings();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DocumentProvider>();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (provider.categories.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('还没有分类',
                    style: TextStyle(color: scheme.onSurfaceVariant)),
              ),
            ...provider.categories.map((c) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: CircleAvatar(
                      radius: 8, backgroundColor: Color(c.color)),
                  title: Text(c.name),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: () => provider.deleteCategory(c.id!),
                  ),
                )),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _addCategory(context),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('新增分类'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addCategory(BuildContext context) async {
    final ctrl = TextEditingController();
    Color color = AppColors.presets.first.color;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('新增分类'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: '分类名称'),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                children: AppColors.presets.map((p) {
                  final sel = color.toARGB32() == p.color.toARGB32();
                  return InkWell(
                    onTap: () => setState(() => color = p.color),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: p.color,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: sel ? Colors.black : Colors.transparent,
                            width: 2),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('确定')),
          ],
        ),
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty && context.mounted) {
      await context
          .read<DocumentProvider>()
          .addCategory(ctrl.text.trim(), color);
    }
  }
}

class _TagSettings extends StatelessWidget {
  const _TagSettings();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DocumentProvider>();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (provider.tags.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('还没有标签',
                    style: TextStyle(color: scheme.onSurfaceVariant)),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: provider.tags
                  .map((t) => Chip(
                        label: Text(t.name),
                        onDeleted: () => provider.deleteTag(t.id!),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _addTag(context),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('新增标签'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addTag(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新增标签'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: '标签名'),
          onSubmitted: (_) => Navigator.pop(ctx, true),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确定')),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty && context.mounted) {
      await context.read<DocumentProvider>().addTag(ctrl.text.trim());
    }
  }
}

class _AccountSettings extends StatelessWidget {
  const _AccountSettings();

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: scheme.primary.withValues(alpha: 0.15),
                  child: Icon(Icons.person, color: scheme.primary),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(auth.user?.username ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                      Text('账号 ID：${_short(auth.user?.id ?? '')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (AppLayout.isPhone(context))
                  IconButton(
                    tooltip: '退出登录',
                    icon: const Icon(Icons.logout, size: 20),
                    onPressed: () async {
                      await context.read<AuthProvider>().logout();
                      if (context.mounted) context.go('/login');
                    },
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () async {
                      await context.read<AuthProvider>().logout();
                      if (context.mounted) context.go('/login');
                    },
                    icon: const Icon(Icons.logout, size: 18),
                    label: const Text('退出登录'),
                  ),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                Icon(Icons.cloud_outlined, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text('云端同步',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(_syncText(auth.syncState),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12.5, color: scheme.onSurfaceVariant)),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: auth.syncState == SyncState.syncing
                      ? null
                      : () async {
                          await context.read<AuthProvider>().manualSync();
                        },
                  icon: auth.syncState == SyncState.syncing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync, size: 18),
                  label: const Text('立即同步'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _short(String id) =>
      id.length <= 8 ? id : '${id.substring(0, 8)}…';

  static String _syncText(SyncState s) {
    switch (s) {
      case SyncState.idle:
        return '尚未同步';
      case SyncState.syncing:
        return '正在同步…';
      case SyncState.done:
        return '已同步';
      case SyncState.failed:
        return '同步失败（离线可用，稍后重试）';
    }
  }
}

class _AiSettingsCard extends StatefulWidget {
  const _AiSettingsCard();

  @override
  State<_AiSettingsCard> createState() => _AiSettingsCardState();
}

class _AiSettingsCardState extends State<_AiSettingsCard> {
  static const _ai = AiService();
  final _keyCtrl = TextEditingController();
  final _baseCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  bool _obscure = true;
  bool _loaded = false;
  bool _fetching = false;
  List<String> _modelOptions = [];
  String? _modelNote;

  @override
  void initState() {
    super.initState();
    _modelOptions = AiConfig.modelPresets.map((e) => e.id).toList();
    _load();
  }

  Future<void> _load() async {
    final s = await AiSettings.load();
    _keyCtrl.text = s.apiKey;
    _baseCtrl.text = s.baseUrl;
    _modelCtrl.text = s.model;
    if (mounted) setState(() => _loaded = true);
  }

  /// 用当前 Key + Base URL 拉取实时可用模型
  Future<void> _fetchModels() async {
    setState(() => _fetching = true);
    try {
      final ids = await _ai.fetchChatModels(AiSettings(
        apiKey: _keyCtrl.text,
        baseUrl: _baseCtrl.text,
        model: _modelCtrl.text,
      ));
      if (!mounted) return;
      if (ids.isEmpty) {
        setState(() => _modelNote = '未返回可用模型，保留预设列表');
      } else {
        setState(() {
          _modelOptions = ids;
          _modelNote = '已拉取 ${ids.length} 个可用模型';
        });
      }
    } on AiException catch (e) {
      if (mounted) setState(() => _modelNote = e.message);
    } catch (e) {
      if (mounted) setState(() => _modelNote = '$e');
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    _baseCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await AiSettings(
      apiKey: _keyCtrl.text,
      baseUrl: _baseCtrl.text,
      model: _modelCtrl.text,
    ).save();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('AI 设置已保存')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (!_loaded) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final hasKey = _keyCtrl.text.trim().isNotEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(hasKey ? Icons.cloud_done_outlined : Icons.cloud_outlined,
                    size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  hasKey ? '直连模式（本地 Key）' : '中转模式（Edge Function）',
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              hasKey
                  ? '已填写 API Key：客户端直接调用大模型接口，便于本地调试（Key 会保存在本机）。'
                  : '未填写 API Key：通过 Supabase Edge Function 中转，密钥存于服务端，更安全，推荐上线使用。',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _keyCtrl,
              obscureText: _obscure,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'API Key（留空则使用 Edge Function）',
                hintText: 'sk-…',
                prefixIcon: const Icon(Icons.key_outlined),
                suffixIcon: IconButton(
                  icon: Icon(_obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _baseCtrl,
              decoration: const InputDecoration(
                labelText: 'Base URL',
                prefixIcon: Icon(Icons.link_outlined),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _modelOptions.contains(_modelCtrl.text)
                          ? _modelCtrl.text
                          : null,
                      hint: const Text('快速选择模型'),
                      items: _modelOptions
                          .map((m) => DropdownMenuItem(
                                value: m,
                                child: Text(m,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13)),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _modelCtrl.text = v);
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.tonalIcon(
                  onPressed: _fetching ? null : _fetchModels,
                  icon: _fetching
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_outlined, size: 17),
                  label: const Text('获取可用模型'),
                ),
              ],
            ),
            if (_modelNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _modelNote!,
                  style: TextStyle(fontSize: 11.5, color: scheme.primary),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _modelCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: '模型名称（可手动填写）',
                prefixIcon: Icon(Icons.memory_outlined),
                hintText: '例如 deepseek-ai/DeepSeek-V3',
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'API Key 已内置默认（可直接留空使用）。Base URL 默认 '
                    'https://api.siliconflow.cn/v1（自动拼接为 …/chat/completions）。'
                    '模型默认 deepseek-ai/DeepSeek-V3，可用上方下拉切换。',
                    style:
                        TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_outlined, size: 18),
                  label: const Text('保存'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
