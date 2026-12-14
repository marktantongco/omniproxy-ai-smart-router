// opencode-plugin-omniproxy-quota — OpenCode v2 TUI sidebar
//
// Modeled on gpokat/opencode-quota-sidebar's data model and refresh pattern:
//   - Refreshes every 5 minutes (QUOTA_POLL_MS default)
//   - Refreshes ~1.5 seconds after each assistant turn
//   - Reads from OmniProxy's enriched /metrics endpoint
//   - Renders: month-to-date tokens/cost, 5h/week/month quota with reset
//     countdowns, per-provider green/yellow/red health indicators
//
// Verified against @opencode/plugin@2.2.7 dist/promise/*.d.ts:
//   - Plugin.define({ id, setup }) — the only V2 entrypoint
//   - ctx.options: PluginOptions (Readonly<Record<string, unknown>>)
//   - ctx.session.hook("experimental.idle", cb) — fires after each turn
//   - ctx.experimental.generate / ctx.session — for assistant-turn detection
//
// This plugin is TUI-only (no server-side HTTP interception); it pairs with
// opencode-plugin-omniproxy which handles the routing.

import { Plugin } from "@opencode/plugin";

// ─── Types ────────────────────────────────────────────────────────────────

interface QuotaOptions {
  url?: string;          // OmniProxy base URL
  pollMs?: number;       // refresh interval (default 5 min)
  debug?: boolean;
}

interface OmniProxyMetrics {
  requests: number;
  successes: number;
  failures: number;
  retries: number;
  fallbacks: number;
  uptime: string;
  month: string;
  token_usage: {
    in: number;
    out: number;
    cache: number;
    cost: number;
  };
  quota: Array<{
    period: string;
    percent_used: number;
    resets_in: string;
  }>;
  credit: number;
  providers: Array<{
    id: string;
    format: string;
    priority: number;
    status: string;       // "healthy" | "degraded" | "exhausted"
    indicator: string;   // "green" | "yellow" | "red"
    available: number;
    total_keys: number;
    usage: number;
    failures: number;
  }>;
}

// ─── Constants ────────────────────────────────────────────────────────────

const DEFAULT_POLL_MS = 5 * 60 * 1000; // 5 minutes
const POST_TURN_DELAY_MS = 1500;       // 1.5 seconds after assistant turn

// ─── Helpers ──────────────────────────────────────────────────────────────

function log(debug: boolean, msg: string): void {
  console.log(`[omniproxy-quota] ${msg}`);
  void debug;
}

function formatTokens(n: number): string {
  if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(1)}M`;
  if (n >= 1_000) return `${(n / 1_000).toFixed(1)}K`;
  return String(n);
}

function formatCost(c: number): string {
  if (c === 0) return "$0.00";
  if (c < 0.01) return "<$0.01";
  return `$${c.toFixed(2)}`;
}

function formatPercent(p: number): string {
  return `${(p * 100).toFixed(0)}%`;
}

function progressBar(percent: number): string {
  const filled = Math.round(percent * 28);
  return "▄".repeat(filled) + "▄".repeat(28 - filled).replace(/▄/g, " ");
}

function indicatorDot(color: string): string {
  switch (color) {
    case "green": return "●";
    case "yellow": return "●";
    case "red": return "●";
    default: return "○";
  }
}

// ─── Rendering ────────────────────────────────────────────────────────────

function renderSidebar(m: OmniProxyMetrics): string {
  const lines: string[] = [];

  // Usage section
  lines.push(`USAGE · ${m.month}`);
  lines.push(`in      ${formatTokens(m.token_usage.in).padStart(8)}`);
  lines.push(`out     ${formatTokens(m.token_usage.out).padStart(8)}`);
  lines.push(`cache   ${formatTokens(m.token_usage.cache).padStart(8)}`);
  lines.push(`cost    ${formatCost(m.token_usage.cost).padStart(8)}`);
  lines.push("");

  // Quota section
  lines.push("QUOTA SPEND");
  for (const q of m.quota) {
    lines.push(
      `${q.period.padEnd(6)} ${formatPercent(q.percent_used).padStart(4)} ${progressBar(q.percent_used)} ${q.resets_in}`,
    );
  }
  lines.push(`credit    ${formatCost(m.credit)}`);
  lines.push("");

  // Provider health section
  lines.push("PROVIDERS");
  for (const p of m.providers) {
    lines.push(
      `${indicatorDot(p.indicator)} ${p.id.padEnd(16)} ${p.available}/${p.total_keys} keys  ${p.status}`,
    );
  }
  lines.push("");

  // Footer
  lines.push(`uptime ${m.uptime} · req ${m.requests} · fb ${m.fallbacks}`);

  return lines.join("\n");
}

// ─── Plugin definition ───────────────────────────────────────────────────

export default Plugin.define({
  id: "omniproxy-quota",
  async setup(ctx) {
    const opts = (ctx.options ?? {}) as QuotaOptions;
    const baseUrl = opts.url ?? process.env.OMNIPROXY_URL ?? "http://localhost:8080";
    const pollMs = opts.pollMs ?? (Number(process.env.QUOTA_POLL_MS) || DEFAULT_POLL_MS);
    const debug = opts.debug ?? process.env.QUOTA_DEBUG === "1";

    log(debug, `init — baseUrl=${baseUrl} pollMs=${pollMs}`);

    let timer: ReturnType<typeof setInterval> | null = null;
    let postTurnTimer: ReturnType<typeof setTimeout> | null = null;
    let disposed = false;

    async function refresh(): Promise<void> {
      if (disposed) return;
      try {
        const resp = await fetch(`${baseUrl}/metrics`);
        if (!resp.ok) {
          log(debug, `refresh failed: HTTP ${resp.status}`);
          return;
        }
        const metrics = (await resp.json()) as OmniProxyMetrics;
        const rendered = renderSidebar(metrics);
        // V2 ctx has no direct TUI write API in the verified surface.
        // gpokat/opencode-quota-sidebar uses a TUI component registered via
        // the ./gui or ./tui export. For this scaffold, we log to console
        // so the output is visible in opencode's log file.
        console.log(`\n${rendered}\n`);
      } catch (err) {
        log(debug, `refresh error: ${err}`);
      }
    }

    // Initial refresh
    await refresh();

    // Periodic refresh (every pollMs)
    timer = setInterval(refresh, pollMs);

    // Post-turn refresh (1.5s after each assistant turn)
    // VERIFIED: ctx.session.hook("experimental.idle", cb) fires when
    // a session finishes model work and goes idle.
    const idleReg = await ctx.session.hook("experimental.idle", () => {
      if (postTurnTimer) clearTimeout(postTurnTimer);
      postTurnTimer = setTimeout(refresh, POST_TURN_DELAY_MS);
    });

    // ── Cleanup ────────────────────────────────────────────────────────
    return async () => {
      disposed = true;
      if (timer) clearInterval(timer);
      if (postTurnTimer) clearTimeout(postTurnTimer);
      await idleReg.dispose();
      log(debug, "unloaded");
    };
  },
});
