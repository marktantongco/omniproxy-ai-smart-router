"use strict";

/* cf-oc-proxy-worker — Cloudflare Workers port of oc-proxy (Layer P).
 *
 * Ported from MarkDev11/oc-proxy @ 2a41370e (api/*.js + server.js) to the
 * Workers fetch-handler model. Contract is identical to the Node/Vercel
 * deployment that serves Northflank/Render today:
 *
 *   GET  /                     -> monitor dashboard (public/index.html)
 *   GET  /api/health           -> health check (no auth, like upstream)
 *   GET  /v1/models            -> live *-free model list (5 min cache; no auth)
 *   POST /v1/chat/completions  -> OpenAI-shaped chat (stream + non-stream)
 *   GET  /api/stats            -> in-memory stats snapshot (per isolate)
 *
 * Auth: env.GATEWAY_API_KEY (comma-separated); unset = open access.
 *
 * Workers deltas vs the Node build (by design):
 *   - lib/proxy.js (HTTP CONNECT fallback pool) is NOT ported: net/tls
 *     sockets do not exist in Workers. Behavior equals the Node build with
 *     PROXY_FALLBACK unset — direct upstream fetch only.
 *   - SOFT/ABS deadlines default to 240000/270000 ms (no Vercel hard-kill to
 *     dodge; kept for agent-loop auto-continue friendliness).
 *   - Stats and the models cache are per-isolate (same caveat as Vercel).
 *
 * Zero npm dependencies. nodejs_compat supplies node:crypto.
 */

import {
  checkAuth,
  corsHeaders,
  isAllowedModel,
  buildUpstreamBody,
  buildHeaders,
  upstreamUrl,
  newSessionId,
  splitFrames,
  parseFrame,
  makeTranslator,
} from "./lib/opencode.js";
import * as stats from "./lib/stats.js";
import { DASHBOARD_HTML } from "./dashboard.js";

const MODELS_TTL_MS = 5 * 60 * 1000;
let modelsCache = { at: 0, data: null };

// Upstream /zen/v1/models endpoint still serves the catalog (chat moved to
// /inference/v1; catalog did not). Verbatim from api/v1/models.js.
const MODELS_FALLBACK = [
  { id: "oc/muse-spark-1.3-contributor-free", object: "model", owned_by: "opencode", context_length: 1048576, max_completion_tokens: 131072 },
  { id: "oc/muse-spark-1.2-contributor-free", object: "model", owned_by: "opencode", context_length: 1048576, max_completion_tokens: 131072 },
  { id: "muse-spark-1.3-contributor-free", object: "model", owned_by: "opencode", context_length: 1048576, max_completion_tokens: 131072 },
  { id: "muse-spark-1.2-contributor-free", object: "model", owned_by: "opencode", context_length: 1048576, max_completion_tokens: 131072 },
];

function json(obj, status, extra) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", ...corsHeaders(), ...(extra || {}) },
  });
}
function jsonError(message, status) {
  return json({ error: { message } }, status);
}

function config(env) {
  return {
    base: env.UPSTREAM_BASE_URL || "https://opencode.ai",
    apiKey: String(env.GATEWAY_API_KEY || "").trim(),
    softMs: Math.max(1000, parseInt(env.SOFT_DEADLINE_MS || "240000", 10) || 240000),
  };
}

/* ---------- GET /api/health (verbatim shape from api/health.js) ---------- */
function handleHealth() {
  return json({
    status: "ok",
    provider: "opencode",
    upstream: "https://opencode.ai/inference/v1",
    models: ["oc/muse-spark-1.3-contributor-free", "oc/muse-spark-1.2-contributor-free", "muse-spark-1.3-contributor-free", "muse-spark-1.2-contributor-free"],
  });
}

/* ---------- GET /v1/models (port of api/v1/models.js) ---------- */
async function handleModels() {
  const now = Date.now();
  if (modelsCache.data && now - modelsCache.at < MODELS_TTL_MS) {
    return json({ object: "list", data: modelsCache.data });
  }
  try {
    const r = await fetch("https://opencode.ai/zen/v1/models", {
      headers: { Authorization: "Bearer public", "User-Agent": "opencode/1.18.31" },
    });
    if (!r.ok) throw new Error(`upstream ${r.status}`);
    const j = await r.json();
    const list = Array.isArray(j.data) ? j.data : [];
    // Follow upstream free tier: only expose *-free models (same as we allow in chat).
    const seen = new Set();
    const out = [];
    for (const m of list) {
      if (!m || typeof m.id !== "string") continue;
      const id = m.id.trim();
      if (!id || seen.has(id)) continue;
      if (!id.toLowerCase().includes("free")) continue;
      seen.add(id);
      const base = { id, object: "model", owned_by: m.owned_by || "opencode" };
      if (m.created) base.created = m.created;
      out.push(base);
      const alias = `oc/${id}`;
      if (!seen.has(alias)) {
        seen.add(alias);
        out.push({ ...base, id: alias });
      }
    }
    if (out.length) {
      modelsCache = { at: now, data: out };
      return json({ object: "list", data: out });
    }
  } catch {
    // fall through to fallback
  }
  modelsCache = { at: now, data: MODELS_FALLBACK };
  return json({ object: "list", data: MODELS_FALLBACK });
}

/* ---------- POST /v1/chat/completions (port of api/v1/chat/completions.js) --- */
async function handleChat(request, env) {
  const cfg = config(env);
  const url = new URL(request.url);
  const u = url.pathname;
  const method = request.method.toUpperCase();

  if (method === "OPTIONS") return new Response(null, { status: 200, headers: corsHeaders() });

  // Stats share the chat handler's isolate (Vercel parity: /api/stats rewritten
  // onto this handler in upstream too). Any other GET -> 405 like upstream.
  if (method === "GET") {
    if (u === "/api/stats" || url.search.includes("internal=stats")) {
      const snap = stats.snapshot();
      snap.pool = { enabled: false, size: 0 }; // proxy pool not portable to Workers
      return json(snap);
    }
    return jsonError("method not allowed", 405);
  }
  if (method !== "POST") return jsonError("method not allowed", 405);
  if (!checkAuth(request, cfg.apiKey)) return jsonError("invalid api key", 401);

  let chatBody;
  try {
    chatBody = await request.json();
  } catch {
    return jsonError("invalid JSON body", 400);
  }

  if (!chatBody || typeof chatBody !== "object") return jsonError("empty body", 400);
  if (!chatBody.model || !isAllowedModel(chatBody.model)) {
    return jsonError(
      `unsupported model '${chatBody.model}'. Use any *-free opencode model (e.g. oc/muse-spark-1.3-contributor-free, deepseek-v4.1-flash-free).`,
      400
    );
  }

  const clientWantsStream = chatBody.stream === true;
  const displayModel = String(chatBody.model);
  const t0 = Date.now();
  let upBody;
  let renameMap;
  try {
    const built = buildUpstreamBody(chatBody);
    upBody = built.body;
    renameMap = built.map;
  } catch (e) {
    return jsonError(e.message, 400);
  }

  const headers = buildHeaders({
    sessionId: request.headers.get("x-opencode-session") || newSessionId(),
    userAgent: request.headers.get("user-agent"),
  });

  let upstream;
  try {
    upstream = await fetch(upstreamUrl(displayModel, cfg.base), {
      method: "POST",
      headers,
      body: JSON.stringify(upBody),
    });
  } catch (e) {
    stats.record({ m: displayModel, ok: false, st: 502, ms: Date.now() - t0, fin: "error" });
    return jsonError(`upstream unreachable: ${e.message}`, 502);
  }
  if (!upstream.ok || !upstream.body) {
    const err = await forwardUpstreamError(upstream);
    stats.record({ m: displayModel, ok: false, st: err.status, ms: Date.now() - t0, fin: "error" });
    return new Response(JSON.stringify(err.body), {
      status: err.status,
      headers: { "Content-Type": "application/json; charset=utf-8", ...corsHeaders() },
    });
  }

  let tr = makeTranslator(displayModel, renameMap);
  let reader = upstream.body.getReader();
  const decoder = new TextDecoder();

  // Soft deadline: close gracefully with finish_reason "length" BEFORE the
  // platform kills the stream mid-token, so agent loops auto-continue. The
  // per-content deadline runs from the FIRST upstream bytes (slow TTFB must
  // not eat the whole budget); the absolute cap is the final failsafe.
  const startedAt = Date.now();
  const absMs = Math.max(cfg.softMs, parseInt(env.ABSOLUTE_DEADLINE_MS || "270000", 10) || 270000);
  let firstBytesAt = 0;
  const expired = () => {
    const t = Date.now();
    if (t - startedAt > absMs) return true;
    return firstBytesAt > 0 && t - firstBytesAt > cfg.softMs;
  };
  const cutOff = () => {
    tr.markCutoff();
    try {
      reader.cancel();
    } catch {}
  };

  const drainFrames = async (onFrame) => {
    let buf = "";
    for (;;) {
      if (expired()) {
        cutOff();
        break;
      }
      const { done, value } = await reader.read();
      if (done) break;
      if (!firstBytesAt && value && value.length) firstBytesAt = Date.now();
      buf += decoder.decode(value, { stream: true });
      const { frames, rest } = splitFrames(buf);
      buf = rest;
      for (const f of frames) {
        const p = parseFrame(f);
        if (!p || p.event === "done") continue;
        for (const s of onFrame(p.event, p.data)) void s;
      }
    }
    const tail = decoder.decode();
    if (tail) {
      const { frames } = splitFrames(tail);
      for (const f of frames) {
        const p = parseFrame(f);
        if (!p || p.event === "done") continue;
        for (const s of onFrame(p.event, p.data)) void s;
      }
    }
  };

  if (!clientWantsStream) {
    // Non-stream: accumulate the whole SSE, return one chat.completion JSON.
    try {
      await drainFrames((event, data) => tr.apply(event, data).map(() => null));
      const out = tr.finalJson();
      stats.record({
        m: displayModel,
        ok: true,
        st: 200,
        p: out.usage.prompt_tokens || stats.est(upBody),
        c: out.usage.completion_tokens || stats.est(tr.state.text),
        ms: Date.now() - t0,
        fin: out.choices[0].finish_reason,
      });
      return json(out);
    } catch (e) {
      stats.record({ m: displayModel, ok: false, st: 502, ms: Date.now() - t0, fin: "error" });
      return jsonError(e.message, 502);
    } finally {
      try {
        reader.cancel();
      } catch {}
    }
  }

  // Streaming: translate Responses SSE -> OpenAI chunks on the fly.
  const enc = new TextEncoder();
  const stream = new ReadableStream({
    async start(controller) {
      try {
        await drainFrames((event, data) => tr.apply(event, data).map((s) => controller.enqueue(enc.encode(s))));
        controller.enqueue(enc.encode(tr.finalChunk()));
        controller.enqueue(enc.encode("data: [DONE]\n\n"));
        controller.close();
        const u = tr.state.usage || {};
        stats.record({
          m: displayModel,
          ok: true,
          st: 200,
          p: u.prompt_tokens || stats.est(upBody),
          c: u.completion_tokens || stats.est(tr.state.text),
          ms: Date.now() - t0,
          fin: tr.finish(),
        });
      } catch (e) {
        stats.record({ m: displayModel, ok: false, st: 200, ms: Date.now() - t0, fin: "error" });
        try {
          controller.enqueue(enc.encode(`data: ${JSON.stringify({ error: { message: e.message } })}\n\n`));
          controller.enqueue(enc.encode("data: [DONE]\n\n"));
          controller.close();
        } catch {}
      } finally {
        try {
          reader.cancel();
        } catch {}
      }
    },
  });
  return new Response(stream, {
    status: 200,
    headers: {
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-cache, no-transform",
      "Access-Control-Allow-Origin": "*",
    },
  });
}

/* ---------- upstream error passthrough (verbatim from upstream) ---------- */
async function forwardUpstreamError(upstream) {
  const text = await upstream.text().catch(() => "");
  let body = text;
  try {
    body = text ? JSON.parse(text) : { error: { message: `upstream ${upstream.status}` } };
  } catch {
    body = { error: { message: text.slice(0, 2000) || `upstream ${upstream.status}` } };
  }
  return { status: upstream.status >= 400 ? upstream.status : 502, body };
}

/* ---------- dashboard (GET /) ---------- */
function handleDashboard(request) {
  if (request.method.toUpperCase() === "OPTIONS") return new Response(null, { status: 200, headers: corsHeaders() });
  if (request.method.toUpperCase() !== "GET") return jsonError("method not allowed", 405);
  return new Response(DASHBOARD_HTML, {
    status: 200,
    headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store", ...corsHeaders() },
  });
}

/* ---------- Worker entrypoint ---------- */
export default {
  async fetch(request, env) {
    const cfg = config(env);
    const url = new URL(request.url);
    const u = url.pathname;
    const method = request.method.toUpperCase();

    try {
      if (u === "/" || u === "/index.html") return handleDashboard(request);
      if (u === "/api/health") return handleHealth();
      if (u === "/v1/models") {
        if (method === "OPTIONS") return new Response(null, { status: 200, headers: corsHeaders() });
        if (method !== "GET") return jsonError("method not allowed", 405);
        return await handleModels();
      }
      if (u === "/v1/chat/completions" || u === "/api/stats") return await handleChat(request, env);

      // 404 (JSON, CORS-friendly)
      if (method === "OPTIONS") return new Response(null, { status: 200, headers: corsHeaders() });
      return jsonError(`not found: ${u}`, 404);
    } catch (e) {
      return jsonError(e.message || "internal error", 500);
    }
  },
};
