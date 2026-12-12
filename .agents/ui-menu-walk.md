# Safe Automated UI Menu Walk Reference

This document summarizes the verified methodology for running an automated UI menu-walk verification against a regular KOReader SDL emulator (without `KO_MONKEY_TEST=1`) via `HttpInspector`, live widget-tree inspection, rendered PNG captures, and emulator debug logs.

---

## 1. Isolated Regular SDL Emulator Setup

Run emulator walks in a `/tmp` archive copy rather than a checked-out git working tree so settings mutations and sidecars stay isolated:

1. Export the target branch: `git archive <branch> | tar -x -C /tmp/<walk_dir>`.
2. Seed `linux/settings.reader.lua` with `httpinspector_port = 0` and `httpinspector_autostart = true`.
3. Leave `KO_MONKEY_TEST` unset and launch `./luajit reader.lua -d` inside the archived `linux/` directory with:
   ```bash
   SDL_VIDEODRIVER=dummy EMULATE_READER_W=600 EMULATE_READER_H=800 ./luajit reader.lua -d
   ```
4. Read the bound ephemeral port from `linux/httpinspector.port` once `HttpInspector` starts.
5. Capture rendered framebuffer screenshots on demand via `/koreader/device/screen/bb` alongside emulator stdout/stderr logs.

---

## 2. Live Widget Tree & Screen Querying (No Hardcoded Coordinates)

Query active widgets through `HttpInspector` JSON/HTML endpoints and tap live `dimen` bounding boxes rather than hardcoded screen coordinates:

### `TouchMenu` Discovery & Navigation
* Open menus via `/koreader/key/Menu`.
* Inspect tabs at `/bar/icon_widgets/{k}/dimen` and `icon`.
* Inspect visible menu slots under `/item_group/` (`TouchMenuItem`): read `item_frame/1/2/text`, `dimen`, `isEnabled/`, `page`, `page_num`, chevrons `page_info_left_chev/dimen` & `page_info_right_chev/dimen`, and footer Back `footer/1/1/dimen`.
* Tap items at `x_ratio = 0.55` inside `dimen` so taps stay clear of `checkmark_tap_width` in both LTR and RTL layouts.

### `FileManager:reinit()` Fallback & `Menu` Disambiguation
* Probe `/koreader/ui/menu/menu_container/1/page_num` first.
* After a `FileManager` rotation (`FileManager:reinit()` calls `setupLayout()`, replacing `self.menu` while `self[2]` keeps the initial `FileManagerMenu`), fall back down `/koreader/UIManager/_window_stack/{idx}/widget/1/bar/icon_widgets/1/dimen`.
* Match `bar/icon_widgets/...` rather than `page_num` or `item_table_stack` so paginated `Menu` dialogs (`Table of contents`, `History`, `Bookmarks`) are never misidentified as `TouchMenu`.

### Bottom `ConfigDialog`
* Open the bottom bar in `ReaderUI` by tapping bottom center `(sw // 2, sh - 25)` (with fallback to `/koreader/ui/config/onShowConfigMenu/`).
* Recompute row count `#layout` on `/koreader/ui/config/config_dialog/layout/` for every tab, because row counts vary across tabs and `layout[#layout]` holds the bottom tab `IconButton`s (`self.menu_items`).
* Collect interactive controls across `layout[1 .. rows - 1]` by checking `ges_events` + `dimen` (splitting `ToggleSwitch` cells cleanly using `toggle` and `n_pos`) and depth-2 `FrameContainer`s with `focusable == true`.

---

## 3. Modal Dismissal, Pre-Tap Guards & Crash Recovery

* **Pre-tap state checks**: Before every click, check `ui_kind` (`/koreader/ui/document/` vs `/koreader/ui/file_chooser/`), current `TouchMenu` nesting depth, current `page`, and `_window_stack` length (expected `<= 3` in `ReaderUI`, `<= 2` in `FileManager`). Re-scan visible slots whenever dynamic items alter row positions, and sleep at least `0.15s` after each tap before checking logs/process state so `TouchMenuItem` invert-flash `scheduleIn` callbacks complete.
* **Overlay dismissal priority**:
  1. `title_bar/right_button/dimen`
  2. Explicit close/cancel/`✕`/`✖` button match across `button_table`, `buttontable`, `1/button_table`, and `1/buttontable`
  3. `/koreader/key/Esc`
  4. `/koreader/touch/10/10`
  5. Last-button fallback only if the overlay still remains open
* **Crash detection & recovery**: Check `proc.poll()` for unexpected process exit (and re-check if `_window_stack` queries fail or yield `stack_len < 0`). On exit, record `CRASH` with the traceback tail, restart the emulator on the archived workspace, restore the target app (`FileManager`, or `ReaderUI` via `Open last document` or `Help > Quickstart guide`), re-navigate to the active path, and continue walking.

---

## 4. Hazard Exclusion Rules for Regular SDL Emulator

Exclude items that terminate the emulator/server, block without an active PTY/UI fallback, trigger bulk external I/O, or duplicate identical subtrees:

* **Process, server, PTY, DPI & suspend hazards**:
  * `Remotely control KOReader` (`Stop HTTP server`, `Port:`)
  * `Exit` subtree (`Restart KOReader`, `Switch to Lua`, `Switch to LuaJIT`, `Sleep`, `Power off`, `Reboot the device`)
  * `Report a bug`, `Lua vs LuaJIT benchmark`, `Plugin management` toggles (prompt for restart)
  * `Size of user interface (Screen DPI)` children (mutates DPI immediately before prompting for restart)
  * `Terminal emulator` / `Legacy terminal emulator`, `SSH server`, `Use external dictionary`
  * `Device status alerts`: SDL emulates `0%` battery (`powerd:getCapacity()` / not charging), causing `ReaderDeviceStatus:onTimesChange_5M()` (`_checkBatteryStatus()`) to trigger `UIManager:suspend()` after `300s` and stop `HttpInspector`
* **Input & layout lockouts**: `With a swipe` (gesture lockout unless key/RPC fallback is driven), `Language` children (locale/RTL switch + restart prompt).
* **External network delays & bulk transfers**: `Download dictionaries` (~190 entries), `Connect`, `Synchronize now`, `Retrieve new articles from server`, `Sync news feeds`, `Today's forecast`, `View weather forecast`, `Push progress`, `Pull progress`, `Translate current page`, `Wikipedia lookup`, `OPDS catalog`, `Calibre metadata search`, `Cloud storage`, and `Check for updates`.
* **Duplicate `Dispatcher` subtrees**: Under `Taps and gestures > Gesture manager`, walk all `Dispatcher` categories once on one trigger zone and skip repeated trigger zones (`rel == 2`).

---

## 5. Known Walk Quirks & Baseline Issues (On `dev` `a4fbeba59`)

These behaviors were observed during an automated regular SDL UI walk on `dev` (`a4fbeba59`) and may affect overlay dismissal, stack inspection, or log scanning until resolved:

* **`statistics.koplugin`**: `FileManager > Tools > Reading statistics > Settings > Freeze statistics of finished books` indexes `self.ui.doc_settings` (`nil` in `FileManager` mode) and crashes.
* **`FileManager:reinit()` (`Screen > Rotation`)**: `reinit()` calls `setupLayout()`, replacing `self.menu` while `self[2]` retains the original `FileManagerMenu` reference (`reinit` workaround in Section 2).
* **`coverbrowser.koplugin`**: `Book info cache management` menu callbacks call `UIManager:close(self.file_dialog)` when `self.file_dialog` is `nil`, logging `WARN FixMe`.
* **`calculator.koplugin` (`CalculatorConvertDialog`)**: stores a `ButtonDialog` in `self[1]`, so `Esc`/tap-outside runs `ButtonDialog:onExit()` (`UIManager:close(self[1])`) instead of closing `CalculatorConvertDialog` (`WARN FixMe: widget ... has been closed already` and a stuck dialog).
* **`ConfirmBox` (`Trapper:confirm()`)**: pressing `Esc` (e.g. `News downloader > Delete all downloaded items`) invokes `cancel_callback()`, which closes the box before `ConfirmBox` also calls `UIManager:close(self)`, logging `WARN FixMe`.
* **`exporter.koplugin` (`joplin.lua`)**: Joplin IP/Port `MultiInputDialog` Cancel buttons omit `id = "close"`, requiring button-text fallback matching when dismissing modals.
* **`japanese.koplugin` (`deinflector.lua`)**: mutating `language_japanese_text_conversions` via `G_reader_settings:save(...)` logged `INFO FixMe` during the walk.
