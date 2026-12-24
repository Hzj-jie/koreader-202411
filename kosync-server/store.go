package main

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"database/sql"
	"encoding/base64"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"time"

	"golang.org/x/crypto/argon2"
	_ "modernc.org/sqlite"
)

const (
	argonTime      uint32 = 1
	argonMemoryKiB uint32 = 16 * 1024
	argonThreads   uint8  = 1
	argonKeyLen    uint32 = 32
	argonSaltLen          = 16
	argonMaxWorker        = 8

	defaultMaxDocumentsPerUser = 100000
)

var (
	// ErrUserExists indicates an attempted registration for an existing username.
	ErrUserExists = errors.New("user already exists")
	// ErrAccountNotFound indicates an account could not be found.
	ErrAccountNotFound = errors.New("account not found")
	// ErrUnauthorized indicates missing or invalid user credentials.
	ErrUnauthorized = errors.New("unauthorized")
	// ErrDocumentLimitReached indicates a user exceeded the per-account document cap.
	ErrDocumentLimitReached = errors.New("document limit reached")
)

// ProgressRecord represents one user's reading state for a single document.
type ProgressRecord struct {
	Document   string  `json:"document,omitempty"`
	Progress   string  `json:"progress,omitempty"`
	Percentage float64 `json:"percentage"`
	Device     string  `json:"device,omitempty"`
	DeviceID   *string `json:"device_id,omitempty"`
	Timestamp  int64   `json:"timestamp,omitempty"`
}

// Store wraps SQLite persistence and bounded Argon2id verification.
type Store struct {
	db             *sql.DB
	hashSem        chan struct{}
	maxDocsPerUser int
}

// buildSQLiteDSN appends connection PRAGMAs so every pooled handle configures WAL
// and foreign-key enforcement consistently on both Linux and Windows.
func buildSQLiteDSN(dbPath string) string {
	pragmas := "_pragma=busy_timeout(5000)&_pragma=journal_mode(WAL)&_pragma=synchronous(NORMAL)&_pragma=foreign_keys(ON)"
	if strings.Contains(dbPath, "?") {
		return dbPath + "&" + pragmas
	}
	return dbPath + "?" + pragmas
}

// OpenStore opens or creates the SQLite database at dbPath and applies the schema.
func OpenStore(ctx context.Context, dbPath string) (*Store, error) {
	if dbPath != ":memory:" && !strings.HasPrefix(dbPath, "file:") {
		dir := filepath.Dir(dbPath)
		if dir != "." && dir != "" {
			if err := os.MkdirAll(dir, 0o750); err != nil {
				return nil, fmt.Errorf("create db directory: %w", err)
			}
		}
	}

	db, err := sql.Open("sqlite", buildSQLiteDSN(dbPath))
	if err != nil {
		return nil, fmt.Errorf("open sqlite: %w", err)
	}
	// SQLite allows one concurrent writer; capping at 1 avoids SQLITE_BUSY storms.
	db.SetMaxOpenConns(1)
	db.SetMaxIdleConns(1)

	if err := initSchema(ctx, db); err != nil {
		_ = db.Close()
		return nil, err
	}

	workers := runtime.GOMAXPROCS(0)
	if workers < 2 {
		workers = 2
	} else if workers > argonMaxWorker {
		workers = argonMaxWorker
	}

	return &Store{
		db:             db,
		hashSem:        make(chan struct{}, workers),
		maxDocsPerUser: defaultMaxDocumentsPerUser,
	}, nil
}

func initSchema(ctx context.Context, db *sql.DB) error {
	if _, err := db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS users (
			username TEXT PRIMARY KEY,
			key_hash TEXT NOT NULL,
			created_at INTEGER NOT NULL
		);
		CREATE TABLE IF NOT EXISTS progress (
			username TEXT NOT NULL,
			document TEXT NOT NULL,
			progress TEXT NOT NULL,
			percentage REAL NOT NULL,
			device TEXT NOT NULL,
			device_id TEXT,
			timestamp INTEGER NOT NULL,
			PRIMARY KEY (username, document),
			FOREIGN KEY (username) REFERENCES users(username) ON DELETE CASCADE
		);
	`); err != nil {
		return fmt.Errorf("initialize sqlite schema: %w", err)
	}
	return nil
}

// Close closes the underlying SQLite handle cleanly so WAL checkpoints run on shutdown.
func (s *Store) Close() error {
	return s.db.Close()
}

func (s *Store) acquireHashSlot(ctx context.Context) error {
	select {
	case s.hashSem <- struct{}{}:
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}

func (s *Store) releaseHashSlot() {
	<-s.hashSem
}

func (s *Store) hashKey(ctx context.Context, rawKey string) (string, error) {
	salt := make([]byte, argonSaltLen)
	if _, err := rand.Read(salt); err != nil {
		return "", fmt.Errorf("generate salt: %w", err)
	}
	if err := s.acquireHashSlot(ctx); err != nil {
		return "", err
	}
	defer s.releaseHashSlot()
	derived := argon2.IDKey([]byte(rawKey), salt, argonTime, argonMemoryKiB, argonThreads, argonKeyLen)

	return fmt.Sprintf(
		"$argon2id$v=%d$m=%d,t=%d,p=%d$%s$%s",
		argon2.Version,
		argonMemoryKiB,
		argonTime,
		argonThreads,
		base64.RawStdEncoding.EncodeToString(salt),
		base64.RawStdEncoding.EncodeToString(derived),
	), nil
}

func (s *Store) verifyKey(ctx context.Context, rawKey, encoded string) (bool, error) {
	parts := strings.Split(encoded, "$")
	if len(parts) != 6 || parts[0] != "" || parts[1] != "argon2id" {
		return false, errors.New("unsupported key hash format")
	}
	var version int
	if _, err := fmt.Sscanf(parts[2], "v=%d", &version); err != nil || version != argon2.Version {
		return false, errors.New("unsupported argon2 version")
	}
	mem, t, threads, err := parseArgonParams(parts[3])
	if err != nil {
		return false, err
	}
	salt, err := base64.RawStdEncoding.DecodeString(parts[4])
	if err != nil {
		return false, fmt.Errorf("decode salt: %w", err)
	}
	expected, err := base64.RawStdEncoding.DecodeString(parts[5])
	if err != nil || len(expected) == 0 {
		return false, errors.New("invalid key hash digest")
	}

	if err := s.acquireHashSlot(ctx); err != nil {
		return false, err
	}
	defer s.releaseHashSlot()
	derived := argon2.IDKey([]byte(rawKey), salt, t, mem, threads, uint32(len(expected)))

	return subtle.ConstantTimeCompare(derived, expected) == 1, nil
}

func parseArgonParams(s string) (uint32, uint32, uint8, error) {
	var mem uint32
	var t uint32
	var p uint8
	for _, kv := range strings.Split(s, ",") {
		k, v, ok := strings.Cut(kv, "=")
		if !ok {
			return 0, 0, 0, errors.New("malformed argon2 params")
		}
		n, err := strconv.ParseUint(v, 10, 32)
		if err != nil || n == 0 {
			return 0, 0, 0, errors.New("invalid argon2 param value")
		}
		switch k {
		case "m":
			mem = uint32(n)
		case "t":
			t = uint32(n)
		case "p":
			if n > 255 {
				return 0, 0, 0, errors.New("argon2 threads out of range")
			}
			p = uint8(n)
		default:
			return 0, 0, 0, errors.New("unknown argon2 param")
		}
	}
	if mem == 0 || t == 0 || p == 0 || mem < 8*uint32(p) {
		return 0, 0, 0, errors.New("invalid or insufficient argon2 params")
	}
	return mem, t, p, nil
}

// CreateUser registers a new user, returning ErrUserExists on duplicate usernames.
func (s *Store) CreateUser(ctx context.Context, username, rawKey string) error {
	hash, err := s.hashKey(ctx, rawKey)
	if err != nil {
		return err
	}
	res, err := s.db.ExecContext(
		ctx,
		`INSERT INTO users (username, key_hash, created_at) VALUES (?, ?, ?) ON CONFLICT (username) DO NOTHING`,
		username,
		hash,
		time.Now().Unix(),
	)
	if err != nil {
		return fmt.Errorf("insert user: %w", err)
	}
	n, err := res.RowsAffected()
	if err != nil {
		return fmt.Errorf("check created rows: %w", err)
	}
	if n == 0 {
		return ErrUserExists
	}
	return nil
}

// Authenticate verifies username and rawKey and returns the stored hash for CAS writes.
func (s *Store) Authenticate(ctx context.Context, username, rawKey string) (string, error) {
	var storedHash string
	// Scan completes immediately, releasing the single SQLite connection before Argon2id runs.
	err := s.db.QueryRowContext(
		ctx,
		`SELECT key_hash FROM users WHERE username = ?`,
		username,
	).Scan(&storedHash)
	if errors.Is(err, sql.ErrNoRows) {
		return "", ErrUnauthorized
	}
	if err != nil {
		return "", fmt.Errorf("lookup user: %w", err)
	}

	ok, err := s.verifyKey(ctx, rawKey, storedHash)
	if err != nil {
		return "", err
	}
	if !ok {
		return "", ErrUnauthorized
	}
	return storedHash, nil
}

// UpdatePassword rotates a user's stored key hash using CAS against expectedHash.
func (s *Store) UpdatePassword(ctx context.Context, username, expectedHash, newRawKey string) error {
	newHash, err := s.hashKey(ctx, newRawKey)
	if err != nil {
		return err
	}
	res, err := s.db.ExecContext(
		ctx,
		`UPDATE users SET key_hash = ? WHERE username = ? AND key_hash = ?`,
		newHash,
		username,
		expectedHash,
	)
	if err != nil {
		return fmt.Errorf("update password: %w", err)
	}
	n, err := res.RowsAffected()
	if err != nil {
		return fmt.Errorf("check updated rows: %w", err)
	}
	if n == 0 {
		return ErrUnauthorized
	}
	return nil
}

// DeleteUser authenticates and deletes the account and its cascaded progress rows.
func (s *Store) DeleteUser(ctx context.Context, username, rawKey string) error {
	var storedHash string
	err := s.db.QueryRowContext(
		ctx,
		`SELECT key_hash FROM users WHERE username = ?`,
		username,
	).Scan(&storedHash)
	if errors.Is(err, sql.ErrNoRows) {
		return ErrAccountNotFound
	}
	if err != nil {
		return fmt.Errorf("lookup user for delete: %w", err)
	}

	ok, err := s.verifyKey(ctx, rawKey, storedHash)
	if err != nil {
		return err
	}
	if !ok {
		return ErrUnauthorized
	}

	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("begin delete tx: %w", err)
	}
	defer func() { _ = tx.Rollback() }()

	res, err := tx.ExecContext(
		ctx,
		`DELETE FROM users WHERE username = ? AND key_hash = ?`,
		username,
		storedHash,
	)
	if err != nil {
		return fmt.Errorf("delete user: %w", err)
	}
	n, err := res.RowsAffected()
	if err != nil {
		return fmt.Errorf("check deleted rows: %w", err)
	}
	if n == 0 {
		var dummy int
		err := tx.QueryRowContext(ctx, `SELECT 1 FROM users WHERE username = ?`, username).Scan(&dummy)
		if errors.Is(err, sql.ErrNoRows) {
			return ErrAccountNotFound
		}
		if err != nil {
			return fmt.Errorf("recheck deleted user: %w", err)
		}
		return ErrUnauthorized
	}

	if err := tx.Commit(); err != nil {
		return fmt.Errorf("commit delete tx: %w", err)
	}
	return nil
}

// UpsertProgress writes a document position atomically only if the user's key_hash matches.
func (s *Store) UpsertProgress(ctx context.Context, username, expectedHash string, rec ProgressRecord) (int64, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return 0, fmt.Errorf("begin progress tx: %w", err)
	}
	defer func() { _ = tx.Rollback() }()

	var currentHash string
	err = tx.QueryRowContext(ctx, `SELECT key_hash FROM users WHERE username = ?`, username).Scan(&currentHash)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && currentHash != expectedHash) {
		return 0, ErrUnauthorized
	}
	if err != nil {
		return 0, fmt.Errorf("verify user in progress tx: %w", err)
	}

	ts := time.Now().Unix()
	var devID sql.NullString
	if rec.DeviceID != nil {
		devID = sql.NullString{String: *rec.DeviceID, Valid: true}
	}

	res, err := tx.ExecContext(
		ctx,
		`UPDATE progress
		 SET progress = ?,
		     percentage = ?,
		     device = ?,
		     device_id = COALESCE(?, device_id),
		     timestamp = ?
		 WHERE username = ? AND document = ?`,
		rec.Progress,
		rec.Percentage,
		rec.Device,
		devID,
		ts,
		username,
		rec.Document,
	)
	if err != nil {
		return 0, fmt.Errorf("update progress: %w", err)
	}
	n, err := res.RowsAffected()
	if err != nil {
		return 0, fmt.Errorf("check updated progress rows: %w", err)
	}
	if n == 0 {
		var count int
		if err := tx.QueryRowContext(ctx, `SELECT COUNT(*) FROM progress WHERE username = ?`, username).Scan(&count); err != nil {
			return 0, fmt.Errorf("count user documents: %w", err)
		}
		if count >= s.maxDocsPerUser {
			return 0, ErrDocumentLimitReached
		}
		if _, err := tx.ExecContext(
			ctx,
			`INSERT INTO progress (username, document, progress, percentage, device, device_id, timestamp)
			 VALUES (?, ?, ?, ?, ?, ?, ?)`,
			username,
			rec.Document,
			rec.Progress,
			rec.Percentage,
			rec.Device,
			devID,
			ts,
		); err != nil {
			return 0, fmt.Errorf("insert progress: %w", err)
		}
	}

	if err := tx.Commit(); err != nil {
		return 0, fmt.Errorf("commit progress tx: %w", err)
	}
	return ts, nil
}

// GetProgress returns the stored record for (username, document), or nil when unseen.
func (s *Store) GetProgress(ctx context.Context, username, document string) (*ProgressRecord, error) {
	var rec ProgressRecord
	var devID sql.NullString
	err := s.db.QueryRowContext(
		ctx,
		`SELECT document, progress, percentage, device, device_id, timestamp
		 FROM progress
		 WHERE username = ? AND document = ?`,
		username,
		document,
	).Scan(&rec.Document, &rec.Progress, &rec.Percentage, &rec.Device, &devID, &rec.Timestamp)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("query progress: %w", err)
	}
	if devID.Valid {
		val := devID.String
		rec.DeviceID = &val
	}
	return &rec, nil
}
