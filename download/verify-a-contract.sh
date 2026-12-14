#!/usr/bin/env bash
# ============================================================================
# verify-a-contract.sh
#
# CONTRACT TEST for the opencode v2 "unlimited models" equation:
#
#     Ecosystem = B (offline generator) + A (opencode-models-discovery plugin)
#
# The contract under test:  **A only adds, never overwrites.**
# B writes an explicit model entry (qwen3-coder) with hand-set overrides
# (tools:true, limit.context:131072). A then discovers the same model from a
# mock gateway's /v1/models. The contract holds iff:
#
#   C1  qwen3-coder appears exactly ONCE per effective model list (no dup)
#   C2  tools override survives A's discovery (true, not clobbered)
#   C3  limit.context override survives (131072)
#   C4  llama-3.3-70b appears (A's add-missing worked AND apiKey passthrough
#       worked, since the mock gateway 401s bad Bearer tokens)
#   C5  text-embedding-3-large is absent (A's skip-embeddings worked)
#
# Evidence logic: "gateway" is a custom provider absent from the models.dev
# catalog, and llama-3.3-70b is never written by B -> if C4 passes, the
# plugin provably loaded and discovered. If C4 fails while C1-C3 pass, the
# plugin failed to load (npm/network), not the contract.
#
# USAGE
#   bash verify-a-contract.sh                     # full end-to-end test
#   bash verify-a-contract.sh --selftest          # test the assertion engine only
#   bash verify-a-contract.sh --smoke-gateway     # boot mock gateway, curl, exit
#   bash verify-a-contract.sh --schema v1         # npm/options/tool_call shape
#   bash verify-a-contract.sh --keep              # keep workspace for debugging
#   bash verify-a-contract.sh --plugin-spec "file:///path/to/dist"
#
# EXIT CODES
#   0  CONTRACT PASS          2  RAN but could not verify (schema mismatch)
#   1  CONTRACT FAIL          3  prerequisites missing (opencode/python3/curl)
#
# Internal mode (used by --selftest, do not call directly):
#   verify-a-contract.sh --assert-helper doc1.json [doc2.json ...]
# ============================================================================

set -Eeuo pipefail

# ----------------------------- defaults ------------------------------------
SCHEMA="auto"               # auto-detect from binary version; v1 = plugin/provider/npm/options; v2 = plugins/providers/package/settings
PLUGIN_SPEC="opencode-models-discovery@2.1.2"
GW_PORT=$((18000 + RANDOM % 2000))
API_PORT=$((GW_PORT + 100))
OC_BIN="${OC_BIN:-opencode}"
TARGET_ID="qwen3-coder"
PROV_ID="gateway"           # test provider id; assertions are scoped to this provider
CONTROL_ID="llama-3.3-70b"
EMBEDDING_ID="text-embedding-3-large"
EXPECTED_CONTEXT=131072
API_KEY="sk-test-contract"
KEEP=0
MODE="full"
POSITIONALS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --selftest)       MODE="selftest" ;;
    --smoke-gateway)  MODE="smoke" ;;
    --assert-helper)  MODE="assert" ;;
    --schema)         SCHEMA="$2"; shift ;;
    --plugin-spec)    PLUGIN_SPEC="$2"; shift ;;
    --plugin-version) PLUGIN_SPEC="opencode-models-discovery@$2"; shift ;;
    --opencode-bin)   OC_BIN="$2"; shift ;;
    --keep)           KEEP=1 ;;
    -h|--help)        grep '^#' "$0" | sed -n '1,45p'; exit 0 ;;
    *) POSITIONALS+=("$1") ;;   # positional args (fixture docs for --assert-helper)
  esac
  shift
done

# ----------------------------- helpers -------------------------------------
log()  { printf '\033[1;34m[verify]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  PASS \033[0m %s\n' "$*"; }
bad()  { printf '\033[1;31m  FAIL \033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  WARN \033[0m %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

# portable timeout (GNU coreutils absent on stock macOS)
run_to() {
  if have timeout; then
    timeout 90s "$@"
    return $?
  fi
  "$@" &
  local p=$!
  ( sleep 90; kill "$p" 2>/dev/null || true ) &
  local w=$!
  local rc=0
  wait "$p" || rc=$?
  kill "$w" 2>/dev/null || true
  return "$rc"
}

wait_http() { # url, tries
  local url="$1" tries="${2:-30}" i=0
  while (( i < tries )); do
    if curl -fsS -o /dev/null "$url" 2>/dev/null; then return 0; fi
    sleep 0.5; i=$((i+1))
  done
  return 1
}

# ============================================================================
# MODE: assert (internal) — the contract-assertion engine, pure python
# ============================================================================
if [[ "$MODE" == "assert" ]]; then
  exec python3 - ${POSITIONALS[@]+"${POSITIONALS[@]}"} <<'PY'
import json, sys, os

docs = []
for p in sys.argv[1:]:
    with open(p) as f:
        docs.append((os.path.basename(p), json.load(f)))

TARGET       = os.environ.get("TARGET_ID", "qwen3-coder")
CONTROL_ID   = os.environ.get("CONTROL_ID", "llama-3.3-70b")
EMBEDDING_ID = os.environ.get("EMBEDDING_ID", "text-embedding-3-large")
EXPECTED_CTX = int(os.environ.get("EXPECTED_CONTEXT", "131072"))

TOOL_PATHS  = [("capabilities","tools"), ("capabilities","tool_call"),
               ("tools",), ("tool_call",)]
LIMIT_PATHS = [("limit","context"), ("limitContext",), ("context_length",),
               ("contextWindow",), ("limit","context_window")]

def gn(node, path):
    cur = node
    for k in path:
        if isinstance(cur, dict) and k in cur: cur = cur[k]
        else: return None
    return cur

matches = []   # (doc, path, node)
def walk(node, path="$", doc=""):
    if isinstance(node, dict):
        ident = node.get("id") or node.get("modelID") or node.get("modelId")
        if ident == TARGET:
            matches.append((doc, path, node))
        for k, v in node.items():
            walk(v, f"{path}.{k}", doc)
    elif isinstance(node, list):
        for i, v in enumerate(node):
            walk(v, f"{path}[{i}]", doc)

for doc, content in docs:
    walk(content, "$", doc)

results = {}

# C1: no duplicate entry within a single effective list (one document)
per_doc = {}
for d, _, _ in matches:
    per_doc[d] = per_doc.get(d, 0) + 1
dup = {d: c for d, c in per_doc.items() if c > 1}
if dup:
    results["C1_no_duplicate"] = ("FAIL", dup)
elif not matches:
    results["C1_no_duplicate"] = ("FAIL", "target absent from all evidence")
else:
    results["C1_no_duplicate"] = ("PASS", per_doc)

# C2: tools override survives
tstate = "unknown"
for _, _, node in matches:
    for p in TOOL_PATHS:
        v = gn(node, p)
        if v is True:
            tstate = "preserved"
        elif v is False and tstate != "preserved":
            tstate = "clobbered"
results["C2_tools_preserved"] = (tstate, {})

# C3: limit.context override survives
cstate, seen = "unknown", {}
for _, _, node in matches:
    for p in LIMIT_PATHS:
        v = gn(node, p)
        if isinstance(v, (int, float)):
            seen["/".join(p)] = v
            cstate = "preserved" if int(v) == EXPECTED_CTX else "clobbered"
results["C3_limit_context"] = (cstate, seen)

# C4: control model discovered by A (proves plugin loaded + auth passthrough)
blob = json.dumps([c for _, c in docs])
results["C4_discovery_adds_missing"] = ("PASS" if CONTROL_ID in blob else "FAIL", {})

# C5: embedding model skipped
results["C5_embeddings_skipped"] = ("FAIL" if EMBEDDING_ID in blob else "PASS", {})

print(json.dumps({"matches": len(matches), "results": results}, indent=2))
rank = {"preserved": 0, "PASS": 0, "unknown": 2, "clobbered": 1, "FAIL": 1}
sys.exit(max(rank.get(v[0], 2) for v in results.values()))
PY
fi

# ============================================================================
# MODE: selftest — validate the assertion engine against built-in fixtures
# ============================================================================
if [[ "$MODE" == "selftest" ]]; then
  log "selftest: validating assertion engine (no opencode needed)"
  have python3 || { bad "python3 required"; exit 3; }
  SELFTEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/vac-selftest.XXXXXX")"
  python3 - "$SELFTEST_DIR" <<'PY'
import json, os, sys
work = sys.argv[1]
# fixture 1: contract HOLDS
ok_doc = {"provider": {"gateway": {"models": {
    "qwen3-coder": {"id": "qwen3-coder", "name": "Qwen3 Coder",
                    "capabilities": {"tools": True},
                    "limit": {"context": 131072, "output": 65536}},
    "llama-3.3-70b": {"id": "llama-3.3-70b", "capabilities": {"tools": True}},
}}}}
# fixture 2: contract BROKEN (A clobbered tools, duplicated the entry, kept an embedding ghost)
bad_doc = {"provider": {"gateway": {"models": [
    {"id": "qwen3-coder", "capabilities": {"tools": False}, "limit": {"context": 4096}},
    {"id": "qwen3-coder", "capabilities": {"tools": True}},
    {"id": "text-embedding-3-large"},
]}}}
json.dump(ok_doc,  open(os.path.join(work, "fx_ok.json"),  "w"))
json.dump(bad_doc, open(os.path.join(work, "fx_bad.json"), "w"))
PY
  bash "$0" --assert-helper "$SELFTEST_DIR/fx_ok.json" >/dev/null 2>&1 && rc_ok=0 || rc_ok=$?
  bash "$0" --assert-helper "$SELFTEST_DIR/fx_bad.json" >/dev/null 2>&1 && rc_bad=0 || rc_bad=$?
  rm -rf "$SELFTEST_DIR"
  if [[ $rc_ok == 0 && $rc_bad == 1 ]]; then
    ok "engine: PASS fixture detected as PASS (rc=$rc_ok)"
    ok "engine: FAIL fixture detected as FAIL (rc=$rc_bad)"
    log "SELFTEST PASS"; exit 0
  fi
  bad "engine rc_ok=$rc_ok (want 0), rc_bad=$rc_bad (want 1)"
  log "SELFTEST FAIL"; exit 1
fi

# ----------------------------- workspace -----------------------------------
WORK="$(mktemp -d "${TMPDIR:-/tmp}/verify-a-contract.XXXXXX")"
GATEWAY_PID=""
SERVE_PID=""
cleanup() {
  [[ -n "$GATEWAY_PID" ]] && kill "$GATEWAY_PID" 2>/dev/null || true
  [[ -n "$SERVE_PID" ]] && kill "$SERVE_PID" 2>/dev/null || true
  if (( KEEP )); then log "workspace kept: $WORK"; else rm -rf "$WORK"; fi
}
trap cleanup EXIT INT TERM

# ============================================================================
# Mock gateway (2 chat models + 1 embedding negative-control)
# ============================================================================
write_gateway() {
  cat > "$WORK/mock_gateway.py" <<PY
#!/usr/bin/env python3
import json, sys, http.server, socketserver
PORT = int(sys.argv[1])
MODELS = {"object": "list", "data": [
  {"id": "$TARGET_ID", "object": "model", "owned_by": "vllm",
   "max_model_len": $EXPECTED_CONTEXT, "max_completion_tokens": 65536},
  {"id": "$CONTROL_ID", "object": "model", "owned_by": "openai", "max_model_len": 128000},
  {"id": "$EMBEDDING_ID", "object": "model", "owned_by": "openai", "mode": "embedding"},
]}
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/health"):
            return self._send(200, {"status": "ok"})
        if self.path.startswith("/v1/models"):
            if self.headers.get("Authorization", "") != "Bearer $API_KEY":
                return self._send(401, {"error": {"message": "bad bearer token"}})
            return self._send(200, MODELS)
        return self._send(404, {"error": "not found"})
    def _send(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *a): pass
socketserver.ThreadingTCPServer.allow_reuse_address = True
with socketserver.ThreadingTCPServer(("127.0.0.1", PORT), H) as s:
    s.serve_forever()
PY
}

# ============================================================================
# MODE: smoke — boot mock gateway, curl both endpoints, exit
# ============================================================================
if [[ "$MODE" == "smoke" ]]; then
  have python3 || { bad "python3 required"; exit 3; }
  have curl    || { bad "curl required"; exit 3; }
  write_gateway
  python3 "$WORK/mock_gateway.py" "$GW_PORT" & GATEWAY_PID=$!
  wait_http "http://127.0.0.1:$GW_PORT/health" 20 || { bad "gateway did not boot"; exit 1; }
  ok "gateway /health -> 200"
  code=$(curl -sS -o /dev/null -w '%{http_code}' "http://127.0.0.1:$GW_PORT/v1/models")
  if [[ "$code" == "401" ]]; then ok "/v1/models without auth -> 401 (auth enforced)"; else bad "expected 401, got $code"; exit 1; fi
  echo "--- /v1/models with auth (expect 200 + 3 models):"
  curl -sS -H "Authorization: Bearer $API_KEY" "http://127.0.0.1:$GW_PORT/v1/models"
  echo
  log "SMOKE PASS"; exit 0
fi

# ============================================================================
# MODE: full end-to-end
# ============================================================================
log "prerequisites"
have python3 || { bad "python3 required"; exit 3; }
have curl    || { bad "curl required"; exit 3; }
if ! have "$OC_BIN"; then
  bad "opencode binary '$OC_BIN' not found on PATH"
  log "install it first, then re-run:   npm i -g opencode-ai@latest"
  exit 3
fi
ok "opencode found: $(command -v "$OC_BIN")"
OC_VERSION=$("$OC_BIN" --version 2>/dev/null | head -1 || true)
log "opencode version: ${OC_VERSION:-unknown}"
if [[ "$SCHEMA" == "auto" ]]; then
  case "$OC_VERSION" in
    2.*) SCHEMA="v2" ;;
    *)   SCHEMA="v1" ;;   # npm opencode-ai 1.x binaries run the V1 config schema internally
  esac
fi
log "config schema: $SCHEMA (v1 = plugin/provider/npm/options; v2 = plugins/providers/package/settings)"

# ---- 1. mock gateway -------------------------------------------------------
log "step 1/5: mock gateway (2 chat models + 1 embedding control)"
write_gateway
python3 "$WORK/mock_gateway.py" "$GW_PORT" & GATEWAY_PID=$!
wait_http "http://127.0.0.1:$GW_PORT/health" 30 || { bad "gateway did not boot"; exit 1; }
ok "gateway up on :$GW_PORT (auth enforced)"

# ---- 2. B-layer: explicit config -------------------------------------------
log "step 2/5: writing B-layer config (schema=$SCHEMA: explicit qwen3-coder, tools=true, ctx=131072)"
if [[ "$SCHEMA" == "v1" ]]; then
  cat > "$WORK/opencode.json" <<JSON
{
  "\$schema": "https://opencode.ai/config.json",
  "plugin": ["$PLUGIN_SPEC"],
  "provider": {
    "gateway": {
      "name": "Contract Test Gateway",
      "npm": "@ai-sdk/openai-compatible",
      "options": {
        "baseURL": "http://127.0.0.1:$GW_PORT/v1",
        "apiKey": "$API_KEY",
        "modelsDiscovery": { "enabled": true, "smartModelName": true, "timeoutMs": 3000 }
      },
      "models": {
        "qwen3-coder": {
          "name": "Qwen3 Coder",
          "tool_call": true,
          "limit": { "context": 131072, "output": 65536 }
        }
      }
    }
  }
}
JSON
else
  cat > "$WORK/opencode.json" <<JSON
{
  "\$schema": "https://opencode.ai/config.json",
  "plugins": ["$PLUGIN_SPEC"],
  "providers": {
    "gateway": {
      "name": "Contract Test Gateway",
      "package": "@opencode/ai/providers/openai-compatible",
      "settings": {
        "baseURL": "http://127.0.0.1:$GW_PORT/v1",
        "apiKey": "$API_KEY",
        "modelsDiscovery": { "enabled": true, "smartModelName": true, "timeoutMs": 3000 }
      },
      "models": {
        "qwen3-coder": {
          "modelID": "qwen3-coder",
          "name": "Qwen3 Coder",
          "capabilities": { "tools": true },
          "limit": { "context": 131072, "output": 65536 }
        }
      }
    }
  }
}
JSON
fi
python3 -c "import json;json.load(open('$WORK/opencode.json'))" \
  || { bad "generated config is not valid JSON"; exit 1; }
ok "config valid (llama-3.3-70b intentionally NOT written by B)"

# ---- 3. run opencode, harvest model evidence -------------------------------
log "step 3/5: starting opencode and harvesting effective model state"
DOCS_DIR="$WORK/docs"; mkdir -p "$DOCS_DIR"
cd "$WORK"                                   # project-local opencode.json loads from cwd
export OPENCODE_CONFIG="$WORK/opencode.json"  # belt-and-suspenders if supported

# strategy 1: opencode models (CLI listing, scoped to the test provider)
if run_to "$OC_BIN" models "$PROV_ID" --print-logs > "$WORK/models_cli.txt" 2> "$WORK/cli.err" \
   && [[ -s "$WORK/models_cli.txt" ]]; then
  cp "$WORK/models_cli.txt" "$DOCS_DIR/01_cli_models_${PROV_ID}.txt"
  ok "CLI 'models ${PROV_ID}' captured"
else
  warn "CLI 'models ${PROV_ID}' produced no output (provider not registered?)"
fi

# strategy 1b: CONTROL run without external plugins - proves plugin contribution by delta
if run_to "$OC_BIN" models "$PROV_ID" --pure --print-logs > "$WORK/models_pure.txt" 2>> "$WORK/cli.err" \
   && [[ -s "$WORK/models_pure.txt" ]]; then
  cp "$WORK/models_pure.txt" "$DOCS_DIR/02_cli_models_${PROV_ID}_pure.txt"
  ok "control run (--pure, no plugins) captured"
else
  warn "control run (--pure) produced no output"
fi

# strategy 2: opencode serve + HTTP API (rich JSON evidence)
"$OC_BIN" serve --hostname 127.0.0.1 --port "$API_PORT" > "$WORK/serve.log" 2>&1 &
SERVE_PID=$!

wait_http "http://127.0.0.1:$API_PORT/" 40 || true

# candidate API bases: requested port first, then any URL serve printed
CANDS=("http://127.0.0.1:$API_PORT")
while IFS= read -r u; do
  [[ -n "$u" ]] && CANDS+=("$u") || true
done < <(grep -oE 'http://[0-9A-Za-z.:/?=&_-]+' "$WORK/serve.log" 2>/dev/null | sort -u || true)

BEFORE=$(ls "$DOCS_DIR" 2>/dev/null | wc -l)
i=0
for base in "${CANDS[@]}"; do
  b="${base%/}"
  for ep in /provider /providers /models /config /app /status; do
    if [[ "$b" == *"?"* ]]; then url="$b&$(echo "$ep" | sed 's#^/##')"; else url="$b$ep"; fi
    if curl -fsS "$url" -o "$WORK/resp.json" 2>/dev/null \
       && python3 -c "import json;json.load(open('$WORK/resp.json'))" 2>/dev/null; then
      i=$((i+1))
      cp "$WORK/resp.json" "$DOCS_DIR/api_$(echo "$b$ep" | tr '/:' '__').json"
    fi
  done
  if (( i > 0 )); then break; fi
done
NEWDOCS=$(( $(ls "$DOCS_DIR" 2>/dev/null | wc -l) - BEFORE ))
if (( NEWDOCS > 0 )); then
  ok "captured $NEWDOCS JSON API response(s)"
else
  warn "serve API gave no JSON; CLI evidence only"
fi

TOTAL_DOCS=$(ls "$DOCS_DIR" 2>/dev/null | wc -l)
if (( TOTAL_DOCS == 0 )); then
  bad "no evidence harvested - cannot run contract"
  log "re-run with --keep and inspect $WORK for logs"
  exit 1
fi

# ---- 4. assert the contract -------------------------------------------------
log "step 4/5: asserting the contract"
VERDICT_JSON="$WORK/verdict.json"
TARGET_ID="$TARGET_ID" TARGET_PROV="$PROV_ID" CONTROL_ID="$CONTROL_ID" \
EMBEDDING_ID="$EMBEDDING_ID" EXPECTED_CONTEXT="$EXPECTED_CONTEXT" \
python3 - "$DOCS_DIR" "$VERDICT_JSON" <<'PY'
import json, sys, os, glob
docs_dir, out_path = sys.argv[1], sys.argv[2]
docs = []
for p in sorted(glob.glob(os.path.join(docs_dir, "*.json"))):
    try:
        docs.append((os.path.basename(p), json.load(open(p))))
    except Exception:
        pass

TARGET  = os.environ["TARGET_ID"]
PROV    = os.environ["TARGET_PROV"]
CONTROL = os.environ["CONTROL_ID"]
EMBED   = os.environ["EMBEDDING_ID"]
CTX     = int(os.environ["EXPECTED_CONTEXT"])
TOOL_PATHS  = [("capabilities","toolcall"), ("capabilities","tool_call"),
               ("capabilities","tools"), ("toolcall",), ("tool_call",), ("tools",)]
LIMIT_PATHS = [("limit","context"), ("limitContext",), ("context_length",),
               ("contextWindow",), ("limit","context_window")]
def gn(node, path):
    cur = node
    for k in path:
        if isinstance(cur, dict) and k in cur: cur = cur[k]
        else: return None
    return cur

# Provider-scoped collection: for every provider object whose id == PROV,
# capture its whole models map. Walk never recurses INTO captured maps' entries
# for matching purposes (model nodes contain nested api:{id:...} sub-objects
# that would double-count).
gw = {}   # doc -> list of models-dicts (one per provider object seen)
smatches = []  # (doc, node) provider-scoped TARGET entries
def walk(node, path="$", doc="", prov=None):
    if isinstance(node, dict):
        cur = prov
        mid = node.get("id") or node.get("modelID") or node.get("modelId")
        if isinstance(node.get("models"), dict) and mid:
            cur = mid
            if cur == PROV:
                gw.setdefault(doc, []).append(node["models"])
        for k, v in node.items():
            walk(v, f"{path}.{k}", doc, cur)
    elif isinstance(node, list):
        for i, v in enumerate(node):
            walk(v, f"{path}[{i}]", doc, prov)

for doc, c in docs:
    walk(c, "$", doc)

per_doc = {}
for doc, mds in gw.items():
    c = sum(1 for md in mds if TARGET in md)
    if c:
        per_doc[doc] = c
    for md in mds:
        if TARGET in md:
            smatches.append((doc, md[TARGET]))

txt_all = ""
for p in sorted(glob.glob(os.path.join(docs_dir, "*.txt"))):
    txt_all += open(p, encoding="utf-8", errors="replace").read()
txt_scoped = "\n".join(l for l in txt_all.splitlines()
                       if l.startswith(PROV + "/"))

res = {}
dup = {d: c for d, c in per_doc.items() if c > 1}
if dup:
    res["C1_no_duplicate"] = ("FAIL", dup)
elif not smatches:
    res["C1_no_duplicate"] = ("FAIL", "target absent under provider '"+PROV+"'")
else:
    res["C1_no_duplicate"] = ("PASS", per_doc)

tstate = "unknown"
for _, n in smatches:
    for p in TOOL_PATHS:
        v = gn(n, p)
        if v is True:
            tstate = "preserved"
        elif v is False and tstate != "preserved":
            tstate = "clobbered"
if tstate == "unknown" and TARGET in txt_scoped:
    tstate = "unverifiable_text_only"
res["C2_tools_preserved"] = (tstate, {})

cstate, seen = "unknown", {}
for _, n in smatches:
    for p in LIMIT_PATHS:
        v = gn(n, p)
        if isinstance(v, (int, float)):
            seen["/".join(p)] = v
            cstate = "preserved" if int(v) == CTX else "clobbered"
res["C3_limit_context"] = (cstate, seen)

all_gw_keys = set()
for mds in gw.values():
    for md in mds:
        all_gw_keys.update(md.keys())
res["C4_discovery_adds_missing"] = (
    "PASS" if (CONTROL in all_gw_keys or CONTROL in txt_scoped) else "FAIL", {})
res["C5_embeddings_skipped"] = (
    "FAIL" if (EMBED in all_gw_keys or EMBED in txt_scoped) else "PASS", {})

verdict = "FAIL" if any(v[0] == "FAIL" for v in res.values()) else \
          "WARN" if any(v[0] in ("unknown", "unverifiable_text_only") for v in res.values()) else "PASS"
json.dump({"verdict": verdict, "results": res, "match_count": len(smatches),
           "gw_model_count": len(all_gw_keys)},
          open(out_path, "w"), indent=2)
PY

RC=0
python3 - "$VERDICT_JSON" "$TARGET_ID" <<'PY' || RC=$?
import json, sys
GREEN  = "\033[1;32m PASS \033[0m"
RED    = "\033[1;31m FAIL \033[0m"
YELLOW = "\033[1;33m WARN \033[0m"
CHIP = {"PASS": GREEN, "preserved": GREEN, "FAIL": RED, "clobbered": RED,
        "unknown": YELLOW, "unverifiable_text_only": YELLOW}
v = json.load(open(sys.argv[1]))
target = sys.argv[2] if len(sys.argv) > 2 else "target"
print(f"  evidence: {v['match_count']} '{target}' entry(ies) under test provider; "
      f"{v.get('gw_model_count', '?')} models total in provider state")
for k, (state, detail) in v["results"].items():
    line = f"{k}: {state}"
    if isinstance(detail, dict) and detail:
        line += f"  {json.dumps(detail)}"
    print(CHIP.get(state, YELLOW) + " " + line)
print(f"CONTRACT: {v['verdict']}")
sys.exit({"PASS": 0, "FAIL": 1, "WARN": 2}[v["verdict"]])
PY

# ---- 5. diagnostics ----------------------------------------------------------
log "step 5/5: diagnostics"
if grep -qiE "models-discovery|modelsDiscovery" "$WORK/serve.log" "$WORK/cli.err" 2>/dev/null; then
  ok "plugin load referenced in opencode logs"
else
  warn "no plugin-load line found in logs (C4 PASS is the stronger proof)"
fi

# config-shape compatibility diagnostics (the #1 real-world failure mode)
if grep -q "configuration compatibility diagnostic" "$WORK/cli.err" "$WORK/serve.log" 2>/dev/null; then
  warn "config compatibility diagnostics emitted - some settings were OMITTED by opencode:"
  grep -m4 "compatibility diagnostic" "$WORK/cli.err" "$WORK/serve.log" 2>/dev/null | sed 's/^/    /' || true
  log "hint: schema shape mismatch. Binary 1.x needs --schema v1 (plugin/provider/npm/options);"
  log "      native v2 builds need --schema v2 (plugins/providers/package/settings)."
fi

# plugin contribution proof: model present with plugins, absent under --pure
if [[ -s "$WORK/models_cli.txt" && -s "$WORK/models_pure.txt" ]] \
   && grep -q "${PROV_ID}/${CONTROL_ID}" "$WORK/models_cli.txt" \
   && ! grep -q "${PROV_ID}/${CONTROL_ID}" "$WORK/models_pure.txt"; then
  ok "plugin contribution proven: $CONTROL_ID appears ONLY in the plugin-enabled run"
fi

if (( RC == 2 )); then
  log "RAN but could not verify tools/limit flags from harvested evidence."
  log "Likely cause: API response schema differs from expected. Re-run with --keep"
  log "and inspect docs/*.json to extend TOOL_PATHS/LIMIT_PATHS in the helper."
elif (( RC == 1 )); then
  log "CONTRACT FAIL - A did NOT honor 'only adds, never overwrites'."
  log "Fall back to B-only (remove plugins[] from config) - your explicit entries stay intact."
else
  log "CONTRACT PASS - equation validated against a real gateway. 10/10 unlocked."
fi

if (( KEEP )); then log "workspace: $WORK"; fi
exit "$RC"
