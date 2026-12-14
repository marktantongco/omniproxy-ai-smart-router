// Package handlers implements the HTTP handlers for OmniProxy's Go server:
//
//   GET  /v1/models        — OpenAI-compatible model list (LiteLLM auto-discovery)
//   GET  /v1/model/info    — LiteLLM-compatible model info (richer metadata)
//   POST /relay            — x-relay-target/x-relay-path protocol handler
//   GET  /health            — liveness probe
//   GET  /metrics           — usage counters (existing)
//   GET  /providers/health  — per-provider availability dashboard
//
// All handlers are pure functions over *router.Router so they're testable
// without booting the full server.
package handlers

import (
        "encoding/json"
        "net/http"

        "github.com/marktantongco/omniproxy-v2/internal/metrics"
        "github.com/marktantongco/omniproxy-v2/internal/models"
        "github.com/marktantongco/omniproxy-v2/internal/router"
)

// Handlers bundles all HTTP handlers with a shared router reference.
type Handlers struct {
        rtr  *router.Router
        metc *metrics.Collector
}

// New creates a Handlers instance.
func New(rtr *router.Router, metc *metrics.Collector) *Handlers {
        return &Handlers{rtr: rtr, metc: metc}
}

// Register mounts all handlers on the given ServeMux.
func (h *Handlers) Register(mux *http.ServeMux) {
        mux.HandleFunc("/v1/models", h.handleModels)
        mux.HandleFunc("/v1/model/info", h.handleModelInfo)
        mux.HandleFunc("/relay", h.handleRelay)
        mux.HandleFunc("/health", h.handleHealth)
        mux.HandleFunc("/metrics", h.handleMetrics)
        mux.HandleFunc("/providers/health", h.handleProvidersHealth)
}

// GET /v1/models — OpenAI-compatible model list.
// LiteLLM and opencode-plugin-omniproxy call this for auto-discovery.
func (h *Handlers) handleModels(w http.ResponseWriter, r *http.Request) {
        if r.Method != http.MethodGet {
                http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
                return
        }
        resp := models.NewListResponse(h.rtr.Models())
        writeJSON(w, http.StatusOK, resp)
}

// GET /v1/model/info — LiteLLM-compatible model info (richer metadata).
// Includes pricing, modality, context window, and OmniProxy routing metadata.
func (h *Handlers) handleModelInfo(w http.ResponseWriter, r *http.Request) {
        if r.Method != http.MethodGet {
                http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
                return
        }
        resp := models.NewInfoListResponse(h.rtr.ModelInfo())
        writeJSON(w, http.StatusOK, resp)
}

// POST /relay — x-relay-target/x-relay-path protocol handler.
// Compatible with @nofendian17/opencode-relay-plugin.
func (h *Handlers) handleRelay(w http.ResponseWriter, r *http.Request) {
        if r.Method != http.MethodPost && r.Method != http.MethodGet {
                http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
                return
        }

        body := make([]byte, 0)
        if r.Body != nil {
                // Read up to 10MB (the OmniProxy body limit)
                r.Body = http.MaxBytesReader(w, r.Body, 10<<20)
                buf := make([]byte, 0, len(body))
                chunk := make([]byte, 4096)
                for {
                        n, err := r.Body.Read(chunk)
                        if n > 0 {
                                buf = append(buf, chunk[:n]...)
                        }
                        if err != nil {
                                break
                        }
                }
                body = buf
        }

        headers := make(map[string][]string)
        for k, vs := range r.Header {
                headers[k] = vs
        }

        relayReq := models.RelayRequest{
                Target:  r.Header.Get("X-Relay-Target"),
                Path:    r.Header.Get("X-Relay-Path"),
                Method:  r.Method,
                Body:    body,
                Headers: headers,
        }

        if relayReq.Target == "" {
                relayReq.Target = "https://opencode.ai"
        }
        if relayReq.Path == "" {
                relayReq.Path = "/inference/v1/chat/completions"
        }

        resp, err := h.rtr.HandleRelay(r.Context(), relayReq)
        if err != nil {
                http.Error(w, `{"error":{"type":"router_error","message":"`+err.Error()+`"}}`, http.StatusInternalServerError)
                return
        }

        for k, vs := range resp.Headers {
                for _, v := range vs {
                        w.Header().Add(k, v)
                }
        }
        w.WriteHeader(resp.StatusCode)
        w.Write(resp.Body)
}

// GET /health — liveness probe (existing OmniProxy endpoint).
func (h *Handlers) handleHealth(w http.ResponseWriter, r *http.Request) {
        resp := map[string]interface{}{
                "status":    "ok",
                "providers": len(h.rtr.Providers()),
        }
        writeJSON(w, http.StatusOK, resp)
}

// GET /metrics — enriched usage counters with per-token cost + quota breakdown.
// Modeled on gpokat/opencode-quota-sidebar's data model.
func (h *Handlers) handleMetrics(w http.ResponseWriter, r *http.Request) {
        // Build provider snapshots from the router
        snapshots := make([]metrics.ProviderSnapshot, 0, len(h.rtr.Providers()))
        for _, p := range h.rtr.Providers() {
                status := p.Pool.Status()
                indicator := "red"
                if status == "healthy" {
                        indicator = "green"
                } else if status == "degraded" {
                        indicator = "yellow"
                }
                snapshots = append(snapshots, metrics.ProviderSnapshot{
                        ID:        p.ID,
                        Format:    p.Format,
                        Priority:  p.Priority,
                        Status:    status,
                        Indicator: indicator,
                        Available: p.Pool.Available(),
                        TotalKeys: p.Pool.Total(),
                })
        }

        snapshot := h.metc.Snapshot(snapshots)
        writeJSON(w, http.StatusOK, snapshot)
}

// GET /providers/health — per-provider availability dashboard.
// Returns green/yellow/red status for each provider plus key pool health.
func (h *Handlers) handleProvidersHealth(w http.ResponseWriter, r *http.Request) {
        snapshots := make([]metrics.ProviderSnapshot, 0, len(h.rtr.Providers()))
        for _, p := range h.rtr.Providers() {
                status := p.Pool.Status()
                indicator := "red"
                if status == "healthy" {
                        indicator = "green"
                } else if status == "degraded" {
                        indicator = "yellow"
                }
                snapshots = append(snapshots, metrics.ProviderSnapshot{
                        ID:        p.ID,
                        Format:    p.Format,
                        Priority:  p.Priority,
                        Status:    status,
                        Indicator: indicator,
                        Available: p.Pool.Available(),
                        TotalKeys: p.Pool.Total(),
                })
        }
        resp := map[string]interface{}{
                "providers": snapshots,
        }
        writeJSON(w, http.StatusOK, resp)
}

// writeJSON marshals v and writes it with the given status code.
func writeJSON(w http.ResponseWriter, status int, v interface{}) {
        w.Header().Set("Content-Type", "application/json")
        w.WriteHeader(status)
        json.NewEncoder(w).Encode(v)
}
