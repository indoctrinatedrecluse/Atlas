# ATLAS Architecture

Aligned with [ATLAS_V_File_Manager_Project_Dossier.docx](../ATLAS_V_File_Manager_Project_Dossier.docx) (§7, §7.1, §7.2, §11).

## Layer separation

```
main.v              Entrypoint & V UI window wiring
ui_shell/           Presentation layer (zero direct filesystem calls)
  ├── theme.v       Neon Graphite + High-Contrast palettes & V UI stylesheet
  ├── layout.v      Treemap layout & box/text helpers
  ├── shell.v       Topbar, sidebar, inspector, status bar, event/key dispatch
  ├── browser.v     Dual-pane browser + collapsible bottom insight dock
  └── modes.v       Spatial, Graph, Search, Operations & Plugins views
app/
  └── state.v       Application state, selection sync, history, sorting, search
ops/
  ├── queue.v       OperationJob queue, conflict policies, audit log
  └── ops_test.v    Unit tests against MemoryFS
fs/
  ├── local.v       LocalFS provider (atomic temp-file writes, SHA-256 copy verify)
  └── memory.v      Seeded MemoryFS provider for UI design & tests
domain/
  ├── model.v       Platform-neutral models (Entry, Volume, GraphEdge, PluginManifest)
  ├── interfaces.v  FileSystemProvider, PreviewProvider, IndexProvider contracts
  ├── format.v      Byte formatting, breadcrumbs, sorting, stem-pair graph edges
  └── domain_test.v Unit tests for core domain helpers
```

## Phase 0 / 1 Checklist

- [x] Domain models & provider interfaces decoupled from UI
- [x] Safe `MemoryFS` demo provider + `LocalFS` provider
- [x] Operation queue (`copy`, `move`, `rename`, `delete`, `mkdir`) with conflict policies & audit log
- [x] Dual-pane V UI shell matching Mockup 4 (Page 4, bottom)
- [x] All 6 top-level modes wired (`BROWSER`, `SPATIAL`, `GRAPH`, `SEARCH`, `OPERATIONS`, `PLUGINS`)
- [x] Neon Graphite + High-Contrast toggle & density toggle (`CMP` / `COMF`)
- [x] Deterministic Graph mode (PBR/variant stem pairs, symlinks, size-matched duplicates)
- [x] Install V (2026-12-16+) & `vlang/ui`, compile & visually tune with `-d ui_custom_rendering`
- [x] Vector logo mark, DPI-independent file icons, gradients, glow shadows & donut chart
- [x] Visual Bezier node-and-edge Graph mode + category stacked bar in Spatial mode
- [x] Command Palette (`Ctrl+K`), New Folder (`F7`) / Rename (`F2`) modals & OS drag-and-drop (`ui.on_drop`)
- [x] Win32 `GetDiskFreeSpaceExW` live drive stats, real image preview (`ui.image`) & SHA-256 inspector button
- [x] Multi-line text wrapping fixes (`lines: 0, valign: .top`) across Inspector, Preview & Info tabs
- [x] Mouse-wheel scroll hook (`ui.on_scroll`), multi-tab bar (`+`/`x`), Grid/List toggle & glowing 3D folder cards
- [x] Recursive directory copy planner (`copy_dir_recursive`, safely skips symlinks)
- [x] Thread-safe async background worker queue (`sync.Mutex` + `spawn` + `ui.after` refresh poll)
- [x] Live Win32 CPU/RAM telemetry (`GetProcAddress` `GetSystemTimes` + `GlobalMemoryStatusEx`) with sparkline bars
- [x] Mockup-faithful widgets: `TAGS` category filter counts, Inspector `SIZE BREAKDOWN` donut + `RECENT ACTIVITY` feed, custom `+TAG` pills, mini yellow-hub Bezier Graph card
- [x] 10k-row synthetic directory benchmark in `MemoryFS` (`BENCH 10K` + `fs/bench_test.v` — **47 ms** list + sort)
- [x] Win32 Recycle Bin integration (`SHFileOperationW` via `shell32.dll` `GetProcAddress`, safe `TRASH: ON` default + `TRASH: PERM` toggle)
- [x] Built-in SQLite 3.53.4 + FTS5 `IndexProvider` (`index/sqlite_index.v` + `INDEX NOW` in `SEARCH` mode)
- [x] Archive VFS preview & extraction adapter (`fs/archive.v`, `bsdtar`/`libarchive` via arg arrays — never shell strings)
- [x] Opt-in cloud/remote adapter probe (`fs/rclone.v`) & external terminal launcher (`fs/terminal.v` — `wt.exe` / PowerShell)
- [x] Staged duplicate finder (`ops/duplicates.v` — exact size grouping → SHA-256 verification)
- [x] Out-of-process JSON plugin manifest host (`plugins/host.v`, `json2`, permission allowlist) + sample manifest (`plugins/manifests/atlas_disk_report.json`)
- [x] Persistent `.atlas/config.toml` preferences (`app/config.v`) & persistent `.atlas/atlas.db` SQLite tags + saved searches
- [x] Release packaging script (`scripts/build_release.ps1` → `dist/`, `SHA256SUMS.txt`, `RELEASE.txt`)
