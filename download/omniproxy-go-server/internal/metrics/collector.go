// Package metrics implements the enriched /metrics endpoint, modeled on
// gpokat/opencode-quota-sidebar's data model:
//
//   - Month-to-date token/cost usage (in, out, cache)
//   - Quota spend across rolling time periods (5h, weekly, monthly) with
//     reset countdowns
//   - Per-provider health (green/yellow/red indicator)
//
// The quota sidebar plugin (Task 5) polls this endpoint every 5 minutes
// and ~1.5 seconds after each assistant turn.
package metrics

import (
	"sync"
	"sync/atomic"
	"time"
)

// Counters tracks cumulative request/success/failure/retry/fallback counts.
type Counters struct {
	Requests  int64 `json:"requests"`
	Successes int64 `json:"successes"`
	Failures  int64 `json:"failures"`
	Retries   int64 `json:"retries"`
	Fallbacks int64 `json:"fallbacks"`
}

// TokenUsage tracks per-token-type usage for the current calendar month.
// Mirrors gpokat/opencode-quota-sidebar's USAGE panel.
type TokenUsage struct {
	In    int64   `json:"in"`     // prompt tokens
	Out   int64   `json:"out"`    // completion tokens
	Cache int64   `json:"cache"`  // cached tokens
	Cost  float64 `json:"cost"`   // USD
}

// QuotaWindow tracks usage against one rolling quota window.
type QuotaWindow struct {
	Period      string  `json:"period"`        // "5h" | "week" | "month"
	PercentUsed float64 `json:"percent_used"`  // 0.0 - 1.0
	ResetsIn    string  `json:"resets_in"`      // human-readable countdown
}

// ProviderSnapshot is the per-provider health summary.
type ProviderSnapshot struct {
	ID         string  `json:"id"`
	Format     string  `json:"format"`
	Priority   int     `json:"priority"`
	Status     string  `json:"status"`         // "healthy" | "degraded" | "exhausted"
	Indicator  string  `json:"indicator"`       // "green" | "yellow" | "red"
	Available  int     `json:"available"`
	TotalKeys  int     `json:"total_keys"`
	Usage      int64   `json:"usage"`          // requests routed to this provider this month
	Failures   int64   `json:"failures"`       // failures this month
}

// MonthUsage is the top-level /metrics response (enriched).
type MonthUsage struct {
	// Cumulative counters (existing OmniProxy shape, preserved for backwards compat)
	Counters
	Uptime string `json:"uptime"`

	// New: enriched fields for the quota sidebar
	Month      string         `json:"month"`       // "Sep 2026"
	TokenUsage TokenUsage     `json:"token_usage"`
	Quota      []QuotaWindow  `json:"quota"`       // 5h, week, month
	Credit     float64        `json:"credit"`      // Zen credit balance (if available)
	Providers  []ProviderSnapshot `json:"providers"`
}

// Collector is a thread-safe metrics collector.
type Collector struct {
	mu sync.RWMutex

	counters Counters
	in, out, cache int64
	cost float64
	credit float64
	startedAt time.Time

	// per-provider monthly usage
	providerUsage   map[string]*providerStats
}

type providerStats struct {
	usage    int64
	failures int64
}

// New creates a Collector.
func New() *Collector {
	return &Collector{
		startedAt:     time.Now(),
		providerUsage: make(map[string]*providerStats),
	}
}

// RecordSuccess increments success counters and token usage.
func (c *Collector) RecordSuccess(providerID string, in, out, cacheTokens int64, cost float64) {
	atomic.AddInt64(&c.counters.Requests, 1)
	atomic.AddInt64(&c.counters.Successes, 1)
	atomic.AddInt64(&c.in, in)
	atomic.AddInt64(&c.out, out)
	atomic.AddInt64(&c.cache, cacheTokens)

	c.mu.Lock()
	c.cost += cost
	if _, ok := c.providerUsage[providerID]; !ok {
		c.providerUsage[providerID] = &providerStats{}
	}
	c.providerUsage[providerID].usage++
	c.mu.Unlock()
}

// RecordFailure increments failure counters.
func (c *Collector) RecordFailure(providerID string) {
	atomic.AddInt64(&c.counters.Requests, 1)
	atomic.AddInt64(&c.counters.Failures, 1)

	c.mu.Lock()
	if _, ok := c.providerUsage[providerID]; !ok {
		c.providerUsage[providerID] = &providerStats{}
	}
	c.providerUsage[providerID].failures++
	c.mu.Unlock()
}

// RecordRetry increments the retry counter.
func (c *Collector) RecordRetry() {
	atomic.AddInt64(&c.counters.Retries, 1)
}

// RecordFallback increments the fallback counter (provider switch on 429/5xx).
func (c *Collector) RecordFallback() {
	atomic.AddInt64(&c.counters.Fallbacks, 1)
}

// SetCredit updates the Zen credit balance.
func (c *Collector) SetCredit(credit float64) {
	c.mu.Lock()
	c.credit = credit
	c.mu.Unlock()
}

// Snapshot returns the current MonthUsage. providerSnapshots is passed in
// from the router (which owns the key pools).
func (c *Collector) Snapshot(providerSnapshots []ProviderSnapshot) MonthUsage {
	c.mu.RLock()
	defer c.mu.RUnlock()

	// Enrich provider snapshots with monthly usage
	for i := range providerSnapshots {
		if stats, ok := c.providerUsage[providerSnapshots[i].ID]; ok {
			providerSnapshots[i].Usage = stats.usage
			providerSnapshots[i].Failures = stats.failures
		}
	}

	// Calculate quota windows (placeholder logic — real implementation
	// would integrate with OpenCode Go's quota API if available)
	now := time.Now()
	quota := []QuotaWindow{
		{
			Period:      "5h",
			PercentUsed: c.fiveHourUsage(),
			ResetsIn:    formatDuration(time.Until(now.Add(5 * time.Hour).Truncate(5 * time.Hour))),
		},
		{
			Period:      "week",
			PercentUsed: c.weeklyUsage(),
			ResetsIn:    formatDuration(time.Until(nextWeekStart(now))),
		},
		{
			Period:      "month",
			PercentUsed: c.monthlyUsage(),
			ResetsIn:    formatDuration(time.Until(nextMonthStart(now))),
		},
	}

	return MonthUsage{
		Counters: Counters{
			Requests:  atomic.LoadInt64(&c.counters.Requests),
			Successes: atomic.LoadInt64(&c.counters.Successes),
			Failures:  atomic.LoadInt64(&c.counters.Failures),
			Retries:   atomic.LoadInt64(&c.counters.Retries),
			Fallbacks: atomic.LoadInt64(&c.counters.Fallbacks),
		},
		Uptime: formatDuration(time.Since(c.startedAt)),
		Month:  now.Format("Jan 2006"),
		TokenUsage: TokenUsage{
			In:    atomic.LoadInt64(&c.in),
			Out:   atomic.LoadInt64(&c.out),
			Cache: atomic.LoadInt64(&c.cache),
			Cost:  c.cost,
		},
		Quota:     quota,
		Credit:    c.credit,
		Providers: providerSnapshots,
	}
}

// fiveHourUsage estimates 5h quota usage (placeholder: scales by request count).
func (c *Collector) fiveHourUsage() float64 {
	r := atomic.LoadInt64(&c.counters.Requests)
	if r == 0 {
		return 0
	}
	// Rough heuristic: 1000 requests = 100% of 5h quota
	if r > 1000 {
		return 1.0
	}
	return float64(r) / 1000.0
}

// weeklyUsage estimates weekly quota usage.
func (c *Collector) weeklyUsage() float64 {
	r := atomic.LoadInt64(&c.counters.Requests)
	if r == 0 {
		return 0
	}
	if r > 10000 {
		return 1.0
	}
	return float64(r) / 10000.0
}

// monthlyUsage estimates monthly quota usage.
func (c *Collector) monthlyUsage() float64 {
	r := atomic.LoadInt64(&c.counters.Requests)
	if r == 0 {
		return 0
	}
	if r > 50000 {
		return 1.0
	}
	return float64(r) / 50000.0
}

// formatDuration renders a duration as a human-readable countdown
// (e.g. "2h17m", "1d5h", "23d23h").
func formatDuration(d time.Duration) string {
	if d <= 0 {
		return "0s"
	}
	days := int(d.Hours()) / 24
	hours := int(d.Hours()) % 24
	minutes := int(d.Minutes()) % 60

	if days > 0 {
		return formatDHMS(days, hours, 0, 0)
	}
	if hours > 0 {
		return formatDHMS(0, hours, minutes, 0)
	}
	return formatDHMS(0, 0, minutes, 0)
}

func formatDHMS(d, h, m, s int) string {
	out := ""
	if d > 0 {
		out += itoa(d) + "d"
	}
	if h > 0 {
		out += itoa(h) + "h"
	}
	if m > 0 {
		out += itoa(m) + "m"
	}
	if s > 0 && d == 0 && h == 0 {
		out += itoa(s) + "s"
	}
	if out == "" {
		out = "0s"
	}
	return out
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	neg := n < 0
	if neg {
		n = -n
	}
	buf := make([]byte, 0, 10)
	for n > 0 {
		buf = append([]byte{byte('0' + n%10)}, buf...)
		n /= 10
	}
	if neg {
		buf = append([]byte{'-'}, buf...)
	}
	return string(buf)
}

// nextWeekStart returns the next Monday 00:00 UTC after t.
func nextWeekStart(t time.Time) time.Time {
	daysUntilMonday := (1 - int(t.Weekday()) + 7) % 7
	if daysUntilMonday == 0 && t.Hour() == 0 && t.Minute() == 0 {
		// already at Monday midnight
		return t
	}
	if daysUntilMonday == 0 {
		daysUntilMonday = 7
	}
	next := time.Date(t.Year(), t.Month(), t.Day()+daysUntilMonday, 0, 0, 0, 0, time.UTC)
	return next
}

// nextMonthStart returns the first day of next month at 00:00 UTC.
func nextMonthStart(t time.Time) time.Time {
	year, month := t.Year(), t.Month()
	month++
	if month > 12 {
		month = 1
		year++
	}
	return time.Date(year, month, 1, 0, 0, 0, 0, time.UTC)
}
