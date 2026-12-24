package main

import (
	"context"
	"crypto/tls"
	"errors"
	"flag"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"syscall"
	"time"
)

type config struct {
	addr              string
	dbPath            string
	allowRegistration bool
	tls               TLSOptions
}

func envOrDefault(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

func envBoolOrDefault(key string, fallback bool) (bool, error) {
	v := os.Getenv(key)
	if v == "" {
		return fallback, nil
	}
	b, err := strconv.ParseBool(v)
	if err != nil {
		return false, fmt.Errorf("invalid %s=%q: %w", key, v, err)
	}
	return b, nil
}

func parseConfig(args []string) (config, error) {
	fs := flag.NewFlagSet("kosync-server", flag.ContinueOnError)
	var cfg config

	allowRegDefault, err := envBoolOrDefault("KOSYNC_ALLOW_REGISTRATION", true)
	if err != nil {
		return cfg, err
	}

	fs.StringVar(&cfg.addr, "addr", envOrDefault("KOSYNC_ADDR", ""), "listen address (default 127.0.0.1:7200 HTTP, :8443 -tls-domain, :7200 -tls-cert)")
	fs.StringVar(&cfg.dbPath, "db", envOrDefault("KOSYNC_DB", "kosync.db"), "path to SQLite database file")
	fs.BoolVar(&cfg.allowRegistration, "allow-registration", allowRegDefault, "allow POST /users/create registration")
	fs.StringVar(&cfg.tls.Domain, "tls-domain", envOrDefault("KOSYNC_TLS_DOMAIN", ""), "domain for automatic Let's Encrypt TLS (TLS-ALPN-01)")
	fs.StringVar(&cfg.tls.CertDir, "cert-dir", envOrDefault("KOSYNC_CERT_DIR", "certs"), "directory to cache Let's Encrypt certificates")
	fs.StringVar(&cfg.tls.Email, "tls-email", envOrDefault("KOSYNC_TLS_EMAIL", ""), "optional contact email for Let's Encrypt ACME registration")
	fs.StringVar(&cfg.tls.ACMEHTTPAddr, "acme-http-addr", envOrDefault("KOSYNC_ACME_HTTP_ADDR", ""), "optional HTTP address (e.g. :80) for Let's Encrypt HTTP-01 challenges")
	fs.StringVar(&cfg.tls.CertFile, "tls-cert", envOrDefault("KOSYNC_TLS_CERT", ""), "path to PEM certificate file (auto-reloaded on update)")
	fs.StringVar(&cfg.tls.KeyFile, "tls-key", envOrDefault("KOSYNC_TLS_KEY", ""), "path to PEM private key file (auto-reloaded on update)")

	if err := fs.Parse(args); err != nil {
		return cfg, err
	}
	if fs.NArg() > 0 {
		return cfg, fmt.Errorf("unexpected arguments: %v", fs.Args())
	}
	if err := ValidateTLSOptions(cfg.tls); err != nil {
		return cfg, err
	}

	if cfg.addr == "" {
		switch {
		case cfg.tls.Domain != "":
			cfg.addr = ":8443"
		case cfg.tls.CertFile != "":
			cfg.addr = ":7200"
		default:
			cfg.addr = "127.0.0.1:7200"
		}
	}
	return cfg, nil
}

func newHTTPServer(addr string, handler http.Handler, tlsCfg *tls.Config) *http.Server {
	return &http.Server{
		Addr:              addr,
		Handler:           handler,
		TLSConfig:         tlsCfg,
		ReadHeaderTimeout: 20 * time.Second,
		ReadTimeout:       20 * time.Second,
		WriteTimeout:      20 * time.Second,
		IdleTimeout:       60 * time.Second,
	}
}

func run(ctx context.Context, cfg config) error {
	tlsCfg, acmeHTTPHandler, err := BuildTLSConfig(cfg.tls)
	if err != nil {
		return err
	}

	store, err := OpenStore(ctx, cfg.dbPath)
	if err != nil {
		return err
	}
	defer func() {
		if err := store.Close(); err != nil {
			log.Printf("error closing sqlite store: %v", err)
		}
	}()

	apiServer := NewServer(store, cfg.allowRegistration)
	mainSrv := newHTTPServer(cfg.addr, apiServer, tlsCfg)

	var acmeSrv *http.Server
	if cfg.tls.ACMEHTTPAddr != "" {
		acmeSrv = newHTTPServer(cfg.tls.ACMEHTTPAddr, acmeHTTPHandler, nil)
	}

	errCh := make(chan error, 2)
	if acmeSrv != nil {
		go func() {
			log.Printf("ACME HTTP-01 challenge listener starting on %s", cfg.tls.ACMEHTTPAddr)
			if err := acmeSrv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
				errCh <- fmt.Errorf("acme http server: %w", err)
			}
		}()
	}

	go func() {
		if tlsCfg != nil {
			log.Printf("kosync-server listening with TLS on %s (registration=%v)", cfg.addr, cfg.allowRegistration)
			if err := mainSrv.ListenAndServeTLS("", ""); err != nil && !errors.Is(err, http.ErrServerClosed) {
				errCh <- fmt.Errorf("https server: %w", err)
			}
			return
		}
		log.Printf("kosync-server listening on http://%s (registration=%v)", cfg.addr, cfg.allowRegistration)
		if err := mainSrv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- fmt.Errorf("http server: %w", err)
		}
	}()

	select {
	case err := <-errCh:
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = mainSrv.Shutdown(shutdownCtx)
		if acmeSrv != nil {
			_ = acmeSrv.Shutdown(shutdownCtx)
		}
		return err
	case <-ctx.Done():
		log.Printf("shutting down kosync-server...")
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		errMain := mainSrv.Shutdown(shutdownCtx)
		var errACME error
		if acmeSrv != nil {
			errACME = acmeSrv.Shutdown(shutdownCtx)
		}
		if errMain != nil {
			return errMain
		}
		return errACME
	}
}

func main() {
	cfg, err := parseConfig(os.Args[1:])
	if err != nil {
		if errors.Is(err, flag.ErrHelp) {
			os.Exit(0)
		}
		fmt.Fprintf(os.Stderr, "kosync-server: %v\n", err)
		os.Exit(2)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	if err := run(ctx, cfg); err != nil {
		fmt.Fprintf(os.Stderr, "kosync-server: %v\n", err)
		os.Exit(1)
	}
}
