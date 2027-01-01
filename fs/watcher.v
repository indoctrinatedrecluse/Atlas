module fs

import strings

const watcher_max_snapshots = 32

// DirWatcher performs lightweight reconciliation snapshots for visible directories
// using single-pass Win32 FindFirstFileExW (zero per-file stat syscalls on ticks!).
pub struct DirWatcher {
mut:
	snapshots map[string]string
	order     []string
}

pub fn new_watcher() DirWatcher {
	return DirWatcher{
		snapshots: map[string]string{}
		order:     []string{}
	}
}

fn dir_fingerprint(path string) string {
	items, has_more := walk_dir_limited(path, 200) or { return '' }
	mut sorted := items.clone()
	sorted.sort_with_compare(fn (a &FastDirItem, b &FastDirItem) int {
		return if a.name < b.name { -1 } else if a.name > b.name { 1 } else { 0 }
	})
	mut total := strings.new_builder(1024)
	total.write_string('${sorted.len}|${if has_more { '+' } else { '=' }}|')
	for it in sorted {
		total.write_string('${it.name}:${it.size}:${it.modified};')
	}
	return total.str()
}

// check_changed returns true if a watched local directory's contents changed since last check.
pub fn (mut w DirWatcher) check_changed(path string) bool {
	if path.len == 0 {
		return false
	}
	fp := dir_fingerprint(path)
	if fp.len == 0 {
		return false
	}
	if prev := w.snapshots[path] {
		if prev != fp {
			w.snapshots[path] = fp
			return true
		}
		return false
	}
	if w.snapshots.len >= watcher_max_snapshots && w.order.len > 0 {
		oldest := w.order[0]
		w.order = w.order[1..].clone()
		w.snapshots.delete(oldest)
	}
	w.snapshots[path] = fp
	w.order << path
	return false
}
