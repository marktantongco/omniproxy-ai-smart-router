// opencode-plugin-omniproxy — OpenCode v2 plugin
//
// Verified against @opencode/plugin@2.2.7 dist/promise/*.d.ts:
//   - Plugin.define({ id, setup }) — the only V2 entrypoint
//   - ctx.plugin: Pick<PluginApi, "list"> — list() is the only method
//   - ctx.provider.transform(editor => ...) — provider/model registration
//   - ctx.session.hook("http.request", cb) — HTTP interception
//   - SessionHttpRequest.request is MUTABLE (rewrite to relay)
//   - SessionHttpResponse.response is MUTABLE
//   - SessionRetry.decision is MUTABLE: { retry: false } | { retry: true; delay: number }
//   - Registration.dispose() for cleanup
//
// Coexistence with @nofendian17/opencode-relay-plugin:
//   If relay-plugin is detected via ctx.plugin.list(), OmniProxy defers
//   HTTP routing to it and only contributes /v1/models discovery. This
//   is the only sound design given that the plugin domain exposes no
//   mutation API (verified: ctx.plugin = Pick<PluginApi, "list">).

import { Plugin } from "@opencode/plugin";

// ─── Types ────────────────────────────────────────────────────────────────

interface OmniProxyOptions {
  url?: string | string[];
  debug?: boolean;
  discoverModels?: boolean;
}

interface PluginInfo {
  id: string;
  source:
    | { type: "package"; target: string; version?: string }
    | { type: "local"; path: string }
    | { type: "sdk" };
  state: { status: "active" } | { status: "failed"; error: string };
}

const RELAY_PLUGIN_TARGET = "@nofendian17/opencode-relay-plugin";
const ZEN_ORIGIN = "https://opencode.ai";

// ─── Helpers ──────────────────────────────────────────────────────────────

function normalizeUrls(input: unknown): string[] {
  if (!input) return [];
  if (typeof input === "string") {
    return input.split(",").map((s) => s.trim()).filter(Boolean);
  }
  if (Array.isArray(input)) {
    return input.filter((s): s is string => typeof s === "string" && s.length > 0);
  }
  return [];
}

function log(debug: boolean, msg: string): void {
  // V2 ctx has no log API (verified). Use console.log with a prefix,
  // matching @nofendian17/opencode-relay-plugin's pattern.
  console.log(`[omniproxy] ${msg}`);
  if (debug) {
    // Verbose per-request logging would go here.
  }
}

// ─── Model discovery ──────────────────────────────────────────────────────

interface DiscoveredModel {
  id: string;
  owned_by: string;
}

interface ModelInfoResponse {
  data: Array<{
    model_name: string;
    litellm_params: {
      model: string;
      api_base: string;
      custom_llm_provider: string;
    };
    model_info: {
      mode: string;
      supports_function_calling: boolean;
      supports_vision: boolean;
      max_tokens: number;
      max_input_tokens: number;
      provider_priority: number;
      provider_available: boolean;
      key_pool_status: string;
    };
  }>;
}

async function fetchModels(baseUrl: string): Promise<DiscoveredModel[]> {
  try {
    const resp = await fetch(`${baseUrl}/v1/models`);
    if (!resp.ok) {
      log(true, `model discovery failed: HTTP ${resp.status}`);
      return [];
    }
    const json = (await resp.json()) as { data: DiscoveredModel[] };
    return json.data ?? [];
  } catch (err) {
    log(true, `model discovery error: ${err}`);
    return [];
  }
}

// ─── Plugin definition ───────────────────────────────────────────────────

export default Plugin.define({
  id: "omniproxy",
  async setup(ctx) {
    const opts = (ctx.options ?? {}) as OmniProxyOptions;
    const urls = normalizeUrls(opts.url ?? process.env.OMNIPROXY_URL);
    if (urls.length === 0) {
      log(false, "disabled — set url or OMNIPROXY_URL");
      return;
    }
    const target = urls[0];
    log(false, `init — target=${target}`);

    // ── Coexistence probe ──────────────────────────────────────────────
    // VERIFIED: ctx.plugin: Pick<PluginApi, "list"> — list() is the only
    // method. No API to mutate another plugin's options at runtime.
    const plugins = (await ctx.plugin.list()) as PluginInfo[];
    const relayActive = plugins.some(
      (p) =>
        p.source.type === "package" &&
        p.source.target === RELAY_PLUGIN_TARGET &&
        p.state.status === "active",
    );

    if (relayActive) {
      log(false, "relay-plugin detected — deferring HTTP routing, contributing models only");
    } else {
      log(false, "no relay-plugin — installing direct HTTP hooks");
    }

    // ── Provider registration ─────────────────────────────────────────
    // VERIFIED: ctx.provider.transform(editor => { editor.add(...); editor.update(...) })
    const providerReg = await ctx.provider.transform((editor) => {
      // Re-enable built-in opencode (Zen) provider if disabled.
      // Matches relay-plugin's exact pattern.
      editor.update("opencode", (provider) => {
        provider.disabled = false;
      });
    });

    // ── Model discovery (OmniProxy's value-add over relay-plugin) ─────
    let modelsReg = null;
    if (opts.discoverModels !== false) {
      const models = await fetchModels(target);
      if (models.length > 0) {
        log(false, `discovered ${models.length} models from ${target}`);
        modelsReg = await ctx.provider.transform((editor) => {
          // Register OmniProxy as an OpenAI-compatible provider.
          // The actual model list comes from OmniProxy's /v1/models.
          editor.add({
            info: {
              id: "omniproxy",
              name: "OmniProxy (smart router)",
              // @ts-expect-error — Provider.Info is a complex schema; we provide the minimum
              npm: "@ai-sdk/openai-compatible",
              api: `${target}/v1`,
              options: {
                apiKey: process.env.OMNIPROXY_API_KEY ?? "anything-works",
              },
            } as any,
            models: models.map((m) => ({
              id: m.id,
              name: m.id,
              // @ts-expect-error — Model.Info minimum fields
              providerID: "omniproxy",
            })) as any,
          });
        });
      }
    }

    // ── HTTP hooks — ONLY if relay-plugin is absent ──────────────────
    let httpReqReg = null;
    let httpResReg = null;
    let retryReg = null;

    if (!relayActive) {
      let rotation = 0;

      // VERIFIED: ctx.session.hook("http.request", cb) → Promise<Registration>
      // VERIFIED: SessionHttpRequest.request is MUTABLE
      httpReqReg = await ctx.session.hook("http.request", (input) => {
        const url = new URL(input.request.url);
        // Only intercept opencode.ai traffic (Zen + inference).
        // Other providers are left untouched (matches relay-plugin scope).
        if (url.origin !== ZEN_ORIGIN) return;

        const relay = urls[rotation++ % urls.length];
        const headers = new Headers(input.request.headers);
        // Relay protocol headers (matches @nofendian17/opencode-relay-plugin)
        headers.set("x-relay-target", url.origin);
        headers.set("x-relay-path", url.pathname + url.search);

        input.request = new Request(`${relay}/relay`, {
          method: input.request.method,
          headers,
          body: input.request.body,
          // @ts-expect-error — duplex required for streaming bodies in Node 18+
          duplex: "half",
        });

        if (opts.debug) {
          log(true, `${input.request.method} ${url.pathname} → ${relay}/relay`);
        }
      });

      // VERIFIED: SessionHttpResponse.response is MUTABLE
      httpResReg = await ctx.session.hook("http.response", (input) => {
        const url = new URL(input.request.url);
        if (url.origin !== ZEN_ORIGIN) return;
        // Non-200 responses are handled by retry hook (rotation advances on next http.request)
        if (!input.response.ok && opts.debug) {
          log(true, `relay returned ${input.response.status} for ${url.pathname}`);
        }
      });

      // VERIFIED: SessionRetry.decision is MUTABLE
      retryReg = await ctx.session.hook("retry", (input) => {
        const url = new URL(input.request.url);
        if (url.origin !== ZEN_ORIGIN) return;
        // Force retry on network errors — next attempt picks the next relay
        input.decision = { retry: true, delay: 0 };
        if (opts.debug) {
          log(true, `retrying ${url.pathname} (attempt ${input.attempt})`);
        }
      });
    }

    // ── Cleanup ────────────────────────────────────────────────────────
    // VERIFIED: setup returns Cleanup = () => Promise<void> | void
    // VERIFIED: Registration.dispose() exists on all hook/transform registrations
    return async () => {
      await providerReg.dispose();
      if (modelsReg) await modelsReg.dispose();
      if (httpReqReg) await httpReqReg.dispose();
      if (httpResReg) await httpResReg.dispose();
      if (retryReg) await retryReg.dispose();
      log(false, "unloaded");
    };
  },
});
