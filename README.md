# KOReader Customization (2024.11 Derivative)

A focused, highly stabilized derivative of **KOReader 2024.11 "Slang"**, engineered to maintain core compatibility while delivering essential bug fixes, reducing structural bloat, and hardening the underlying execution framework against silent logic failures.

## 🎯 Core Philosophy
This repository is developed for users who value long-term stability over continuous downstream feature churn. It intentionally bypasses unnecessary modifications that introduce regressions or remove valuable workflows, preserving the high-fidelity E-Ink reading experience on targeted devices.

---

## 📦 Supported Platforms
Native binaries are isolated from the platform-independent Lua core and organized into dedicated deployment directories:
*   **Kindle (Firmware `< 5.16.3`)**: `pw2/` (`pw2.tar.gz`) — Kindle Paperwhite 2 / 3 / 4 / 5, Voyage, Oasis 1 / 2 / 3, Basic (KT2 / KT3 / KT4 / KT5), and Scribe running firmware `< 5.16.3` (`kindlepw2`).
*   **Kindle Legacy**: `legacy/` (`legacy.tar.gz`) — Kindle 2, Kindle DX, Kindle DXG, and Kindle 3 (Kindle Keyboard) (`kindle-legacy`).
*   **Kobo Architecture**: `kobo/` (`kobo.tar.gz`)
*   **Linux & WSL (Ubuntu 22.04+)**: `linux/` (`linux.tar.gz`)

The Kindle Legacy package uses `Legacy terminal emulator` in place of `Terminal emulator` and omits `Cover browser`. Non-network models (Kindle 2, Kindle DX, and Kindle DXG) automatically hide online features and network plugins, while non-touch models automatically hide touch-only games and keep keyboard-playable `2048` and `Math Puzzle` active.

### Installation
Deploying this build closely mirrors the official KOReader setup workflow:
1.  **E-Ink Devices**: Complete the standard KOReader installation process on your device, then overwrite the base `koreader/` directory with the extracted contents of the corresponding platform release archive from the [Latest Release](https://github.com/Hzj-jie/koreader-202411/releases/latest). On networked Kindle and Kobo devices, future releases can also be downloaded and applied in-app from the main menu's *Update* entry.
2.  **Linux & WSL Environments**: Extract `linux.tar.gz` to your desired path and execute `run.sh` (default LuaJIT runtime) or `run.lua.sh` (bundled Lua 5.5 runtime).

---

## 🏗️ Repository Architecture
To streamline maintenance and ensure reliable formatting, this repository adopts a strict structural separation:
*   `koreader/`: Contains all platform-independent Lua application source code and shared assets.
*   `kindle/`: Houses logic and scripts shared across various Kindle device models.
*   `native/`: Holds `native/set-env.sh`, `native/make.sh`, build scripts and ARM glibc compatibility shims for the bundled Lua 5.5 runtime (`native/lua/`), and patches, extensions, and native build scripts for the bundled C/C++ libraries (`native/base/`).
*   `kosync-server/`: Contains a standalone Go + SQLite progress synchronization server ([kosync-server/README.md](kosync-server/README.md), [Windows setup guide](kosync-server/WINDOWS.md)) and prebuilt Windows binary (`kosync-server.exe`) for self-hosting behind DDNS with Let's Encrypt TLS.
*   `origin/`: Retains pristine copies of upstream files to serve as an unformatted historical reference.
*   `origin.stylua/`: Contains pure source files formatted against the project's `StyLua` rules, establishing the formatting baseline.

To compare the active logic directly against the styled upstream baseline, execute:
```bash
diff -rw koreader/ origin.stylua/
```

*(Note: Native compilation is not officially supported directly inside this tree apart from `native/make.sh`, though building within `origin/` after executing `install-deps.sh` remains possible. The bundled Linux binaries are specifically rebuilt to ensure backwards compatibility with legacy Intel Core 2 Duo architectures).*

---

## 🚀 Highlights vs. Stock KOReader 2024.11
Compared to stock KOReader 2024.11, this fork focuses on noticeable day-to-day improvements in speed, responsiveness, and reliability:

*   **Faster E-Ink Rendering & Less Flicker**: Redesigned screen refresh control reduces unnecessary display flickering and ships tuned refresh defaults for Kindle and Kobo.
*   **Reliable Wi-Fi & Hardware-Aware Networking**: Reworks Wi-Fi connection triggering and pending network jobs for consistent, reliable online transitions, runs connectivity checks and Wi-Fi auto-disable in the background without blocking the UI, prompts to switch networks when connected but offline, adds a refresh button to the Wi-Fi list, and automatically hides network menus and plugins on non-network hardware (such as Kindle 2, Kindle DX, and Kindle DXG).
*   **Non-Blocking Background & Cloud Sync**: Reworks existing sync and network features—reading progress (`KOSync`), reading statistics, RSS/news feeds (`NewsDownloader`), optional NTP clock sync, and the adapted third-party `AnnotationSync` plugin—so their network traffic runs asynchronously in background and idle tasks without blocking the reading UI, while defaulting `KOSync` to `https://kosync-server.duckdns.org/` with an included self-hostable Go + SQLite server (`kosync-server/`) and clear server and network error messages across sync, login, and registration dialogs.
*   **In-App Updates for Kindle & Kobo**: Adds a main-menu *Update* option on networked Kindle and Kobo devices to download and install new releases in-app while keeping user settings intact.
*   **Reading-Status Auto Collections & Integrated History Recovery**: Groups books automatically by reading status (*Reading*, *On hold*, and *Finished*) alongside manual collections, and lets you rebuild reading history from existing book folders from the History filter menu.
*   **Optional AI Reading Assistant**: Adapts [omer-faruq/assistant.koplugin](https://github.com/omer-faruq/assistant.koplugin) (`v1.22`) for non-blocking AI queries on books, dictionary words, and highlights via OpenAI, Anthropic, or Google Gemini providers, with quick prompts and saving conversations as bookmark notes.
*   **Smoother UI, Input & Markdown Reading**: Delivers more reliable touch and gesture handling to prevent accidental page turns behind popups and helps prevent lingering menus and frozen screens, while opening Markdown documents directly with formatting and table-of-contents support.
*   **First-Class Kindle Legacy & Non-Touch Experience**: Significantly improves UI and book rendering performance on legacy Kindles (`K2`, `DX`, `DXG`, `K3`), adds physical keyboard menu shortcuts and Page-button tab navigation, refines the DX/DXG `Sym` key numeric layout, makes bottom reader settings accessible without a touchscreen, and limits games on non-touch models to keyboard-playable titles.
*   **Built-In Games, Utilities & Web Remote Control**: Includes an optional *Tools → Games* collection (`Math Puzzle`, `2048`, `Checkers`, `Nonogram`, `Slide Puzzle`, `Sokoban`, `Solitaire`, and `Sudoku`), built-in utilities (`Calculator`, fullscreen analog `Clock`, `Weather`, and `Legacy terminal emulator`), SSH server auto-start, and a browser-based remote control interface.
*   **Optional Lua 5.5.1 Compatibility Runtime & Benchmark**: Bundles a LuaJIT-compatible Lua 5.5.1 runtime alongside the default LuaJIT runtime in all four platform archives, with per-session switching from the Exit menu (or direct launch via `run.lua.sh` on Linux and KUAL on Kindle) plus a built-in UI benchmark tool under *Help*.
*   **Upgraded Core Libraries & Expanded Chinese Localization**: Ships refreshed document rendering, text shaping, TLS, and archive libraries alongside complete Simplified and Traditional Chinese interface translations.

For a project-by-project technical breakdown of how these improvements were built and the specific issues they solved, see [IMPROVEMENTS.md](IMPROVEMENTS.md).

For the Lua runtime contract required to run this repository, see [REQUIREMENTS.md](REQUIREMENTS.md).

---

## 🔧 Companion Repositories
The bundled Lua 5.5 runtime is built from two companion forks maintained alongside this repository:
*   **[lua-jit-5.5.1](https://github.com/hzj-jie/lua-jit-5.5.1)**: Lua 5.5.1 fork with LuaJIT API compatibility used to build the bundled `lua` binaries across all four platform targets.
*   **[cffi-lua](https://github.com/hzj-jie/cffi-lua)**: CFFI fork embedded into the bundled Lua 5.5 runtime to provide LuaJIT-compatible FFI bindings.

---

## 📜 Credits & Upstream Sources
This build incorporates logic and binaries from the following critical upstream packages:
*   **KOReader 2024.11 "Slang"**: Base framework and source distributions from the [v2024.11 Release](https://github.com/koreader/koreader/releases/tag/v2024.11).
*   **Platform Distributions**: Bundled resources derived from official release packages (`koreader-kindlepw2-v2024.11.zip`, `koreader-kindle-legacy-v2024.11.zip`, `koreader-kobo-v2024.11.zip`).
*   **Third-Party Plugin Integrations**: Adapts and reworks [dani84bs/AnnotationSync.koplugin](https://github.com/dani84bs/AnnotationSync.koplugin) (`v1.9.9`, commit `58edf0be`) for background cloud synchronization, and reworks [omer-faruq/assistant.koplugin](https://github.com/omer-faruq/assistant.koplugin) (`v1.22`, commit `4305d788`) as `assistant.koplugin` for non-blocking AI queries.
*   **Upgraded Native Libraries & Runtimes**: Ships refreshed C/C++ libraries and runtimes across all four platforms (`linux`, `pw2`, `kobo`, `legacy`), including **MuPDF 1.27.2**, **CREngine** (`f335f7a97` with **MD4C 0.5.3**), **LibreSSL 4.4.0** (with **LuaSec 1.3.2**), **libarchive 3.8.10**, **HarfBuzz 14.5.1**, **libjpeg-turbo 3.2.0**, **libunibreak 8.0** (Unicode 17.0), **lunasvg 3.5.0** (with **plutovg 1.3.1**), **utf8proc 2.12.0** (Unicode 18.0), **xxHash 0.8.4**, and **LuaJIT 2.1.1792588164**.
*   **SortedIteration**: Embedded ordered traversal utilities sourced from [Lua-Users SortedIteration](http://lua-users.org/wiki/SortedIteration).
*   **Formatting & Linting**: Integration powered by **StyLua v2.1.0** and **Luacheck v1.2.0**.
*   **Code Coverage**: Integration powered by **LuaCov v0.17.0** (sourced via `luarocks unpack luacov 0.17.0` / [lunarmodules/luacov](https://github.com/lunarmodules/luacov)).
*   **Embedded Server**: SSH server operations backed by **Dropbear** (**2026.94** dynamic binary on Kobo; **2024.85** static binary on Linux; not bundled in the Kindle `pw2` or `legacy` archives).
