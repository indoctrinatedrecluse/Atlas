module fs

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

// scan_dir_stats computes real recursive size & direct item count using single-pass
// Win32 FindFirstFileExW + O(1) BFS queue cursor (never blocks the UI thread!).
pub fn scan_dir_stats(root string, max_entries int, max_ms i64) DirStats {
	sw := time.new_stopwatch()
	entry_limit := if max_entries > 0 { max_entries } else { 4000 }
	time_limit := if max_ms > 0 { max_ms } else { 250 }
	mut queue := [root]
	mut head := 0
	mut total := i64(0)
	mut direct_count := 0
	mut visited := 0
	mut truncated := false
	mut first := true
	for head < queue.len {
		if sw.elapsed().milliseconds() >= time_limit || visited >= entry_limit {
			truncated = true
			break
		}
		dir := queue[head]
		head++
		rem := entry_limit - visited
		if rem < 1 {
			truncated = true
			break
		}
		items, has_more := walk_dir_limited(dir, rem) or {
			if first {
				first = false
			}
			continue
		}
		if has_more {
			truncated = true
		}
		if first {
			direct_count = items.len
			first = false
		}
		join_base := dir.replace('\\', '/').trim_right('/')
		for it in items {
			visited++
			if visited >= entry_limit || sw.elapsed().milliseconds() >= time_limit {
				truncated = true
				break
			}
			if it.is_link {
				continue
			}
			if it.is_dir {
				if should_skip_heavy_dir(it.name) {
					truncated = true
					continue
				}
				if queue.len - head < 512 {
					queue << '${join_base}/${it.name}'
				} else {
					truncated = true
				}
			} else {
				total += it.size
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

// scan_child_dir_sizes scans immediate subfolders accurately with single-pass enumeration.
// Run this on a background thread so UI navigation stays instantaneous.
pub fn scan_child_dir_sizes(parent_path string, max_dirs int) map[string]DirStats {
	mut out := map[string]DirStats{}
	items := walk_dir_fast(parent_path) or { return out }
	join_base := if parent_path.len > 3 { parent_path.replace('\\', '/').trim_right('/') } else { parent_path.replace('\\', '/') }
	sw := time.new_stopwatch()
	mut scanned := 0
	limit := if max_dirs > 0 { max_dirs } else { 40 }
	for it in items {
		if scanned >= limit || sw.elapsed().milliseconds() >= 2500 {
			break
		}
		if !it.is_dir || it.is_link {
			continue
		}
		full := if join_base.ends_with('/') { '${join_base}${it.name}' } else { '${join_base}/${it.name}' }
		if should_skip_heavy_dir(it.name) {
			out[full] = DirStats{
				total_bytes: 0
				item_count:  0
				truncated:   true
				scanned:     true
			}
			continue
		}
		out[full] = scan_dir_stats(full, 4000, 180)
		scanned++
	}
	return out
}
