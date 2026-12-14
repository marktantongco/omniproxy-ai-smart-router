// Package keypool implements the in-memory API key pool with round-robin
// distribution and per-key cooldown on failure. Thread-safe.
//
// This is the existing OmniProxy key pool, refactored to expose health
// status for the /providers/health endpoint.
package keypool

import (
	"sync"
	"time"
)

// CooldownDuration is how long a key sits out after a failure.
const CooldownDuration = 60 * time.Second

// KeyState tracks per-key usage and cooldown.
type KeyState struct {
	Index     int       `json:"index"`
	Uses      int64     `json:"uses"`
	Failures  int64     `json:"failures"`
	Cooldown  string    `json:"cooldown"`           // human-readable; "none" if ready
	LastUsed  time.Time `json:"-"`
	coolUntil time.Time
}

// Ready reports whether the key is available (not in cooldown).
func (k *KeyState) Ready() bool {
	return time.Now().After(k.coolUntil)
}

// Pool is a thread-safe collection of keys for one provider.
type Pool struct {
	mu      sync.Mutex
	keys    []*KeyState
	rrIndex int
}

// NewPool creates a pool with n keys (placeholder; real keys loaded from config).
func NewPool(n int) *Pool {
	keys := make([]*KeyState, n)
	for i := range keys {
		keys[i] = &KeyState{Index: i}
	}
	return &Pool{keys: keys}
}

// Acquire returns the next ready key via round-robin, or nil if all keys
// are in cooldown.
func (p *Pool) Acquire() *KeyState {
	p.mu.Lock()
	defer p.mu.Unlock()

	for i := 0; i < len(p.keys); i++ {
		idx := (p.rrIndex + i) % len(p.keys)
		k := p.keys[idx]
		if k.Ready() {
			p.rrIndex = (idx + 1) % len(p.keys)
			k.Uses++
			k.LastUsed = time.Now()
			return k
		}
	}
	return nil // all keys in cooldown
}

// MarkFailure puts a key into cooldown and increments its failure counter.
func (p *Pool) MarkFailure(idx int) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if idx < 0 || idx >= len(p.keys) {
		return
	}
	k := p.keys[idx]
	k.Failures++
	k.coolUntil = time.Now().Add(CooldownDuration)
}

// Available returns how many keys are currently ready.
func (p *Pool) Available() int {
	p.mu.Lock()
	defer p.mu.Unlock()
	count := 0
	for _, k := range p.keys {
		if k.Ready() {
			count++
		}
	}
	return count
}

// Total returns the total number of keys in the pool.
func (p *Pool) Total() int {
	return len(p.keys)
}

// States returns a snapshot of all keys (for /metrics and /providers/health).
func (p *Pool) States() []KeyState {
	p.mu.Lock()
	defer p.mu.Unlock()
	out := make([]KeyState, len(p.keys))
	for i, k := range p.keys {
		out[i] = KeyState{
			Index:    k.Index,
			Uses:     k.Uses,
			Failures: k.Failures,
			Cooldown: cooldownString(k),
			LastUsed: k.LastUsed,
		}
	}
	return out
}

// Status returns "healthy" (≥50% keys ready), "degraded" (some ready), or "exhausted".
func (p *Pool) Status() string {
	avail := p.Available()
	total := p.Total()
	if total == 0 {
		return "exhausted"
	}
	ratio := float64(avail) / float64(total)
	if ratio >= 0.5 {
		return "healthy"
	}
	if ratio > 0 {
		return "degraded"
	}
	return "exhausted"
}

func cooldownString(k *KeyState) string {
	if k.Ready() {
		return "none"
	}
	remaining := time.Until(k.coolUntil).Round(time.Second)
	return remaining.String()
}
