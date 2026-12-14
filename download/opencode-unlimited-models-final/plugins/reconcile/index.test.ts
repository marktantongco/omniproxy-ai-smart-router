// index.test.ts — unit test for the D_thin reconcile plugin CORE LOGIC
//
// v15.0.0 migration note: the pre-migration harness (reconcile.test.ts)
// DUPLICATED the pass logic inline because the plugin was a monolith mixing
// Plugin.define with logic. The logic now lives in core.ts (zero
// @opencode/plugin dependency), so these tests import and exercise the REAL
// shipped functions — no drift risk.
//
// Contract under test (unchanged from v14):
//   T1  ghost model is DISABLED (enabled=false), not deleted
//   T2  B's overrides are PRESERVED (tools/limit/name untouched)
//   T3  dry-run mode (disableMissing=false) detects but doesn't disable
//   T4  missing/failed gateway catalog skips disable — preserves all
//   T5  providerFilter restricts reconcile to specific provider IDs
//   T6  built-in providers (no settings.baseURL) are skipped
//   T7  provider with no apiKey is skipped
//   T8  (new, v15) one applyReconcile call covers MULTIPLE targets — the
//       single-persistent-transform idiom (migration item M-2)

import { describe, test, expect, beforeEach } from "bun:test"
import {
  applyReconcile,
  normalizeTargets,
  type ReconcileTarget,
  type ReconcileEditor,
  type MockModelLike,
} from "./core"

// --- Mock registry + editor (same semantics as the pre-v15 harness) --------
interface MockModelInfo extends MockModelLike {
  capabilities?: { tools?: boolean }
  limit?: { context?: number; output?: number }
  name?: string
}

let registry: MockModelInfo[]

function makeEditor(): ReconcileEditor {
  return {
    list: (providerID?: string) =>
      providerID ? registry.filter((m) => m.providerID === providerID) : registry,
    update: (pid, mid, update) => {
      const m = registry.find((x) => x.providerID === pid && x.id === mid)
      if (m) update(m)
    },
    remove: (pid, mid) => {
      registry = registry.filter((x) => !(x.providerID === pid && x.id === mid))
    },
  }
}

describe("D_thin reconcile plugin (core.ts)", () => {
  beforeEach(() => {
    // Initial registry: B's explicit entries (preserved from opencode.json)
    registry = [
      {
        id: "kimi-k3", providerID: "opencode", enabled: true,
        capabilities: { tools: true }, limit: { context: 1048576, output: 131072 },
        name: "Kimi K3",
      },
      { id: "claude-haiku-5-5", providerID: "opencode", enabled: true,
        capabilities: { tools: true } },
      // This will be a ghost in T1 (gateway doesn't list it)
      { id: "legacy-model-removed-from-gateway", providerID: "opencode", enabled: true },
    ]
  })

  test("T1: ghost model is DISABLED (enabled=false), not deleted", () => {
    const gatewayIDs = new Set(["kimi-k3", "claude-haiku-5-5"])
    const targets: ReconcileTarget[] = [
      { id: "opencode", baseURL: "https://opencode.ai/inference/v1", apiKey: "oc_sk_test" },
    ]
    const catalogs = new Map([["https://opencode.ai/inference/v1", gatewayIDs]])

    const result = applyReconcile(targets, catalogs, makeEditor(), { disableMissing: true })

    expect(result.preserved).toContain("opencode/kimi-k3")
    expect(result.preserved).toContain("opencode/claude-haiku-5-5")
    expect(result.disabled).toEqual(["opencode/legacy-model-removed-from-gateway"])

    // Confirm the ghost is disabled (enabled=false) but STILL IN THE REGISTRY
    const ghost = registry.find((m) => m.id === "legacy-model-removed-from-gateway")
    expect(ghost).toBeDefined() // disable-not-delete contract
    expect(ghost!.enabled).toBe(false)
  })

  test("T2: B's overrides are PRESERVED (tools/limit/name untouched)", () => {
    const gatewayIDs = new Set(["kimi-k3", "claude-haiku-5-5"])
    const targets: ReconcileTarget[] = [
      { id: "opencode", baseURL: "https://opencode.ai/inference/v1", apiKey: "oc_sk_test" },
    ]
    const catalogs = new Map([["https://opencode.ai/inference/v1", gatewayIDs]])

    applyReconcile(targets, catalogs, makeEditor(), { disableMissing: true })

    const kimi = registry.find((m) => m.id === "kimi-k3")!
    expect(kimi.enabled).toBe(true) // still enabled
    expect(kimi.capabilities?.tools).toBe(true) // B's tools override preserved
    expect(kimi.limit?.context).toBe(1048576) // B's context limit preserved
    expect(kimi.limit?.output).toBe(131072) // B's output limit preserved
    expect(kimi.name).toBe("Kimi K3") // B's name override preserved
  })

  test("T3: dry-run mode (disableMissing=false) detects but doesn't disable", () => {
    const gatewayIDs = new Set(["kimi-k3", "claude-haiku-5-5"])
    const targets: ReconcileTarget[] = [
      { id: "opencode", baseURL: "https://opencode.ai/inference/v1", apiKey: "oc_sk_test" },
    ]
    const catalogs = new Map([["https://opencode.ai/inference/v1", gatewayIDs]])

    const result = applyReconcile(targets, catalogs, makeEditor(), { disableMissing: false })

    expect(result.disabled).toEqual([]) // nothing disabled
    expect(result.logged).toContain(
      "[reconcile] ghost detected (dry-run): opencode/legacy-model-removed-from-gateway",
    )

    const ghost = registry.find((m) => m.id === "legacy-model-removed-from-gateway")!
    expect(ghost.enabled).toBe(true)
  })

  test("T4: missing gateway catalog (fetch failed) skips provider — preserves all", () => {
    // Simulate fetch failure: catalogs has NO entry for the baseURL
    // (the plugin deletes the entry when fetchGatewayModelIDs returns null)
    const targets: ReconcileTarget[] = [
      { id: "opencode", baseURL: "https://opencode.ai/inference/v1", apiKey: "oc_sk_test" },
    ]
    const catalogs = new Map<string, Set<string>>() // empty = fetch failed

    const result = applyReconcile(targets, catalogs, makeEditor(), { disableMissing: true })

    expect(result.disabled).toEqual([])
    expect(result.preserved).toEqual([])
    expect(registry.every((m) => m.enabled)).toBe(true)
  })

  test("T5: providerFilter restricts reconcile to specific provider IDs", () => {
    const gatewayIDs = new Set(["kimi-k3", "claude-haiku-5-5"])

    // Two providers, both with custom baseURL, but only "opencode" passes the filter
    const providers = [
      { id: "opencode",
        settings: { baseURL: "https://opencode.ai/inference/v1", apiKey: "oc_sk_test" } },
      { id: "other-gateway",
        settings: { baseURL: "https://other.example.com/v1", apiKey: "oc_sk_test2" } },
    ]
    const targets = normalizeTargets(providers, ["opencode"])
    expect(targets).toHaveLength(1)
    expect(targets[0].id).toBe("opencode")

    // Add a model under other-gateway that should NOT be touched
    registry.push({ id: "other-gateway-model", providerID: "other-gateway", enabled: true })

    const catalogs = new Map([["https://opencode.ai/inference/v1", gatewayIDs]])
    const result = applyReconcile(targets, catalogs, makeEditor(), { disableMissing: true })

    expect(result.disabled).toEqual(["opencode/legacy-model-removed-from-gateway"])
    const other = registry.find((m) => m.id === "other-gateway-model")!
    expect(other.enabled).toBe(true)
  })

  test("T6: built-in providers (no settings.baseURL) are skipped", () => {
    const providers = [{ id: "anthropic" }] // built-in, no settings
    const targets = normalizeTargets(providers)
    expect(targets).toEqual([])

    const result = applyReconcile(targets, new Map(), makeEditor(), { disableMissing: true })
    expect(result.preserved).toEqual([])
    expect(result.disabled).toEqual([])
    expect(result.logged).toEqual([])
  })

  test("T7: provider with no apiKey is skipped", () => {
    const warns: string[] = []
    const providers = [
      { id: "missing-key-provider",
        settings: { baseURL: "https://gateway.example.com/v1" } }, // no apiKey
    ]
    const targets = normalizeTargets(providers, undefined, (m) => warns.push(m))
    expect(targets).toEqual([])
    expect(warns.some((w) => w.includes("no apiKey for missing-key-provider"))).toBe(true)

    const result = applyReconcile(targets, new Map(), makeEditor(), { disableMissing: true })
    expect(result.disabled).toEqual([])
    expect(result.preserved).toEqual([])
    expect(registry.every((m) => m.enabled)).toBe(true)
  })

  test("T8: one applyReconcile call covers MULTIPLE targets (single-transform idiom)", () => {
    // v15 migration item M-2: the plugin registers exactly ONE transform whose
    // callback reconciles ALL targets in a single pass. This test pins the
    // multi-target behavior of that one call.
    registry.push({ id: "ghost-on-second", providerID: "second-gw", enabled: true })

    const targets: ReconcileTarget[] = [
      { id: "opencode", baseURL: "https://gw1.example.com/v1", apiKey: "k1" },
      { id: "second-gw", baseURL: "https://gw2.example.com/v1", apiKey: "k2" },
    ]
    const catalogs = new Map<string, Set<string>>([
      ["https://gw1.example.com/v1", new Set(["kimi-k3", "claude-haiku-5-5"])],
      ["https://gw2.example.com/v1", new Set(["nothing-matches"])],
    ])

    const result = applyReconcile(targets, catalogs, makeEditor(), { disableMissing: true })

    // Ghosts from BOTH providers disabled in the ONE call
    expect(result.disabled).toEqual([
      "opencode/legacy-model-removed-from-gateway",
      "second-gw/ghost-on-second",
    ])
    // Both ghosts disabled, neither deleted
    expect(registry.find((m) => m.id === "legacy-model-removed-from-gateway")!.enabled).toBe(false)
    expect(registry.find((m) => m.id === "ghost-on-second")!.enabled).toBe(false)
    expect(registry.find((m) => m.id === "legacy-model-removed-from-gateway")).toBeDefined()
    expect(registry.find((m) => m.id === "ghost-on-second")).toBeDefined()
  })

  test("T9: partial fetch failure — failed provider skipped, healthy provider reconciled", () => {
    // Two targets; gw1 fetch failed (no catalog entry), gw2 healthy.
    // gw1's models must ALL be preserved; gw2's ghost still disabled.
    registry.push({ id: "ghost-on-second", providerID: "second-gw", enabled: true })

    const targets: ReconcileTarget[] = [
      { id: "opencode", baseURL: "https://gw1.example.com/v1", apiKey: "k1" },
      { id: "second-gw", baseURL: "https://gw2.example.com/v1", apiKey: "k2" },
    ]
    const catalogs = new Map<string, Set<string>>([
      // gw1 ABSENT — fetch failed this pass
      ["https://gw2.example.com/v1", new Set(["nothing-matches"])],
    ])

    const result = applyReconcile(targets, catalogs, makeEditor(), { disableMissing: true })

    // gw1 untouched (no preserved/disabled entries for opencode/*)
    expect(result.preserved.every((p) => !p.startsWith("opencode/"))).toBe(true)
    expect(result.disabled.every((d) => !d.startsWith("opencode/"))).toBe(true)
    // gw1 ghosts still enabled (transient outage must not grey out models)
    expect(registry.find((m) => m.id === "legacy-model-removed-from-gateway")!.enabled).toBe(true)
    // gw2 ghost disabled
    expect(result.disabled).toEqual(["second-gw/ghost-on-second"])
  })
})
