// Package models defines the LiteLLM-compatible model list response shapes
// returned by GET /v1/models and GET /v1/model/info.
//
// These types match the OpenAI /v1/models schema so that opencode-litellm
// and the opencode-plugin-omniproxy plugin can auto-discover OmniProxy's
// provider chain.
package models

// Model is a single entry in the /v1/models response (OpenAI shape).
type Model struct {
	ID      string `json:"id"`
	Object  string `json:"object"`            // always "model"
	Created int64  `json:"created"`            // unix timestamp
	OwnedBy string `json:"owned_by"`          // provider name
}

// ListResponse is the /v1/models envelope.
type ListResponse struct {
	Object string  `json:"object"` // always "list"
	Data   []Model `json:"data"`
}

// ModelInfo is a single entry in the /v1/model/info response (LiteLLM shape).
// This carries richer metadata than /v1/models: pricing, modality, context window,
// and OmniProxy-specific routing metadata (provider chain priority, key pool status).
type ModelInfo struct {
	ModelName     string         `json:"model_name"`
	LitellmParams LiteLLMParams  `json:"litellm_params"`
	ModelInfo     ModelInfoBody  `json:"model_info"`
}

// LiteLLMParams mirrors the LiteLLM model_list entry shape.
type LiteLLMParams struct {
	Model       string `json:"model"`        // upstream model ID
	APIBase     string `json:"api_base"`     // upstream base URL
	APIKey      string `json:"api_key,omitempty"` // masked in responses
	CustomLLMProvider string `json:"custom_llm_provider"` // "anthropic" | "openai"
}

// ModelInfoBody carries the metadata that the quota sidebar and opencode picker use.
type ModelInfoBody struct {
	Mode             string  `json:"mode"`              // "chat" | "embedding" | "image" | "audio"
	SupportsFunction bool    `json:"supports_function_calling"`
	SupportsVision   bool    `json:"supports_vision"`
	MaxTokens        int     `json:"max_tokens"`
	MaxInputTokens  int     `json:"max_input_tokens"`
	InputCostPerToken  float64 `json:"input_cost_per_token"`
	OutputCostPerToken float64 `json:"output_cost_per_token"`
	// OmniProxy-specific routing metadata
	ProviderPriority int    `json:"provider_priority"` // 1 = highest
	ProviderAvailable bool  `json:"provider_available"`
	KeyPoolStatus     string `json:"key_pool_status"` // "healthy" | "degraded" | "exhausted"
}

// InfoListResponse is the /v1/model/info envelope (LiteLLM shape).
type InfoListResponse struct {
	Data []ModelInfo `json:"data"`
}

// RelayRequest is the shape of the x-relay-target / x-relay-path protocol
// used by @nofendian17/opencode-relay-plugin. OmniProxy's /relay handler
// reads these headers and forwards to the smart router.
type RelayRequest struct {
	Target string // x-relay-target header value (e.g. "https://opencode.ai")
	Path   string // x-relay-path header value (e.g. "/inference/v1/chat/completions")
	Method string
	Body   []byte
	Headers map[string][]string
}

// RelayResponse carries the upstream provider's response back to the relay client.
type RelayResponse struct {
	StatusCode int
	Body       []byte
	Headers    map[string][]string
}
