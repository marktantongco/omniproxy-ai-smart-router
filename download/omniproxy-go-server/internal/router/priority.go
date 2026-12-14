// Package router — priority classification for incoming requests.
//
// Classifies requests into P1/P3/P5 based on heuristics ported from
// UnlimitedNIM's design:
//   - P1 (user message): small body, single-turn, "chat" or "messages" endpoint
//   - P3 (tool call): medium body, multi-turn, agent loop
//   - P5 (debug dump): very large body (>100KB) or stack-trace markers
package router

import "bytes"

// ClassifyPriority inspects the request body and path to assign a priority.
// This is a heuristic; in production the agent could set it explicitly via
// an X-Omniproxy-Priority header.
func ClassifyPriority(path string, body []byte) int {
	// Explicit override (highest precedence)
	// (caller checks header before calling this)

	// Very large body → debug dump
	if len(body) > 100*1024 {
		return 5 // PriorityDebug
	}

	// Stack-trace markers in body
	if bytes.Contains(body, []byte("stack trace")) ||
		bytes.Contains(body, []byte("Error: ")) ||
		bytes.Contains(body, []byte("panic:")) {
		return 5
	}

	// Tool-call markers (agent loop)
	if bytes.Contains(body, []byte(`"tool_call`)) ||
		bytes.Contains(body, []byte(`"function`)) ||
		bytes.Contains(body, []byte(`"tool_use`)) {
		return 3 // PriorityTool
	}

	// Default: user message
	return 1 // PriorityUser
}
