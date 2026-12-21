// ============================================================
// Supabase Edge Function: ai
// 作用：作为 AI 大模型调用的安全中转（Key 存服务端，前端不暴露）
// 兼容 OpenAI 协议，可对接硅基流动 SiliconFlow 或官方 DeepSeek。
//
// 部署方式（需先安装 Supabase CLI 并登录）：
//   supabase functions deploy ai --project-ref <你的项目ref>
// 配置密钥（不要写进代码）：
//   supabase secrets set AI_API_KEY=sk-xxxxxxxx
//   supabase secrets set AI_BASE_URL=https://api.siliconflow.cn/v1
//   supabase secrets set AI_MODEL=deepseek-ai/DeepSeek-V3
// ============================================================

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const PROMPTS: Record<string, string> = {
  continue:
    "你是专业写作助手。请紧接用户提供的文字自然续写，保持原有文风、人称与语气，情节连贯。只输出续写内容，不要解释，也不要重复原文。",
  polish:
    "你是专业文字编辑。请对用户提供的文字进行润色，使表达更流畅、准确、优美，保留原意与信息。只输出润色后的文字，不要解释。",
  summarize:
    "你是内容提炼助手。请用简洁的语言提炼用户所给内容的核心要点。只输出提炼结果，不要解释。",
  condense:
    "你是文字编辑。请在完全保留原意的前提下精简用户提供的文字，去除冗余表达。只输出精简后的文字，不要解释。",
  outline:
    "你是写作规划助手。请根据用户提供的主题或内容，生成一份层次清晰、结构合理的写作大纲。只输出大纲，不要解释。",
  extract_outline:
    "你是阅读分析助手。请提取用户所给章节或文章的大纲，分条列出主要脉络与要点。只输出大纲，不要解释。",
  expand:
    "你是写作助手。请在不改变原意与主线的前提下扩写用户提供的文字，补充合理细节与描写。只输出扩写后的文字，不要解释。",
  style:
    "你是风格改写助手。请将用户提供的文字改写为指定风格，保持原意与信息。只输出改写后的文字，不要解释。",
  naming:
    "你是创意起名助手。请依据用户要求生成若干候选名称（人名 / 地名 / 作品名 / 章节名等），每个附一句简短说明。只输出结果。",
  analyze:
    "你是文学分析助手。请对用户提供的文章进行拆解与赏析，分析其结构、写作手法与亮点。只输出赏析内容。",
  chat: "你是中文写作助手，请根据用户的问题给出有帮助、清晰的回答。",
};

interface Msg {
  role: string;
  content: string;
}

interface AiBody {
  action?: string;
  text?: string;
  style?: string;
  instruction?: string;
  history?: Msg[];
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS });
  }

  try {
    const { action, text, style, instruction, history }: AiBody =
      await req.json();

    const apiKey = Deno.env.get("AI_API_KEY");
    const baseUrl = Deno.env.get("AI_BASE_URL") ??
      "https://api.siliconflow.cn/v1";
    const model = Deno.env.get("AI_MODEL") ??
      "deepseek-ai/DeepSeek-V3";

    if (!apiKey) {
      throw new Error("服务端未配置 AI_API_KEY，请在 Supabase 设置 secrets。");
    }

    let system = PROMPTS[action ?? "chat"] ?? PROMPTS.chat;
    if (action === "style" && style && style.trim()) {
      system += `（目标风格：${style.trim()}）`;
    }
    const user = instruction && instruction.trim()
      ? `${instruction.trim()}\n\n${(text ?? "").trim()}`
      : (text ?? "").trim();

    const messages: Msg[] = [{ role: "system", content: system }];
    if (Array.isArray(history)) {
      for (const m of history) {
        if (m && typeof m.role === "string" &&
          typeof m.content === "string" && m.content.trim()) {
          messages.push({ role: m.role, content: m.content });
        }
      }
    }
    messages.push({ role: "user", content: user });

    const resp = await fetch(
      `${baseUrl.replace(/\/+$/, "")}/chat/completions`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Authorization": `Bearer ${apiKey}`,
        },
        body: JSON.stringify({
          model,
          messages,
          temperature: 0.7,
        }),
      },
    );

    if (!resp.ok) {
      const t = await resp.text();
      throw new Error(`模型调用失败（${resp.status}）：${t.slice(0, 200)}`);
    }

    const data = await resp.json();
    const result: string = data?.choices?.[0]?.message?.content?.trim() ?? "";
    if (!result) throw new Error("模型未返回内容");

    return new Response(JSON.stringify({ result }), {
      headers: { ...CORS, "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(
      JSON.stringify({ error: String((e as Error)?.message ?? e) }),
      { headers: { ...CORS, "Content-Type": "application/json" } },
    );
  }
});
