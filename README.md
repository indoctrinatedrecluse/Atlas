# ATLAS

Next-generation, cyberpunk-inspired dual-pane native file manager built in **V** and **V UI**.

> **Design rule:** Useful first, spectacular second. Core filesystem logic, operations, and state live behind interfaces completely decoupled from the UI layer.

## Prerequisites

The current `vlang/ui` module (which merged `vlang/ui2` and moved the legacy API to the `ui-old` branch) requires a **recent V build (2026-12-16 / commit `3f1f4038da` or newer)** when using the custom `gg`/Sokol renderer.

1. Install V (from source or official release) and ensure `v` is on your `PATH`.
   - On Windows, the bundled MinGW 6.3.0 in `C:\MinGW\bin` is very old—use V's built-in `tcc`, MSVC Build Tools, or a modern MinGW-w64 toolchain.
2. Install the V UI module:
   ```powershell
   v install ui
   ```
   (Or clone `https://github.com/vlang/ui` and link/place it at `~/.vmodules/ui`.)

## Running ATLAS

```powershell
# Custom gg/Sokol renderer (recommended for the full cyberpunk Neon Graphite theme)
v -d ui_custom_rendering run .

# Native Windows controls renderer (great for Phase 0 side-by-side comparison)
v run .

# Launch directly on your real local drives (default!)
.\atlas.exe

# Launch in the seeded in-memory Demo sandbox
.\atlas.exe --demo
```

## Running Tests

```powershell
v test .
```

## Keyboard Shortcuts

| Key | Action |
| --- | --- |
| `Up` / `Down` | Move selection |
| `PageUp` / `PageDown` | Jump 10 rows |
| `Enter` | Open folder / symlink or preview file |
| `Backspace` | Go to parent folder |
| `Tab` | Switch active pane (`L` ↔ `R`) |
| `F5` | Queue copy selected file to opposite pane |
| `F6` | Queue move selected file to opposite pane |
| `F8` | Queue delete selected entry |

## Quick Controls in Topbar

- **Mode Tabs:** `BROWSER` · `SPATIAL` · `GRAPH` · `SEARCH` · `OPERATIONS` · `PLUGINS`
- **`DEMO FS` / `LOCAL FS`:** Toggle between seeded in-memory workspace and live local disk
- **`DOCK ON` / `DOCK OFF`:** Collapse or expand the Storage / Spatial / Graph bottom dock
- **`NEON` / `HI-CON`:** Switch between Neon Graphite and high-contrast accessible palette
- **`CMP` / `COMF`:** Toggle row density (compact vs comfortable)

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the layer map and Phase 0–1 checklist.
