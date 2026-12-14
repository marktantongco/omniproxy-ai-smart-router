#!/usr/bin/env node
/**
 * oc-llm-bridge.js — local OpenAI-compatible bridge for llm-wiki-agent
 *
 * Serves POST /v1/chat/completions (non-streaming) backed by z-ai-web-dev-sdk.
 * Purpose: fallback LLM backend while oc-proxy upstream free quota is exhausted
 * (all models returning 429 FreeUsageLimitError as of 2026-12-01).
 *
 * Usage:
 *   node mini-services/oc-llm-bridge/oc-llm-bridge.js [--port 8756]
 *
 * Wire llm-wiki-agent to it:
 *   export OPENAI_API_BASE=http://localhost:8756/v1
 *   export OPENAI_API_KEY=local-bridge
 *   export LLM_MODEL=openai/zai-glm            (any model id accepted)
 *   export LLM_MODEL_FAST=openai/zai-glm-fast  (same backend, marked fast)
 */
const http = require("http");
const ZAI = require("z-ai-web-dev-sdk").default || require("z-ai-web-dev-sdk");

const PORT = parseInt(process.argv.includes("--port")
  ? process.argv[process.argv.indexOf("--port") + 1]
  : process.env.BRIDGE_PORT || "8756", 10);

let zaiInstance = null;
async function getZAI() {
  if (!zaiInstance) zaiInstance = await ZAI.create();
  return zaiInstance;
}

const server = http.createServer(async (req, res) => {
  if (req.method === "GET" && req.url === "/health") {
    res.writeHead(200, { "Content-Type": "application/json" });
    return res.end(JSON.stringify({ status: "ok", bridge: "oc-llm-bridge" }));
  }
  if (req.method !== "POST" || !req.url.startsWith("/v1/chat/completions")) {
    res.writeHead(404, { "Content-Type": "application/json" });
    return res.end(JSON.stringify({ error: { message: "not found" } }));
  }

  let body = "";
  req.on("data", (c) => (body += c));
  req.on("end", async () => {
    try {
      const parsed = JSON.parse(body || "{}");
      const messages = parsed.messages || [{ role: "user", content: "hi" }];
      const zai = await getZAI();
      // Retry with backoff — z-ai backend occasionally 429s under burst load
      let content, lastErr;
      for (let attempt = 1; attempt <= 4; attempt++) {
        try {
          const completion = await zai.chat.completions.create({
            messages,
            thinking: { type: "disabled" },
          });
          content = completion.choices?.[0]?.message?.content || "";
          break;
        } catch (e) {
          lastErr = e;
          const retriable = /429|rate|too many/i.test(e.message || String(e));
          if (!retriable || attempt === 4) throw e;
          const delay = 5000 * attempt * attempt;
          console.error(`bridge: 429, retry ${attempt}/4 in ${delay}ms`);
          await new Promise((r) => setTimeout(r, delay));
        }
      }
      // litellm expects .choices[0].message.content — non-string content breaks it
      if (typeof content !== "string") {
        content = Array.isArray(content)
          ? content.map((p) => (typeof p === "string" ? p : p.text || JSON.stringify(p))).join("")
          : String(content);
      }
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({
        id: `bridge-${Date.now()}`,
        object: "chat.completion",
        created: Math.floor(Date.now() / 1000),
        model: parsed.model || "zai-glm",
        choices: [{ index: 0, message: { role: "assistant", content }, finish_reason: "stop" }],
        usage: { prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 },
      }));
    } catch (e) {
      console.error("bridge error:", e.message);
      res.writeHead(500, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ error: { message: e.message, type: "bridge_error" } }));
    }
  });
});

getZAI().then(() => {
  server.listen(PORT, "127.0.0.1", () =>
    console.log(`oc-llm-bridge listening on http://127.0.0.1:${PORT}/v1 (z-ai backend ready)`));
}).catch((e) => {
  console.error("z-ai init failed:", e.message);
  process.exit(1);
});
