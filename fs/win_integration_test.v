module fs

import os

fn test_windows_junction_reparse_safety() {
	$if !windows {
		return
	}
	base := os.join_path(os.temp_dir(), 'atlas_win_int_${os.getpid()}')
	target_dir := os.join_path(base, 'real_target')
	link_dir := os.join_path(base, 'junction_link')
	os.mkdir_all(target_dir)!
	defer {
		if os.exists(link_dir) {
			os.rmdir(link_dir) or {}
		}
		os.rmdir_all(base) or {}
	}
	sentinel := os.join_path(target_dir, 'keep_me.txt')
	os.write_file(sentinel, 'do-not-delete')!

	msg := create_junction(link_dir, target_dir)!
	assert msg.contains('junction')
	assert os.exists(link_dir)

	// Walk must flag the NTFS junction as `is_link` so recursive ops never follow loops.
	items, _ := walk_dir_limited(base, 50)!
	mut saw_junction_as_link := false
	for it in items {
		if it.name == 'junction_link' {
			saw_junction_as_link = it.is_link
		}
	}
	assert saw_junction_as_link

	// Removing the junction must leave the real target & sentinel file untouched!
	os.rmdir(link_dir)!
	assert os.exists(sentinel)
	assert os.read_file(sentinel)! == 'do-not-delete'
}

fn test_windows_atomic_copy_refuses_missing_source() {
	$if !windows {
		return
	}
	base := os.join_path(os.temp_dir(), 'atlas_win_miss_${os.getpid()}')
	os.mkdir_all(base)!
	defer { os.rmdir_all(base) or {} }
	dst := os.join_path(base, 'out.txt')
	if _ := copy_file_resumable(os.join_path(base, 'nope.bin'), dst, '${dst}.atlas_part', fn (_ i64, _ i64) {}) {
		assert false, 'expected failure for missing source'
	}
	assert !os.exists(dst)
}
