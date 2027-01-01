# ATLAS

![V](https://img.shields.io/badge/V-0.5.x-5D41B8?style=flat-square&logo=v&logoColor=white)
![V UI](https://img.shields.io/badge/V_UI-gg_%2F_Sokol-00E5FF?style=flat-square)
![SQLite FTS5](https://img.shields.io/badge/SQLite-FTS5_%2B_WAL-003B57?style=flat-square&logo=sqlite&logoColor=white)
![Platform](https://img.shields.io/badge/Windows-x64-FCEE0A?style=flat-square&logo=windows&logoColor=black)
![Build](https://img.shields.io/badge/MSVC-x64_Release-5C2D91?style=flat-square)
![Installer](https://img.shields.io/badge/Inno_Setup-6-FF2A85?style=flat-square)
![License](https://img.shields.io/badge/License-Apache_2.0-1DE9B6?style=flat-square)

A next-generation, cyberpunk-inspired dual-pane native desktop file manager built in **V** and **V UI**.

## Project Brief

ATLAS pairs a high-contrast, translucent Neon Graphite workspace with a strictly decoupled, interface-driven core filesystem engine. Core file providers, async operations, undo/redo history, indexing, and plugin manifests operate independently from the presentation layer so the app stays responsive, testable, and safe to use on real local drives.

## Scope

- **Dual-pane browsing:** Independent tabs, Grid and List views, multi-selection checkboxes, batch operations, pattern-based batch rename, draggable splitters, clipboard cut/copy/paste with status-bar indicator, `Ctrl+L` Go To Path jumps (including `archive.zip::inner`), pane swap (`Ctrl+Shift+S`), and a feature-rich area-aware right-click context menu.
- **Standard file-manager clicks & keys:** single-click selects and previews, double-click or `Enter` opens files in the default app and drills into folders/archives, `Delete` removes the selection immediately (undoable), `Space` toggles multi-select, `Home`/`End` jump, and `Ctrl+click` / `Shift+click` handle multi-selection just like Explorer — consistently across Browser, Spatial, Graph, Search, and Compare views.
- **Visual workspace modes:** `BROWSER`, `SPATIAL` (balanced storage clusters + proportional size map), `GRAPH` (with a `RELATIONS` node-edge canvas **and** the neon `GIT` Matrix: commit timeline lanes, branches, ahead/behind, working tree status, commit diff inspector, multi-repo switching), `COMPARE` (Left vs Right sync matrix with status filters, balance bar, per-row and bulk one-way pushes), `SEARCH` (SQLite FTS5 + facet filters + duplicate scan), `OPERATIONS` (async queue + visual Undo/Redo timeline), and `PLUGINS` (capability probes & manifest allowlists).
- **In-app media & archive tools:** Pure-V image dimension parsing, syntax-highlighted code preview, `bsdtar` virtual archive browsing/extraction/zipping, Recycle Bin deletion, and SHA-256 verification.
- **Distribution & updates:** Portable ZIP, Inno Setup Windows installer (shared icon, optional Explorer integration, Control Panel entries), and SHA-256 verified in-place auto-updater via GitHub Releases.
- **Out of scope:** Built-in cloud sync daemons (delegated to optional `rclone` probing), arbitrary un-sandboxed script execution, and modifying OS system directories without explicit user action.

## Stack

| Layer | Technology |
| --- | --- |
| Language & Runtime | **V** (`0.5.x`, MSVC x64 release builds) |
| Desktop UI | **`vlang/ui`** (custom `gg`/Sokol renderer + native Windows backend) |
| Indexing & Search | **SQLite 3** with **`FTS5`** (`db.sqlite`, `-DSQLITE_ENABLE_FTS5`) |
| Archives & Shell | **`bsdtar` / `libarchive`**, Windows `Shell32` / `Kernel32` FFI, `wt.exe` / PowerShell |
| Config & Manifests | **TOML** (`.atlas/config.toml`), **JSON** (`json2`) |
| Packaging & CI | **Inno Setup 6**, **PowerShell**, **GitHub Actions** |

## Architecture

```mermaid
flowchart TB
    subgraph UI["Presentation Layer  ·  V UI / gg / Sokol"]
        SHELL["ui_shell/shell.v<br/>Topbar · Sidebar · Inspector · About · Modals"]
        BROW["ui_shell/browser.v<br/>Dual Panes · Grid/List · Multi-Select · Splitters"]
        MODES["ui_shell/modes.v<br/>Spatial · Graph · Compare · Search · Ops Timeline · Plugins"]
        EXT["context_menu.v · syntax.v · cyber_widgets.v<br/>Context Menu · Code Highlight · Vector Gauges"]
    end

    subgraph APP["Application Layer  ·  State & Orchestration"]
        STATE["app/state.v · app/actions.v<br/>Tabs · Selection · Modals · Command Palette"]
        CFG["app/config.v · app/updater.v<br/>TOML Persistence · SHA-256 Updater"]
    end

    subgraph CORE["Core Engines  ·  Pure V · Thread-Safe"]
        OPS["ops/<br/>Async Queue · Undo/Redo Stack · SHA-256 Dup Finder"]
        IDX["index/<br/>SQLite + FTS5 · Facet Filters · Tags"]
        PLG["plugins/<br/>JSON Manifests · Permission Allowlist"]
        DOM["domain/<br/>Entry · Volume · Query · Interfaces"]
    end

    subgraph FS["Providers & OS Integration  ·  Win32 / CLI"]
        LOCAL["fs/local.v · fs/memory.v<br/>LocalFS (Recycle Bin) · MemoryFS (Demo)"]
        TOOLS["fs/archive.v · fs/media_meta.v · fs/shell_actions.v<br/>bsdtar VFS · Image Headers · Explorer / VS Code"]
        TEL["fs/telemetry.v · fs/stats.v · fs/deps.v · fs/watcher.v<br/>CPU/RAM · Async Dir Scan · Import Graph · Watcher"]
    end

    UI --> APP
    APP --> OPS
    APP --> IDX
    APP --> PLG
    APP --> DOM
    OPS --> DOM
    IDX --> DOM
    PLG --> DOM
    FS -. implements .-> DOM
    APP --> FS
    OPS --> FS
```

## Reliability Model

- **Normal operation:** Fast, staged, verified, and atomic where the filesystem permits (same-volume rename moves, exclusive temp files with `FlushFileBuffers` + `MoveFileExW`, safe staged zip/unzip).
- **Interrupted operation:** Recoverable via `.atlas/transfer_journal.json` with no silent destructive continuation — sources are never deleted until destinations are verified and recorded.
- **Sudden power loss:** Best-effort recovery for a fast personal file manager, not a database-grade durability guarantee. Failed or recovery-needed states are always reported honestly.
