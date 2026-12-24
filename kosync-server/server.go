package main

import (
	"encoding/json"
	"errors"
	"io"
	"log"
	"math"
	"net/http"
	"strconv"
	"strings"
	"time"
)

const (
	maxBodyBytes = 64 * 1024

	codeInternalError        = 2000
	codeUnauthorized         = 2001
	codeUserExists           = 2002
	codeInvalidFields        = 2003
	codeDocumentMissing      = 2004
	codeRegistrationDisabled = 2005
	codeAccountNotFound      = 2006
	codeDocumentNotServable  = 2007
	codeDocumentLimitReached = 2008
	codeInvalidJSON          = 104
)

type apiError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
}

// Server serves the KOReader progress synchronization HTTP API.
type Server struct {
	store             *Store
	allowRegistration bool
	globalLimiter     *ipLimiter
	registerLimiter   *ipLimiter
	mutationLimiter   *ipLimiter
	authSyncLimiter   *ipLimiter
	authBlock         *authCooldown
}

// NewServer constructs an HTTP handler implementing the KOSync API.
func NewServer(store *Store, allowRegistration bool) *Server {
	return newServerWithClock(store, allowRegistration, time.Now)
}

func newServerWithClock(store *Store, allowRegistration bool, now func() time.Time) *Server {
	return &Server{
		store:             store,
		allowRegistration: allowRegistration,
		globalLimiter:     newIPLimiter(30, time.Second, now),
		registerLimiter:   newIPLimiter(3, 30*time.Minute, now),
		mutationLimiter:   newIPLimiter(5, 10*time.Minute, now),
		authSyncLimiter:   newIPLimiter(15, 3*time.Second, now),
		authBlock:         newAuthCooldown(30*time.Second, now),
	}
}

// ServeHTTP dispatches routes explicitly without automatic path-cleaning redirects.
func (s *Server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if !s.allowRate(w, r, s.globalLimiter, "Too many requests") {
		return
	}
	path := r.URL.Path
	switch path {
	case "/healthcheck":
		if r.Method != http.MethodGet {
			writeMethodNotAllowed(w, http.MethodGet)
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"state": "OK"})

	case "/users/create":
		if r.Method != http.MethodPost {
			writeMethodNotAllowed(w, http.MethodPost)
			return
		}
		s.handleCreateUser(w, r)

	case "/users/auth":
		if r.Method != http.MethodGet {
			writeMethodNotAllowed(w, http.MethodGet)
			return
		}
		if !s.checkAuthRateAndCooldown(w, r, s.authSyncLimiter) {
			return
		}
		s.handleAuth(w, r)

	case "/users/password":
		if r.Method != http.MethodPut {
			writeMethodNotAllowed(w, http.MethodPut)
			return
		}
		if !s.checkAuthRateAndCooldown(w, r, s.mutationLimiter) {
			return
		}
		s.handleUpdatePassword(w, r)

	case "/users/me":
		if r.Method != http.MethodDelete {
			writeMethodNotAllowed(w, http.MethodDelete)
			return
		}
		if !s.checkAuthRateAndCooldown(w, r, s.mutationLimiter) {
			return
		}
		s.handleDeleteUser(w, r)

	case "/syncs/progress":
		if r.Method != http.MethodPut {
			writeMethodNotAllowed(w, http.MethodPut)
			return
		}
		if !s.checkAuthRateAndCooldown(w, r, s.authSyncLimiter) {
			return
		}
		s.handleUpdateProgress(w, r)

	default:
		if doc, ok := strings.CutPrefix(path, "/syncs/progress/"); ok {
			if doc == "" || strings.Contains(doc, "/") {
				writeError(w, http.StatusNotFound, codeInternalError, "Not found")
				return
			}
			if r.Method != http.MethodGet {
				writeMethodNotAllowed(w, http.MethodGet)
				return
			}
			if !s.checkAuthRateAndCooldown(w, r, s.authSyncLimiter) {
				return
			}
			s.handleGetProgress(w, r, doc)
			return
		}
		writeError(w, http.StatusNotFound, codeInternalError, "Not found")
	}
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func writeError(w http.ResponseWriter, status, code int, msg string) {
	writeJSON(w, status, apiError{Code: code, Message: msg})
}

func writeMethodNotAllowed(w http.ResponseWriter, allow string) {
	w.Header().Set("Allow", allow)
	writeError(w, http.StatusMethodNotAllowed, codeInternalError, "Method not allowed")
}

func writeRateLimited(w http.ResponseWriter, retryAfter int, msg string) {
	w.Header().Set("Retry-After", strconv.Itoa(retryAfter))
	writeError(w, http.StatusTooManyRequests, codeInternalError, msg)
}

func (s *Server) allowRate(w http.ResponseWriter, r *http.Request, lim *ipLimiter, msg string) bool {
	ok, retryAfter := lim.allow(r.RemoteAddr)
	if !ok {
		writeRateLimited(w, retryAfter, msg)
		return false
	}
	return true
}

func (s *Server) checkAuthRateAndCooldown(w http.ResponseWriter, r *http.Request, tierLimiter *ipLimiter) bool {
	if blocked, retryAfter := s.authBlock.isBlocked(r.RemoteAddr); blocked {
		writeRateLimited(w, retryAfter, "Too many failed requests")
		return false
	}
	return s.allowRate(w, r, tierLimiter, "Too many requests")
}

func isValidKeyField(v string) bool {
	return v != "" && !strings.Contains(v, ":")
}

func isServableDocument(doc string) bool {
	if doc == "" {
		return false
	}
	for i := 0; i < len(doc); i++ {
		c := doc[i]
		if !((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_') {
			return false
		}
	}
	return true
}

func (s *Server) authenticateRequest(w http.ResponseWriter, r *http.Request) (string, string, bool) {
	username := r.Header.Get("x-auth-user")
	rawKey := r.Header.Get("x-auth-key")
	if !isValidKeyField(username) || rawKey == "" {
		s.authBlock.recordFailure(r.RemoteAddr)
		writeError(w, http.StatusUnauthorized, codeUnauthorized, "Unauthorized")
		return "", "", false
	}

	storedHash, err := s.store.Authenticate(r.Context(), username, rawKey)
	if err != nil {
		if errors.Is(err, ErrUnauthorized) {
			s.authBlock.recordFailure(r.RemoteAddr)
			writeError(w, http.StatusUnauthorized, codeUnauthorized, "Unauthorized")
			return "", "", false
		}
		log.Printf("authenticate %q failed: %v", username, err)
		writeError(w, http.StatusInternalServerError, codeInternalError, "Internal error")
		return "", "", false
	}
	s.authBlock.recordSuccess(r.RemoteAddr)
	return username, storedHash, true
}

func decodeJSONObject(w http.ResponseWriter, r *http.Request) (map[string]json.RawMessage, bool) {
	raw, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxBodyBytes))
	if err != nil {
		var maxErr *http.MaxBytesError
		if errors.As(err, &maxErr) {
			writeError(w, http.StatusRequestEntityTooLarge, codeInvalidJSON, "Request body too large")
			return nil, false
		}
		writeError(w, http.StatusBadRequest, codeInvalidJSON, "Invalid JSON")
		return nil, false
	}

	var obj map[string]json.RawMessage
	if err := json.Unmarshal(raw, &obj); err != nil || obj == nil {
		writeError(w, http.StatusBadRequest, codeInvalidJSON, "Invalid JSON")
		return nil, false
	}
	return obj, true
}

func extractString(obj map[string]json.RawMessage, key string) (string, bool, bool) {
	raw, exists := obj[key]
	if !exists {
		return "", false, true
	}
	if string(raw) == "null" {
		return "", false, true
	}
	var val string
	if err := json.Unmarshal(raw, &val); err != nil {
		return "", true, false
	}
	return val, true, true
}

func extractNumber(obj map[string]json.RawMessage, key string) (float64, bool, bool) {
	raw, exists := obj[key]
	if !exists || string(raw) == "null" {
		return 0, false, true
	}
	var val float64
	if err := json.Unmarshal(raw, &val); err != nil {
		return 0, true, false
	}
	return val, true, true
}

func (s *Server) handleCreateUser(w http.ResponseWriter, r *http.Request) {
	if !s.allowRegistration {
		writeError(w, http.StatusPaymentRequired, codeRegistrationDisabled, "User registration is disabled")
		return
	}
	if !s.allowRate(w, r, s.registerLimiter, "Too many requests") {
		return
	}

	obj, ok := decodeJSONObject(w, r)
	if !ok {
		return
	}
	username, uPresent, uOK := extractString(obj, "username")
	password, pPresent, pOK := extractString(obj, "password")
	if !uOK || !pOK || !uPresent || !pPresent || !isValidKeyField(username) || password == "" {
		writeError(w, http.StatusForbidden, codeInvalidFields, "Invalid fields")
		return
	}

	err := s.store.CreateUser(r.Context(), username, password)
	if err != nil {
		if errors.Is(err, ErrUserExists) {
			writeError(w, http.StatusPaymentRequired, codeUserExists, "User already exists")
			return
		}
		log.Printf("create user %q failed: %v", username, err)
		writeError(w, http.StatusInternalServerError, codeInternalError, "Internal error")
		return
	}
	writeJSON(w, http.StatusCreated, map[string]string{"username": username})
}

func (s *Server) handleAuth(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.authenticateRequest(w, r); !ok {
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"authorized": "OK"})
}

func (s *Server) handleUpdatePassword(w http.ResponseWriter, r *http.Request) {
	username, storedHash, ok := s.authenticateRequest(w, r)
	if !ok {
		return
	}
	obj, ok := decodeJSONObject(w, r)
	if !ok {
		return
	}
	newPassword, present, valid := extractString(obj, "password")
	if !valid || !present || newPassword == "" {
		writeError(w, http.StatusForbidden, codeInvalidFields, "Invalid fields")
		return
	}

	err := s.store.UpdatePassword(r.Context(), username, storedHash, newPassword)
	if err != nil {
		if errors.Is(err, ErrUnauthorized) {
			s.authBlock.recordFailure(r.RemoteAddr)
			writeError(w, http.StatusUnauthorized, codeUnauthorized, "Unauthorized")
			return
		}
		if errors.Is(err, ErrDocumentLimitReached) {
			writeError(w, http.StatusForbidden, codeDocumentLimitReached, "Document limit reached")
			return
		}
		log.Printf("update password %q failed: %v", username, err)
		writeError(w, http.StatusInternalServerError, codeInternalError, "Internal error")
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"updated": true})
}

func (s *Server) handleDeleteUser(w http.ResponseWriter, r *http.Request) {
	username := r.Header.Get("x-auth-user")
	rawKey := r.Header.Get("x-auth-key")
	if !isValidKeyField(username) || rawKey == "" {
		s.authBlock.recordFailure(r.RemoteAddr)
		writeError(w, http.StatusUnauthorized, codeUnauthorized, "Unauthorized")
		return
	}

	err := s.store.DeleteUser(r.Context(), username, rawKey)
	if err != nil {
		if errors.Is(err, ErrUnauthorized) {
			s.authBlock.recordFailure(r.RemoteAddr)
			writeError(w, http.StatusUnauthorized, codeUnauthorized, "Unauthorized")
			return
		}
		if errors.Is(err, ErrDocumentLimitReached) {
			writeError(w, http.StatusForbidden, codeDocumentLimitReached, "Document limit reached")
			return
		}
		if errors.Is(err, ErrAccountNotFound) {
			s.authBlock.recordFailure(r.RemoteAddr)
			writeError(w, http.StatusNotFound, codeAccountNotFound, "Account not found")
			return
		}
		log.Printf("delete user %q failed: %v", username, err)
		writeError(w, http.StatusInternalServerError, codeInternalError, "Internal error")
		return
	}
	s.authBlock.recordSuccess(r.RemoteAddr)
	writeJSON(w, http.StatusOK, map[string]bool{"deleted": true})
}

func (s *Server) handleUpdateProgress(w http.ResponseWriter, r *http.Request) {
	username, storedHash, ok := s.authenticateRequest(w, r)
	if !ok {
		return
	}
	obj, ok := decodeJSONObject(w, r)
	if !ok {
		return
	}

	doc, docPresent, docValid := extractString(obj, "document")
	if !docValid || !docPresent || !isValidKeyField(doc) {
		writeError(w, http.StatusForbidden, codeDocumentMissing, "Document field missing")
		return
	}
	if !isServableDocument(doc) {
		writeError(w, http.StatusForbidden, codeDocumentNotServable, "Document ID not servable")
		return
	}

	progress, progPresent, progValid := extractString(obj, "progress")
	percentage, pctPresent, pctValid := extractNumber(obj, "percentage")
	device, devPresent, devValid := extractString(obj, "device")
	if !progValid || !progPresent || progress == "" ||
		!pctValid || !pctPresent || math.IsNaN(percentage) || math.IsInf(percentage, 0) || percentage < 0 || percentage > 1 ||
		!devValid || !devPresent || device == "" {
		writeError(w, http.StatusForbidden, codeInvalidFields, "Invalid progress fields")
		return
	}

	var devIDPtr *string
	if devID, idPresent, idValid := extractString(obj, "device_id"); !idValid {
		writeError(w, http.StatusForbidden, codeInvalidFields, "Invalid device_id field")
		return
	} else if idPresent {
		devIDPtr = &devID
	}

	ts, err := s.store.UpsertProgress(r.Context(), username, storedHash, ProgressRecord{
		Document:   doc,
		Progress:   progress,
		Percentage: percentage,
		Device:     device,
		DeviceID:   devIDPtr,
	})
	if err != nil {
		if errors.Is(err, ErrUnauthorized) {
			s.authBlock.recordFailure(r.RemoteAddr)
			writeError(w, http.StatusUnauthorized, codeUnauthorized, "Unauthorized")
			return
		}
		if errors.Is(err, ErrDocumentLimitReached) {
			writeError(w, http.StatusForbidden, codeDocumentLimitReached, "Document limit reached")
			return
		}
		log.Printf("upsert progress %q/%q failed: %v", username, doc, err)
		writeError(w, http.StatusInternalServerError, codeInternalError, "Internal error")
		return
	}

	writeJSON(w, http.StatusOK, struct {
		Document  string `json:"document"`
		Timestamp int64  `json:"timestamp"`
	}{
		Document:  doc,
		Timestamp: ts,
	})
}

func (s *Server) handleGetProgress(w http.ResponseWriter, r *http.Request, doc string) {
	username, _, ok := s.authenticateRequest(w, r)
	if !ok {
		return
	}
	if !isServableDocument(doc) {
		writeError(w, http.StatusNotFound, codeDocumentNotServable, "Not found")
		return
	}

	rec, err := s.store.GetProgress(r.Context(), username, doc)
	if err != nil {
		log.Printf("get progress %q/%q failed: %v", username, doc, err)
		writeError(w, http.StatusInternalServerError, codeInternalError, "Internal error")
		return
	}
	if rec == nil {
		writeJSON(w, http.StatusOK, struct{}{})
		return
	}
	writeJSON(w, http.StatusOK, rec)
}
