import { Plugin } from "@opencode/plugin"
import * as fs from "node:fs"

// verify.probe v2 — installed-host observation plugin for H2/H3/H7.
// serve-mode console.log is not observable, so this plugin writes its
// observations directly to a JSONL file (PROBE_OUT env or default path).
const OUT =
  process.env.PROBE_OUT ??
  "/home/z/my-project/scripts/v15-host-verify/probe-observations.jsonl"

function observe(record: Record<string, unknown>) {
  try {
    fs.appendFileSync(OUT, JSON.stringify({ ts: new Date().toISOString(), ...record }) + "\n")
  } catch (e) {
    // observation must never crash the plugin
  }
}

export default Plugin.define({
  id: "verify.probe",
  async setup(ctx) {
    observe({ kind: "setup", id: "verify.probe" })
    // ---- H7: raw provider.list() shape --------------------------------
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
        json: (JSON.stringify(raw) ?? "undefined").slice(0, 3000),
      })
    } catch (e) {
      observe({ kind: "H7-provider-list-THREW", error: String(e) })
    }
    // ---- H2/H3: single transform, replay observer ----------------------
    let replays = 0
    await (ctx as any).model.transform((editor: any) => {
      replays++
      const out: Array<{ id: string; enabled: unknown }> = []
      try {
        for (const m of editor.list("mock-gw") ?? []) {
          out.push({ id: String(m?.id), enabled: (m as any)?.enabled })
        }
      } catch (e) {
        out.push({ id: `<editor.list threw: ${String(e)}>`, enabled: "?" })
      }
      observe({ kind: "transform-replay", replayNo: replays, models: out })
    })
    observe({ kind: "transform-registered-once" })
    return () => observe({ kind: "cleanup-called" })
  },
})
