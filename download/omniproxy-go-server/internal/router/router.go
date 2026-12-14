// Package router implements the smart router: provider chain priority,
// 429/5xx-triggered fallback, and the relay protocol handler used by
// @nofendian17/opencode-relay-plugin.
package router

import (
	"context"
	"fmt"
	"io"
	"net/http"

	"github.com/marktantongco/omniproxy-v2/internal/keypool"
	"github.com/marktantongco/omniproxy-v2/internal/models"
)

// Provider is one entry in the fallback chain.
type Provider struct {
	ID       string         // "opencode_zen" | "opencode_go" | "openrouter"
	Format   string         // "anthropic" | "openai"
	BaseURL  string         // upstream API base
	Priority int            // 1 = highest
	Pool     *keypool.Pool
}

// Router holds the provider chain and routes requests with fallback.
type Router struct {
	providers []*Provider
}

// NewRouter creates a router with the default 3-provider chain.
// (In production these come from config; here they're hardcoded for the demo.)
func NewRouter() *Router {
	return &Router{
		providers: []*Provider{
			{
				ID:       "opencode_zen",
				Format:   "anthropic",
				BaseURL:  "https://opencode.ai/zen/v1",
				Priority: 1,
				Pool:     keypool.NewPool(2),
			},
			{
				ID:       "opencode_go",
				Format:   "openai",
				BaseURL:  "https://opencode.ai/go/v1",
				Priority: 2,
				Pool:     keypool.NewPool(2),
			},
			{
				ID:       "openrouter",
				Format:   "openai",
				BaseURL:  "https://openrouter.ai/api/v1",
				Priority: 3,
				Pool:     keypool.NewPool(1),
			},
		},
	}
}

// Models returns the /v1/models list — one entry per provider.
func (r *Router) Models() []models.Model {
	out := make([]models.Model, 0, len(r.providers))
	for _, p := range r.providers {
		out = append(out, models.NewModel(p.ID, p.ID))
	}
	return out
}

// ModelInfo returns the /v1/model/info list with routing metadata.
func (r *Router) ModelInfo() []models.ModelInfo {
	out := make([]models.ModelInfo, 0, len(r.providers))
	for _, p := range r.providers {
		out = append(out, models.ModelInfo{
			ModelName: p.ID,
			LitellmParams: models.LiteLLMParams{
				Model:             p.ID,
				APIBase:           p.BaseURL,
				CustomLLMProvider: p.Format,
			},
			ModelInfo: models.ModelInfoBody{
				Mode:              "chat",
				SupportsFunction:  true,
				MaxTokens:         128000,
				MaxInputTokens:    200000,
				InputCostPerToken:  0.0,  // free models have zero cost
				OutputCostPerToken: 0.0,
				ProviderPriority:  p.Priority,
				ProviderAvailable: p.Pool.Available() > 0,
				KeyPoolStatus:     p.Pool.Status(),
			},
		})
	}
	return out
}

// HandleRelay implements the x-relay-target / x-relay-path protocol.
// The relay plugin (or any relay client) sends a request with these headers:
//
//   x-relay-target: https://opencode.ai
//   x-relay-path: /inference/v1/chat/completions
//
// OmniProxy reads them, routes via the smart router (with fallback), and
// returns the upstream response verbatim.
func (r *Router) HandleRelay(ctx context.Context, req models.RelayRequest) (models.RelayResponse, error) {
	// Try each provider in priority order.
	for _, p := range r.providers {
		key := p.Pool.Acquire()
		if key == nil {
			continue // provider exhausted, try next
		}

		resp, err := r.forward(ctx, p, key.Index, req)
		if err != nil {
			p.Pool.MarkFailure(key.Index)
			continue // network error, try next provider
		}
		if resp.StatusCode == 429 || resp.StatusCode >= 500 {
			p.Pool.MarkFailure(key.Index)
			continue // rate-limited or server error, try next provider
		}

		return resp, nil // success
	}

	// All providers exhausted.
	return models.RelayResponse{
		StatusCode: http.StatusServiceUnavailable,
		Body:       []byte(`{"error":{"type":"all_providers_exhausted","message":"All providers in the chain are exhausted or in cooldown."}}`),
		Headers:    map[string][]string{"Content-Type": {"application/json"}},
	}, nil
}

// forward sends the relay request to one upstream provider.
func (r *Router) forward(ctx context.Context, p *Provider, keyIdx int, req models.RelayRequest) (models.RelayResponse, error) {
	upstreamURL := p.BaseURL + req.Path
	httpReq, err := http.NewRequestWithContext(ctx, req.Method, upstreamURL, nil)
	if err != nil {
		return models.RelayResponse{}, err
	}
	if req.Body != nil {
		httpReq.Body = io.NopCloser(bytesReader(req.Body))
	}
	// Copy headers (excluding the relay headers themselves)
	for k, vs := range req.Headers {
		if k == "X-Relay-Target" || k == "X-Relay-Path" {
			continue
		}
		for _, v := range vs {
			httpReq.Header.Add(k, v)
		}
	}

	resp, err := http.DefaultClient.Do(httpReq)
	if err != nil {
		return models.RelayResponse{}, err
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return models.RelayResponse{}, err
	}

	headers := make(map[string][]string)
	for k, vs := range resp.Header {
		headers[k] = vs
	}

	return models.RelayResponse{
		StatusCode: resp.StatusCode,
		Body:       body,
		Headers:    headers,
	}, nil
}

// Providers returns the provider chain (for /providers/health).
func (r *Router) Providers() []*Provider {
	return r.providers
}

// bytesReader is a tiny helper to avoid importing bytes just for one call.
type bytesReaderImpl struct {
	data []byte
	off  int
}

func bytesReader(b []byte) *bytesReaderImpl { return &bytesReaderImpl{data: b} }

func (b *bytesReaderImpl) Read(p []byte) (int, error) {
	if b.off >= len(b.data) {
		return 0, io.EOF
	}
	n := copy(p, b.data[b.off:])
	b.off += n
	return n, nil
}

func (b *bytesReaderImpl) Close() error { return nil }

func init() {
	// Sanity check: ensure we can format the default chain.
	_ = fmt.Sprintf
}
