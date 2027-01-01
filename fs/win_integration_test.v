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

fn test_windows_extract_refuses_junction_destination() {
	$if !windows {
		return
	}
	base := os.join_path(os.temp_dir(), 'atlas_win_ext_junc_${os.getpid()}')
	src_dir := os.join_path(base, 'src')
	target_dir := os.join_path(base, 'real_target')
	link_dir := os.join_path(base, 'junction_dest')
	os.mkdir_all(src_dir)!
	os.mkdir_all(target_dir)!
	defer {
		if os.exists(link_dir) {
			os.rmdir(link_dir) or {}
		}
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(src_dir, 'evil.txt'), 'would-escape')!
	zip_path := os.join_path(base, 'bundle.zip')
	create_zip_archive(src_dir, ['evil.txt'], zip_path)!
	sentinel := os.join_path(target_dir, 'keep_me.txt')
	os.write_file(sentinel, 'do-not-touch')!
	create_junction(link_dir, target_dir)!

	if _ := extract_archive_safe(zip_path, link_dir) {
		assert false, 'expected extraction into junction destination to be rejected'
	}
	assert !os.exists(os.join_path(target_dir, 'evil.txt'))
	assert os.read_file(sentinel)! == 'do-not-touch'
	for name in os.ls(base) or { []string{} } {
		assert !name.starts_with('.__atlas_ext_'), 'staging leftover: ${name}'
		assert !name.starts_with('.atlas_arc'), 'snapshot leftover: ${name}'
	}
}

fn test_windows_write_file_atomic_flush_and_overwrite() {
	$if !windows {
		return
	}
	base := os.join_path(os.temp_dir(), 'atlas_win_atomic_${os.getpid()}')
	os.mkdir_all(base)!
	defer { os.rmdir_all(base) or {} }
	target := os.join_path(base, 'state.dat')
	write_file_atomic(target, 'first-version'.bytes())!
	assert os.read_file(target)! == 'first-version'
	// Repeated atomic overwrites with different sizes leave zero orphan temps.
	for i in 0 .. 5 {
		payload := 'version-${i}-'.repeat(i * 40 + 1)
		write_file_atomic(target, payload.bytes())!
		assert os.read_file(target)! == payload
	}
	for name in os.ls(base) or { []string{} } {
		assert !name.starts_with('.atlas_tmp'), 'orphan temp file: ${name}'
	}
}

fn test_windows_os_file_lock_exclusivity_and_auto_cleanup() {
	$if !windows {
		return
	}
	base := os.join_path(os.temp_dir(), 'atlas_win_lock_${os.getpid()}')
	os.mkdir_all(base)!
	defer { os.rmdir_all(base) or {} }
	lock_path := os.join_path(base, 'transfer_journal.json.lock')
	first := try_acquire_os_lock(lock_path) or { panic('expected first lock acquire to succeed') }
	// Second concurrent acquire on the same lock path must fail cleanly.
	if _ := try_acquire_os_lock(lock_path) {
		first.release()
		assert false, 'expected second concurrent lock acquire to be rejected'
	}
	first.release()
	// FILE_FLAG_DELETE_ON_CLOSE removes the lock file on release with no stale leftovers.
	assert !os.exists(lock_path)
	reacquired := try_acquire_os_lock(lock_path) or { panic('expected reacquire after release') }
	reacquired.release()
	assert !os.exists(lock_path)
}
