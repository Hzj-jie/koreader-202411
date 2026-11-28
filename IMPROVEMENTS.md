# Technical Improvements & Project Breakdown

This document catalogs the focused engineering projects merged into `master` on top of stock **KOReader 2024.11 "Slang"**, explaining what broke or felt rough upstream and how each project addressed it. For a concise user-facing overview and installation steps, see [README.md](README.md).

---

## 🖼️ 1. Rendering, E-Ink Optimization & Legacy Kindle C Blitter

Stock KOReader triggered redundant screen refreshes on E-Ink panels, defaulted to full refreshes every 6 pages with flashing UI on all devices, and fell back to pure-Lua pixel loops on legacy `einkfb` Kindles.

*   **Refresh Pipeline Overhaul**: Redesigned `UIManager` rendering and refresh scheduling to coalesce updates, cut redundant screen refreshes, and eliminate unnecessary display flicker on E-Ink panels ([PR #428](https://github.com/Hzj-jie/koreader-202411/pull/428)).
*   **Per-Device E-Ink Defaults**: Compared to stock KOReader (full refresh every 6 pages, flashing UI everywhere), disables periodic full refreshes by default on Kindle (24 pages elsewhere) and enables non-flashing UI by default on non-Kobo devices while keeping stock's flashing UI on Kobo ([Commit cc855e25](https://github.com/Hzj-jie/koreader-202411/commit/cc855e25) / [Fix #398](https://github.com/Hzj-jie/koreader-202411/issues/398)).
*   **Native C Blitter for Legacy Kindles & FFI Hot-Path Cleanup**: To address severe rendering slowdowns on legacy Kindles ([Issue #547](https://github.com/Hzj-jie/koreader-202411/issues/547)), enabled the native C blitter on both 4bpp and 8bpp legacy `einkfb` Kindle framebuffers via an 8bpp shadow buffer and native 4bpp blit conversion ([PR #549](https://github.com/Hzj-jie/koreader-202411/pull/549)), and eliminated per-call FFI blitter lookups and cast allocations on the blit hot path ([PR #552](https://github.com/Hzj-jie/koreader-202411/pull/552)).

---

## 🖱️ 2. UI Lifecycle, Event Routing & Input Hardening

In stock 2024.11, complex input stacks could leak touches through popups, leave child dialogs or virtual keyboards stuck on screen after closing a parent view, and interrupt with a restart prompt on the first plugin toggle.

*   **Window-Level Event Routing & Gesture Hardening**: Refactored the window input loop so touch and key events propagate reliably down active layers, hardened multi-finger/malformed touch detection, and configured dialogs, settings pages, and sliders to block background taps from turning pages or highlighting text underneath ([PR #178](https://github.com/Hzj-jie/koreader-202411/pull/178)).
*   **Centralized Widget Lifecycle & Automated Teardown**: Centralized UI widget lifecycle tracking so closing a parent window automatically tears down its child menus, search panels, and overlays instead of leaking widgets or leaving ghost dialogs behind ([Commit f1262f97](https://github.com/Hzj-jie/koreader-202411/commit/f1262f97)).
*   **Core Reader Module Hardening**: Strengthened lifecycle management and error recovery across core reader modules (paging, rolling, annotations, highlighting, cropping, and zooming) ([PR #479](https://github.com/Hzj-jie/koreader-202411/pull/479)).
*   **Deferred Plugin Restart & In-Place Reload**: Defers the restart prompt while toggling multiple plugins until leaving the Plugin Management menu, and reloads the FileManager in place when a full restart is not required ([PR #511](https://github.com/Hzj-jie/koreader-202411/pull/511)).
*   **Smart Highlight & Lookup Menu Positioning**: Anchors highlight action menus and dictionary/lookup dialogs clear of the selected text so the passage remains readable while acting on it ([PR #550](https://github.com/Hzj-jie/koreader-202411/pull/550)).
*   **Keyboard, Tap-Zone & Status Bar Ergonomics**:
    *   Added physical keyboard shortcuts with key-hint overlays in `TouchMenu` and kept system shortcuts responsive while typing in `InputText` ([Commit 50e806cf](https://github.com/Hzj-jie/koreader-202411/commit/50e806cf), [Commit 52d08951](https://github.com/Hzj-jie/koreader-202411/commit/52d08951) / [PR #428](https://github.com/Hzj-jie/koreader-202411/pull/428)).
    *   Enabled Page Up / Page Down tab switching in `ConfigDialog` and `TouchMenu` ([Commit 8c8e6f01](https://github.com/Hzj-jie/koreader-202411/commit/8c8e6f01), [Commit 8395a8b1](https://github.com/Hzj-jie/koreader-202411/commit/8395a8b1)), and tailored the Kindle DX/DXG `Sym` key map so the top letter row inputs digits intuitively ([Commit deaf9ecc](https://github.com/Hzj-jie/koreader-202411/commit/deaf9ecc) / [Fix #370](https://github.com/Hzj-jie/koreader-202411/issues/370)).
    *   Aligned dictionary popups, page browsers, and scrollable text/HTML views with the user's configured page-turn tap zones and removed the dead-zone-prone separate backward ratio setting ([Commit d6e97f25](https://github.com/Hzj-jie/koreader-202411/commit/d6e97f25) / [Fix #139](https://github.com/Hzj-jie/koreader-202411/issues/139), [Commit 38fc7806](https://github.com/Hzj-jie/koreader-202411/commit/38fc7806) / [Fix #233](https://github.com/Hzj-jie/koreader-202411/issues/233), [Issue #120](https://github.com/Hzj-jie/koreader-202411/issues/120)).
    *   Added a top-menu toggle for the alternate status bar and scaled its font size properly by screen DPI ([Commit 6620cd06](https://github.com/Hzj-jie/koreader-202411/commit/6620cd06) / [Fix #352](https://github.com/Hzj-jie/koreader-202411/issues/352), [Commit efbef858](https://github.com/Hzj-jie/koreader-202411/commit/efbef858)).

---

## ⚡ 3. Concurrent Background Task Runner & Subprocess Isolation

Stock plugins ran long network or periodic work either inline on the UI thread or via ad-hoc timers and forks that could contend with reading responsiveness or leave orphaned background workers behind.

*   **Unified Runner & Centralized Activity Tracking**: Moved periodic jobs (`AutoFrontlight`, `AutoTurn`, clock updates, connectivity checks) onto a unified background task runner backed by centralized idle-time tracking, decoupling the background idle threshold from `AutoDim` ([Commit 2a6c63a9](https://github.com/Hzj-jie/koreader-202411/commit/2a6c63a9), [Commit c7fbdc64](https://github.com/Hzj-jie/koreader-202411/commit/c7fbdc64), [Commit d8592e1b](https://github.com/Hzj-jie/koreader-202411/commit/d8592e1b), [Commit 51306f18](https://github.com/Hzj-jie/koreader-202411/commit/51306f18)).
*   **Concurrent Workers & Post-Fork Isolation**: Expanded the background runner for concurrent forked execution with queue capacity bounds, broadcasting a post-fork event that resets LIPC handles with per-process service names and skips document-engine teardown inside child workers ([PR #481](https://github.com/Hzj-jie/koreader-202411/pull/481)).
*   **Automatic Job Deduplication**: Deduplicates queued background jobs and automatic network-retry tasks via closure fingerprinting so repeated idle or network events do not pile up duplicate syncs ([PR #484](https://github.com/Hzj-jie/koreader-202411/pull/484)).
*   **Subprocess Safety & Resource Hygiene**: Lowered forked worker priority to `SCHED_IDLE` / `nice 19` ([Commit c6b5b4ab](https://github.com/Hzj-jie/koreader-202411/commit/c6b5b4ab) / [Fix #502](https://github.com/Hzj-jie/koreader-202411/issues/502)), enforced a 1-hour timeout kill on stalled workers ([Commit cbde93a0](https://github.com/Hzj-jie/koreader-202411/commit/cbde93a0)), ensured child processes are cleaned up on main-process exit or restart ([Commit db028c2f](https://github.com/Hzj-jie/koreader-202411/commit/db028c2f), [Commit d4a1f347](https://github.com/Hzj-jie/koreader-202411/commit/d4a1f347) / [Fix #513](https://github.com/Hzj-jie/koreader-202411/issues/513)), and used `_exit` plus forced termination for stuck children ([Commit 87c0e38f](https://github.com/Hzj-jie/koreader-202411/commit/87c0e38f), [Commit 0122b93e](https://github.com/Hzj-jie/koreader-202411/commit/0122b93e) / [Fix #516](https://github.com/Hzj-jie/koreader-202411/issues/516)).

---

## ☁️ 4. Background & Cloud Synchronization

Cloud and network sync plugins originally ran their network traffic inline, blocking the reading UI while talking to remote servers.

*   **Background Annotation Sync (AnnotationSync)**: Bundled the third-party `AnnotationSync` plugin and reworked it to run both manual and automatic cloud syncs asynchronously via a unified background worker queue, adding three-way merge and emptied-book safeguards, page-indexed merge performance improvements, and non-blocking pending-books UI feedback ([PR #480](https://github.com/Hzj-jie/koreader-202411/pull/480)).
*   **Background Progress Sync (KOSync)**: Decoupled KOSync networking from UI widgets, made the sync client synchronous inside background workers, and removed unreliable suspend/disconnect sync hooks ([PR #487](https://github.com/Hzj-jie/koreader-202411/pull/487), [Commit e5d05d9d](https://github.com/Hzj-jie/koreader-202411/commit/e5d05d9d) / [Fix #506](https://github.com/Hzj-jie/koreader-202411/issues/506)).
*   **Background & Idle Statistics Sync**: Moved reading statistics sync into background workers with optional automatic sync when idle, and initialized the statistics SQLite schema at plugin startup so syncing and calendar/progress views work from the FileManager even before opening a first book ([PR #530](https://github.com/Hzj-jie/koreader-202411/pull/530) / [Fix #510](https://github.com/Hzj-jie/koreader-202411/issues/510), [Commit 328ba279](https://github.com/Hzj-jie/koreader-202411/commit/328ba279)).
*   **Background News Downloads**: Runs `NewsDownloader` RSS/news fetches in background jobs with optional idle auto-sync ([PR #551](https://github.com/Hzj-jie/koreader-202411/pull/551)).
*   **Automatic Idle Time Sync**: Optionally synchronizes the system clock via NTP in the background while idle (off by default), applying a 24-hour cooldown after failed sync attempts to avoid repeated wakeups or network retries ([Commit 05cdebe7](https://github.com/Hzj-jie/koreader-202411/commit/05cdebe7), [Commit 5f35b6ec](https://github.com/Hzj-jie/koreader-202411/commit/5f35b6ec)).

---

## ⚙️ 5. Lua 5.5.1 Compatibility Runtime & Benchmarking

To support running KOReader on standard Lua alongside LuaJIT ([Issue #532](https://github.com/Hzj-jie/koreader-202411/issues/532)), this fork ships a LuaJIT-compatible Lua 5.5.1 runtime (chosen for compact arrays and incremental major GC) across all four platforms.

*   **Dual LuaJIT / Lua 5.5.1 Runtime**: Bundled a LuaJIT-compatible Lua 5.5.1 binary built from [lua-jit-5.5.1](https://github.com/hzj-jie/lua-jit-5.5.1) with embedded [cffi-lua](https://github.com/hzj-jie/cffi-lua) FFI support in all four platform archives (`linux`, `pw2`, `legacy`, `kobo`). LuaJIT remains the default on every startup; users can switch for the current session from the Exit menu (*Switch to Lua* / *Switch to LuaJIT*), or launch directly into Lua 5.5 via `run.lua.sh` on Linux or KUAL's *Start KOReader (lua)* entry on Kindle ([PR #535](https://github.com/Hzj-jie/koreader-202411/pull/535) / [Fix #532](https://github.com/Hzj-jie/koreader-202411/issues/532)).
*   **On-Device UI Benchmark Tool**: Built to investigate and measure Lua 5.5 performance on legacy Kindles ([Issue #547](https://github.com/Hzj-jie/koreader-202411/issues/547)), added a repeatable UI benchmark suite accessible from the *Help* menu (plus a standalone launcher) to compare Lua 5.5 vs. LuaJIT directly on hardware ([Commit 8cff4f48](https://github.com/Hzj-jie/koreader-202411/commit/8cff4f48), [PR #548](https://github.com/Hzj-jie/koreader-202411/pull/548)).
*   **Dynamic Bundled Binary Versions**: Displays detected versions of bundled native binaries via a *Binary versions* button in the *About* dialog, falling back to `Last modified: <date>` when a binary does not expose a parsable version string ([Commit a99db592](https://github.com/Hzj-jie/koreader-202411/commit/a99db592), [Commit 61440dfb](https://github.com/Hzj-jie/koreader-202411/commit/61440dfb), [Commit 50f46040](https://github.com/Hzj-jie/koreader-202411/commit/50f46040)).

---

## 💾 6. Storage Safety, Read-Only Fallbacks & Settings Management

Read-only SD cards, full flash storage, and mixed sidecar locations (`doc`, `dir`, `hash`) could previously fail silently, lose reading progress, or corrupt existing files during writes and book moves.

*   **Tiered Storage & Writable-Path Checks**: Unified temporary-directory fallback (`DataStorage:getTmpDir`), added real directory writability probes with tiered cache fallbacks, and validated destination writability up front in file choosers and the download manager ([PR #489](https://github.com/Hzj-jie/koreader-202411/pull/489), [PR #490](https://github.com/Hzj-jie/koreader-202411/pull/490), [PR #499](https://github.com/Hzj-jie/koreader-202411/pull/499)).
*   **Tiered Book Settings Fallback & Safe Sidecar Moves**: Added a tiered fallback chain with clear read-only notifications when saving book settings ([PR #491](https://github.com/Hzj-jie/koreader-202411/pull/491)). Renaming, moving, or copying a book preserves its current storage mode (`doc`, `dir`, or `hash`) without bogus read-only warnings or purging shared hash sidecars, while explicit in-place *Move book metadata* migrates sidecars and custom files to any selected location including `hash` ([Commit ddf123d1](https://github.com/Hzj-jie/koreader-202411/commit/ddf123d1), [Commit 5cfd916c](https://github.com/Hzj-jie/koreader-202411/commit/5cfd916c)).
*   **Fail-Safe File I/O & `lfs.dir` Hardening**: Hardened file writes so failed writes or copies notify the user and preserve the previous file rather than leaving truncated files behind, and overrode `lfs.dir` to eliminate unsafe `pcall(lfs.dir)` patterns ([PR #521](https://github.com/Hzj-jie/koreader-202411/pull/521), [PR #531](https://github.com/Hzj-jie/koreader-202411/pull/531)).
*   **Storage Longevity, Book Info & History Hygiene**: Reduced redundant configuration disk writes and optimized settings serialization ([Commit 7a0cc257](https://github.com/Hzj-jie/koreader-202411/commit/7a0cc257), [Commit 452c9a04](https://github.com/Hzj-jie/koreader-202411/commit/452c9a04), [PR #298](https://github.com/Hzj-jie/koreader-202411/pull/298) / [Fix #301](https://github.com/Hzj-jie/koreader-202411/issues/301)), added bookmark/settings counts and an hourglass busy indicator ([PR #298](https://github.com/Hzj-jie/koreader-202411/pull/298) / [Fix #282](https://github.com/Hzj-jie/koreader-202411/issues/282)), and filtered non-book logs and settings out of Reading History ([Commit 4626678c](https://github.com/Hzj-jie/koreader-202411/commit/4626678c), [Commit a59238de](https://github.com/Hzj-jie/koreader-202411/commit/a59238de)).

---

## 📶 7. Network Management & Power Reliability

State transitions across Wi-Fi enable/disable, sleep/resume, and low-battery events were a frequent source of UI stalls and unexpected wakeups on E-Ink hardware.

*   **Network Manager & Background Connectivity Checker**: Simplified network connection state transitions to prevent crashes while connecting or disconnecting ([PR #144](https://github.com/Hzj-jie/koreader-202411/pull/144)), and moved online connectivity probing into an asynchronous forked background worker so checks run without blocking the UI ([PR #216](https://github.com/Hzj-jie/koreader-202411/pull/216)).
*   **Critical Battery Auto-Suspend**: When the battery level alert is enabled (*Device status alerts → Battery level*, off by default), automatically suspends the device after a 3-second warning once battery drops to ≤5% while not charging, protecting E-Ink batteries from deep discharge ([Commit c7dc3c29](https://github.com/Hzj-jie/koreader-202411/commit/c7dc3c29), [Commit 8174f417](https://github.com/Hzj-jie/koreader-202411/commit/8174f417) / [Fix #224](https://github.com/Hzj-jie/koreader-202411/issues/224)).
*   **Cleaner Power Paths & Kindle Cover Sensor Fix**: Removed fragile RTC wakeup alarm, Kobo standby, and autoshutdown paths ([Commit 104d2f9b](https://github.com/Hzj-jie/koreader-202411/commit/104d2f9b)), ensured Kindles immediately re-suspend on Hall cover wakeups when the Hall sensor is disabled ([Commit 0aefdc1c](https://github.com/Hzj-jie/koreader-202411/commit/0aefdc1c) / [Fix #493](https://github.com/Hzj-jie/koreader-202411/issues/493)), and added clear *Sleeping* / *Waking up* notifications ([Commit f9b95c08](https://github.com/Hzj-jie/koreader-202411/commit/f9b95c08) / [Fix #534](https://github.com/Hzj-jie/koreader-202411/issues/534)).
*   **Streamlined Notifications**: Removed notification source-filtering categories and past-history overhead so toasts display directly without background filtering or menu clutter ([Commit 84fcc886](https://github.com/Hzj-jie/koreader-202411/commit/84fcc886), [Commit 52db342d](https://github.com/Hzj-jie/koreader-202411/commit/52db342d), [Commit d907be89](https://github.com/Hzj-jie/koreader-202411/commit/d907be89) / [Issue #252](https://github.com/Hzj-jie/koreader-202411/issues/252)).

---

## 🎮 8. Plugins, Games, Diagnostics & Resource Efficiency

*   **Built-In Games (*Tools → Games*)**: Integrated eight optional puzzle and board games (all disabled by default): Sokoban, Solitaire, Sudoku, Checkers, and Slide Puzzle ([Commit 2a509ab7](https://github.com/Hzj-jie/koreader-202411/commit/2a509ab7)), 2048 and Nonogram ([Commit 2cfe91eb](https://github.com/Hzj-jie/koreader-202411/commit/2cfe91eb)), plus **Math Puzzle** with standard arithmetic, fill-in-the-blank, arithmetic progression, Math Snake, and Math Equato modes alongside E-Ink repaint reduction ([PR #486](https://github.com/Hzj-jie/koreader-202411/pull/486), [PR #526](https://github.com/Hzj-jie/koreader-202411/pull/526), [Commit cbdc9a5c](https://github.com/Hzj-jie/koreader-202411/commit/cbdc9a5c), [PR #543](https://github.com/Hzj-jie/koreader-202411/pull/543), [Commit d5face15](https://github.com/Hzj-jie/koreader-202411/commit/d5face15)).
*   **Web-Based Remote Control**: Extends the stock HTTP Inspector plugin ([Commit 9a6ecc33](https://github.com/Hzj-jie/koreader-202411/commit/9a6ecc33)) into a browser-based remote control interface to drive application actions directly from another device.
*   **System & Battery Diagnostics**: Added running-process inspection and normalized CPU usage reporting in System Statistics without `popen` forks ([PR #525](https://github.com/Hzj-jie/koreader-202411/pull/525) / [Fix #514](https://github.com/Hzj-jie/koreader-202411/issues/514), [Commit cd33b9c2](https://github.com/Hzj-jie/koreader-202411/commit/cd33b9c2) / [Fix #306](https://github.com/Hzj-jie/koreader-202411/issues/306)), and allowed opening `batterystat.log` directly from the Battery Statistics page ([PR #524](https://github.com/Hzj-jie/koreader-202411/pull/524)).
*   **Memory Safety & Faster Startup**: Lowered and capped CREngine's document storage size factor to protect RAM-constrained E-Ink devices ([Commit 953ee2a4](https://github.com/Hzj-jie/koreader-202411/commit/953ee2a4) / [Fix #537](https://github.com/Hzj-jie/koreader-202411/issues/537), [Commit ebf890d4](https://github.com/Hzj-jie/koreader-202411/commit/ebf890d4)), and filtered obsolete plugins during the initial directory scan to reduce startup overhead ([Commit e6782844](https://github.com/Hzj-jie/koreader-202411/commit/e6782844)).

---

## 🧪 9. Automated Testing & Code Quality Hardening

To keep regressions out of a long-lived derivative, this fork invested heavily in automated verification and strict internal invariants.

*   **Broad Defect Audits & Unit Test Coverage**: Fixed latent bugs and added comprehensive unit test coverage across foundational UI widgets, core reader modules, FFI helpers, and plugins ([PR #479](https://github.com/Hzj-jie/koreader-202411/pull/479), [PR #519](https://github.com/Hzj-jie/koreader-202411/pull/519), [PR #531](https://github.com/Hzj-jie/koreader-202411/pull/531)), including crash fixes in multiline text boxes, plugin loader validation, image views, TOC navigation, dictionary lookups, and date/time helpers.
*   **Deterministic Dual-Runtime Test Harness**: Hardened the test runner with parallel worker isolation, per-worker temporary sandboxes, host font and battery/charging mock isolation, LuaCov v0.17.0 coverage support, and full suite verification under both LuaJIT and Lua 5.5.
