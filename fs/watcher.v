module fs

// DirWatcher performs lightweight reconciliation snapshots for visible directories
// using single-pass Win32 FindFirstFileExW (zero per-file stat syscalls on ticks!).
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
	items, has_more := walk_dir_limited(path, 200) or { return '' }
	mut sorted := items.clone()
	sorted.sort_with_compare(fn (a &FastDirItem, b &FastDirItem) int {
		return if a.name < b.name { -1 } else if a.name > b.name { 1 } else { 0 }
	})
	mut total := '${sorted.len}|${if has_more { '+' } else { '=' }}|'
	for it in sorted {
		total += '${it.name}:${it.size}:${it.modified};'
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
