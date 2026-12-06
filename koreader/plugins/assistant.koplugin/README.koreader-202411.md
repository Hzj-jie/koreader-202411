# AI Assistant for KOReader v2024.11

This folder contains a reworked integration of `assistant.koplugin` tailored for KOReader v2024.11 and this fork's runtime and repository principles.

## Original Plugin Information
- **Source Repository:** [omer-faruq/assistant.koplugin](https://github.com/omer-faruq/assistant.koplugin)
- **Pinned Release:** `v1.22`
- **Original Git Commit Hash:** `4305d7888ad9784ba1fae4aee6b4fda6fb8e5f65`
- **License:** GPL-3.0 (see `LICENSE`)

## Rework Summary
- **Lazy-loaded, default-disabled plugin:** Disabled by default via `DEFAULT_DISABLED_PLUGINS` in `pluginloader.lua`; `main.lua` defers all submodule and network requires so disabled startups incur no extra memory or subprocess cost.
- **Focused feature scope:** `"Ask <Provider>"` entry in the Reader highlight popup and FileManager / History / Collections / Search long-press menus (using the core `FileDialogButtonsReady` event, with no runtime monkey-patching), `"Ask <Provider> about this book"` in ReaderUI's top-level `Search` menu, single-window `ResultViewer` with configurable quick prompts, and `"Save conversation as note"` reusing `ReaderBookmark` note persistence.
- **Four non-stream LLM protocols:** OpenAI-compatible, OpenAI Responses, Anthropic Messages, and Google Gemini, configured strictly through `settings/assistant.lua` (`LuaSettings`, no `configuration.lua` / `dofile`).
- **Async subprocess requests:** Single-shot HTTP requests run via `ffiUtil.runInSubProcess` following `CommandRunner`'s pipe/collect/standby pattern, updating `ResultViewer` in place from `"Thinking…"` without `Trapper`, modal wait dialogs, or streaming mode.
- **Dual-VM & localization compatibility:** Pure-Lua string building (`table.concat`, no `string.buffer.new()`) for both LuaJIT and Lua 5.5, built-in `apps/filemanager/lib/md` Markdown parser (no prebuilt `libhoedown.so.3` binaries), and standard `gettext` integrated into `koreader/l10n/`.
- **Dropped upstream components:** Self-updater (`core/updater.lua`), runtime hooks (`core/hooks.lua`), private `core/gettext.lua` + `l10n/`, prebuilt `lib/`, external web-search tool loops, multi-notebook manager, AnkiDroid flashcards, dictionary/translator/book-description overrides, and `configuration.lua`.

## Security Notes
- Provider API keys are stored in plain-text per-provider files under `assistant_keys/<provider>.txt` (outside `settings/assistant.lua`), so `settings/assistant.lua` stays free of secrets and can be safely shared or backed up across devices.
- HTTPS requests do not verify TLS certificates, matching all HTTPS requests in this KOReader version (see `common/ssl/https.lua`).
