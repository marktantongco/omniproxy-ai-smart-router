// ============================================================================
// index.ts — Layer D_thin: ghost reconciliation plugin for opencode v2
// (V2-native plugin wrapper — ported in v15.0.0, see
//  docs/opencode-v2-migration-analysis.md)
//
// Plugin ID: opencode.reconcile
// Package:   @opencode/plugin (V2 API: Plugin.define + setup(ctx))
// Layout:    THIS FILE IS THE DIRECTORY ENTRYPOINT. V2 requires configured
//            local plugin paths to name DIRECTORIES — the pre-v15 layout
//            (plugins/reconcile.ts referenced as "./plugins/reconcile") was
//            skipped with a warning by V2 loaders (migration item M-1).
//
// WHAT IT DOES (unchanged from v14 — the disable-not-delete contract)
//
//   For every provider whose `settings.baseURL` points at a gateway exposing
//   `/v1/models`, periodically fetch the live catalog and reconcile the
//   runtime model registry against it:
//
//     - in BOTH gateway and registry  → PRESERVED VERBATIM (B's overrides
//       — tools/limit/name — never touched; contract C2/C3/C7).
//     - in registry but ABSENT from gateway → DISABLED (enabled=false),
//       never deleted ("disable-not-delete"; closes the ghost-model gap).
//     - in gateway but ABSENT from registry → NOT ADDED (Layer A's job).
//     - gateway fetch FAILED → provider skipped entirely this pass (a
//       transient outage must never grey out models).
//
// V2 MIGRATION NOTE (item M-2): the pre-v15 plugin called ctx.model.transform
// inside every interval pass. V2 transforms are PERSISTENT registrations —
// that leaked one transform per pass. The V2-native idiom used here:
//
//   1. Register exactly ONE ctx.model.transform at setup; its synchronous
//      callback reads CAPTURED state (targets + catalogs) — no I/O.
//   2. The interval pass does all async work (provider re-capture + gateway
//      fetches), mutates the captured state, then calls ctx.model.reload()
//      once to replay the transform over fresh state.
//
// CONFIGURATION (unchanged)
//
//   Activate in opencode.json:
//
//     {
//       "$schema": "https://opencode.ai/config.json",
//       "plugins": [
//         { "package": "./plugins/reconcile", "options": {
//             "intervalMs": 300000,          // refresh interval (default: 5 min)
//             "providers": ["gateway"],      // restrict to these provider IDs
//             "disableMissing": true,        // false = log-only dry-run
//             "userAgent": "opencode/2.3.2"  // UA for /v1/models fetch
//         }}
//       ]
//     }
//
// COEXISTENCE (unchanged)
//   - Layer A discovery: compatible (A adds; D_thin disables ghosts; both run
//     as separate transforms in registration order — D_thin delays its first
//     pass 5 s so A registers first).
//   - opencode-egress-router (:8318): compatible (catalog read vs chat rewrite).
//   - SphinX-lite shim: compatible (shim wraps the binary; D_thin runs inside).
// ============================================================================

import { Plugin } from "@opencode/plugin"
import {
  applyReconcile,
  fetchGatewayModelIDs,
  normalizeTargets,
  DEFAULT_INTERVAL_MS,
  DEFAULT_USER_AGENT,
  type ReconcileOptions,
  type ReconcileTarget,
} from "./core"

export default Plugin.define({
  id: "opencode.reconcile",
  async setup(ctx) {
    const opts: ReconcileOptions = (ctx.options as ReconcileOptions) ?? {}
    const intervalMs = opts.intervalMs ?? DEFAULT_INTERVAL_MS
    const userAgent = opts.userAgent ?? DEFAULT_USER_AGENT
    const disableMissing = opts.disableMissing ?? true
    const providerFilter = opts.providers // undefined = all

    // ---- Captured state (read by the transform; mutated by the pass) ------
    const state: {
      targets: ReconcileTarget[]
      catalogs: Map<string, Set<string>> // baseURL -> chat model IDs
    } = { targets: [], catalogs: new Map() }

    // Re-capture targets every pass (providers may load after plugin setup).
    async function refreshTargets() {
      try {
        const rawProviders: unknown = await (ctx as any).provider.list()
        state.targets = normalizeTargets(rawProviders, providerFilter)
      } catch (err) {
        // If provider enumeration fails, keep the previous targets — a stale
        // target list is better than an empty one (empty = preserve all,
        // which is the safe direction).
        console.warn(`[reconcile] provider list failed, keeping previous targets: ${err}`)
      }
    }

    // ---- One reconcile pass: fetch catalogs → mutate state → reload -------
    async function reconcilePass() {
      try {
        await refreshTargets()
        let fetched = 0
        for (const target of state.targets) {
          const ids = await fetchGatewayModelIDs(target.baseURL, target.apiKey, userAgent)
          if (ids === null) {
            state.catalogs.delete(target.baseURL) // fetch failed → skip provider (T4)
            continue
          }
          state.catalogs.set(target.baseURL, ids)
          fetched++
        }
        if (fetched > 0) {
          // Replay the persistent transform over the fresh captured state.
          await (ctx as any).model.reload()
        }
      } catch (err) {
        console.error(`[reconcile] pass failed: ${err}`)
      }
    }

    // ---- THE single persistent transform (registered exactly once) --------
    // Synchronous, cheap, no I/O — reads captured state only (V2 rule).
    await (ctx as any).model.transform((editor: any) => {
      applyReconcile(state.targets, state.catalogs, editor, { disableMissing })
    })

    // First pass after a short delay (Layer A registers its models first —
    // transform replay order is registration order, D_thin runs after A).
    const startupDelay = setTimeout(() => {
      void reconcilePass()
    }, 5_000)

    // Periodic refresh.
    const timer = setInterval(() => {
      void reconcilePass()
    }, intervalMs)

    // Cleanup: clear timers on unload. Hook/transform registrations are
    // disposed automatically by the plugin loader (V2 contract).
    return () => {
      clearTimeout(startupDelay)
      clearInterval(timer)
    }
  },
})
