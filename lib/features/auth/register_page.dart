import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../data/database/app_database.dart';
import '../../data/repositories/document_repository.dart';
import '../../providers/auth_provider.dart';
import 'widgets/auth_scaffold.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _form = GlobalKey<FormState>();
  final _userCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();
  final _pwd2Ctrl = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _userCtrl.dispose();
    _pwdCtrl.dispose();
    _pwd2Ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final user = await auth.register(_userCtrl.text, _pwdCtrl.text);
      if (!mounted) return;

      // 数据安全：本机若还有其它账号名下的旧数据，询问是否迁移到新账号
      final repo = DocumentRepository(AppDatabase.instance);
      final foreign = await repo.foreignUserData(user.id);
      if (!mounted) return;
      var migrated = 0;
      if (foreign.userIds.isNotEmpty) {
        final doIt = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('发现本机旧数据'),
            content: Text(
              '检测到本机有 ${foreign.documents} 篇文稿、'
              '${foreign.libraryEntries} 条资料属于其它账号。\n\n'
              '是否把它们迁移到新账号「${user.username}」？\n'
              '若暂不迁移，这些数据在新账号下将不可见。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('暂不迁移'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('迁移到新账号'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (doIt == true) {
          await repo.transferUserData(
            fromUserIds: foreign.userIds,
            toUserId: user.id,
          );
          migrated = foreign.documents;
        }
        if (!mounted) return;
      }

      messenger.showSnackBar(
        SnackBar(
          content: Text(migrated > 0
              ? '注册成功，已迁移 $migrated 篇旧文稿，请登录'
              : '注册成功，请登录'),
        ),
      );
      context.go('/login');
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceAll('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final busy = context.watch<AuthProvider>().busy;
    return AuthScaffold(
      title: '创建账号',
      subtitle: '注册后即可登录并开启云端创作',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _userCtrl,
              decoration: const InputDecoration(
                labelText: '用户名',
                prefixIcon: Icon(Icons.person_outline),
              ),
              textInputAction: TextInputAction.next,
              validator: (v) {
                if (v == null || v.trim().isEmpty) return '请输入用户名';
                if (v.trim().length < 2) return '用户名至少 2 个字符';
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _pwdCtrl,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: '密码',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(_obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (v) {
                if (v == null || v.isEmpty) return '请输入密码';
                if (v.length < 6) return '密码至少 6 位';
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _pwd2Ctrl,
              obscureText: _obscure,
              decoration: const InputDecoration(
                labelText: '确认密码',
                prefixIcon: Icon(Icons.lock_outline),
              ),
              onFieldSubmitted: (_) => _submit(),
              validator: (v) => v != _pwdCtrl.text ? '两次密码不一致' : null,
            ),
            const SizedBox(height: 26),
            SizedBox(
              height: 50,
              child: FilledButton(
                onPressed: busy ? null : _submit,
                child: busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('注 册'),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('已有账号？',
                    style: TextStyle(color: scheme.onSurfaceVariant)),
                TextButton(
                  onPressed: () => context.go('/login'),
                  child: const Text('返回登录'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
