import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/password_hasher.dart';
import '../database/app_database.dart';
import 'supabase_service.dart';

/// 已登录用户信息（自建账号体系）
class AuthUser {
  final String id; // 本地生成的 UUID，同时作为云端 user_id
  final String username;
  const AuthUser({required this.id, required this.username});
}

/// 认证失败（携带面向用户的中文提示）
class AuthException implements Exception {
  final String message;
  AuthException(this.message);
  @override
  String toString() => message;
}

/// 自建账号服务：本地 users 表为主，云端 users 表做多设备兜底。
/// - 密码使用 [PasswordHasher]（SHA-256 + salt）存储，不保存明文。
/// - 会话以用户 UUID + 用户名持久化到 shared_preferences，实现免登录。
/// - 与 Supabase Auth 无关，因此不受邮箱限流 / 邮箱确认影响。
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const String _kUserId = 'auth_user_id';
  static const String _kUsername = 'auth_username';
  static const _uuid = Uuid();

  SupabaseService get _cloud => SupabaseService.instance;

  Future<AuthUser?> restoreSession() async {
    final sp = await SharedPreferences.getInstance();
    final id = sp.getString(_kUserId);
    final username = sp.getString(_kUsername);
    if (id == null || username == null) return null;

    final db = await AppDatabase.instance.database;
    final rows =
        await db.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) {
      await _clearSession();
      return null;
    }
    return AuthUser(id: id, username: rows.first['username'] as String);
  }

  Future<AuthUser> register(String username, String password) async {
    final name = username.trim();
    if (name.isEmpty) throw AuthException('请输入用户名');
    if (password.isEmpty) throw AuthException('请输入密码');

    final db = await AppDatabase.instance.database;
    final existing = await db.query('users',
        where: 'username = ?', whereArgs: [name], limit: 1);
    if (existing.isNotEmpty) throw AuthException('用户名已存在');

    final id = _uuid.v4();
    final now = DateTime.now().toIso8601String();
    final hash = PasswordHasher.createHash(password);

    await db.insert('users', {
      'id': id,
      'username': name,
      'password_hash': hash,
      'created_at': now,
    });

    // 云端兜底：注册失败（离线/已存在）不阻塞本地使用
    try {
      final remote = await _cloud.client
          .from('users')
          .select('id')
          .eq('username', name)
          .maybeSingle();
      if (remote == null) {
        await _cloud.client.from('users').insert({
          'id': id,
          'username': name,
          'password_hash': hash,
          'created_at': now,
        });
      }
    } catch (_) {
      // 忽略网络错误；后续同步会再补
    }

    // 注册不自动登录：仅创建账号，由用户回到登录页手动登录
    return AuthUser(id: id, username: name);
  }

  Future<AuthUser> login(String username, String password) async {
    final name = username.trim();
    final db = await AppDatabase.instance.database;

    final rows = await db.query('users',
        where: 'username = ?', whereArgs: [name], limit: 1);

    if (rows.isNotEmpty) {
      final stored = rows.first['password_hash'] as String;
      if (!PasswordHasher.verify(password, stored)) {
        throw AuthException('用户名或密码错误');
      }
      final user = AuthUser(
        id: rows.first['id'] as String,
        username: rows.first['username'] as String,
      );
      await _saveSession(user);
      return user;
    }

    // 本地没有（例如换设备登录）：尝试从云端取回并缓存
    try {
      final remote = await _cloud.client
          .from('users')
          .select()
          .eq('username', name)
          .maybeSingle();
      if (remote != null &&
          PasswordHasher.verify(password, remote['password_hash'] as String)) {
        await db.insert('users', {
          'id': remote['id'],
          'username': remote['username'],
          'password_hash': remote['password_hash'],
          'created_at': remote['created_at'] ?? DateTime.now().toIso8601String(),
        });
        final user = AuthUser(
          id: remote['id'] as String,
          username: remote['username'] as String,
        );
        await _saveSession(user);
        return user;
      }
    } catch (_) {
      // 离线：无法远程校验，按失败处理
    }

    throw AuthException('用户名或密码错误');
  }

  Future<void> logout() async {
    await _clearSession();
  }

  Future<void> _saveSession(AuthUser user) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kUserId, user.id);
    await sp.setString(_kUsername, user.username);
  }

  Future<void> _clearSession() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kUserId);
    await sp.remove(_kUsername);
  }
}
