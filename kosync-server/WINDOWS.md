# Windows Home Server Setup Guide

This guide walks through running `kosync-server.exe` on a Windows 10/11 PC behind a home router, Dynamic DNS (DDNS), and automatic Let's Encrypt HTTPS.

> Because `-tls-domain` defaults `-addr` to `:8443` and `-allow-registration` to `true`, you only need `-tls-domain <your-ddns-domain>` on initial startup, then optionally add `-allow-registration=false` once your accounts are created.

## 1. Directory Layout

Create a dedicated folder such as `C:\kosync\` and place `kosync-server.exe` inside it:

```text
C:\kosync\
├── kosync-server.exe   # Built server binary
├── kosync.db           # Auto-created SQLite database on first start (with -wal/-shm files)
└── certs\              # Auto-created Let's Encrypt key and certificate cache
```

Always keep `kosync-server.exe` launching with working directory `C:\kosync\` (or pass `-db` and `-cert-dir` explicitly) so `kosync.db` and `certs\` stay in the expected location.

## 2. How Automatic Let's Encrypt TLS Works

Let's Encrypt (`autocert` via `TLS-ALPN-01`) requires **no account signup, no manual CSR, and no manually created private key**:

- On the first incoming HTTPS connection to `-tls-domain <your-ddns-domain>`, `kosync-server.exe` automatically generates an ACME account private key and a TLS server keypair, completes the `TLS-ALPN-01` challenge over external TCP `443`, and caches both inside `C:\kosync\certs\`.
- Certificates are renewed automatically in the background before expiration.
- **Keep `certs\` across restarts and binary updates.** If you delete or lose `certs\`, `kosync-server.exe` automatically regenerates keys and fetches a fresh certificate on the next HTTPS request, subject to Let's Encrypt's rate limit of `5` duplicate certificates per `7`-day rolling window. User accounts and reading progress live in `kosync.db`, so losing `certs\` never loses sync data.

## 3. Router & DDNS Setup

### DuckDNS (`<yourname>.duckdns.org`)

If you use [DuckDNS](https://www.duckdns.org/), `<yourname>` below is the subdomain prefix without `.duckdns.org`. If your router already has built-in DuckDNS support, configure it there and skip the Windows update task below.

1. Test the update URL once in PowerShell (should print `OK`):

   ```powershell
   curl.exe --ipv4 "https://www.duckdns.org/update?domains=<yourname>&token=<your-token>&ip="
   ```

2. Create a recurring Windows Task Scheduler job (**Administrator PowerShell**) to refresh your IPv4 address at startup and every 5 minutes:

   ```powershell
   $action = New-ScheduledTaskAction `
     -Execute "curl.exe" `
     -Argument '--ipv4 -sS "https://www.duckdns.org/update?domains=<yourname>&token=<your-token>&ip="'

   $triggers = @(
     (New-ScheduledTaskTrigger -AtStartup),
     (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5))
   )

   $settings = New-ScheduledTaskSettingsSet `
     -AllowStartIfOnBatteries `
     -DontStopIfGoingOnBatteries `
     -StartWhenAvailable

   $principal = New-ScheduledTaskPrincipal `
     -UserId "NT AUTHORITY\SYSTEM" `
     -LogonType ServiceAccount `
     -RunLevel Highest

   Register-ScheduledTask `
     -TaskName "DuckDNSUpdater" `
     -Action $action `
     -Trigger $triggers `
     -Settings $settings `
     -Principal $principal `
     -Force

   Start-ScheduledTask -TaskName "DuckDNSUpdater"
   ```

3. Verify DNS propagation:

   ```powershell
   nslookup <yourname>.duckdns.org 1.1.1.1
   ```

### Option A: Standard ISP (External TCP `443` Open)

1. Point your DDNS hostname (e.g. `myhost.ddns.example`) to your home public IPv4 address.
2. Assign your Windows PC a **static LAN IP** (via DHCP reservation in your router settings).
3. Add a **Port Forwarding** rule on your router:
   - **External port:** TCP `443`
   - **Internal target:** your Windows PC's LAN IP, TCP `8443`
4. **CGNAT pre-check:** Compare your router's WAN IPv4 address with what a public IP checker reports. If they differ (for example, your router WAN IP is in `100.64.0.0/10`), your ISP uses Carrier-Grade NAT (CGNAT) and unsolicited inbound TCP `443` traffic will not reach your router until you request a public IPv4 from your ISP or use an external relay/tunnel.
5. **NAT loopback (home Wi-Fi):** If your phone or e-reader reaches `https://<your-ddns-domain>/healthcheck` over cellular data/hotspot but times out on home Wi-Fi, enable **NAT Loopback / Hairpinning** on your router or add a local DNS entry in your router/Pi-hole mapping `<your-ddns-domain>` to the Windows PC's LAN IP.

### Option B: ISP Blocks Inbound Port `443` (`lego` `DNS-01`)

If your ISP blocks inbound port `443`, `TLS-ALPN-01` cannot reach your PC directly. Obtain a certificate with a `DNS-01` ACME client such as [`lego`](https://go-acme.github.io/lego/) (which proves domain ownership via a DNS TXT record instead of port `443`), forward external TCP `8443` -> Windows LAN IP TCP `8443`, and run:

```powershell
C:\kosync\kosync-server.exe -tls-cert C:\kosync\certs\fullchain.pem -tls-key C:\kosync\certs\privkey.pem -addr :8443
```

`kosync-server.exe` watches both PEM files and automatically hot-reloads renewed certificates. Set KOReader's **Custom sync server** to `https://<your-ddns-domain>:8443`.

## 4. Windows Defender Firewall

Allow inbound TCP `8443` from an **Administrator PowerShell** window:

```powershell
New-NetFirewallRule `
  -DisplayName "KOSync Server TLS" `
  -Direction Inbound `
  -Protocol TCP `
  -LocalPort 8443 `
  -Action Allow `
  -Profile Private,Public
```

Inspect or remove the rule later if needed:

```powershell
Get-NetFirewallRule -DisplayName "KOSync Server TLS"
Remove-NetFirewallRule -DisplayName "KOSync Server TLS"
```

> Including `Public` in `-Profile` avoids surprise blocks if Windows classifies your home Ethernet/Wi-Fi network as a Public network.

## 5. Run at Startup with Windows Task Scheduler

### PowerShell Setup (Recommended, Run as Administrator)

Replace `<your-ddns-domain>` with your DDNS hostname:

```powershell
$action = New-ScheduledTaskAction `
  -Execute "C:\kosync\kosync-server.exe" `
  -Argument "-tls-domain <your-ddns-domain>" `
  -WorkingDirectory "C:\kosync"

$trigger = New-ScheduledTaskTrigger -AtStartup

$settings = New-ScheduledTaskSettingsSet `
  -AllowStartIfOnBatteries `
  -DontStopIfGoingOnBatteries `
  -StartWhenAvailable `
  -ExecutionTimeLimit ([TimeSpan]::Zero) `
  -RestartCount 3 `
  -RestartInterval (New-TimeSpan -Minutes 1)

$principal = New-ScheduledTaskPrincipal `
  -UserId "NT AUTHORITY\SYSTEM" `
  -LogonType ServiceAccount `
  -RunLevel Highest

Register-ScheduledTask `
  -TaskName "KOSyncServer" `
  -Action $action `
  -Trigger $trigger `
  -Settings $settings `
  -Principal $principal `
  -Force

Start-ScheduledTask -TaskName "KOSyncServer"
```

### Equivalent Task Scheduler GUI Steps

If you prefer setting it up in `taskschd.msc` (**Create Task...**):

1. **General:** Name `KOSyncServer`, select **Run whether user is logged on or not** (for example `SYSTEM` or your account), and check **Run with highest privileges**.
2. **Triggers:** **New... -> At startup**.
3. **Actions:** **New... -> Start a program**
   - **Program/script:** `C:\kosync\kosync-server.exe`
   - **Add arguments:** `-tls-domain <your-ddns-domain>`
   - **Start in:** `C:\kosync`
4. **Conditions:** Uncheck **Start the task only if the computer is on AC power** (if on a laptop).
5. **Settings:** Check **Allow task to be run on demand**, **Run task as soon as possible after a scheduled start is missed**, **If the task fails, restart every `1 minute`** (`3` times), and **uncheck** **Stop the task if it runs longer than `3 days`**.

### Prevent Windows Sleep / Hibernation

Ensure the PC stays awake while plugged in so sync requests are always answered (Administrator PowerShell):

```powershell
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
```

## 6. Verification & Maintenance

1. **Test healthcheck from outside your home network** (for example on cellular Wi-Fi hotspot or a phone off Wi-Fi; the very first TLS handshake triggers Let's Encrypt issuance and can take `5–15` seconds):

   ```powershell
   curl.exe https://<your-ddns-domain>/healthcheck
   ```

   Expected response:

   ```json
   {"state":"OK"}
   ```

2. **Configure KOReader:** Open **Progress sync -> Custom sync server**, enter `https://<your-ddns-domain>` (no trailing slash, or append `:8443` under Option B), then open **Register / Login** to create your account(s).
3. **Optional — close public registration once accounts exist:** Edit the `KOSyncServer` scheduled task argument to:

   ```text
   -tls-domain <your-ddns-domain> -allow-registration=false
   ```

   Then restart the task (`Stop-ScheduledTask KOSyncServer; Start-ScheduledTask KOSyncServer`).
4. **Back up SQLite database safely:**

   ```powershell
   # Online backup using SQLite CLI (safe while kosync-server.exe is running)
   sqlite3 C:\kosync\kosync.db ".backup C:\kosync\kosync-backup.db"
   ```

   Or stop the service briefly, copy `kosync.db` (plus any `.db-wal` / `.db-shm` files if present), and start the task again:

   ```powershell
   Stop-ScheduledTask -TaskName "KOSyncServer"
   Copy-Item C:\kosync\kosync.db* D:\backups\
   Start-ScheduledTask -TaskName "KOSyncServer"
   ```
