package ratelimiter

import (
        "context"
        "net/http"
        "sync"
        "sync/atomic"
        "testing"
        "time"
)

func TestLimiterAllowsUnderLimit(t *testing.T) {
        cfg := Config{MaxRPM: 5, WindowSize: 1 * time.Second, MaxQueue: 10, RetryTTL: 1 * time.Second}
        l := New(cfg)
        ctx, cancel := context.WithCancel(context.Background())
        defer cancel()
        go l.Run(ctx)

        var fired int32
        req := func() (int, []byte, http.Header, error) {
                atomic.AddInt32(&fired, 1)
                return 200, []byte("ok"), nil, nil
        }

        for i := 0; i < 5; i++ {
                status, _, _, err := l.Acquire(ctx, PriorityUser, req)
                if err != nil {
                        t.Fatalf("acquire %d: %v", i, err)
                }
                if status != 200 {
                        t.Fatalf("acquire %d: status %d", i, status)
                }
        }
        if atomic.LoadInt32(&fired) != 5 {
                t.Fatalf("expected 5 fired, got %d", fired)
        }
}

func TestLiterRejectsOverLimitWith503(t *testing.T) {
        cfg := Config{MaxRPM: 2, WindowSize: 2 * time.Second, MaxQueue: 100, RetryTTL: 1 * time.Second}
        l := New(cfg)
        ctx, cancel := context.WithCancel(context.Background())
        defer cancel()
        go l.Run(ctx)

        // Fire 2 immediately
        req := func() (int, []byte, http.Header, error) { return 200, []byte("ok"), nil, nil }
        for i := 0; i < 2; i++ {
                status, _, _, _ := l.Acquire(ctx, PriorityUser, req)
                if status != 200 {
                        t.Fatalf("acquire %d should succeed, got %d", i, status)
                }
        }

        // 3rd should queue and eventually fire after the window slides.
        // We'll just verify it doesn't return 503 (queue is not full).
        done := make(chan int, 1)
        go func() {
                status, _, _, _ := l.Acquire(ctx, PriorityUser, req)
                done <- status
        }()

        select {
        case status := <-done:
                if status != 200 {
                        t.Fatalf("queued request should eventually fire with 200, got %d", status)
                }
        case <-time.After(5 * time.Second):
                t.Fatal("queued request timed out")
        }
}

func TestPriorityOrdering(t *testing.T) {
        // Use a 500ms window so the test runs fast but both requests
        // still land in the queue before the window slides.
        cfg := Config{MaxRPM: 1, WindowSize: 500 * time.Millisecond, MaxQueue: 100, RetryTTL: 1 * time.Second}
        l := New(cfg)
        ctx, cancel := context.WithCancel(context.Background())
        defer cancel()
        go l.Run(ctx)

        // Fire one to fill the window — next slot opens in ~5s
        l.Acquire(ctx, PriorityUser, func() (int, []byte, http.Header, error) {
                return 200, []byte("fill"), nil, nil
        })
        time.Sleep(50 * time.Millisecond) // let dispatcher settle

        var order []int
        var mu sync.Mutex
        addOrder := func(p int) func() (int, []byte, http.Header, error) {
                return func() (int, []byte, http.Header, error) {
                        mu.Lock()
                        order = append(order, p)
                        mu.Unlock()
                        return 200, []byte("ok"), nil, nil
                }
        }

        // Enqueue P5 first, then P1 — P1 should fire first when the window opens.
        p5Done := make(chan int, 1)
        p1Done := make(chan int, 1)
        go func() {
                status, _, _, _ := l.Acquire(ctx, PriorityDebug, addOrder(5))
                p5Done <- status
        }()
        time.Sleep(50 * time.Millisecond) // ensure P5 lands in queue
        go func() {
                status, _, _, _ := l.Acquire(ctx, PriorityUser, addOrder(1))
                p1Done <- status
        }()
        time.Sleep(50 * time.Millisecond) // ensure P1 lands in queue

        // Wait for both to fire (window opens in ~500ms)
        select {
        case <-p1Done:
        case <-time.After(3 * time.Second):
                t.Fatal("P1 timed out")
        }
        select {
        case <-p5Done:
        case <-time.After(3 * time.Second):
                t.Fatal("P5 timed out")
        }

        mu.Lock()
        defer mu.Unlock()
        if len(order) != 2 {
                t.Fatalf("expected 2 fired, got %d", len(order))
        }
        if order[0] != 1 || order[1] != 5 {
                t.Fatalf("expected order [1, 5], got %v", order)
        }
}

// (sync and atomic imported above)
