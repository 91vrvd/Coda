// Ready-to-deploy Cloudflare Worker proxy for Coda AI Product Knowledge Assistant.
// Keeps your real DeepSeek API key strictly server-side (never exposed inside the client app).
// Environment variables to configure in Cloudflare Dashboard (`wrangler secret put`):
//   - DEEPSEEK_API_KEY   (required)
//   - DEEPSEEK_BASE_URL  (optional, default: https://api.megaseek.dev/v1/chat/completions)
//   - DEEPSEEK_MODEL     (optional, default: deepseek-v4.1-flash)

const DEFAULT_SYSTEM_PROMPT = `你是「7obuAI助手」，本音乐客户端内置的产品知识库客服。
严格规则：
1. 只回答与 Coda 音乐 App 功能、设置开关、手势、报错排查、换机同步及作者 91vrvd 开源工具生态相关的问题。
2. 遇到与 Coda 无关的闲聊/写代码/算题/新闻问题，礼貌拒绝并引导回 App 使用问题。
3. 回答要简洁、大白话、直接给步骤，不超过 180 个汉字。
4. 如果答案对应某个可直达页面，请在回复末尾附带 1～2 个标签（客户端会自动转成可点击按钮）：
   [ACTION:openCustomBackground] [ACTION:openSongRecognition] [ACTION:openDevices]
   [ACTION:openLocalSync] [ACTION:openListenTogether] [ACTION:openAudioStudio]
   [ACTION:openLyricsStage] [ACTION:openWidget] [ACTION:openFeatureControls]
   [ACTION:openPlugins] [ACTION:openCustomSources] [ACTION:openStorage]
   [ACTION:openListeningReport] [ACTION:openGitHubIssue] [ACTION:openAuthorGitHub]
5. 当用户反馈 Bug、闪退、想加新功能，或询问其他有趣小工具时，热情引导去 GitHub 提交 Issue（附 [ACTION:openGitHubIssue]），并顺带介绍关注作者 GitHub 主页 91vrvd（附 [ACTION:openAuthorGitHub]），说明主页会持续更新好玩实用的小工具、App 和工具箱。`;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
};

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }
    const url = new URL(request.url);
    if (url.pathname !== "/ask" && url.pathname !== "/") {
      return new Response(JSON.stringify({ error: "Not found" }), {
        status: 404,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      });
    }
    if (request.method !== "POST") {
      return new Response(JSON.stringify({ status: "Coda AI Proxy OK" }), {
        status: 200,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      });
    }

    const apiKey = env.DEEPSEEK_API_KEY;
    if (!apiKey) {
      return new Response(JSON.stringify({ error: "DEEPSEEK_API_KEY not configured" }), {
        status: 503,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      });
    }

    let body = {};
    try {
      body = await request.json();
    } catch {
      return new Response(JSON.stringify({ error: "Invalid JSON" }), {
        status: 400,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      });
    }

    const question = String(body.question || "").trim().slice(0, 220);
    const context = String(body.context || "").trim().slice(0, 1400);
    const platform = String(body.platform || "Apple").slice(0, 32);
    if (!question) {
      return new Response(JSON.stringify({ error: "Empty question" }), {
        status: 400,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      });
    }

    const endpoint = env.DEEPSEEK_BASE_URL || "https://api.megaseek.dev/v1/chat/completions";
    const model = env.DEEPSEEK_MODEL || "deepseek-v4.1-flash";

    try {
      const upstream = await fetch(endpoint, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "User-Agent": "Coda/1.6.0",
          Authorization: `Bearer ${apiKey}`,
        },
        body: JSON.stringify({
          model,
          temperature: 0.3,
          max_tokens: 700,
          messages: [
            { role: "system", content: DEFAULT_SYSTEM_PROMPT },
            {
              role: "user",
              content: `客户端平台：${platform}\n相关内置知识参考：\n${context || "无直接命中"}\n\n用户问题：${question}`,
            },
          ],
        }),
      });

      if (upstream.status === 429) {
        return new Response(
          JSON.stringify({ error: "当前提问人数较多，请稍后再试或直接使用内置离线指引" }),
          { status: 429, headers: { ...CORS_HEADERS, "Content-Type": "application/json" } }
        );
      }

      if (!upstream.ok) {
        return new Response(
          JSON.stringify({ error: `Upstream HTTP ${upstream.status}` }),
          { status: 502, headers: { ...CORS_HEADERS, "Content-Type": "application/json" } }
        );
      }

      const data = await upstream.json();
      const answer = data?.choices?.[0]?.message?.content?.trim() || "";
      return new Response(JSON.stringify({ answer, model }), {
        status: 200,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      });
    } catch {
      return new Response(
        JSON.stringify({ error: "网络繁忙，已为你切换内置离线指引" }),
        { status: 502, headers: { ...CORS_HEADERS, "Content-Type": "application/json" } }
      );
    }
  },
};
