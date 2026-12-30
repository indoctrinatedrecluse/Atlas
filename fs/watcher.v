module fs

import os

// DirWatcher performs lightweight reconciliation snapshots for visible directories
// (complementing native watchers, which can coalesce or drop events — §4).
pub struct DirWatcher {
mut:
	snapshots map[string]string
}

pub fn new_watcher() DirWatcher {
	return DirWatcher{
		snapshots: map[string]string{}
	}
}

fn dir_fingerprint(path string) string {
	if !os.is_dir(path) {
		return ''
	}
	names := os.ls(path) or { return '' }
	mut sorted := names.clone()
	sorted.sort()
	// Fast O(N) metadata fingerprint: count + sorted names + mtimes (capped for huge dirs).
	limit := if sorted.len < 200 { sorted.len } else { 200 }
	mut total := '${sorted.len}|'
	for i := 0; i < limit; i++ {
		full := os.join_path(path, sorted[i])
		total += '${sorted[i]}:${os.file_last_mod_unix(full)};'
	}
	return total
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
	w.snapshots[path] = fp
	return false
}
