// ============================================================================
// core.ts — D_thin reconcile PURE LOGIC (no @opencode/plugin dependency)
//
// Split out of the monolithic reconcile.ts during the opencode v2 migration
// (v15.0.0, see docs/opencode-v2-migration-analysis.md §5 steps G-A/G-B) so
// that:
//   1. index.ts stays a thin Plugin.define wrapper (V2 plugin contract).
//   2. index.test.ts imports THIS module directly — the tests exercise the
//      real shipped logic instead of a duplicated copy (the pre-migration
//      test harness duplicated the pass logic inline; that drift risk is
//      gone as of v15).
//   3. The V2 transform idiom is honored: transforms must be synchronous,
//      cheap, replayable, and free of one-time side effects. All async work
//      (gateway fetches) happens in the plugin's interval pass, which then
//      calls ctx.model.reload() to replay the transform over fresh captured
//      state.
//
// CONTRACT (unchanged from v14 — verified by index.test.ts T1-T7):
//   - Models in BOTH gateway catalog and registry  → PRESERVED verbatim
//     (B's tools/limit/name overrides are never touched).
//   - Models in registry but ABSENT from gateway   → DISABLED (enabled=false),
//     never deleted ("disable-not-delete").
//   - Models in gateway but ABSENT from registry   → NOT ADDED (Layer A's job).
//   - Missing/failed gateway catalog for a provider → that provider is SKIPPED
//     entirely (transient outage must never grey out models).
// ============================================================================

// OpenAI-compatible /v1/models response shape (minimal subset we read).
export interface GatewayModel {
  id: string
  mode?: string // "embedding" | "chat" | undefined
}
export interface GatewayModelsResponse {
  data?: GatewayModel[]
}

export interface ReconcileOptions {
  intervalMs?: number // default 300_000 (5 min)
  providers?: string[] // restrict to these provider IDs; undefined = all
  disableMissing?: boolean // default true; false = log-only dry-run
  userAgent?: string // default "opencode/2.3.2"
}

export const DEFAULT_INTERVAL_MS = 300_000
export const DEFAULT_USER_AGENT = "opencode/2.3.2"

// A provider worth reconciling: custom OpenAI-compatible gateway with a
// resolvable API key. Built-ins (no settings.baseURL) and key-less providers
// are excluded at capture time.
export interface ReconcileTarget {
  id: string
  baseURL: string
  apiKey: string
}

export interface MockModelLike {
  id: string
  providerID: string
  enabled: boolean
  [k: string]: unknown
}

export interface ReconcileEditor {
  list: (providerID?: string) => MockModelLike[]
  update: (
    providerID: string,
    modelID: string,
    update: (model: MockModelLike) => void,
  ) => void
  remove?: (providerID: string, modelID: string) => void
}

export interface ReconcileStats {
  preserved: string[]
  disabled: string[]
  logged: string[]
}

// ---------------------------------------------------------------------------
// normalizeTargets — defensive provider-list normalization + target filtering.
//
// ctx.provider.list() may return a plain array, {data:[]}, {providers:[]}, or
// a plain object depending on the @opencode/plugin version. Handle all four
// (verification item H7 in docs/opencode-v2-migration-analysis.md).
// ---------------------------------------------------------------------------
export function normalizeProviderList(rawProviders: unknown): any[] {
  const r: any = rawProviders
  if (Array.isArray(r)) return r
  if (Array.isArray(r?.data)) return r.data
  if (Array.isArray(r?.providers)) return r.providers
  if (r && typeof r === "object") return Object.values(r)
  return []
}

export function normalizeTargets(
  rawProviders: unknown,
  filter?: string[],
  warn: (msg: string) => void = (m) => console.warn(m),
): ReconcileTarget[] {
  const providers = normalizeProviderList(rawProviders)
  const selected = filter ? providers.filter((p) => filter.includes(p.id)) : providers
  const targets: ReconcileTarget[] = []
  for (const provider of selected) {
    const baseURL: string | undefined = provider?.settings?.baseURL
    if (!baseURL) continue // built-in provider — skip silently (T6)
    const apiKey: string | undefined =
      provider?.settings?.apiKey ?? provider?.credentials?.apiKey
    if (!apiKey) {
      warn(`[reconcile] no apiKey for ${provider.id}, skipping`)
      continue // T7
    }
    targets.push({ id: provider.id, baseURL, apiKey })
  }
  return targets
}

// ---------------------------------------------------------------------------
// fetchGatewayModelIDs — fetch a provider's /v1/models catalog.
// Returns null on ANY failure (network, non-200, bad JSON) — callers must
// treat null as "skip this provider this pass" (T4 contract).
// ---------------------------------------------------------------------------
export async function fetchGatewayModelIDs(
  baseURL: string,
  apiKey: string,
  userAgent: string = DEFAULT_USER_AGENT,
): Promise<Set<string> | null> {
  try {
    const norm = baseURL.replace(/\/+$/, "")
    const url = norm.endsWith("/v1") ? `${norm}/models` : `${norm}/v1/models`
    const resp = await fetch(url, {
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "User-Agent": userAgent,
      },
      signal: AbortSignal.timeout(10_000),
    })
    if (!resp.ok) {
      console.warn(`[reconcile] ${url} -> HTTP ${resp.status}, skipping reconcile pass`)
      return null
    }
    const json = (await resp.json()) as GatewayModelsResponse
    const ids = new Set<string>()
    for (const m of json.data ?? []) {
      if (m.mode === "embedding") continue // skip embeddings
      if (!m.id) continue
      ids.add(m.id)
    }
    return ids
  } catch (err) {
    console.warn(`[reconcile] fetch failed for ${baseURL}: ${err}`)
    return null
  }
}

// ---------------------------------------------------------------------------
// applyReconcile — THE reconcile transform body. Synchronous; reads captured
// catalogs only (no I/O — V2 transform rule). One call covers ALL targets:
// the plugin registers exactly ONE ctx.model.transform whose callback is
// `(editor) => applyReconcile(state.targets, state.catalogs, editor, opts)`.
//
// Catalog semantics per target:
//   - Map HAS the baseURL     → reconcile against that Set (preserve/disable)
//   - Map MISSING the baseURL → fetch failed or never fetched → SKIP provider
//     entirely (preserve everything) — T4.
// ---------------------------------------------------------------------------
export function applyReconcile(
  targets: ReconcileTarget[],
  catalogs: Map<string, Set<string>>,
  editor: ReconcileEditor,
  opts: { disableMissing: boolean },
): ReconcileStats {
  const result: ReconcileStats = { preserved: [], disabled: [], logged: [] }
  for (const target of targets) {
    const gatewayIDs = catalogs.get(target.baseURL)
    if (!gatewayIDs) continue // no catalog (fetch failed / not yet fetched) → preserve all (T4)

    const models = editor.list(target.id)
    let disabledCount = 0
    let preservedCount = 0
    for (const model of models) {
      if (gatewayIDs.has(model.id)) {
        preservedCount++
        result.preserved.push(`${target.id}/${model.id}`)
        continue // exists in gateway; preserve verbatim (T2)
      }
      // Ghost: in registry, absent from gateway.
      if (opts.disableMissing) {
        editor.update(target.id, model.id, (draft) => {
          draft.enabled = false
        })
        disabledCount++
        const msg = `[reconcile] disabled ghost: ${target.id}/${model.id}`
        result.disabled.push(`${target.id}/${model.id}`)
        result.logged.push(msg)
        console.log(msg)
      } else {
        const msg = `[reconcile] ghost detected (dry-run): ${target.id}/${model.id}`
        result.logged.push(msg)
        console.log(msg)
      }
    }
    const summary =
      `[reconcile] ${target.id}: ${preservedCount} preserved, ` +
      `${disabledCount} ${opts.disableMissing ? "disabled" : "ghosts (dry-run)"} ` +
      `(gateway catalog: ${gatewayIDs.size} chat models)`
    result.logged.push(summary)
    console.log(summary)
  }
  return result
}
