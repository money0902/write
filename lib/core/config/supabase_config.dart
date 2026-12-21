import 'secret_vault.dart';

/// Supabase 与云端配置
///
/// 真实的 Supabase 地址与 publishable key 保存在本机加密保险箱里
/// （[SecretVault]，`%APPDATA%\write\secrets.dat`，Windows DPAPI 加密，仅当前用户可解密）。
/// 代码、仓库、项目目录里都没有任何密钥。
///
/// 新电脑首次运行：`dart run tool/secrets_tool.dart set` 录入即可；不录入则 App 以离线模式运行。
///
/// 注意：数据库必须开启 RLS（见 `supabase_enable_rls.sql`），否则 publishable key
/// 泄露出去仍可能被滥用；开启后该 key 只能做被策略允许的操作。
class SupabaseConfig {
  SupabaseConfig._();

  static String get url => SecretVault.supabaseUrl;
  static String get anonKey => SecretVault.supabasePublishableKey;

  /// 保险箱成功解密且 URL / key 都不为空，才视为已配置云端。
  static bool get isConfigured =>
      url.trim().isNotEmpty && anonKey.trim().isNotEmpty;
}
