import 'package:shared_preferences/shared_preferences.dart';
import 'secret_vault.dart';

/// AI 配置与本地设置。
///
/// 调用方式（按优先级）：
///   1. 若本地配置了 API Key，则客户端直接调用 OpenAI 兼容接口（便于本地调试）。
///   2. 否则通过 Supabase Edge Function `ai` 中转（Key 存服务端，安全，推荐上线）。
class AiConfig {
  AiConfig._();

  /// 默认走硅基流动（OpenAI 兼容），可换官方 DeepSeek：https://api.deepseek.com/v1
  static const String defaultBaseUrl = 'https://api.siliconflow.cn/v1';
  static const String defaultModel = 'deepseek-ai/DeepSeek-V3';

  /// 默认 API Key：来自本机加密保险箱（[SecretVault]，Windows DPAPI 解密到内存）。
  /// 代码与仓库中不保存任何明文密钥；未配置时为空字符串，AI 改走 Edge Function 中转。
  static String get defaultApiKey => SecretVault.siliconflowApiKey;

  static const String functionName = 'ai';

  /// 风格改写预设（可在编辑器中直接选择，也支持自定义）
  static const List<String> stylePresets = [
    '古风',
    '幽默',
    '正式',
    '简洁',
    '文艺',
    '热血',
    '悬疑',
    '学术',
  ];

  /// 预设模型（离线兜底）。设置页可点「获取可用模型」拉取当前 Key 的实时列表。
  static const List<AiModelOption> modelPresets = [
    AiModelOption('deepseek-ai/DeepSeek-V3', 'DeepSeek-V3 · 默认，通用写作'),
    AiModelOption('deepseek-ai/DeepSeek-V4-Flash', 'DeepSeek-V4-Flash · 性价比高'),
    AiModelOption('deepseek-ai/DeepSeek-V4.1-Flash', 'DeepSeek-V4.1-Flash · 最新一代'),
    AiModelOption('zai-org/GLM-5.3-Flash', 'GLM-5.3-Flash · 便宜快速'),
    AiModelOption('Qwen/Qwen3.6-27B', 'Qwen3.6-27B · 通义千问'),
    AiModelOption('deepseek-ai/DeepSeek-OCR', 'DeepSeek-OCR · 免费，但仅适合OCR，不建议写作'),
  ];
}

/// 预设模型项（ID + 中文说明）
class AiModelOption {
  final String id;
  final String label;
  const AiModelOption(this.id, this.label);
}

/// 可在设置页配置的 AI 选项（持久化到 shared_preferences）
class AiSettings {
  final String apiKey;
  final String baseUrl;
  final String model;

  const AiSettings({
    /// 默认留空；未保存过设置时由 [load] 回退到保险箱里的默认 Key。
    this.apiKey = '',
    this.baseUrl = AiConfig.defaultBaseUrl,
    this.model = AiConfig.defaultModel,
  });

  bool get hasLocalKey => apiKey.trim().isNotEmpty;

  static const _kKey = 'ai_api_key';
  static const _kBase = 'ai_base_url';
  static const _kModel = 'ai_model';

  /// 未保存过 => 用内置默认；保存过空值 => 明确清空（走 Edge Function 中转）。
  static Future<AiSettings> load() async {
    final sp = await SharedPreferences.getInstance();
    return AiSettings(
      apiKey: sp.getString(_kKey) ?? AiConfig.defaultApiKey,
      baseUrl: sp.getString(_kBase) ?? AiConfig.defaultBaseUrl,
      model: sp.getString(_kModel) ?? AiConfig.defaultModel,
    );
  }

  Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kKey, apiKey.trim());
    await sp.setString(_kBase, baseUrl.trim().isEmpty
        ? AiConfig.defaultBaseUrl
        : baseUrl.trim());
    await sp.setString(_kModel,
        model.trim().isEmpty ? AiConfig.defaultModel : model.trim());
  }
}
