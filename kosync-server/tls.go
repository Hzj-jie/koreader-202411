package main

import (
	"crypto/tls"
	"errors"
	"fmt"
	"log"
	"net/http"
	"os"
	"sync"
	"time"

	"golang.org/x/crypto/acme/autocert"
)

// TLSOptions configures either Let's Encrypt autocert or hot-reloaded PEM files.
type TLSOptions struct {
	Domain       string
	CertDir      string
	Email        string
	ACMEHTTPAddr string
	CertFile     string
	KeyFile      string
}

type certReloader struct {
	certPath string
	keyPath  string

	mu        sync.RWMutex
	cert      *tls.Certificate
	certMtime time.Time
	certSize  int64
	keyMtime  time.Time
	keySize   int64
}

func newCertReloader(certPath, keyPath string) (*certReloader, error) {
	r := &certReloader{
		certPath: certPath,
		keyPath:  keyPath,
	}
	if err := r.reloadLocked(); err != nil {
		return nil, err
	}
	return r, nil
}

func (r *certReloader) reloadLocked() error {
	certInfo, err := os.Stat(r.certPath)
	if err != nil {
		return fmt.Errorf("stat tls cert: %w", err)
	}
	keyInfo, err := os.Stat(r.keyPath)
	if err != nil {
		return fmt.Errorf("stat tls key: %w", err)
	}
	pair, err := tls.LoadX509KeyPair(r.certPath, r.keyPath)
	if err != nil {
		return fmt.Errorf("load tls keypair: %w", err)
	}
	r.cert = &pair
	r.certMtime = certInfo.ModTime()
	r.certSize = certInfo.Size()
	r.keyMtime = keyInfo.ModTime()
	r.keySize = keyInfo.Size()
	return nil
}

func (r *certReloader) getCertificate(*tls.ClientHelloInfo) (*tls.Certificate, error) {
	certInfo, certErr := os.Stat(r.certPath)
	keyInfo, keyErr := os.Stat(r.keyPath)

	r.mu.RLock()
	cached := r.cert
	unchanged := certErr == nil && keyErr == nil &&
		certInfo.ModTime().Equal(r.certMtime) && certInfo.Size() == r.certSize &&
		keyInfo.ModTime().Equal(r.keyMtime) && keyInfo.Size() == r.keySize
	r.mu.RUnlock()

	if unchanged {
		return cached, nil
	}

	r.mu.Lock()
	defer r.mu.Unlock()

	if certInfo, certErr = os.Stat(r.certPath); certErr == nil {
		if keyInfo, keyErr = os.Stat(r.keyPath); keyErr == nil {
			if certInfo.ModTime().Equal(r.certMtime) && certInfo.Size() == r.certSize &&
				keyInfo.ModTime().Equal(r.keyMtime) && keyInfo.Size() == r.keySize {
				return r.cert, nil
			}
		}
	}

	if err := r.reloadLocked(); err != nil {
		// Keep serving the previous valid certificate if an external ACME client is mid-write.
		log.Printf("warning: failed to reload TLS cert/key (%v); keeping existing cert", err)
		return r.cert, nil
	}
	log.Printf("reloaded TLS certificate from %s", r.certPath)
	return r.cert, nil
}

// ValidateTLSOptions validates mutual exclusions and flag pairs before opening listeners.
func ValidateTLSOptions(opts TLSOptions) error {
	hasDomain := opts.Domain != ""
	hasCert := opts.CertFile != ""
	hasKey := opts.KeyFile != ""

	if hasCert != hasKey {
		return errors.New("both -tls-cert and -tls-key must be set together")
	}
	if hasDomain && hasCert {
		return errors.New("-tls-domain cannot be combined with -tls-cert/-tls-key")
	}
	if hasDomain && opts.CertDir == "" {
		return errors.New("-cert-dir must not be empty when -tls-domain is set")
	}
	if opts.ACMEHTTPAddr != "" && !hasDomain {
		return errors.New("-acme-http-addr requires -tls-domain")
	}
	return nil
}

// BuildTLSConfig returns a TLS config and optional HTTP-01 challenge handler, or nil for HTTP.
func BuildTLSConfig(opts TLSOptions) (*tls.Config, http.Handler, error) {
	if err := ValidateTLSOptions(opts); err != nil {
		return nil, nil, err
	}

	if opts.Domain != "" {
		if err := os.MkdirAll(opts.CertDir, 0o700); err != nil {
			return nil, nil, fmt.Errorf("create cert cache dir: %w", err)
		}
		mgr := &autocert.Manager{
			Prompt:     autocert.AcceptTOS,
			HostPolicy: autocert.HostWhitelist(opts.Domain),
			Cache:      autocert.DirCache(opts.CertDir),
			Email:      opts.Email,
		}
		tlsCfg := mgr.TLSConfig()
		tlsCfg.MinVersion = tls.VersionTLS12
		return tlsCfg, mgr.HTTPHandler(nil), nil
	}

	if opts.CertFile != "" {
		reloader, err := newCertReloader(opts.CertFile, opts.KeyFile)
		if err != nil {
			return nil, nil, err
		}
		tlsCfg := &tls.Config{
			MinVersion:     tls.VersionTLS12,
			GetCertificate: reloader.getCertificate,
		}
		return tlsCfg, nil, nil
	}

	return nil, nil, nil
}
