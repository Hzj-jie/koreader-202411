package main

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

func openTestStore(t *testing.T, dbPath string) *Store {
	t.Helper()
	s, err := OpenStore(context.Background(), dbPath)
	if err != nil {
		t.Fatalf("OpenStore(%q): %v", dbPath, err)
	}
	t.Cleanup(func() {
		_ = s.Close()
	})
	return s
}

func doReq(t *testing.T, h http.Handler, method, path, user, key string, body any) *httptest.ResponseRecorder {
	t.Helper()
	var buf bytes.Buffer
	switch v := body.(type) {
	case nil:
	case string:
		buf.WriteString(v)
	default:
		if err := json.NewEncoder(&buf).Encode(v); err != nil {
			t.Fatalf("encode body: %v", err)
		}
	}
	req := httptest.NewRequest(method, path, &buf)
	req.RemoteAddr = "127.0.0.1:12345"
	if user != "" {
		req.Header.Set("x-auth-user", user)
	}
	if key != "" {
		req.Header.Set("x-auth-key", key)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec
}

func decodeBody(t *testing.T, rec *httptest.ResponseRecorder) map[string]any {
	t.Helper()
	var m map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &m); err != nil {
		t.Fatalf("decode response JSON (%q): %v", rec.Body.String(), err)
	}
	return m
}

func writeSelfSignedCertPair(t *testing.T, dir, certName, keyName string, cn string, serial int64) (string, string) {
	t.Helper()
	priv, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatalf("generate ecdsa key: %v", err)
	}
	tmpl := &x509.Certificate{
		SerialNumber: big.NewInt(serial),
		Subject:      pkix.Name{CommonName: cn},
		NotBefore:    time.Now().Add(-time.Hour),
		NotAfter:     time.Now().Add(24 * time.Hour),
		KeyUsage:     x509.KeyUsageKeyEncipherment | x509.KeyUsageDigitalSignature,
		ExtKeyUsage:  []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		IPAddresses:  []net.IP{net.ParseIP("127.0.0.1")},
		DNSNames:     []string{"localhost", cn},
	}
	der, err := x509.CreateCertificate(rand.Reader, tmpl, tmpl, &priv.PublicKey, priv)
	if err != nil {
		t.Fatalf("create certificate: %v", err)
	}
	keyBytes, err := x509.MarshalECPrivateKey(priv)
	if err != nil {
		t.Fatalf("marshal private key: %v", err)
	}

	certPath := filepath.Join(dir, certName)
	keyPath := filepath.Join(dir, keyName)
	if err := os.WriteFile(certPath, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}), 0o600); err != nil {
		t.Fatalf("write cert: %v", err)
	}
	if err := os.WriteFile(keyPath, pem.EncodeToMemory(&pem.Block{Type: "EC PRIVATE KEY", Bytes: keyBytes}), 0o600); err != nil {
		t.Fatalf("write key: %v", err)
	}
	return certPath, keyPath
}

func TestParseConfigDefaultsAndValidation(t *testing.T) {
	for _, k := range []string{
		"KOSYNC_ADDR", "KOSYNC_DB", "KOSYNC_ALLOW_REGISTRATION",
		"KOSYNC_TLS_DOMAIN", "KOSYNC_CERT_DIR", "KOSYNC_TLS_EMAIL",
		"KOSYNC_ACME_HTTP_ADDR", "KOSYNC_TLS_CERT", "KOSYNC_TLS_KEY",
	} {
		t.Setenv(k, "")
	}

	cfg, err := parseConfig(nil)
	if err != nil {
		t.Fatalf("parseConfig default: %v", err)
	}
	if cfg.addr != "127.0.0.1:7200" || cfg.dbPath != "kosync.db" || !cfg.allowRegistration {
		t.Fatalf("unexpected defaults: %+v", cfg)
	}

	cfg, err = parseConfig([]string{"-tls-domain", "sync.example.com"})
	if err != nil || cfg.addr != ":8443" {
		t.Fatalf("expected :8443 default for -tls-domain, got cfg=%+v err=%v", cfg, err)
	}

	cfg, err = parseConfig([]string{"-tls-cert", "cert.pem", "-tls-key", "key.pem"})
	if err != nil || cfg.addr != ":7200" {
		t.Fatalf("expected :7200 default for -tls-cert, got cfg=%+v err=%v", cfg, err)
	}

	cfg, err = parseConfig([]string{"-addr", ""})
	if err != nil || cfg.addr != "127.0.0.1:7200" {
		t.Fatalf("expected empty -addr to resolve to default, got cfg=%+v err=%v", cfg, err)
	}

	srv := newHTTPServer(cfg.addr, nil, nil)
	if srv.ReadHeaderTimeout < 20*time.Second || srv.ReadTimeout < 20*time.Second || srv.WriteTimeout < 20*time.Second {
		t.Fatalf("HTTP server timeouts too low for autocert handshake: %+v", srv)
	}

	t.Setenv("KOSYNC_ALLOW_REGISTRATION", "false")
	t.Setenv("KOSYNC_ADDR", "0.0.0.0:9443")
	cfg, err = parseConfig([]string{"-tls-domain", "sync.example.com"})
	if err != nil || cfg.allowRegistration || cfg.addr != "0.0.0.0:9443" {
		t.Fatalf("env override mismatch: %+v err=%v", cfg, err)
	}

	t.Setenv("KOSYNC_ALLOW_REGISTRATION", "true")
	cfg, err = parseConfig([]string{"-allow-registration=false"})
	if err != nil || cfg.allowRegistration {
		t.Fatalf("flag -allow-registration=false override mismatch: %+v err=%v", cfg, err)
	}

	badFlagSets := [][]string{
		{"-tls-cert", "onlycert.pem"},
		{"-tls-key", "onlykey.pem"},
		{"-tls-domain", "example.com", "-tls-cert", "c.pem", "-tls-key", "k.pem"},
		{"-tls-domain", "example.com", "-cert-dir", ""},
		{"-acme-http-addr", ":80"},
		{"-allow-registration", "true", "-tls-domain", "example.com"},
	}
	for _, args := range badFlagSets {
		if _, err := parseConfig(args); err == nil {
			t.Fatalf("expected error for invalid flags %v", args)
		}
	}

	t.Setenv("KOSYNC_ALLOW_REGISTRATION", "yes")
	if _, err := parseConfig(nil); err == nil {
		t.Fatal("expected error for invalid KOSYNC_ALLOW_REGISTRATION=yes")
	}
}

func TestBuildTLSConfigAndCertHotReload(t *testing.T) {
	dir := t.TempDir()
	if _, _, err := BuildTLSConfig(TLSOptions{CertFile: filepath.Join(dir, "missing.pem"), KeyFile: filepath.Join(dir, "missing.key")}); err == nil {
		t.Fatal("expected eager failure for missing PEM files")
	}

	certPath, keyPath := writeSelfSignedCertPair(t, dir, "fullchain.pem", "privkey.pem", "first.example", 1)
	tlsCfg, httpHandler, err := BuildTLSConfig(TLSOptions{CertFile: certPath, KeyFile: keyPath})
	if err != nil {
		t.Fatalf("BuildTLSConfig manual PEM: %v", err)
	}
	if httpHandler != nil || tlsCfg.MinVersion != tls.VersionTLS12 {
		t.Fatalf("unexpected TLS config: min=%x httpHandler=%v", tlsCfg.MinVersion, httpHandler)
	}

	c1, err := tlsCfg.GetCertificate(&tls.ClientHelloInfo{})
	if err != nil {
		t.Fatalf("GetCertificate initial: %v", err)
	}
	leaf1, err := x509.ParseCertificate(c1.Certificate[0])
	if err != nil || leaf1.Subject.CommonName != "first.example" {
		t.Fatalf("unexpected initial leaf cert: cn=%v err=%v", leaf1, err)
	}

	// Simulate renewal with different size/mtime.
	future := time.Now().Add(2 * time.Second)
	writeSelfSignedCertPair(t, dir, "fullchain.pem", "privkey.pem", "rotated.example.com", 2)
	_ = os.Chtimes(certPath, future, future)
	_ = os.Chtimes(keyPath, future, future)

	c2, err := tlsCfg.GetCertificate(&tls.ClientHelloInfo{})
	if err != nil {
		t.Fatalf("GetCertificate rotated: %v", err)
	}
	leaf2, err := x509.ParseCertificate(c2.Certificate[0])
	if err != nil || leaf2.Subject.CommonName != "rotated.example.com" {
		t.Fatalf("expected rotated CN, got %q err=%v", leaf2.Subject.CommonName, err)
	}

	// Corrupt key temporarily (mid-write during external renewal): server keeps cached cert.
	if err := os.WriteFile(keyPath, []byte("partial"), 0o600); err != nil {
		t.Fatalf("corrupt key: %v", err)
	}
	later := future.Add(2 * time.Second)
	_ = os.Chtimes(keyPath, later, later)
	c3, err := tlsCfg.GetCertificate(&tls.ClientHelloInfo{})
	if err != nil || c3 == nil {
		t.Fatalf("expected cached cert on transient reload error, got c3=%v err=%v", c3, err)
	}

	// Validate autocert manager config (does not hit network until TLS handshake).
	acmeCfg, acmeHTTP, err := BuildTLSConfig(TLSOptions{
		Domain:  "ddns.example.com",
		CertDir: filepath.Join(dir, "acme-cache"),
		Email:   "admin@example.com",
	})
	if err != nil || acmeCfg == nil || acmeHTTP == nil || acmeCfg.MinVersion != tls.VersionTLS12 {
		t.Fatalf("unexpected autocert BuildTLSConfig: cfg=%v http=%v err=%v", acmeCfg, acmeHTTP, err)
	}
}

func TestStorePersistenceArgon2AndCascadingDelete(t *testing.T) {
	dbPath := filepath.Join(t.TempDir(), "nested", "kosync.db")
	store := openTestStore(t, dbPath)
	srv := NewServer(store, true)

	// Confirm DSN PRAGMAs take effect directly without explicit initSchema PRAGMA statements.
	var journalMode string
	var foreignKeys, busyTimeout, syncMode int
	if err := store.db.QueryRow(`PRAGMA journal_mode`).Scan(&journalMode); err != nil {
		t.Fatalf("query journal_mode: %v", err)
	}
	if err := store.db.QueryRow(`PRAGMA foreign_keys`).Scan(&foreignKeys); err != nil {
		t.Fatalf("query foreign_keys: %v", err)
	}
	if err := store.db.QueryRow(`PRAGMA busy_timeout`).Scan(&busyTimeout); err != nil {
		t.Fatalf("query busy_timeout: %v", err)
	}
	if err := store.db.QueryRow(`PRAGMA synchronous`).Scan(&syncMode); err != nil {
		t.Fatalf("query synchronous: %v", err)
	}
	if !strings.EqualFold(journalMode, "wal") || foreignKeys != 1 || busyTimeout != 5000 || syncMode != 1 {
		t.Fatalf("unexpected PRAGMAs: journal=%q fk=%d busy=%d sync=%d", journalMode, foreignKeys, busyTimeout, syncMode)
	}

	for _, badHash := range []string{
		"prefix$argon2id$v=19$m=16384,t=1,p=1$c2FsdA$aGFzaA",
		"$argon2id$v=19$m=4,t=1,p=1$c2FsdA$aGFzaA",
	} {
		if _, err := store.verifyKey(context.Background(), "key", badHash); err == nil {
			t.Fatalf("expected error for malformed argon2 hash %q", badHash)
		}
	}

	rec := doReq(t, srv, http.MethodPost, "/users/create", "", "", map[string]string{
		"username": "alice",
		"password": "key123",
	})
	if rec.Code != http.StatusCreated {
		t.Fatalf("create expected 201, got %d: %s", rec.Code, rec.Body.String())
	}

	// Verify raw key is never persisted plaintext in SQLite.
	var storedHash string
	if err := store.db.QueryRow(`SELECT key_hash FROM users WHERE username = 'alice'`).Scan(&storedHash); err != nil {
		t.Fatalf("query stored hash: %v", err)
	}
	if !strings.HasPrefix(storedHash, "$argon2id$v=19$m=16384,t=1,p=1$") || strings.Contains(storedHash, "key123") {
		t.Fatalf("unexpected stored hash format: %q", storedHash)
	}

	// Put progress with device_id, then overwrite without device_id -> preserves prior device_id.
	rec = doReq(t, srv, http.MethodPut, "/syncs/progress", "alice", "key123", map[string]any{
		"document":   "doc_001",
		"progress":   "12",
		"percentage": 0.25,
		"device":     "kindle",
		"device_id":  "dev-a",
	})
	if rec.Code != http.StatusOK {
		t.Fatalf("put with device_id: %d %s", rec.Code, rec.Body.String())
	}
	rec = doReq(t, srv, http.MethodPut, "/syncs/progress", "alice", "key123", map[string]any{
		"document":   "doc_001",
		"progress":   "24",
		"percentage": 0.5,
		"device":     "kobo",
	})
	if rec.Code != http.StatusOK {
		t.Fatalf("put without device_id: %d %s", rec.Code, rec.Body.String())
	}

	// Reopen DB cleanly to prove disk persistence after Close().
	if err := store.Close(); err != nil {
		t.Fatalf("close store: %v", err)
	}
	store2 := openTestStore(t, dbPath)
	srv2 := NewServer(store2, true)

	rec = doReq(t, srv2, http.MethodGet, "/syncs/progress/doc_001", "alice", "key123", nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("get after reopen: %d %s", rec.Code, rec.Body.String())
	}
	body := decodeBody(t, rec)
	if body["device_id"] != "dev-a" || body["progress"] != "24" || body["percentage"] != 0.5 {
		t.Fatalf("unexpected persisted payload: %v", body)
	}

	// Password rotation preserves progress and invalidates old key.
	rec = doReq(t, srv2, http.MethodPut, "/users/password", "alice", "key123", map[string]string{
		"password": "newkey456",
	})
	if rec.Code != http.StatusOK || decodeBody(t, rec)["updated"] != true {
		t.Fatalf("password update failed: %d %s", rec.Code, rec.Body.String())
	}
	if rec = doReq(t, srv2, http.MethodGet, "/users/auth", "alice", "key123", nil); rec.Code != http.StatusUnauthorized {
		t.Fatalf("old key still worked: %d", rec.Code)
	}
	if rec = doReq(t, srv2, http.MethodGet, "/syncs/progress/doc_001", "alice", "newkey456", nil); rec.Code != http.StatusOK {
		t.Fatalf("new key failed reading preserved progress: %d", rec.Code)
	}

	// DELETE /users/me distinguishes wrong key (401/2001), valid delete (200), and missing user (404/2006).
	rec = doReq(t, srv2, http.MethodDelete, "/users/me", "alice", "wrong", nil)
	if rec.Code != http.StatusUnauthorized || decodeBody(t, rec)["code"] != float64(codeUnauthorized) {
		t.Fatalf("delete wrong key mismatch: %d %s", rec.Code, rec.Body.String())
	}
	rec = doReq(t, srv2, http.MethodDelete, "/users/me", "alice", "newkey456", nil)
	if rec.Code != http.StatusOK || decodeBody(t, rec)["deleted"] != true {
		t.Fatalf("delete account failed: %d %s", rec.Code, rec.Body.String())
	}
	var progCount int
	if err := store2.db.QueryRow(`SELECT COUNT(*) FROM progress WHERE username = 'alice'`).Scan(&progCount); err != nil {
		t.Fatalf("count progress after delete: %v", err)
	}
	if progCount != 0 {
		t.Fatalf("expected cascade delete of progress rows, found %d", progCount)
	}
	rec = doReq(t, srv2, http.MethodDelete, "/users/me", "alice", "newkey456", nil)
	if rec.Code != http.StatusNotFound || decodeBody(t, rec)["code"] != float64(codeAccountNotFound) {
		t.Fatalf("delete absent user expected 404/2006, got %d %s", rec.Code, rec.Body.String())
	}
}

func TestRoutingValidationAndErrors(t *testing.T) {
	store := openTestStore(t, filepath.Join(t.TempDir(), "test.db"))
	srv := NewServer(store, true)

	if rec := doReq(t, srv, http.MethodPost, "/users/create", "", "", map[string]string{
		"username": "u1", "password": "p1",
	}); rec.Code != http.StatusCreated {
		t.Fatalf("create user failed: %d", rec.Code)
	}

	// 405 Method Not Allowed with Allow header (never 301).
	for _, tc := range []struct {
		method string
		path   string
		allow  string
	}{
		{http.MethodPost, "/healthcheck", http.MethodGet},
		{http.MethodGet, "/users/create", http.MethodPost},
		{http.MethodPost, "/users/auth", http.MethodGet},
		{http.MethodPost, "/users/password", http.MethodPut},
		{http.MethodGet, "/users/me", http.MethodDelete},
		{http.MethodGet, "/syncs/progress", http.MethodPut},
		{http.MethodPut, "/syncs/progress/doc1", http.MethodGet},
	} {
		rec := doReq(t, srv, tc.method, tc.path, "u1", "p1", nil)
		if rec.Code != http.StatusMethodNotAllowed || rec.Header().Get("Allow") != tc.allow {
			t.Fatalf("%s %s expected 405 Allow:%s, got %d Allow:%q", tc.method, tc.path, tc.allow, rec.Code, rec.Header().Get("Allow"))
		}
	}

	// 404 paths (zero redirects on slashes/extra segments/dotdot).
	for _, p := range []string{"/syncs/progress/", "/syncs/progress/a/b", "//users/auth", "/unknown"} {
		rec := doReq(t, srv, http.MethodGet, p, "u1", "p1", nil)
		if rec.Code != http.StatusNotFound {
			t.Fatalf("GET %s expected 404, got %d", p, rec.Code)
		}
	}

	// Oversized JSON body -> 413.
	huge := fmt.Sprintf(`{"document":"abc","progress":%q,"percentage":0.1,"device":"k"}`, strings.Repeat("x", maxBodyBytes+1024))
	if rec := doReq(t, srv, http.MethodPut, "/syncs/progress", "u1", "p1", huge); rec.Code != http.StatusRequestEntityTooLarge {
		t.Fatalf("oversized body expected 413, got %d", rec.Code)
	}

	// Invalid field types and out-of-range percentage -> 403/2003, non-object JSON -> 400/104.
	for _, body := range []any{
		"[1,2,3]",
		"null",
		"{}{}",
		"{not-json",
	} {
		rec := doReq(t, srv, http.MethodPut, "/syncs/progress", "u1", "p1", body)
		if rec.Code != http.StatusBadRequest || decodeBody(t, rec)["code"] != float64(codeInvalidJSON) {
			t.Fatalf("bad json %v expected 400/104, got %d %s", body, rec.Code, rec.Body.String())
		}
	}
	for _, body := range []any{
		map[string]any{"document": "abc", "progress": 123, "percentage": 0.5, "device": "k"},
		map[string]any{"document": "abc", "progress": "1", "percentage": -0.1, "device": "k"},
		map[string]any{"document": "abc", "progress": "1", "percentage": 1.1, "device": "k"},
		map[string]any{"document": "abc", "progress": "1", "percentage": "0.5", "device": "k"},
		map[string]any{"document": "abc", "progress": "1", "percentage": 0.5, "device": "k", "device_id": 42},
	} {
		rec := doReq(t, srv, http.MethodPut, "/syncs/progress", "u1", "p1", body)
		if rec.Code != http.StatusForbidden || decodeBody(t, rec)["code"] != float64(codeInvalidFields) {
			t.Fatalf("bad fields %v expected 403/2003, got %d %s", body, rec.Code, rec.Body.String())
		}
	}
}

func TestRateLimiterFailureOnlyAndBoundedEviction(t *testing.T) {
	lim := newFailureLimiter(3, time.Second)
	ip := "203.0.113.10:5555"

	for i := 0; i < 3; i++ {
		if lim.isLimited(ip) {
			t.Fatalf("limited prematurely at attempt %d", i)
		}
		lim.recordFailure(ip)
	}
	if !lim.isLimited(ip) {
		t.Fatal("expected IP to be rate limited after exhausting burst")
	}

	// Successful auth clears penalty for that IP.
	lim.recordSuccess(ip)
	if lim.isLimited(ip) {
		t.Fatal("expected recordSuccess to clear limit")
	}

	// Token-bucket refills over elapsed time.
	refillLim := newFailureLimiter(1, 20*time.Millisecond)
	refillLim.recordFailure(ip)
	if !refillLim.isLimited(ip) {
		t.Fatal("expected single-burst limiter to block right after failure")
	}
	time.Sleep(35 * time.Millisecond)
	if refillLim.isLimited(ip) {
		t.Fatal("expected limiter token to refill after interval")
	}

	// Map size stays bounded even across > rateLimitMaxEntries distinct IPs.
	for i := 0; i < rateLimitMaxEntries+100; i++ {
		lim.recordFailure(fmt.Sprintf("198.51.%d.%d:1000", i/256, i%256))
	}
	lim.mu.Lock()
	n := len(lim.buckets)
	lim.mu.Unlock()
	if n > rateLimitMaxEntries {
		t.Fatalf("expected buckets capped at %d, got %d", rateLimitMaxEntries, n)
	}

	// Absent-user DELETE /users/me probes also accrue failure-limiter penalties and trigger 429.
	store := openTestStore(t, filepath.Join(t.TempDir(), "enum.db"))
	srv := NewServer(store, false)
	var got429 bool
	for i := 0; i < 35; i++ {
		rec := doReq(t, srv, http.MethodDelete, "/users/me", fmt.Sprintf("absent_%d", i), "anykey", nil)
		if rec.Code == http.StatusTooManyRequests {
			got429 = true
			break
		}
		if rec.Code != http.StatusNotFound {
			t.Fatalf("attempt %d expected 404 or 429, got %d", i, rec.Code)
		}
	}
	if !got429 {
		t.Fatal("expected repeated absent-user DELETE /users/me attempts to hit 429")
	}
}

func TestConcurrentAuthAndUpsertProgress(t *testing.T) {
	store := openTestStore(t, filepath.Join(t.TempDir(), "race.db"))
	srv := NewServer(store, true)
	if rec := doReq(t, srv, http.MethodPost, "/users/create", "", "", map[string]string{
		"username": "conc", "password": "pw",
	}); rec.Code != http.StatusCreated {
		t.Fatalf("create user: %d", rec.Code)
	}

	var wg sync.WaitGroup
	for i := 0; i < 16; i++ {
		wg.Add(1)
		go func(idx int) {
			defer wg.Done()
			rec := doReq(t, srv, http.MethodPut, "/syncs/progress", "conc", "pw", map[string]any{
				"document":   "doc_race",
				"progress":   fmt.Sprintf("%d", idx),
				"percentage": float64(idx) / 20.0,
				"device":     "worker",
			})
			if rec.Code != http.StatusOK {
				t.Errorf("concurrent put %d failed: %d %s", idx, rec.Code, rec.Body.String())
			}
			rec = doReq(t, srv, http.MethodGet, "/syncs/progress/doc_race", "conc", "pw", nil)
			if rec.Code != http.StatusOK {
				t.Errorf("concurrent get %d failed: %d %s", idx, rec.Code, rec.Body.String())
			}
		}(i)
	}
	wg.Wait()
}
