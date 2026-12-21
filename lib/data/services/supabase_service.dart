import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_config.dart';

/// Supabase 客户端封装。
///
/// 注意：本项目采用自建账号体系（见 [AuthService]），这里**不使用 Supabase Auth**，
/// 仅初始化客户端供云端同步（SyncService）与后续 AI Edge Function 调用。
class SupabaseService {
  SupabaseService._();
  static final SupabaseService instance = SupabaseService._();

  static bool _ready = false;

  /// 是否已成功初始化（未配置密钥 / 初始化失败时为 false，App 以离线模式运行）。
  static bool get isReady => _ready;

  /// 在 main 中调用，完成初始化。
  /// 密钥未配置（新电脑未录入保险箱，或解密失败）时跳过，不抛异常。
  static Future<void> initialize() async {
    _ready = false;
    if (!SupabaseConfig.isConfigured) return;
    try {
      await Supabase.initialize(
        url: SupabaseConfig.url,
        publishableKey: SupabaseConfig.anonKey,
      );
      _ready = true;
    } catch (_) {
      // 网络不可用或配置异常时保持离线模式，不阻塞应用启动
      _ready = false;
    }
  }

  /// 仅在 [isReady] 为 true 时可用；否则抛出 [StateError]，调用方（同步等）会按离线处理。
  SupabaseClient get client {
    if (!_ready) {
      throw StateError('Supabase 未配置或未初始化（离线模式）');
    }
    return Supabase.instance.client;
  }
}
