#!/usr/bin/env node
/* Offline + live validation for cf-oc-proxy-worker (the Workers port of oc-proxy).
 *
 * Offline tests stub globalThis.fetch so NO quota is consumed and NO network
 * call happens; they drive the real Worker fetch handler with canned upstream
 * SSE and assert the full Responses->Chat translation pipeline.
 * Live tests hit opencode.ai read-only endpoints exactly like the deploy-time
 * gates in the Layer P runbooks (health, models).
 *
 * Usage: node scripts/layer3-kit/test-worker.mjs
 * Exit 0 = all pass.
 */
import { readFileSync } from "node:fs";
import worker from "../../download/layer3-activation-kit/cf-oc-proxy-worker/src/index.js";

const ENV = {
  UPSTREAM_BASE_URL: "https://opencode.ai",
  GATEWAY_API_KEY: "oc_sk_test_key",
  SOFT_DEADLINE_MS: "60000",
  ABSOLUTE_DEADLINE_MS: "70000",
};
const OPEN_ENV = { ...ENV, GATEWAY_API_KEY: "" };

let passed = 0, failed = 0;
function ok(name, cond, detail) {
  if (cond) { passed++; console.log(`  PASS  ${name}`); }
  else { failed++; console.log(`  FAIL  ${name}${detail ? " — " + detail : ""}`); }
}

function sseResponse(frames) {
  const body = frames.join("\n\n") + "\n\n";
  return new Response(body, { status: 200, headers: { "content-type": "text/event-stream" } });
}
function dataLine(res) {
  return res.headers.get("data:") ?? "";
}

/* Canned muse-spark (Responses lane) upstream SSE. */
const RESPONSES_FRAMES = [
  `event: response.created\ndata: ${JSON.stringify({ response: { model: "muse-spark-1.3-contributor-free" } })}`,
  `event: response.output_item.added\ndata: ${JSON.stringify({ item: { type: "message" } })}`,
  `event: response.output_text.delta\ndata: ${JSON.stringify({ delta: "Hello" })}`,
  `event: response.output_text.delta\ndata: ${JSON.stringify({ delta: " world" })}`,
  `event: response.output_text.done\ndata: ${JSON.stringify({ text: "Hello world" })}`,
  `event: response.completed\ndata: ${JSON.stringify({ response: { usage: { input_tokens: 5, output_tokens: 2 } } })}`,
  `data: [DONE]`,
];

let upstreamCalls = [];
const realFetch = globalThis.fetch;
function stubFetch(fn) {
  globalThis.fetch = async (url, init) => {
    upstreamCalls.push({ url: String(url), init });
    return fn(url, init);
  };
}
function restoreFetch() { globalThis.fetch = realFetch; }

function chatReq(body, headers = {}, env = ENV) {
  return worker.fetch(new Request("https://w.test/v1/chat/completions", {
    method: "POST",
    headers: { "Content-Type": "application/json", ...headers },
    body: typeof body === "string" ? body : JSON.stringify(body),
  }), env);
}

console.log("== offline: routing & auth ==");
{
  const r = await worker.fetch(new Request("https://w.test/api/health"), ENV);
  const j = await r.json();
  ok("health 200 status ok", r.status === 200 && j.status === "ok" && j.provider === "opencode");
  ok("health lists muse-spark models", Array.isArray(j.models) && j.models.length === 4);
  ok("health has CORS", r.headers.get("access-control-allow-origin") === "*");
}
{
  const r = await worker.fetch(new Request("https://w.test/v1/chat/completions", { method: "OPTIONS" }), ENV);
  ok("OPTIONS preflight 200 + CORS", r.status === 200 && r.headers.get("access-control-allow-origin") === "*");
}
{
  const r = await worker.fetch(new Request("https://w.test/nope"), ENV);
  const j = await r.json();
  ok("404 JSON shape", r.status === 404 && j.error?.message?.includes("not found"));
}
{
  const r = await worker.fetch(new Request("https://w.test/v1/chat/completions", { method: "GET" }), ENV);
  ok("GET chat route -> 405", r.status === 405);
}
{
  const body = JSON.stringify({ model: "oc/muse-spark-1.3-contributor-free", messages: [{ role: "user", content: "hi" }] });
  const r = await worker.fetch(new Request("https://w.test/v1/chat/completions", { method: "POST", headers: { "Content-Type": "application/json" }, body }), ENV);
  ok("no key -> 401", r.status === 401 && (await r.json()).error?.message === "invalid api key");
  const r2 = await worker.fetch(new Request("https://w.test/v1/chat/completions", { method: "POST", headers: { "Content-Type": "application/json", Authorization: "Bearer wrong" }, body }), ENV);
  ok("wrong key -> 401", r2.status === 401);
  const r3 = await worker.fetch(new Request("https://w.test/v1/chat/completions", { method: "POST", headers: { "Content-Type": "application/json", Authorization: "Bearer oc_sk_test_key" }, body }), ENV);
  ok("good key passes auth (reaches model gate or upstream)", r3.status !== 401, `got ${r3.status}`);
}
{
  const body = JSON.stringify({ model: "gpt-4o", messages: [{ role: "user", content: "hi" }] });
  const r = await chatReq(body, { Authorization: "Bearer oc_sk_test_key" });
  const j = await r.json();
  ok("unsupported model -> 400", r.status === 400 && j.error?.message?.includes("unsupported model"));
}

console.log("== offline: /v1/models with stubbed upstream catalog ==");
{
  stubFetch(() => new Response(JSON.stringify({
    data: [
      { id: "muse-spark-1.3-contributor-free", owned_by: "opencode" },
      { id: "deepseek-v4.1-flash-free", owned_by: "opencode" },
      { id: "gpt-4o", owned_by: "openai" },
      { id: "muse-spark-1.3-contributor-free", owned_by: "dup" },
    ],
  }), { status: 200, headers: { "content-type": "application/json" } }));
  const r = await worker.fetch(new Request("https://w.test/v1/models"), ENV);
  const j = await r.json();
  const ids = j.data.map((m) => m.id);
  restoreFetch();
  ok("models 200 object list", r.status === 200 && j.object === "list");
  ok("only *-free exposed", ids.every((id) => id.toLowerCase().includes("free")));
  ok("oc/ aliases added", ids.includes("oc/muse-spark-1.3-contributor-free") && ids.includes("oc/deepseek-v4.1-flash-free"));
  ok("duplicates suppressed", ids.filter((id) => id === "muse-spark-1.3-contributor-free").length === 1);
  ok("gpt-4o filtered out", !ids.some((id) => id === "gpt-4o"));
}

console.log("== offline: streaming POST through canned Responses SSE ==");
{
  stubFetch((url, init) => {
    const h = init.headers;
    ok("upstream URL = /inference/v1/responses for muse-spark", String(url) === "https://opencode.ai/inference/v1/responses");
    ok("upstream UA is v2 form", h["User-Agent"] === "opencode/latest/2.0.26/cli");
    ok("upstream auth Bearer public", h["Authorization"] === "Bearer public");
    ok("upstream session ses_ shape", /^ses_[0-9a-f]{12}[0-9A-Za-z]{14}$/.test(h["x-opencode-session"]));
    ok("upstream accept SSE", h["Accept"] === "text/event-stream");
    const sent = JSON.parse(init.body);
    ok("upstream body stream:true store:false", sent.stream === true && sent.store === false);
    ok("fingerprint tools appended", sent.tools?.some((t) => t.name === "read") && sent.tools?.some((t) => t.name === "shell"));
    return sseResponse(RESPONSES_FRAMES);
  });
  const r = await chatReq(
    { model: "oc/muse-spark-1.3-contributor-free", messages: [{ role: "user", content: "say hi" }], stream: true },
    { Authorization: "Bearer oc_sk_test_key" }
  );
  const text = await r.text();
  restoreFetch();
  ok("stream response 200 + SSE content-type", r.status === 200 && (r.headers.get("content-type") || "").includes("text/event-stream"));
  const chunks = text.split("\n\n").filter((l) => l.startsWith("data: ")).map((l) => l.slice(6));
  ok("ends with [DONE]", chunks[chunks.length - 1] === "[DONE]");
  const parsed = chunks.slice(0, -1).map((s) => JSON.parse(s));
  ok("first chunk is role delta", parsed[0]?.choices?.[0]?.delta?.role === "assistant");
  const content = parsed.map((c) => c.choices?.[0]?.delta?.content || "").join("");
  ok("content deltas concatenate to upstream text", content === "Hello world", JSON.stringify(content));
  const last = parsed[parsed.length - 1];
  ok("final chunk finish_reason stop", last?.choices?.[0]?.finish_reason === "stop");
  ok("final chunk carries usage", last?.usage?.total_tokens === 7);
}

console.log("== offline: non-stream POST returns single chat.completion ==");
{
  stubFetch(() => sseResponse(RESPONSES_FRAMES));
  const r = await chatReq(
    { model: "muse-spark-1.3-contributor-free", messages: [{ role: "user", content: "say hi" }] },
    { Authorization: "Bearer oc_sk_test_key" }
  );
  const j = await r.json();
  restoreFetch();
  ok("non-stream 200 JSON", r.status === 200 && j.object === "chat.completion");
  ok("message content", j.choices?.[0]?.message?.content === "Hello world");
  ok("finish_reason stop", j.choices?.[0]?.finish_reason === "stop");
  ok("usage propagated", j.usage?.total_tokens === 7);
}

console.log("== offline: chat lane (non-muse free model) relays OpenAI chunks ==");
{
  const CHAT_FRAMES = [
    `data: ${JSON.stringify({ id: "chatcmpl-x", model: "deepseek-v4.1-flash-free", choices: [{ index: 0, delta: { role: "assistant", content: "Hey" }, finish_reason: null }] })}`,
    `data: ${JSON.stringify({ id: "chatcmpl-x", model: "deepseek-v4.1-flash-free", choices: [{ index: 0, delta: { content: "!" }, finish_reason: "stop" }] })}`,
    `data: [DONE]`,
  ];
  stubFetch((url) => {
    ok("chat lane URL = /inference/v1/chat/completions", String(url) === "https://opencode.ai/inference/v1/chat/completions");
    return sseResponse(CHAT_FRAMES);
  });
  const r = await chatReq(
    { model: "deepseek-v4.1-flash-free", messages: [{ role: "user", content: "hey" }], stream: true },
    { Authorization: "Bearer oc_sk_test_key" }
  );
  const text = await r.text();
  restoreFetch();
  const chunks = text.split("\n\n").filter((l) => l.startsWith("data: ")).map((l) => l.slice(6)).filter((s) => s !== "[DONE]").map(JSON.parse);
  const content = chunks.map((c) => c.choices?.[0]?.delta?.content || "").join("");
  ok("chat lane relays content", content === "Hey!");
  const finishes = chunks.map((c) => c.choices?.[0]?.finish_reason).filter(Boolean);
  ok("intermediate finish_reason stripped, own final emitted", finishes.length === 1 && finishes[0] === "stop");
}

console.log("== offline: upstream error passthrough ==");
{
  stubFetch(() => new Response(JSON.stringify({ error: { message: "FreeUsageLimitError" } }), { status: 429 }));
  const r = await chatReq(
    { model: "oc/muse-spark-1.3-contributor-free", messages: [{ role: "user", content: "hi" }] },
    { Authorization: "Bearer oc_sk_test_key" }
  );
  const j = await r.json();
  restoreFetch();
  ok("429 forwarded with upstream body", r.status === 429 && j.error?.message === "FreeUsageLimitError");
}

console.log("== offline: /api/stats isolate memory ==");
{
  const r = await worker.fetch(new Request("https://w.test/api/stats"), ENV);
  const j = await r.json();
  ok("stats 200 ok", r.status === 200 && j.ok === true);
  ok("stats counted offline turns", j.totals.requests >= 4, `requests=${j.totals.requests}`);
  ok("stats pool disabled (Workers)", j.pool?.enabled === false);
  ok("stats has model rows", Array.isArray(j.models) && j.models.length >= 1);
}

console.log("== live: read-only gates (no quota spent) ==");
restoreFetch();
{
  const r = await worker.fetch(new Request("https://w.test/api/health"), OPEN_ENV);
  const j = await r.json();
  ok("live health", r.status === 200 && j.status === "ok");
}
{
  const r = await worker.fetch(new Request("https://w.test/v1/models"), OPEN_ENV);
  const j = await r.json();
  const ids = (j.data || []).map((m) => m.id);
  ok("live /v1/models 200", r.status === 200);
  ok("live models non-empty and all *-free", ids.length >= 1 && ids.every((id) => id.toLowerCase().includes("free")), `count=${ids.length}`);
  console.log(`        live model count: ${ids.length}`);
}

console.log(`\nRESULT: ${passed} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);
