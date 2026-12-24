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
	"strconv"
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

func doReqFrom(t *testing.T, h http.Handler, remoteAddr, method, path, user, key string, body any) *httptest.ResponseRecorder {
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
	req.RemoteAddr = remoteAddr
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

func doReq(t *testing.T, h http.Handler, method, path, user, key string, body any) *httptest.ResponseRecorder {
	t.Helper()
	return doReqFrom(t, h, "127.0.0.1:12345", method, path, user, key, body)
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
	if rec = doReqFrom(t, srv2, "192.0.2.10:1234", http.MethodGet, "/users/auth", "alice", "key123", nil); rec.Code != http.StatusUnauthorized {
		t.Fatalf("old key still worked: %d", rec.Code)
	}
	if rec = doReq(t, srv2, http.MethodGet, "/syncs/progress/doc_001", "alice", "newkey456", nil); rec.Code != http.StatusOK {
		t.Fatalf("new key failed reading preserved progress: %d", rec.Code)
	}

	// DELETE /users/me distinguishes wrong key (401/2001), valid delete (200), and missing user (404/2006).
	rec = doReqFrom(t, srv2, "192.0.2.11:1234", http.MethodDelete, "/users/me", "alice", "wrong", nil)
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

func assertRateLimited(t *testing.T, rec *httptest.ResponseRecorder, minRetryAfter int) {
	t.Helper()
	if rec.Code != http.StatusTooManyRequests {
		t.Fatalf("expected 429 Too Many Requests, got %d: %s", rec.Code, rec.Body.String())
	}
	ra := rec.Header().Get("Retry-After")
	secs, err := strconv.Atoi(ra)
	if err != nil || secs < minRetryAfter {
		t.Fatalf("expected Retry-After >= %d, got %q (err=%v)", minRetryAfter, ra, err)
	}
}

func TestRateLimiterTiersAuthCooldownAndBoundedEviction(t *testing.T) {
	fakeNow := time.Date(2026, 12, 23, 12, 0, 0, 0, time.UTC)
	var clockMu sync.Mutex
	nowFn := func() time.Time {
		clockMu.Lock()
		defer clockMu.Unlock()
		return fakeNow
	}
	advance := func(d time.Duration) {
		clockMu.Lock()
		fakeNow = fakeNow.Add(d)
		clockMu.Unlock()
	}

	// Direct limiter refill, Retry-After calculation, and bounded IP pruning.
	lim := newIPLimiter(3, time.Second, nowFn)
	ip := "203.0.113.10:5555"
	for i := 0; i < 3; i++ {
		if ok, ra := lim.allow(ip); !ok || ra != 0 {
			t.Fatalf("limited prematurely at attempt %d: ok=%v ra=%d", i, ok, ra)
		}
	}
	if ok, ra := lim.allow(ip); ok || ra != 1 {
		t.Fatalf("expected limited with Retry-After=1, got ok=%v ra=%d", ok, ra)
	}
	advance(time.Second)
	if ok, _ := lim.allow(ip); !ok {
		t.Fatal("expected limiter token to refill after 1s")
	}

	for i := 0; i < rateLimitMaxEntries+100; i++ {
		lim.allow(fmt.Sprintf("198.51.%d.%d:1000", i/256, i%256))
	}
	lim.mu.Lock()
	n := len(lim.buckets)
	lim.mu.Unlock()
	if n > rateLimitMaxEntries {
		t.Fatalf("expected buckets capped at %d, got %d", rateLimitMaxEntries, n)
	}

	store := openTestStore(t, filepath.Join(t.TempDir(), "ratelimit.db"))

	// Disabled registration always returns 402 even past registration burst.
	disabledSrv := newServerWithClock(store, false, nowFn)
	for i := 0; i < 5; i++ {
		rec := doReqFrom(t, disabledSrv, "198.51.100.1:1000", http.MethodPost, "/users/create", "", "", map[string]string{
			"username": "x", "password": "y",
		})
		if rec.Code != http.StatusPaymentRequired || decodeBody(t, rec)["code"] != float64(codeRegistrationDisabled) {
			t.Fatalf("disabled register attempt %d expected 402/2005, got %d %s", i, rec.Code, rec.Body.String())
		}
	}

	srv := newServerWithClock(store, true, nowFn)

	// 1. Global per-IP tier: burst 30, 1/1s across healthcheck/404/405.
	globalIP := "198.51.100.2:1000"
	for i := 0; i < 30; i++ {
		method, path := http.MethodGet, "/healthcheck"
		want := http.StatusOK
		if i%3 == 1 {
			path, want = "/missing", http.StatusNotFound
		} else if i%3 == 2 {
			method, want = http.MethodPost, http.StatusMethodNotAllowed
		}
		if rec := doReqFrom(t, srv, globalIP, method, path, "", "", nil); rec.Code != want {
			t.Fatalf("global request %d expected %d, got %d", i, want, rec.Code)
		}
	}
	assertRateLimited(t, doReqFrom(t, srv, globalIP, http.MethodGet, "/healthcheck", "", "", nil), 1)
	advance(time.Second)
	if rec := doReqFrom(t, srv, globalIP, http.MethodGet, "/healthcheck", "", "", nil); rec.Code != http.StatusOK {
		t.Fatalf("expected global refill after 1s, got %d", rec.Code)
	}

	// 2. Registration tier: burst 3, 1/30m.
	regIP := "198.51.100.3:1000"
	for i := 0; i < 3; i++ {
		rec := doReqFrom(t, srv, regIP, http.MethodPost, "/users/create", "", "", map[string]string{
			"username": fmt.Sprintf("reguser_%d", i), "password": "pw1",
		})
		if rec.Code != http.StatusCreated {
			t.Fatalf("register %d expected 201, got %d %s", i, rec.Code, rec.Body.String())
		}
	}
	assertRateLimited(t, doReqFrom(t, srv, regIP, http.MethodPost, "/users/create", "", "", map[string]string{
		"username": "reguser_3", "password": "pw1",
	}), 1800)
	advance(30 * time.Minute)
	if rec := doReqFrom(t, srv, regIP, http.MethodPost, "/users/create", "", "", map[string]string{
		"username": "reguser_3", "password": "pw1",
	}); rec.Code != http.StatusCreated {
		t.Fatalf("expected registration refill after 30m, got %d", rec.Code)
	}

	// 3. Auth & sync tier: burst 15, 1/3s shared across GET /users/auth, PUT/GET progress.
	syncIP := "198.51.100.4:1000"
	for i := 0; i < 15; i++ {
		var rec *httptest.ResponseRecorder
		switch i % 3 {
		case 0:
			rec = doReqFrom(t, srv, syncIP, http.MethodGet, "/users/auth", "reguser_0", "pw1", nil)
		case 1:
			rec = doReqFrom(t, srv, syncIP, http.MethodPut, "/syncs/progress", "reguser_0", "pw1", map[string]any{
				"document": "doc_rate", "progress": "1", "percentage": 0.5, "device": "k",
			})
		case 2:
			rec = doReqFrom(t, srv, syncIP, http.MethodGet, "/syncs/progress/doc_rate", "reguser_0", "pw1", nil)
		}
		if rec.Code != http.StatusOK {
			t.Fatalf("auth/sync %d expected 200, got %d %s", i, rec.Code, rec.Body.String())
		}
	}
	assertRateLimited(t, doReqFrom(t, srv, syncIP, http.MethodGet, "/syncs/progress/doc_rate", "reguser_0", "pw1", nil), 3)
	advance(3 * time.Second)
	if rec := doReqFrom(t, srv, syncIP, http.MethodGet, "/users/auth", "reguser_0", "pw1", nil); rec.Code != http.StatusOK {
		t.Fatalf("expected auth/sync refill after 3s, got %d", rec.Code)
	}

	// 4. Account mutations tier: burst 5, 1/10m across PUT /users/password and DELETE /users/me.
	mutIP := "198.51.100.5:1000"
	pw := "pw1"
	for i := 0; i < 4; i++ {
		nextPw := fmt.Sprintf("pw_next_%d", i)
		rec := doReqFrom(t, srv, mutIP, http.MethodPut, "/users/password", "reguser_1", pw, map[string]string{
			"password": nextPw,
		})
		if rec.Code != http.StatusOK {
			t.Fatalf("password update %d expected 200, got %d", i, rec.Code)
		}
		pw = nextPw
	}
	if rec := doReqFrom(t, srv, mutIP, http.MethodDelete, "/users/me", "reguser_1", pw, nil); rec.Code != http.StatusOK {
		t.Fatalf("5th mutation DELETE expected 200, got %d", rec.Code)
	}
	assertRateLimited(t, doReqFrom(t, srv, mutIP, http.MethodPut, "/users/password", "reguser_2", "pw1", map[string]string{
		"password": "pw2",
	}), 600)
	advance(10 * time.Minute)
	if rec := doReqFrom(t, srv, mutIP, http.MethodPut, "/users/password", "reguser_2", "pw1", map[string]string{
		"password": "pw2",
	}); rec.Code != http.StatusOK {
		t.Fatalf("expected mutation refill after 10m, got %d", rec.Code)
	}

	// 5. Failed-auth 30s IP cooldown: blocks auth/sync/password/delete immediately on single 401/404,
	// stays active even if registration succeeds from that IP, and expires cleanly after 30s.
	badIP := "198.51.100.6:1000"
	if rec := doReqFrom(t, srv, badIP, http.MethodGet, "/users/auth", "reguser_0", "wrong", nil); rec.Code != http.StatusUnauthorized {
		t.Fatalf("expected initial 401, got %d", rec.Code)
	}
	assertRateLimited(t, doReqFrom(t, srv, badIP, http.MethodGet, "/users/auth", "reguser_0", "pw1", nil), 30)
	assertRateLimited(t, doReqFrom(t, srv, badIP, http.MethodPut, "/syncs/progress", "reguser_0", "pw1", map[string]any{
		"document": "doc_rate", "progress": "1", "percentage": 0.5, "device": "k",
	}), 30)
	assertRateLimited(t, doReqFrom(t, srv, badIP, http.MethodDelete, "/users/me", "reguser_0", "pw1", nil), 30)

	// Registration still allowed independently and does NOT clear the failed-auth block.
	if rec := doReqFrom(t, srv, badIP, http.MethodPost, "/users/create", "", "", map[string]string{
		"username": "reg_during_block", "password": "pw1",
	}); rec.Code != http.StatusCreated {
		t.Fatalf("expected registration 201 during auth cooldown, got %d", rec.Code)
	}
	advance(10 * time.Second)
	assertRateLimited(t, doReqFrom(t, srv, badIP, http.MethodGet, "/syncs/progress/doc_rate", "reguser_0", "pw1", nil), 20)

	// Another IP is unaffected.
	if rec := doReqFrom(t, srv, "198.51.100.99:1000", http.MethodGet, "/users/auth", "reguser_0", "pw1", nil); rec.Code != http.StatusOK {
		t.Fatalf("other IP affected by badIP cooldown: %d", rec.Code)
	}

	// After full 30s expiry, good auth works again; absent-user DELETE (404) also starts a 30s block.
	advance(20 * time.Second)
	if rec := doReqFrom(t, srv, badIP, http.MethodGet, "/users/auth", "reguser_0", "pw1", nil); rec.Code != http.StatusOK {
		t.Fatalf("expected auth cooldown expiry after 30s, got %d", rec.Code)
	}
	if rec := doReqFrom(t, srv, badIP, http.MethodDelete, "/users/me", "absent_user", "pw1", nil); rec.Code != http.StatusNotFound {
		t.Fatalf("absent-user DELETE expected 404, got %d", rec.Code)
	}
	assertRateLimited(t, doReqFrom(t, srv, badIP, http.MethodGet, "/users/auth", "reguser_0", "pw1", nil), 30)

	// Bounded pruning on cooldown map across > rateLimitMaxEntries distinct IPs.
	for i := 0; i < rateLimitMaxEntries+50; i++ {
		srv.authBlock.recordFailure(fmt.Sprintf("203.0.%d.%d:1000", i/256, i%256))
	}
	srv.authBlock.mu.Lock()
	bn := len(srv.authBlock.blocked)
	srv.authBlock.mu.Unlock()
	if bn > rateLimitMaxEntries {
		t.Fatalf("expected authBlock capped at %d, got %d", rateLimitMaxEntries, bn)
	}

	// Long-refill buckets (e.g. registration burst 3, 1/30m) must not be pruned at 20m
	// while still exhausted; only fully refilled entries are pruned as stale.
	regLim := newIPLimiter(3, 30*time.Minute, nowFn)
	if ok, _ := regLim.allow("198.51.100.60:1000"); !ok {
		t.Fatal("expected first call for refilled probe IP to succeed")
	}
	advance(70 * time.Minute)
	exhaustedIP := "198.51.100.50:1000"
	for i := 0; i < 3; i++ {
		if ok, _ := regLim.allow(exhaustedIP); !ok {
			t.Fatalf("expected register attempt %d to succeed before cap", i)
		}
	}
	if ok, _ := regLim.allow(exhaustedIP); ok {
		t.Fatal("expected exhaustedIP to be rate limited after burst")
	}
	advance(20 * time.Minute)
	for i := 0; i < rateLimitMaxEntries-2; i++ {
		regLim.allow(fmt.Sprintf("198.51.%d.%d:1000", 128+i/256, i%256))
	}
	// Map is now at rateLimitMaxEntries; next distinct IP triggers pruneBoundedMap.
	regLim.allow("198.51.250.1:1000")
	regLim.mu.Lock()
	_, refilledStillPresent := regLim.buckets["198.51.100.60"]
	regLim.mu.Unlock()
	if refilledStillPresent {
		t.Fatal("expected fully-refilled entry 198.51.100.60 to be pruned as stale")
	}
	if ok, _ := regLim.allow(exhaustedIP); ok {
		t.Fatal("expected exhausted 198.51.100.50 at 20m idle to remain rate limited under map saturation")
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
			rec := doReqFrom(t, srv, fmt.Sprintf("192.0.2.%d:1000", idx+1), http.MethodPut, "/syncs/progress", "conc", "pw", map[string]any{
				"document":   "doc_race",
				"progress":   fmt.Sprintf("%d", idx),
				"percentage": float64(idx) / 20.0,
				"device":     "worker",
			})
			if rec.Code != http.StatusOK {
				t.Errorf("concurrent put %d failed: %d %s", idx, rec.Code, rec.Body.String())
			}
			rec = doReqFrom(t, srv, fmt.Sprintf("192.0.2.%d:1000", idx+1), http.MethodGet, "/syncs/progress/doc_race", "conc", "pw", nil)
			if rec.Code != http.StatusOK {
				t.Errorf("concurrent get %d failed: %d %s", idx, rec.Code, rec.Body.String())
			}
		}(i)
	}
	wg.Wait()
}

func TestPerUserDocumentLimit(t *testing.T) {
	store := openTestStore(t, filepath.Join(t.TempDir(), "doclimit.db"))
	if store.maxDocsPerUser != defaultMaxDocumentsPerUser {
		t.Fatalf("expected default maxDocsPerUser=%d, got %d", defaultMaxDocumentsPerUser, store.maxDocsPerUser)
	}
	store.maxDocsPerUser = 3
	srv := NewServer(store, true)

	for _, user := range []string{"alice", "bob"} {
		if rec := doReqFrom(t, srv, "198.51.100.10:1000", http.MethodPost, "/users/create", "", "", map[string]string{
			"username": user, "password": "pw",
		}); rec.Code != http.StatusCreated {
			t.Fatalf("create %s: %d", user, rec.Code)
		}
	}

	for i := 1; i <= 3; i++ {
		payload := map[string]any{
			"document":   fmt.Sprintf("doc_%d", i),
			"progress":   "1",
			"percentage": 0.1,
			"device":     "k",
		}
		if i == 1 {
			payload["device_id"] = "d1"
		}
		if rec := doReqFrom(t, srv, "198.51.100.11:1000", http.MethodPut, "/syncs/progress", "alice", "pw", payload); rec.Code != http.StatusOK {
			t.Fatalf("alice insert doc_%d expected 200, got %d %s", i, rec.Code, rec.Body.String())
		}
	}

	// Updating an existing document at the cap still succeeds and preserves device_id.
	if rec := doReqFrom(t, srv, "198.51.100.11:1000", http.MethodPut, "/syncs/progress", "alice", "pw", map[string]any{
		"document":   "doc_1",
		"progress":   "99",
		"percentage": 0.9,
		"device":     "k2",
	}); rec.Code != http.StatusOK {
		t.Fatalf("alice update at cap expected 200, got %d %s", rec.Code, rec.Body.String())
	}
	getRec := doReqFrom(t, srv, "198.51.100.11:1000", http.MethodGet, "/syncs/progress/doc_1", "alice", "pw", nil)
	if getRec.Code != http.StatusOK {
		t.Fatalf("alice get doc_1: %d", getRec.Code)
	}
	if body := decodeBody(t, getRec); body["device_id"] != "d1" || body["progress"] != "99" {
		t.Fatalf("unexpected doc_1 state after update at cap: %v", body)
	}

	// Creating a 4th new document fails with 403 and codeDocumentLimitReached.
	overRec := doReqFrom(t, srv, "198.51.100.11:1000", http.MethodPut, "/syncs/progress", "alice", "pw", map[string]any{
		"document":   "doc_4",
		"progress":   "1",
		"percentage": 0.1,
		"device":     "k",
	})
	if overRec.Code != http.StatusForbidden {
		t.Fatalf("alice 4th doc expected 403, got %d %s", overRec.Code, overRec.Body.String())
	}
	if body := decodeBody(t, overRec); body["code"] != float64(codeDocumentLimitReached) || body["message"] != "Document limit reached" {
		t.Fatalf("unexpected limit error body: %v", body)
	}

	// Another user's quota is independent.
	for i := 1; i <= 3; i++ {
		if rec := doReqFrom(t, srv, "198.51.100.12:1000", http.MethodPut, "/syncs/progress", "bob", "pw", map[string]any{
			"document":   fmt.Sprintf("bob_%d", i),
			"progress":   "1",
			"percentage": 0.2,
			"device":     "b",
		}); rec.Code != http.StatusOK {
			t.Fatalf("bob insert bob_%d expected 200, got %d", i, rec.Code)
		}
	}
	if rec := doReqFrom(t, srv, "198.51.100.12:1000", http.MethodPut, "/syncs/progress", "bob", "pw", map[string]any{
		"document":   "bob_4",
		"progress":   "1",
		"percentage": 0.2,
		"device":     "b",
	}); rec.Code != http.StatusForbidden {
		t.Fatalf("bob 4th doc expected 403, got %d", rec.Code)
	}
}

func TestGetProgressUnsyncedAndErrors(t *testing.T) {
	store := openTestStore(t, filepath.Join(t.TempDir(), "getprogress.db"))
	srv := NewServer(store, true)

	if rec := doReqFrom(t, srv, "198.51.100.30:1000", http.MethodPost, "/users/create", "", "", map[string]string{
		"username": "u1", "password": "p1",
	}); rec.Code != http.StatusCreated {
		t.Fatalf("create user failed: %d", rec.Code)
	}

	unsyncedRec := doReqFrom(t, srv, "198.51.100.30:1000", http.MethodGet, "/syncs/progress/never_synced", "u1", "p1", nil)
	if unsyncedRec.Code != http.StatusOK {
		t.Fatalf("unsynced get expected 200, got %d %s", unsyncedRec.Code, unsyncedRec.Body.String())
	}
	if strings.TrimSpace(unsyncedRec.Body.String()) != "{}" {
		t.Fatalf("unsynced get expected {}, got %q", unsyncedRec.Body.String())
	}

	badDocRec := doReqFrom(t, srv, "198.51.100.30:1000", http.MethodGet, "/syncs/progress/doc-bad", "u1", "p1", nil)
	if badDocRec.Code != http.StatusNotFound || decodeBody(t, badDocRec)["code"] != float64(codeDocumentNotServable) {
		t.Fatalf("non-servable get expected 404/%d, got %d %s", codeDocumentNotServable, badDocRec.Code, badDocRec.Body.String())
	}

	unauthRec := doReqFrom(t, srv, "198.51.100.31:1000", http.MethodGet, "/syncs/progress/never_synced", "u1", "wrong", nil)
	if unauthRec.Code != http.StatusUnauthorized || decodeBody(t, unauthRec)["code"] != float64(codeUnauthorized) {
		t.Fatalf("unauthorized get expected 401/%d, got %d %s", codeUnauthorized, unauthRec.Code, unauthRec.Body.String())
	}
}
