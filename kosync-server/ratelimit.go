package main

import (
	"net"
	"sync"
	"time"
)

const (
	rateLimitMaxEntries = 4096
	rateLimitStaleAfter = 15 * time.Minute
)

type ipBucket struct {
	tokens   float64
	lastTick time.Time
	lastSeen time.Time
}

// failureLimiter applies a token-bucket limit strictly to failed auth/registration attempts.
type failureLimiter struct {
	mu      sync.Mutex
	burst   float64
	ratePer time.Duration
	nowFn   func() time.Time
	buckets map[string]*ipBucket
}

func newFailureLimiter(burst int, refillEvery time.Duration) *failureLimiter {
	return &failureLimiter{
		burst:   float64(burst),
		ratePer: refillEvery,
		nowFn:   time.Now,
		buckets: make(map[string]*ipBucket),
	}
}

func extractClientIP(remoteAddr string) string {
	host, _, err := net.SplitHostPort(remoteAddr)
	if err == nil && host != "" {
		return host
	}
	return remoteAddr
}

func (l *failureLimiter) isLimited(remoteAddr string) bool {
	ip := extractClientIP(remoteAddr)
	now := l.nowFn()

	l.mu.Lock()
	defer l.mu.Unlock()

	b, ok := l.buckets[ip]
	if !ok {
		return false
	}
	l.refillLocked(b, now)
	return b.tokens < 1.0
}

func (l *failureLimiter) recordFailure(remoteAddr string) {
	ip := extractClientIP(remoteAddr)
	now := l.nowFn()

	l.mu.Lock()
	defer l.mu.Unlock()

	b, ok := l.buckets[ip]
	if !ok {
		if len(l.buckets) >= rateLimitMaxEntries {
			l.pruneLocked(now)
		}
		b = &ipBucket{
			tokens:   l.burst,
			lastTick: now,
			lastSeen: now,
		}
		l.buckets[ip] = b
	} else {
		l.refillLocked(b, now)
	}
	if b.tokens >= 1.0 {
		b.tokens -= 1.0
	} else {
		b.tokens = 0
	}
	b.lastSeen = now
}

func (l *failureLimiter) recordSuccess(remoteAddr string) {
	ip := extractClientIP(remoteAddr)
	l.mu.Lock()
	delete(l.buckets, ip)
	l.mu.Unlock()
}

func (l *failureLimiter) refillLocked(b *ipBucket, now time.Time) {
	if now.After(b.lastTick) && l.ratePer > 0 {
		elapsed := now.Sub(b.lastTick)
		add := float64(elapsed) / float64(l.ratePer)
		b.tokens += add
		if b.tokens > l.burst {
			b.tokens = l.burst
		}
		b.lastTick = now
	}
}

func (l *failureLimiter) pruneLocked(now time.Time) {
	for k, b := range l.buckets {
		if now.Sub(b.lastSeen) >= rateLimitStaleAfter {
			delete(l.buckets, k)
		}
	}
	// If the map is still full under active churn, evict oldest entries to cap memory.
	for len(l.buckets) >= rateLimitMaxEntries {
		var oldestKey string
		var oldestTime time.Time
		first := true
		for k, b := range l.buckets {
			if first || b.lastSeen.Before(oldestTime) {
				oldestKey = k
				oldestTime = b.lastSeen
				first = false
			}
		}
		if oldestKey == "" {
			break
		}
		delete(l.buckets, oldestKey)
	}
}
