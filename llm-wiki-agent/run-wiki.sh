#!/usr/bin/env bash
# ============================================================================
# run-wiki.sh — env wiring for llm-wiki-agent against the oc-proxy stack
#
# LLM backend chain (first reachable wins):
#   P1 Northflank  https://web--oc-proxy--kn9sfsrmdk4x.code.run  (own GK)
#   P2 Render      https://oc-proxy.onrender.com                 (oc_sk_ key)
#   P3 Oracle      <vm>.sslip.io                                 (pending)
#   Fallback       local z-ai bridge (mini-services/oc-llm-bridge, :8756)
#
# Credentials are read from the environment at runtime — NEVER stored here.
#   export OC_PROXY_OC_KEY=oc_sk_...   # gateway key (Render-deployed instance)
#   export NF_GATEWAY_KEY=nf-oc_sk_... # optional: Northflank's own GK
#
# Usage:
#   bash run-wiki.sh ingest raw/papers/my-paper.md
#   bash run-wiki.sh query "what changed in v2 migration?"
#   bash run-wiki.sh lint | build-graph | heal | health
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

WIKI_BACKEND="${WIKI_BACKEND:-auto}"

resolve_backend() {
  if [ "$WIKI_BACKEND" != "auto" ]; then
    echo "$WIKI_BACKEND"; return
  fi
  # Local bridge (zero-cost, always available in sandbox)
  if curl -sf --max-time 2 http://127.0.0.1:8756/health >/dev/null 2>&1; then
    echo "bridge"; return
  fi
  # oc-proxy Render (auth check: 429 = key accepted; 401 = rejected)
  if [ -n "${OC_PROXY_OC_KEY:-}" ]; then
    code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 \
      -H "Authorization: Bearer $OC_PROXY_OC_KEY" \
      https://oc-proxy.onrender.com/v1/models || echo 000)
    case "$code" in 200|429) echo "render"; return ;; esac
  fi
  echo "bridge"  # final fallback: start nothing, user must run the bridge
}

BACKEND=$(resolve_backend)
case "$BACKEND" in
  render)
    export OPENAI_API_BASE="https://oc-proxy.onrender.com/v1"
    export OPENAI_API_KEY="$OC_PROXY_OC_KEY"
    export LLM_MODEL="${LLM_MODEL:-openai/deepseek-v4.1-flash-free}"
    export LLM_MODEL_FAST="${LLM_MODEL_FAST:-openai/mimo-v2.6-flash-free}"
    echo "[run-wiki] backend: oc-proxy Render (P2)"
    ;;
  northflank)
    export OPENAI_API_BASE="https://web--oc-proxy--kn9sfsrmdk4x.code.run/v1"
    export OPENAI_API_KEY="$NF_GATEWAY_KEY"
    export LLM_MODEL="${LLM_MODEL:-openai/deepseek-v4.1-flash-free}"
    export LLM_MODEL_FAST="${LLM_MODEL_FAST:-openai/mimo-v2.6-flash-free}"
    echo "[run-wiki] backend: oc-proxy Northflank (P1)"
    ;;
  *)
    if ! curl -sf --max-time 2 http://127.0.0.1:8756/health >/dev/null 2>&1; then
      echo "[run-wiki] starting local z-ai bridge on :8756 ..."
      node ../mini-services/oc-llm-bridge/oc-llm-bridge.js > /tmp/oc-llm-bridge.log 2>&1 &
      for i in $(seq 1 20); do
        curl -sf --max-time 2 http://127.0.0.1:8756/health >/dev/null 2>&1 && break
        sleep 1
      done
    fi
    export OPENAI_API_BASE="http://127.0.0.1:8756/v1"
    export OPENAI_API_KEY="local-bridge"
    export LLM_MODEL="${LLM_MODEL:-openai/zai-glm}"
    export LLM_MODEL_FAST="${LLM_MODEL_FAST:-openai/zai-glm-fast}"
    echo "[run-wiki] backend: local z-ai bridge (fallback)"
    ;;
esac

CMD="${1:-help}"; shift || true
case "$CMD" in
  ingest)      python3 tools/ingest.py "$@" ;;
  query)       python3 tools/query.py "$@" ;;
  lint)        python3 tools/lint.py "$@" ;;
  heal)        python3 tools/heal.py "$@" ;;
  health)      python3 tools/health.py "$@" ;;
  build-graph) python3 tools/build_graph.py "$@" ;;
  *)
    echo "usage: bash run-wiki.sh {ingest|query|lint|heal|health|build-graph} [args]"
    ;;
esac
