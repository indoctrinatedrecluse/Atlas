# Changelog

All notable changes to **ATLAS** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.3.4] - 2027-01-01

### Fixed
- **Pre-v1.3 hybrid config migration:** configs written by pre-v1.3 builds (modern `[section]` headers combined with repeated legacy `tab =` / `recent =` / `layout =` / `fview =` scalar keys) are now recognized and migrated instead of failing strict TOML parsing with a duplicate-key config error. Truly malformed TOML configs are still rejected and preserved.
- Added regression coverage verifying hybrid legacy config values are recovered and re-saved as valid modern TOML.

## [1.3.3] - 2027-01-01

### Added
- **Cross-process OS lock for journal recovery (`fs/win_lock.v`, `ops/journal.v`):** `resume_journal()` now acquires an exclusive Win32 `CreateFileW` lock (`dwShareMode = 0`, `FILE_FLAG_DELETE_ON_CLOSE`) alongside the in-process guard so two ATLAS processes cannot concurrently recover the same journal, leaving zero stale `.lock` files even after an abrupt crash.
- **Windows durability & lock integration tests (`fs/win_integration_test.v`):** added coverage for repeated `write_file_atomic()` flush/overwrites with zero orphan temps and cross-handle OS lock exclusivity/auto-cleanup.
- **Reliability Model section in `README.md`:** explicitly documents ATLAS's three practical guarantees (normal, interrupted, and sudden power-loss behavior).

## [1.3.2] - 2027-01-01

### Fixed
- **Prevent premature journal deletion on failed final write (`ops/journal.v`):** `resume_journal()` now tracks `session_persist_failed` and reverts `j.entries[i]` to its last successfully persisted state whenever a journal write fails. The on-disk journal is only removed when every entry is `'done'`, no persistence error occurred during recovery, and the removal itself succeeds (otherwise reported in `ResumeReport.failed` and `errors`).
- **Centralized diagnostic write errors:** replaced swallowed `persist_journal(path, j) or {}` calls in recovery error branches with `persist_diagnostic()`, ensuring failed status writes are recorded in `ResumeReport.errors` and prevent journal deletion.
- Added fault-injection regression tests covering failed final `'done'` journal persistence and failed `'copy_verified'` persistence immediately before destructive `move` source deletion.

## [1.3.1] - 2027-01-01

### Fixed
- **Journal persistence is now fail-closed:** `upsert_journal_entry()`, `remove_journal_entry()`, `discard_journal()`, and `record_transfer_batch()` return errors instead of silently swallowing failures. A failed initial journal write aborts queued copy/move operations before touching destination files, and a failed `copy_verified` transition leaves the source intact until verification is durably recorded.
- **Directory copy/move verification is content-addressed:** `copy_dir_staged_replace()` and `move_dir` recovery now build and compare deterministic SHA-256 tree manifests (relative path, size, digest) between source and staging/destination instead of trusting file counts and byte totals.
- **Resume validates source identity:** `.atlas_part` resumes discard stale partial files when source size/mtime changed, and `move` re-hashes the current source after copying before deleting it; changed sources keep the source and report the mismatch.
- **Single-owner recovery guard:** concurrent `resume_journal()` calls for the same journal path are rejected with an explicit in-progress error.
- **Corrupt journals and configs are visible and preserved:** unreadable/corrupt transfer journals surface as corrupt recovery state, return a resume error, and remain on disk for inspection until discarded; malformed modern TOML configs report a parse error and are never overwritten or silently parsed by the legacy fallback (legacy flat configs are still migrated only when every line is a recognized legacy key).
- **Archive extraction snapshot isolation:** archive preflight inspection and extraction both operate on a private immutable snapshot copy, preventing archive-swap TOCTOU races; staging/snapshot cleanup failures are reported, and extraction into a symlink/junction destination is refused without touching the target.

### Added
- Regression and fault-injection coverage for worker shutdown during large file copies/directory traversal/journal transitions, the full grouped rename undo/redo failure matrix, archive snapshot/replacement/junction races, corrupt journal/config handling, manifest tampering, stale partial invalidation, and journal write failure before copy.

## [1.3.0] - 2027-01-01

### Added
- **Crash / power-cut resumable transfer journal (`ops/journal.v`):**
  - Persists live `copy`, `move`, `copy_dir`, `move_dir`, `zip`, and `unzip` tasks atomically at `.atlas/transfer_journal.json` with mutex protection (`journal_mu`) and startup detection.
  - File `copy` and `move` resume from `.atlas_part` only after verifying the prefix SHA-256 matches the source; `move` records `copy_verified` + hash before deleting the source to prevent split-brain data loss.
  - `move_dir` resume re-verifies source and destination file/byte totals before removing the source directory.
  - Asynchronous `RESUME` and `DISCARD` recovery banner in the Operations Centre (drained cleanly in `tick()`).
- **Staged, transactional recursive directory copy & overwrite backup:** `copy_dir_staged_replace()` copies into a unique sibling staging dir, verifies file count + bytes, backs up any existing destination before commit, rolls back on failure, and surfaces cleanup errors separately.
- **Explicit `JobStatus.partial`, `OperationPlan`, `RecoveryIssue`, and `OperationResult`:** cross-volume move fallback reports `PARTIAL` (never misleading `DONE` or `FAILED`) when a verified destination copy exists but source deletion fails.
- **Async worker shutdown barrier:** cooperative `request_stop()` and `wait_for_worker(timeout_ms)` called on both update-quit (re-arming if mid-transfer) and normal window close.
- **Windows integration & safety test suite:** expanded to 15 tests covering NTFS junction reparse-point safety, exclusive temps, atomic overwrite, resumable `.atlas_part` (valid & corrupt), staged dir copy rollback, partial move, strict undo rollback, archive trust boundaries, journal resume, worker shutdown, and TOML config parsing.

### Changed
- **Real TOML config parser (`app/config.v`):** switched to V's built-in `toml` parser with `is_legacy_config()` migration for pre-`v1.3` flat key-value configs and durable atomic saves.
- **Exclusive temp files & durability (`fs/local.v`):** replaced PID-only temp names with Win32 `CREATE_NEW` exclusive sibling temp files (`reserve_exclusive_temp_with_ext`) and `FlushFileBuffers()` before `MoveFileExW` atomic replace in both `write_file_atomic()` and `copy_file_resumable()`.
- **Hardened archive extraction & staging (`fs/archive.v`):** `bsdtar -tvf` preflight rejects traversal (`..`), absolute/UNC paths, colons (drive/ADS), reserved DOS names, trailing dots/spaces, control chars, symlinks, hardlinks, devices, and FIFOs; post-extract `verify_staged_tree()` guards against TOCTOU swaps; `move_tree_into_ex()` refuses pre-existing symlink destinations and skips overwriting rollback on pre-existing files; zip creation stages exclusively with a `.zip` suffix.
- Cached `FindFirstFileExW`/`FindNextFileW`/`FindClose` pointers in `fs/win_walk.v`, `strings.Builder` + 32-dir LRU bound in `fs/watcher.v`, SQLite `ROLLBACK` on batch upsert errors, detached child-process handle cleanup (`spawn_detached()` + `p.close()`), and live progress reporting on cross-volume move fallbacks.

### Fixed
- Zip/unzip now use `upsert_journal_entry()` / `remove_journal_entry()` instead of overwriting or discarding unrelated pending transfers in the journal.
- Failed queued `copy`, `move`, `copy_dir`, and `move_dir` jobs now mark their journal entry `'failed'` instead of leaving stale `'in_progress'` banners on next launch.
- `resume_journal()` preserves the journal file when entries are terminally `'failed'` so diagnostic `error_msg` details remain inspectable until discarded.
- Switching from `--demo` to `LocalFS` now initializes `engine.journal_path` and refreshes `journal_pending`.
- `inspect_archive_verbose_line()` preserves multi-word filenames containing spaces on `< 9`-column locale outputs.
- Observable undo/redo rollback: replaced silent `provider.rename(...) or {}` with structured `RecoveryIssue` reporting exposed via `engine.recovery_issues()` and the Operations recovery banner.

## [1.2.1] - 2027-01-01

### Changed
- **Spatial is now the default startup tab:** fresh launches open directly into `SPATIAL` (while previously saved `BROWSER` sessions still restore cleanly).

### Added
- **Full keyboard & multi-select support in `SPATIAL`:** `Ctrl+A`, `Ctrl+I`, `Shift+E`, `Ctrl+C`/`X`/`V`, `Del`, `Backspace` (clears inline filter first, then navigates up), `Space` (toggle select + calculate folder size on dirs), `Arrow` / `Home` / `End` navigation synced to size-ranked pagination, and `Ctrl`/`Shift`+click tile selection.
- **Spatial multi-select visuals:** selected cards glow cyan with a corner `[x]` badge (only rendered when checked) and a `· N SEL` indicator in the header; pager hint updated to show `Ctrl+A/X/C/V · Del · type to filter`.

### Fixed
- `select_path_in_active_pane()` keeps the active pane focused when both panes show the same folder.
- `active_selected_count()`, `select_all_active()`, and `invert_selection()` now stay symmetric and report consistent counts matching the active pane badge.
- `move_spatial_selection()` now lands cleanly on the first/last item when pressing arrows/End with nothing focused.

## [1.2.0] - 2027-01-01

### Added
- **Windows OS clipboard (`CF_HDROP`) interop:** `Ctrl+C` / `Ctrl+X` publish `CF_HDROP` + `Preferred DropEffect` so files paste directly into Explorer, Discord, or VS Code, and `Ctrl+V` reads files copied/cut in Explorer right into ATLAS (while smartly recognizing ATLAS's own clipboard copy/cut).
- **Multi-file external drop:** dropping one folder/archive opens it; dropping one or more files copies them into the active pane (skipping self/already-in-folder items).
- **Native Windows OS actions:** Properties sheet (`Alt+Enter`), elevated PowerShell/app launch (`runas`), symlink creation, NTFS directory junctions (no admin required), and guarded Recycle Bin empty confirmation modal.
- **Single-instance forwarding:** launching a second `atlas.exe <folder>` forwards the path into the running window as a new tab (toggleable in config / command palette).
- **OneDrive & async WSL discovery:** adds OneDrive to Quick Access and probes WSL distros off the startup path using proper UTF-16LE decoding.
- **Live Batch Rename Builder:** `BEFORE -> AFTER` preview modal with pattern tokens (`{name}`, `{n}`, `{ext}`), Find/Replace, Regex toggle, `KEEP`/`LOWER`/`UPPER`/`TITLE` case modes, `EXT ONLY` mode, invalid-character/reserved-DOS-name rejection, and on-disk collision blocking.
- **Grouped undo/redo & 2-phase rename staging:** batch paste and batch rename now share an undo `group` with strict all-or-nothing rollback and group-boundary undo-stack trimming.
- **Selection, sort & dual-pane power tools:** `Ctrl+I` invert selection, `Shift+E` select same extension, `+`/`-` glob pattern select modal, `SortField.ext`, `SortField.count`, `folders_first` toggle, `Ctrl+=` mirror pane, `sync_panes` locked navigation, `Ctrl+W` close tab, `Ctrl+Tab`/`Ctrl+Shift+Tab` cycle tabs, `Alt+Left`/`Right`/`Up` navigation, `Ctrl+D` pin folder, and `F1` keyboard shortcuts cheat sheet.
- **Async Flat / Branch View (`Ctrl+B`) & On-Demand Folder Sizing (`Space`):** flattens nested files recursively using `display_name` (keeping `name` as the real basename) and calculates directory sizes off the UI thread.
- **Async Checksum Suite & sidecar export:** single-pass streaming MD5, SHA-1, SHA-256, and SHA-512 modal with copy buttons and `.sha256` sidecar export; SHA-256 syncs back to the Inspector for clipboard match verification.
- **Rich previews & metadata:** CSV/TSV table preview, pretty-printed JSON preview, zero-dep JPEG EXIF metadata (camera make/model, date), and async optional `ffprobe` audio/video metadata.
- **Saved Layouts / Workspaces & Per-Folder View Memory:** snapshot/restore named dual-pane layouts and remember Grid/List + sort order per folder (sanitized & deterministically sorted in `config.toml`).
- **1-click `UNDO` toast chip:** paste and batch-rename toasts include an inline `UNDO` button (plus `amber` accent color).

### Fixed
- Grid view skips inline image thumbnail decoding above 12 MB so scrolling raw photo folders stays responsive.
- Fixed Windows `tcc` compilation for `ShellExecuteExW` / `SHEmptyRecycleBinW` via dynamic `shell32.dll` loading with cached function pointers and proper `CloseHandle()` cleanup.
- Background checksum, AV metadata, WSL probe, and folder-size toast updates are now drained safely on the UI thread via `scan_mu`-guarded pending slots.
- Pressing `Enter` in Batch Rename refreshes the live preview from the current input fields instead of immediately renaming.
- Batch rename rollback now reverts already-committed renames on mid-loop failure so grouped undo/redo stays strictly all-or-nothing.
- Conflict resolution tracks an explicit `conflict_dst_dir`, and `navigate_pair()` prevents `sync_panes` from clobbering tab or layout restores.

## [1.1.0] - 2026-12-31

### Added
- **Session restore:** ATLAS remembers open workspace tabs, the active mode, per-pane grid/list view modes, and recently visited folders across launches (`Ctrl+P` opens recent folders). Session state now saves on navigation/tab/mode changes and on exit.
- **Theme accent presets:** switch the UI accent between `YELLOW`, `CYAN`, `RED`, and `GREEN` from the command palette (`Ctrl+K`); applies to highlights, focus borders, and active-row styling.
- **History Forward navigation:** new `>` buttons in both pane headers step forward through previously visited folders.
- **Quick keys:** `Ctrl+F` focuses the active pane's filter field (or the Search input in `SEARCH` mode); `Ctrl+P` opens the recent-folders dialog.
- **Rich previews:** rendered Markdown preview, hex + ASCII dump for binary files, and a unified git-diff preview when single-clicking a working-tree file in the Git Matrix.
- **Clipboard hash verification:** after computing a file's SHA-256, ATLAS compares it against any 64-hex-character SHA-256 digest on the clipboard and shows a `CLIPBOARD SHA-256 MATCH / MISMATCH` badge.
- **Conflict resolution modal:** copying/moving onto an existing file (`F5`/`F6` single or batch) now prompts with `SKIP`, `KEEP BOTH`, `OVERWRITE`, and `APPLY ALL`.
- **Toast notifications:** transient toasts for theme switches, queued transfers, and conflict resolutions.
- **Breadcrumb path editing:** clicking a pane's path bar opens the Go To Path dialog for that pane.

### Changed
- Scoped recursive search from Spatial `Tab` escalation now runs off the UI thread (results arrive via the tick loop) so large folder trees never freeze the window.
- Everything-backed searches now honor the active `SCOPE` pill, and navigating to another folder clears the scope.

### Fixed
- Restoring a saved session on `GRAPH` or `COMPARE` mode now initializes the graph context / comparison matrix at launch instead of showing an empty view.
- Startup folders are kept in the Recent list instead of being overwritten by persisted history on launch.
- Single-item `F5`/`F6` transfers now use the same conflict prompt as batch transfers, and resolving a conflict targets the original destination folder even if the other pane changed.
- Config saves are now atomic (`MoveFileExW` replace with cached function pointer), and WinINet requests fail cleanly when the HTTP status query fails.
- Scoped Everything CLI searches now pass `-path` directly to `es.exe` so global hits outside the scope folder never crowd out matching files.

## [1.0.5] - 2026-12-31

### Added
- **Spatial inline type-to-filter HUD (`SPATIAL` tab only):** start typing letters, digits, `.`, `-`, or `_` to narrow visible Spatial cards live inside a neon `FILTER: <query>_` bar with match count, `Backspace` editing, `Esc` clear, `Enter` open first match, and `Space` support while filtering (ignored on all other tabs and during shortcuts/modals/menus).
- **One-key escalation to recursive scoped `SEARCH`:** press `Tab` (or click `TAB -> RECURSIVE SEARCH`) while filtering in `SPATIAL` to jump into `SEARCH` with `global_search_input` auto-focused and the current Spatial folder locked as a recursive target root, displayed as a removable `SCOPE: <folder> (rec) ×` pill compatible with all facet filters.

## [1.0.4] - 2026-12-31

### Changed
- **Zero-subprocess updater & registry lookup on Windows:** replaced `curl.exe` and `reg.exe` calls in `app/updater.v` with direct Win32 `wininet.dll` HTTPS (`fs/win_http.v`) and `advapi32.dll` registry queries, completely eliminating console window flashes during startup, update checks, release-note fetches, and installer downloads.
- Lazy Git Matrix commit shortstats now fetch directly by commit hash (`git show --no-patch --shortstat`) via `load_git_commit_stats_for_hashes()`, making them immune to concurrent commit/rebase `--skip` shifts.
- Restored pure read-only `build_shell(state &app.AppState)` by triggering lazy Git stats fetches on snapshot completion and page/navigation events instead of during render.

### Fixed
- Guarded `request_git_stats()` with `git_stats_attempted` so failed or partial `git` shortstat calls never trigger a background retry loop.

## [1.0.3] - 2026-12-31

### Changed
- **Git Matrix opens instantly:** the initial git scan now runs `status`, `log`, `branch`, `remote` and `rev-parse` concurrently and no longer blocks on `git log --shortstat` (which stalled first paint for seconds on repositories with large initial commits); branch, working-tree and commit-timeline metadata appear right away.
- Per-commit `files / +insertions / -deletions` shortstats are now lazy-loaded in the background for the visible timeline page only and merged into the view as they arrive; paging (`< PREV` / `NEXT >`, PgUp/PgDn) fetches stats for each newly visible page on demand.

### Fixed
- **No more console window flashes:** every background process ATLAS launches (git, tar, rclone, Everything CLI, plugin host, registry query, update manifest/release-notes `curl` calls, and Explorer / "Open With" / VS Code / URL handlers) now spawns with `CREATE_NO_WINDOW`; only the user-facing installer and terminal launches remain visible.

## [1.0.2] - 2026-12-30

### Added
- **Clickable bottom-bar update notification** (`▲ UPDATE vX.Y.Z`) that lights up automatically when a newer release is detected on launch.
- **Theme-consistent cyberpunk Auto-Updater modal** with a scrollable **Markdown release notes renderer** (headings, bullets, quotes, inline code cleanup, word wrapping), install-target badge (`SETUP · <install_dir>` or `PORTABLE ZIP`), live download/SHA-256 progress, and `RECHECK` / `GITHUB` / `LATER` / `INSTALL & RESTART` buttons.

### Changed
- Clicking `INSTALL & RESTART` downloads the setup EXE, strictly verifies its SHA-256 digest, launches the installer targeting the existing `install_dir` with `/CLOSEAPPLICATIONS /FORCECLOSEAPPLICATIONS /RESTARTAPPLICATIONS`, and exits ATLAS cleanly so the in-place upgrade succeeds with zero file locks (portable installs verify and reveal the ZIP in Explorer).
- `build_release.ps1` now embeds the full Markdown section from `CHANGELOG.md` into `version.json`'s `release_notes` field (with GitHub Releases API fallback for older single-line manifests).
- `Ctrl+K → Check for ATLAS updates` and right-click `Check for Updates` now run asynchronously and open the themed Auto-Updater modal.

## [1.0.1] - 2026-12-30

### Added
- Confirmation modal before permanent deletion when Recycle Bin mode is disabled (`TRASH: PERM`), preventing accidental irreversible deletes from the `Delete` key.

### Changed
- `refresh_git_view()` now scans repositories and commit diffs asynchronously off the UI thread with request-ID guards so switching panes/repos never freezes the interface.
- `collect_child_repos()` and sibling repo discovery in Git Matrix now use single-pass `walk_dir_fast()` (`FindFirstFileExW`) instead of `os.ls()` + `os.is_dir()`.
- `disk_report_plugin.exe` is now compiled with `-prod` in release builds.
- GitHub Release workflow now extracts curated release notes from `CHANGELOG.md` for each tag.

### Fixed
- Cached `GetAsyncKeyState` pointer once in `fs/input.v`, avoiding repeated `LoadLibraryA` refcount increments on every mouse click.
- Switched Win32 minimum-size chrome calculation to `AdjustWindowRectExForDpi` (with fallback to `AdjustWindowRectEx`) for accurate window borders at high DPI scaling.
- Clarified `v1.0.0` `Delete` note: Recycle Bin restores deleted items (deletion records remain non-reversible in the Undo timeline).
- Included absolute `atlas.res` CI workflow fix (`4f67a4a`) in a tagged release.

## [1.0.0] - 2026-12-30

### Added
- **GIT MATRIX inside the GRAPH tab:** a `RELATIONS` / `GIT` segmented switch that follows the active pane folder automatically (walks up to the repo root, discovers child/sibling repos for multi-repo switching, refreshes on navigation and pane focus).
  - Flashy commit timeline with colored lane rails/nodes, `HEAD`/branch/tag badges, author, relative time, and per-commit `files / +insertions / -deletions` shortstats, with pager (`< PREV` / `NEXT >`, PgUp/PgDn, Up/Down commit stepping).
  - Branch hero chip (detached/amber), upstream tracking with `ahead/behind` sync pill, remote URL, and `STAGED / MODIFIED / UNTRACKED / CONFLICT` stat pills.
  - Working-tree panel with per-file status rows (`git status` codes) — single-click inspects, double-click opens in Browser, right-click offers open/default-app/VS Code/reveal/copy-path.
  - Commit Inspector showing the selected commit's file-level diff (`A/M/D/R` + line counts), plus Branches & Remote panel when no commit is selected; `REFRESH` re-reads git safely with `--no-optional-locks`.
  - Area-aware right-click menus for commit rows, working-tree rows, and the Git canvas.
- **Consolidated file-manager click & keyboard behavior:**
  - Single-click selects/previews, double-click opens — files launch in the OS default app (same as Explorer), folders navigate, archives open in the in-app archive browser. Applied consistently to Browser list/grid, dock tiles, Spatial tiles, Graph nodes, Search hits, and Compare rows.
  - `Enter` opens the selected item (Search hits / Compare rows open their selection too), `Delete` immediately deletes the active selection (sent to Recycle Bin when `TRASH: ON`), `Space` toggles multi-select, `Home`/`End` jump to first/last item.
  - `Ctrl+click` toggles selection and `Shift+click` range-selects list/grid rows like Windows Explorer; right-click selects the item under the cursor across Search/Compare/Git views.
- **COMPARE / SYNC MATRIX mode (`Ctrl+7`):** side-by-side Left vs Right comparison with per-row status (`SYNC`, `DIFF`, `L NEWER`, `R NEWER`, `L ONLY`, `R ONLY`), status filter chips with live counts, balance bar, per-row directional push buttons (`L>` / `<R`), bulk `PUSH L -> R` / `PUSH R -> L`, `SWAP` panes, and pagination (`< PREV` / `NEXT >` / PgUp / PgDn).
- **Go To Path modal (`Ctrl+L`):** accepts folders, files (selects in Browser), and virtual archive paths (`archive.zip::inner`).
- **Pane swap (`Ctrl+Shift+S`):** exchanges Left and Right panes in place, refreshes preview and comparison.
- **Clipboard status indicator** in the status bar (`CLIP:COPY n` / `CLIP:CUT n`).
- Area-aware right-click context menus for Compare rows and Compare workspace blank space.
- Explorer "Open in ATLAS" and CLI path arguments now navigate the launched window to the given folder/file.
- **Responsive layout:** every tab adapts to window resizes and maximization; the window enforces a 960x640 minimum client size (DPI-scaled) so the shell never collapses, and the top bar switches to a compact layout before the mode tabs would overlap.
- **Cyberpunk custom mouse cursor** inside the app window: a glowing closed-fist-with-raised-middle-finger pointer rendered from a multi-resolution `.cur` (32/48/64), applied via window chrome subclassing and loaded relative to the executable so shortcuts and Explorer launches work from any working directory.
- **Automatic update check on app open:** a single background request against the release manifest (`version.json` on the latest GitHub release, overridable via `ATLAS_REPO`); when a newer version is available the status bar surfaces it (manual check remains in the context menu / command palette `Ctrl+K`).

### Changed
- Top-bar telemetry pills now start at a wider window threshold so all seven mode tabs stay readable.

### Fixed
- Inspector quick-action hero buttons (OS Open / VS Code / Explorer / Extract / Zip / Hash) no longer overflow the hero card in the DIR view of the Browser tab.
- Custom cursor bitmaps no longer get double-scaled, clipped at the bottom edge, or misaligned at high DPI; hotspot tracks the raised fingertip across all cursor sizes.
- Release packaging and the Windows installer now ship `assets/atlas_cursor.cur` alongside the icon assets, and the version resource compiles in CI where the MSVC environment is pre-activated instead of a local `vcvars64.bat`.
- Installer/Explorer context-menu launches passing a `%1` / `%V` path argument are now opened instead of ignored.

[Unreleased]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.3.4...HEAD
[1.3.4]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.3.3...v1.3.4
[1.3.3]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.3.2...v1.3.3
[1.3.2]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.3.1...v1.3.2
[1.3.1]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.3.0...v1.3.1
[1.3.0]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.2.1...v1.3.0
[1.2.1]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.0.5...v1.1.0
[1.0.5]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.0.4...v1.0.5
[1.0.4]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.0.3...v1.0.4
[1.0.3]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.0.2...v1.0.3
[1.0.2]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.0.1...v1.0.2
[1.0.1]: https://github.com/indoctrinatedrecluse/Atlas/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/indoctrinatedrecluse/Atlas/releases/tag/v1.0.0
