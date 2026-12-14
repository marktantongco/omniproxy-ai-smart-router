import { Plugin } from "@opencode/plugin"
import * as fs from "node:fs"

// verify.probe-live — live-gateway observation plugin for v15.1.0 (L3/H2/H7).
// serve-mode console.* is invisible (ruling F1), so observations are written
// to a JSONL file (PROBE_OUT env). Registered AFTER ./plugins/reconcile in
// the config's plugin list, so its transform replays AFTER the reconcile
// transform — its editor view shows the post-reconcile model state.
const OUT = process.env.PROBE_OUT ?? "/tmp/probe-observations.jsonl"

function observe(record: Record<string, unknown>) {
  try {
    fs.appendFileSync(OUT, JSON.stringify({ ts: new Date().toISOString(), ...record }) + "\n")
  } catch {
    // observation must never crash the plugin
  }
}

function mask(json: string): string {
  // never persist gateway keys into evidence files
  return json.replace(/(oc_sk_)[0-9a-f]+/g, "$1<MASKED>")
}

export default Plugin.define({
  id: "verify.probe-live",
  async setup(ctx) {
    observe({ kind: "setup", id: "verify.probe-live" })
    // ---- H7 (live): raw provider.list() shape + target resolution --------
    try {
      const raw: unknown = await (ctx as any).provider.list()
      const shape = Array.isArray(raw)
        ? `array(${(raw as unknown[]).length})`
        : raw && typeof raw === "object"
          ? `object keys=[${Object.keys(raw as object).join(",")}]`
          : `primitive ${typeof raw}`
      observe({ kind: "H7-provider-list-shape", shape })
      observe({
        kind: "H7-provider-list-json",
        json: mask((JSON.stringify(raw) ?? "undefined").slice(0, 4000)),
      })
    } catch (e) {
      observe({ kind: "H7-provider-list-THREW", error: String(e) })
    }
    // ---- single transform: replay observer over BOTH live providers ------
    let replays = 0
    await (ctx as any).model.transform((editor: any) => {
      replays++
      const dump = (providerID: string) => {
        const out: Array<{ id: string; enabled: unknown }> = []
        try {
          for (const m of editor.list(providerID) ?? []) {
            out.push({ id: String(m?.id), enabled: (m as any)?.enabled })
          }
        } catch (e) {
          out.push({ id: `<editor.list threw: ${String(e)}>`, enabled: "?" })
        }
        return out
      }
      observe({
        kind: "transform-replay",
        replayNo: replays,
        "oc-proxy-northflank": dump("oc-proxy-northflank"),
        "oc-proxy-render": dump("oc-proxy-render"),
      })
    })
    observe({ kind: "transform-registered-once" })
    return () => observe({ kind: "cleanup-called" })
  },
})
