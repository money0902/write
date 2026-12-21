import 'package:flutter_test/flutter_test.dart';
import 'package:write/core/config/ai_config.dart';
import 'package:write/data/services/ai_service.dart';

void main() {
  group('AiConfig 默认值', () {
    test('默认 Base URL 指向硅基流动且不含 /chat/completions', () {
      expect(AiConfig.defaultBaseUrl, 'https://api.siliconflow.cn/v1');
      expect(
        '${AiConfig.defaultBaseUrl.replaceAll(RegExp(r'/+$'), '')}/chat/completions',
        'https://api.siliconflow.cn/v1/chat/completions',
      );
    });

    test('默认模型为文本模型且在预设列表中', () {
      expect(AiConfig.defaultModel, 'deepseek-ai/DeepSeek-V3');
      expect(
        AiConfig.modelPresets.map((e) => e.id).contains(AiConfig.defaultModel),
        true,
      );
    });

    test('预设模型 ID 均非空且唯一', () {
      final ids = AiConfig.modelPresets.map((e) => e.id).toList();
      expect(ids.every((s) => s.trim().isNotEmpty), true);
      expect(ids.toSet().length, ids.length);
    });
  });

  group('AiService.decodeChatModels', () {
    test('解析标准 /models 响应并按 ID 排序', () {
      const body = '''
{
  "object": "list",
  "data": [
    {"id": "zai-org/GLM-5.3-Flash", "object": "model"},
    {"id": "deepseek-ai/DeepSeek-V3", "object": "model"},
    {"id": "Qwen/Qwen3.6-27B", "object": "model"}
  ]
}
''';
      expect(AiService.decodeChatModels(body), [
        'Qwen/Qwen3.6-27B',
        'deepseek-ai/DeepSeek-V3',
        'zai-org/GLM-5.3-Flash',
      ]);
    });

    test('过滤缺失 id 的条目', () {
      const body =
          '{"data":[{"id":"a/b"},{"object":"model"},{"id":null},{"id":""},{"id":"c/d"}]}';
      expect(AiService.decodeChatModels(body), ['a/b', 'c/d']);
    });

    test('非 JSON 内容返回空列表', () {
      expect(AiService.decodeChatModels('<html>502</html>'), isEmpty);
      expect(AiService.decodeChatModels(''), isEmpty);
    });

    test('非 OpenAI 结构（如错误对象）返回空列表', () {
      expect(AiService.decodeChatModels('{"error":"forbidden"}'), isEmpty);
      expect(AiService.decodeChatModels('[1,2,3]'), isEmpty);
      expect(AiService.decodeChatModels('{"data":{}}'), isEmpty);
    });
  });
}
