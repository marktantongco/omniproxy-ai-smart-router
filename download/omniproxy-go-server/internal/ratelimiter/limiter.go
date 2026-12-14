// Package ratelimiter implements a priority queue with a sliding-window
// rate limiter, ported from shivnathtathe/UnlimitedNIM's Python design.
//
// Design (verified against UnlimitedNIM README):
//   - Three priority levels:
//       P1 = user messages (highest)
//       P3 = agent loop tool calls (bulk of traffic)
//       P5 = debug dumps / huge stack traces (lowest)
//   - Sliding-window limiter: never fires more than MaxRPM requests per
//     60-second window per key.
//   - Bounded queue: rejects with 503 + Retry-After when full.
//   - Starvation protection: low-priority requests promote to P1 after
//     RetryTTL seconds (default 300).
package ratelimiter

import (
	"context"
	"net/http"
	"sync"
	"time"
)

// Priority levels ( UnlimitedNIM: P1=1, P3=3, P5=5 ).
const (
	PriorityUser   = 1 // user messages
	PriorityTool   = 3 // agent loop tool calls
	PriorityDebug  = 5 // debug dumps, huge stack traces
)

// Defaults ( UnlimitedNIM env table).
const (
	DefaultMaxRPM     = 40
	DefaultWindowSize = 60 * time.Second
	DefaultMaxQueue   = 500
	DefaultRetryTTL   = 300 * time.Second
)

// Config tunes the limiter.
type Config struct {
	MaxRPM     int
	WindowSize time.Duration
	MaxQueue   int
	RetryTTL   time.Duration
}

// DefaultConfig returns UnlimitedNIM's documented defaults.
func DefaultConfig() Config {
	return Config{
		MaxRPM:     DefaultMaxRPM,
		WindowSize: DefaultWindowSize,
		MaxQueue:   DefaultMaxQueue,
		RetryTTL:   DefaultRetryTTL,
	}
}

// queuedRequest is an entry in the priority queue.
type queuedRequest struct {
	ctx        context.Context
	priority   int
	enqueuedAt time.Time
	request    func() (int, []byte, http.Header, error) // returns status, body, headers, err
	resultCh   chan result
}

type result struct {
	statusCode int
	body       []byte
	headers    http.Header
	err        error
}

// Limiter is a thread-safe priority queue with sliding-window rate limiting.
type Limiter struct {
	cfg Config

	mu     sync.Mutex
	queue  []queuedRequest // min-heap by (priority, enqueuedAt)
	times  []time.Time    // sliding window of recent fire timestamps
	closed bool

	notify chan struct{} // signal that a new request is queued
}

// New creates a Limiter with the given config.
func New(cfg Config) *Limiter {
	if cfg.MaxRPM <= 0 {
		cfg = DefaultConfig()
	}
	return &Limiter{
		cfg:    cfg,
		notify: make(chan struct{}, 1),
	}
}

// Acquire enqueues a request with the given priority and blocks until it
// fires (or returns 503 + Retry-After if the queue is full).
//
// The request function is called by the limiter when a slot opens; its
// return value is forwarded to the caller.
func (l *Limiter) Acquire(ctx context.Context, priority int, req func() (int, []byte, http.Header, error)) (int, []byte, http.Header, error) {
	if priority < 1 {
		priority = PriorityUser
	}
	if priority > 5 {
		priority = PriorityDebug
	}

	resultCh := make(chan result, 1)
	qr := queuedRequest{
		ctx:        ctx,
		priority:   priority,
		enqueuedAt: time.Now(),
		request:    req,
		resultCh:   resultCh,
	}

	l.mu.Lock()
	if l.closed {
		l.mu.Unlock()
		return http.StatusServiceUnavailable, []byte(`{"error":{"type":"limiter_closed"}}`), nil, nil
	}
	if len(l.queue) >= l.cfg.MaxQueue {
		l.mu.Unlock()
		retryAfter := l.estimateRetryAfter()
		h := http.Header{}
		h.Set("Retry-After", retryAfter.String())
		return http.StatusServiceUnavailable,
			[]byte(`{"error":{"type":"queue_full","retry_after":"` + retryAfter.String() + `"}}`),
			h, nil
	}
	l.queue = append(l.queue, qr)
	// Restore heap invariant by priority (then enqueue time)
	l.sortQueue()
	l.mu.Unlock()

	// Notify the dispatcher that work is available
	select {
	case l.notify <- struct{}{}:
	default:
	}

	select {
	case r := <-resultCh:
		return r.statusCode, r.body, r.headers, r.err
	case <-ctx.Done():
		return http.StatusServiceUnavailable, nil, nil, ctx.Err()
	}
}

// Run starts the dispatcher loop. Blocks until ctx is canceled.
// Must be called exactly once; typically in a goroutine.
func (l *Limiter) Run(ctx context.Context) {
	for {
		select {
		case <-ctx.Done():
			l.mu.Lock()
			l.closed = true
			// Fail all queued requests.
			for _, qr := range l.queue {
				qr.resultCh <- result{statusCode: http.StatusServiceUnavailable, err: ctx.Err()}
			}
			l.queue = nil
			l.mu.Unlock()
			return
		case <-l.notify:
			l.dispatch()
		}
	}
}

// dispatch fires as many requests as the sliding window allows.
func (l *Limiter) dispatch() {
	for {
		l.mu.Lock()
		if len(l.queue) == 0 {
			l.mu.Unlock()
			return
		}

		// Evict timestamps outside the window
		now := time.Now()
		cutoff := now.Add(-l.cfg.WindowSize)
		i := 0
		for ; i < len(l.times); i++ {
			if l.times[i].After(cutoff) {
				break
			}
		}
		l.times = l.times[i:]

		// Promote starved low-priority requests (older than RetryTTL)
		for i, qr := range l.queue {
			if qr.priority > PriorityUser && now.Sub(qr.enqueuedAt) > l.cfg.RetryTTL {
				l.queue[i].priority = PriorityUser
			}
		}
		l.sortQueue()

		// If window is full, wait
		if len(l.times) >= l.cfg.MaxRPM {
			oldest := l.times[0]
			wait := l.cfg.WindowSize - now.Sub(oldest)
			l.mu.Unlock()
			time.Sleep(wait)
			continue
		}

		// Pop the highest-priority (lowest number) request
		qr := l.queue[0]
		l.queue = l.queue[1:]
		l.times = append(l.times, now)
		l.mu.Unlock()

		// Fire (without holding the lock)
		status, body, headers, err := qr.request()
		qr.resultCh <- result{statusCode: status, body: body, headers: headers, err: err}
	}
}

// sortQueue re-sorts the queue by (priority asc, enqueuedAt asc).
// Simple O(n log n) sort; fine for queues < 500 entries.
func (l *Limiter) sortQueue() {
	// Insertion sort — stable and cache-friendly for small slices.
	for i := 1; i < len(l.queue); i++ {
		j := i
		for j > 0 {
			a, b := l.queue[j-1], l.queue[j]
			if a.priority > b.priority || (a.priority == b.priority && a.enqueuedAt.After(b.enqueuedAt)) {
				l.queue[j-1], l.queue[j] = b, a
				j--
			} else {
				break
			}
		}
	}
}

// estimateRetryAfter guesses how long until a slot opens.
func (l *Limiter) estimateRetryAfter() time.Duration {
	l.mu.Lock()
	defer l.mu.Unlock()
	if len(l.times) == 0 {
		return 0
	}
	oldest := l.times[0]
	wait := l.cfg.WindowSize - time.Since(oldest)
	if wait < 0 {
		return 0
	}
	return wait
}

// QueueDepth returns the current queue size (for /metrics).
func (l *Limiter) QueueDepth() int {
	l.mu.Lock()
	defer l.mu.Unlock()
	return len(l.queue)
}

// WindowUsage returns (count, max) for the current sliding window.
func (l *Limiter) WindowUsage() (int, int) {
	l.mu.Lock()
	defer l.mu.Unlock()
	cutoff := time.Now().Add(-l.cfg.WindowSize)
	i := 0
	for ; i < len(l.times); i++ {
		if l.times[i].After(cutoff) {
			break
		}
	}
	l.times = l.times[i:]
	return len(l.times), l.cfg.MaxRPM
}
