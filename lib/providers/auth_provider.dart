import 'package:flutter/material.dart';

import '../data/services/auth_service.dart';
import '../data/services/sync_service.dart';

enum SyncState { idle, syncing, done, failed }

/// 认证状态（自建账号体系 + 本地会话持久登录）
class AuthProvider extends ChangeNotifier {
  final AuthService _auth;
  SyncService? _sync;

  AuthUser? _user;
  bool _initializing = true;
  bool _busy = false;
  SyncState _syncState = SyncState.idle;

  /// 同步完成后回调（用于刷新界面数据）
  void Function()? onSynced;

  AuthProvider(this._auth);

  AuthUser? get user => _user;
  bool get isLoggedIn => _user != null;
  bool get initializing => _initializing;
  bool get busy => _busy;
  SyncState get syncState => _syncState;

  void attachSync(SyncService sync) => _sync = sync;

  /// 启动：从本地会话恢复登录状态，实现免登录
  Future<void> bootstrap() async {
    try {
      _user = await _auth.restoreSession();
    } catch (_) {
      _user = null;
    }
    _initializing = false;
    notifyListeners();
    if (_user != null) {
      // 后台静默同步
      _backgroundSync();
    }
  }

  Future<bool> login(String username, String password) async {
    _setBusy(true);
    try {
      _user = await _auth.login(username.trim(), password);
      notifyListeners();
      await _syncAfterAuth();
      return true;
    } finally {
      _setBusy(false);
    }
  }

  Future<AuthUser> register(String username, String password) async {
    _setBusy(true);
    try {
      // 仅创建账号，不自动登录（注册成功后跳转到登录页）
      final user = await _auth.register(username.trim(), password);
      return user;
    } finally {
      _setBusy(false);
    }
  }

  Future<void> logout() async {
    await _auth.logout();
    _user = null;
    _syncState = SyncState.idle;
    notifyListeners();
  }

  Future<void> manualSync() async {
    if (_user == null) return;
    _setSync(SyncState.syncing);
    try {
      await _sync?.fullSync(_user!.id);
      _setSync(SyncState.done);
      onSynced?.call();
    } catch (_) {
      _setSync(SyncState.failed);
    }
  }

  Future<void> _syncAfterAuth() async {
    if (_user == null || _sync == null) return;
    _setSync(SyncState.syncing);
    try {
      await _sync!.fullSync(_user!.id);
      _setSync(SyncState.done);
      onSynced?.call();
    } catch (_) {
      _setSync(SyncState.failed);
    }
  }

  Future<void> _backgroundSync() async {
    try {
      await _sync?.fullSync(_user!.id);
      onSynced?.call();
    } catch (_) {
      // 离线时忽略
    }
  }

  void _setSync(SyncState s) {
    _syncState = s;
    notifyListeners();
  }

  void _setBusy(bool v) {
    _busy = v;
    notifyListeners();
  }
}
