package main

import (
	"math"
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

func extractClientIP(remoteAddr string) string {
	host, _, err := net.SplitHostPort(remoteAddr)
	if err == nil && host != "" {
		return host
	}
	return remoteAddr
}

func retryAfterSeconds(d time.Duration) int {
	if d <= time.Second {
		return 1
	}
	return int((d + time.Second - 1) / time.Second)
}

func pruneBoundedMap[V any](m map[string]V, maxEntries int, isStale func(V) bool, stamp func(V) time.Time) {
	for k, v := range m {
		if isStale(v) {
			delete(m, k)
		}
	}
	// If the map is still full under active churn, evict oldest entries to cap memory.
	for len(m) >= maxEntries {
		var oldestKey string
		var oldestStamp time.Time
		first := true
		for k, v := range m {
			t := stamp(v)
			if first || t.Before(oldestStamp) {
				oldestKey = k
				oldestStamp = t
				first = false
			}
		}
		if first {
			break
		}
		delete(m, oldestKey)
	}
}

// ipLimiter enforces a bounded per-IP token bucket.
type ipLimiter struct {
	mu      sync.Mutex
	burst   float64
	ratePer time.Duration
	now     func() time.Time
	buckets map[string]*ipBucket
}

func newIPLimiter(burst int, refillEvery time.Duration, now func() time.Time) *ipLimiter {
	return &ipLimiter{
		burst:   float64(burst),
		ratePer: refillEvery,
		now:     now,
		buckets: make(map[string]*ipBucket),
	}
}

func (l *ipLimiter) allow(remoteAddr string) (bool, int) {
	ip := extractClientIP(remoteAddr)
	now := l.now()

	l.mu.Lock()
	defer l.mu.Unlock()

	b, ok := l.buckets[ip]
	if !ok {
		if len(l.buckets) >= rateLimitMaxEntries {
			pruneBoundedMap(
				l.buckets,
				rateLimitMaxEntries,
				func(entry *ipBucket) bool {
					return now.Sub(entry.lastSeen) >= rateLimitStaleAfter
				},
				func(entry *ipBucket) time.Time {
					return entry.lastSeen
				},
			)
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

	b.lastSeen = now
	if b.tokens >= 1.0 {
		b.tokens -= 1.0
		return true, 0
	}

	wait := time.Duration(math.Ceil((1.0 - b.tokens) * float64(l.ratePer)))
	return false, retryAfterSeconds(wait)
}

func (l *ipLimiter) refillLocked(b *ipBucket, now time.Time) {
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

// authCooldown blocks an IP for a fixed duration after an authentication failure.
type authCooldown struct {
	mu      sync.Mutex
	window  time.Duration
	now     func() time.Time
	blocked map[string]time.Time
}

func newAuthCooldown(window time.Duration, now func() time.Time) *authCooldown {
	return &authCooldown{
		window:  window,
		now:     now,
		blocked: make(map[string]time.Time),
	}
}

func (c *authCooldown) isBlocked(remoteAddr string) (bool, int) {
	ip := extractClientIP(remoteAddr)
	now := c.now()

	c.mu.Lock()
	defer c.mu.Unlock()

	until, ok := c.blocked[ip]
	if !ok {
		return false, 0
	}
	if !now.Before(until) {
		delete(c.blocked, ip)
		return false, 0
	}
	return true, retryAfterSeconds(until.Sub(now))
}

func (c *authCooldown) recordFailure(remoteAddr string) {
	ip := extractClientIP(remoteAddr)
	now := c.now()

	c.mu.Lock()
	defer c.mu.Unlock()

	if _, exists := c.blocked[ip]; !exists && len(c.blocked) >= rateLimitMaxEntries {
		pruneBoundedMap(
			c.blocked,
			rateLimitMaxEntries,
			func(until time.Time) bool {
				return !now.Before(until)
			},
			func(until time.Time) time.Time {
				return until
			},
		)
	}
	c.blocked[ip] = now.Add(c.window)
}

func (c *authCooldown) recordSuccess(remoteAddr string) {
	ip := extractClientIP(remoteAddr)
	c.mu.Lock()
	delete(c.blocked, ip)
	c.mu.Unlock()
}
