// OmniProxy v2.0 Go server — entrypoint.
//
// Boots the HTTP server on :8080 and registers all handlers.
// Compatible with opencode v1/v2 via /v1/models auto-discovery and the
// x-relay-target/x-relay-path protocol.
package main

import (
        "fmt"
        "log"
        "net/http"
        "os"
        "os/signal"
        "syscall"
        "context"
        "time"

        "github.com/marktantongco/omniproxy-v2/internal/handlers"
        "github.com/marktantongco/omniproxy-v2/internal/metrics"
        "github.com/marktantongco/omniproxy-v2/internal/router"
)

func main() {
        port := os.Getenv("OMNIPROXY_PORT")
        if port == "" {
                port = "8080"
        }

        rtr := router.NewRouter()
        metc := metrics.New()
        h := handlers.New(rtr, metc)

        mux := http.NewServeMux()
        h.Register(mux)

        srv := &http.Server{
                Addr:         ":" + port,
                Handler:      mux,
                ReadTimeout:  10 * time.Second,
                WriteTimeout: 300 * time.Second, // long for SSE streaming
                IdleTimeout:  120 * time.Second,
        }

        // Graceful shutdown
        go func() {
                sigCh := make(chan os.Signal, 1)
                signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
                <-sigCh
                log.Println("[omniproxy] shutting down...")

                ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
                defer cancel()
                srv.Shutdown(ctx)
        }()

        fmt.Printf("OmniProxy v2.0 — listening on :%s\n", port)
        fmt.Printf("  /v1/models        — model list (LiteLLM auto-discovery)\n")
        fmt.Printf("  /v1/model/info    — model info (richer metadata)\n")
        fmt.Printf("  /relay            — relay protocol (x-relay-target/x-relay-path)\n")
        fmt.Printf("  /health           — liveness probe\n")
        fmt.Printf("  /metrics          — usage counters\n")
        fmt.Printf("  /providers/health — per-provider availability\n")

        if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
                log.Fatalf("[omniproxy] server error: %v", err)
        }
}
