module fs

import os
import time

pub struct DirStats {
pub:
	total_bytes i64
	item_count  int
	truncated   bool
	scanned     bool
}

fn should_skip_heavy_dir(name string) bool {
	return name in ['node_modules', '.git', 'target', '.dart_tool', '\$RECYCLE.BIN',
		'\$Recycle.Bin', 'System Volume Information', '__pycache__', '.venv', 'venv']
}

// scan_dir_stats computes real recursive size & direct item count with generous budgets
// suitable for background threads (never blocks the UI thread!).
pub fn scan_dir_stats(root string, max_entries int, max_ms i64) DirStats {
	if !os.is_dir(root) {
		return DirStats{ scanned: true }
	}
	sw := time.new_stopwatch()
	entry_limit := if max_entries > 0 { max_entries } else { 4000 }
	time_limit := if max_ms > 0 { max_ms } else { 250 }
	mut queue := [root]
	mut total := i64(0)
	mut direct_count := 0
	mut visited := 0
	mut truncated := false
	mut first := true
	for queue.len > 0 {
		if sw.elapsed().milliseconds() >= time_limit || visited >= entry_limit {
			truncated = true
			break
		}
		dir := queue[0]
		queue.delete(0)
		names := os.ls(dir) or {
			if first {
				first = false
			}
			continue
		}
		if first {
			direct_count = names.len
			first = false
		}
		for name in names {
			visited++
			if visited >= entry_limit || sw.elapsed().milliseconds() >= time_limit {
				truncated = true
				break
			}
			full := os.join_path(dir, name)
			if os.is_link(full) {
				continue
			}
			if os.is_dir(full) {
				if should_skip_heavy_dir(name) {
					truncated = true
					continue
				}
				if queue.len < 256 {
					queue << full
				} else {
					truncated = true
				}
			} else {
				total += i64(os.file_size(full))
			}
		}
	}
	return DirStats{
		total_bytes: total
		item_count:  direct_count
		truncated:   truncated
		scanned:     true
	}
}

// scan_child_dir_sizes scans immediate subfolders accurately with generous per-folder budgets.
// Run this on a background thread so UI navigation stays instantaneous.
pub fn scan_child_dir_sizes(parent_path string, max_dirs int) map[string]DirStats {
	mut out := map[string]DirStats{}
	names := os.ls(parent_path) or { return out }
	sw := time.new_stopwatch()
	mut scanned := 0
	limit := if max_dirs > 0 { max_dirs } else { 40 }
	for name in names {
		if scanned >= limit || sw.elapsed().milliseconds() >= 2500 {
			break
		}
		if should_skip_heavy_dir(name) {
			out[os.join_path(parent_path, name).replace('\\', '/')] = DirStats{
				total_bytes: 0
				item_count:  0
				truncated:   true
				scanned:     true
			}
			continue
		}
		full := os.join_path(parent_path, name).replace('\\', '/')
		if os.is_link(full) || !os.is_dir(full) {
			continue
		}
		out[full] = scan_dir_stats(full, 4000, 180)
		scanned++
	}
	return out
}
