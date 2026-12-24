# Standalone KOSync Server

Lightweight Go + SQLite implementation of the KOReader progress synchronization API (`api.json`), designed to run as a single binary on a home Windows or Linux machine behind DDNS with Let's Encrypt TLS.

## Features

- Zero runtime dependencies (`CGO_ENABLED=0` static binary using pure-Go `modernc.org/sqlite` in WAL mode).
- Implements the core KOSync v1 routes (`GET /healthcheck`, `POST /users/create`, `GET /users/auth`, `PUT /syncs/progress`, `GET /syncs/progress/:document`) plus `PUT /users/password` and `DELETE /users/me`.
- Stores per-user randomized Argon2id hashes of KOReader's `x-auth-key` (`md5(password)`), enforces tiered per-IP rate limits across every route with a `30s` failed-auth cooldown (`429 Too Many Requests` + `Retry-After`), and enables public registration by default (`-allow-registration=true`; pass `-allow-registration=false` to close sign-ups after creating accounts).
- Built-in Let's Encrypt ACME (`-tls-domain` using TLS-ALPN-01, or optional `-acme-http-addr`) as well as hot-reloaded external PEM certificates (`-tls-cert` + `-tls-key`) for DNS-01 workflows.

## Building

From `kosync-server/`:

```sh
# Linux x64
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o kosync-server .

# Windows x64 (cross-compiled from Linux or built in Git Bash)
CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o kosync-server.exe .

# Native Windows PowerShell build
$env:CGO_ENABLED="0"; go build -trimpath -ldflags="-s -w" -o kosync-server.exe .

# Linux arm64 (e.g. Raspberry Pi / SBC)
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -trimpath -ldflags="-s -w" -o kosync-server .
```

## Running with Let's Encrypt & DDNS

### Option A: Built-in Let's Encrypt (`TLS-ALPN-01`, no port 80 needed)

Let's Encrypt validates `-tls-domain` over external TCP port `443`. Forward external `443` on your router to port `8443` on the host (the default when `-tls-domain` is set, avoiding root/Admin port binding conflicts; override with `-addr :443` if exposing directly):

1. First run only, start the server and create your account(s) from KOReader (registration defaults to `-allow-registration=true`):

   ```sh
   ./kosync-server -tls-domain myhost.ddns.example -cert-dir ./certs
   ```

2. On KOReader (`Progress sync -> Custom sync server`), enter `https://myhost.ddns.example` (no trailing slash, or append `:8443` if exposing a non-443 external port), then open **Register / Login** to create your account.
3. Optional: once your accounts exist, restart with `-allow-registration=false` (or `KOSYNC_ALLOW_REGISTRATION=false`) so public sign-ups stay closed:

   ```sh
   ./kosync-server -tls-domain myhost.ddns.example -cert-dir ./certs -allow-registration=false
   ```

### Option B: ISP Blocks Port 443 (`DNS-01` external cert + custom port)

If your residential ISP blocks incoming ports `80` and `443` (or you already run `certbot`, `lego`, or `win-acme` via DNS-01), pass the generated PEM files instead. Updated certificates are hot-reloaded automatically on renewal:

```sh
./kosync-server -tls-cert /path/to/fullchain.pem -tls-key /path/to/privkey.pem -addr :8443
```

Set KOReader's **Custom sync server** to `https://myhost.ddns.example:8443`.

### Home Network Notes (Windows & Linux)

- **Windows Firewall & startup:** Allow inbound TCP on the listen port (`8443` or `443`) in Windows Defender Firewall, and run `kosync-server.exe` from Windows Task Scheduler (At startup, working directory set cleanly so `kosync.db` and `certs/` stay together).
- **Linux `systemd`:** Run under a dedicated unprivileged user with `WorkingDirectory=/var/lib/kosync-server` and `ExecStart=/usr/local/bin/kosync-server -tls-domain ... -addr :8443`.
- **Home Wi-Fi (NAT hairpinning):** If devices on your home Wi-Fi fail to connect to `https://myhost.ddns.example` while cellular/external Wi-Fi succeeds, enable NAT loopback/reflection on your router or map `myhost.ddns.example` to your server's LAN IP in local DNS.
- **No redirects or trailing slashes:** KOReader's HTTP client disables redirect following (`301`/`302`/`308`). Always enter the final `https://` scheme and exact port/domain in **Custom sync server** without trailing slashes.

## Rate Limiting

All routes enforce bounded per-IP limits (up to `4096` tracked IPs, pruned after `15m`) and respond with `429 Too Many Requests` and a `Retry-After` header when exceeded:

- **Global (all routes):** burst `30`, refill `1` token per `1s`.
- **Registration (`POST /users/create`, when enabled):** burst `3`, refill `1` token per `30m`.
- **Account mutations (`PUT /users/password`, `DELETE /users/me`):** burst `5`, refill `1` token per `10m`.
- **Auth and progress sync (`GET /users/auth`, `PUT /syncs/progress`, `GET /syncs/progress/:document`):** burst `15`, refill `1` token per `3s`.
- **Failed-auth cooldown:** any authentication failure (`401`, or `404` on `DELETE /users/me`) blocks that IP on auth, sync, password, and delete routes for `30s` before Argon2id verification or SQLite queries run.
- **Per-user storage quota:** each account may track up to `100,000` distinct documents (`403 Forbidden` with code `2008` when creating new documents beyond the limit; updates to existing documents remain allowed).

## Flags & Environment Variables

| Flag | Env Var | Default | Description |
| --- | --- | --- | --- |
| `-addr` | `KOSYNC_ADDR` | `127.0.0.1:7200` (HTTP), `:8443` (`-tls-domain`), `:7200` (`-tls-cert`) | TCP listen address |
| `-db` | `KOSYNC_DB` | `kosync.db` | SQLite database path |
| `-allow-registration` | `KOSYNC_ALLOW_REGISTRATION` | `true` | Allow `POST /users/create` |
| `-tls-domain` | `KOSYNC_TLS_DOMAIN` | `""` | Domain for built-in Let's Encrypt `autocert` |
| `-cert-dir` | `KOSYNC_CERT_DIR` | `certs` | Directory caching Let's Encrypt certs |
| `-tls-email` | `KOSYNC_TLS_EMAIL` | `""` | Optional ACME account email |
| `-acme-http-addr` | `KOSYNC_ACME_HTTP_ADDR` | `""` | Optional HTTP-01 listener (e.g. `:80`, requires `-tls-domain`) |
| `-tls-cert` | `KOSYNC_TLS_CERT` | `""` | PEM certificate chain path (requires `-tls-key`) |
| `-tls-key` | `KOSYNC_TLS_KEY` | `""` | PEM private key path (requires `-tls-cert`) |
