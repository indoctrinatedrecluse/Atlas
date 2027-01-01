module fs

import os
import sync
import time

fn test_exclusive_temp_and_atomic_overwrite() {
	dir := os.join_path(os.temp_dir(), 'atlas_tmp_safety_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }

	t1 := reserve_exclusive_temp(dir, '.t')!
	t2 := reserve_exclusive_temp(dir, '.t')!
	assert t1 != t2
	assert os.exists(t1) && os.exists(t2)
	os.rm(t1) or {}
	os.rm(t2) or {}

	target := os.join_path(dir, 'doc.txt')
	write_file_atomic(target, 'old-content'.bytes())!
	assert os.read_file(target)! == 'old-content'
	write_file_atomic(target, 'new-verified-content'.bytes())!
	assert os.read_file(target)! == 'new-verified-content'
}

fn test_resumable_copy_valid_and_corrupt_part() {
	dir := os.join_path(os.temp_dir(), 'atlas_part_safety_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }

	src := os.join_path(dir, 'big.bin')
	dst := os.join_path(dir, 'dst.bin')
	part := '${dst}.atlas_part'
	payload := 'ATLAS-RESUMABLE-BLOCK-'.repeat(400)
	os.write_file(src, payload)!

	// 1. Valid prefix resume
	os.write_file(part, payload[..500])!
	h1 := copy_file_resumable(src, dst, part, fn (_ i64, _ i64) {})!
	assert os.read_file(dst)! == payload
	assert !os.exists(part)
	assert h1 == file_sha256(src)!

	// 2. Corrupt prefix is discarded and restarted safely
	os.rm(dst)!
	os.write_file(part, 'CORRUPT-BYTES'.repeat(30))!
	h2 := copy_file_resumable(src, dst, part, fn (_ i64, _ i64) {})!
	assert os.read_file(dst)! == payload
	assert !os.exists(part)
	assert h2 == h1
}

fn test_archive_trust_boundaries() {
	// Reject traversal, absolute, drive-letter, UNC, control/newline
	for bad in ['../evil.txt', 'a/../../evil.txt', 'a\\..\\..\\evil.txt', '/etc/passwd',
		'\\windows\\system32\\cmd.exe', 'C:/Windows/win.ini', 'foo\nbar.txt', 'a\x00b'] {
		if _ := validate_archive_entry_path(bad) {
			assert false, 'expected rejection for ${bad}'
		}
	}
	assert validate_archive_entry_path('folder/sub/file.txt')! == 'folder/sub/file.txt'

	// Reject symlinks, hardlinks, devices, FIFOs from tar -tvf lines
	assert_err := fn (line string) {
		if _ := inspect_archive_verbose_line(line) {
			assert false, 'expected unsafe type rejection for ${line}'
		}
	}
	assert_err('lrwxrwxrwx 0 0 0 10 Jan 01 12:00 link -> /etc/passwd')
	assert_err('hrw-r--r-- 0 0 0 10 Jan 01 12:00 hard link to target')
	assert_err('crw-rw-rw- 0 0 0 1,3 Jan 01 12:00 null')
	assert_err('prw-r--r-- 0 0 0 0 Jan 01 12:00 pipe')

	// Safe regular file passes
	rel := inspect_archive_verbose_line('-rw-r--r-- 0 0 0 123 Jan 01 12:00 docs/hello.txt')!
	assert rel == 'docs/hello.txt'
}

fn test_staged_zip_and_safe_extract_roundtrip() {
	dir := os.join_path(os.temp_dir(), 'atlas_arc_safety_${os.getpid()}')
	src_dir := os.join_path(dir, 'src')
	out_dir := os.join_path(dir, 'out')
	os.mkdir_all(src_dir)!
	defer { os.rmdir_all(dir) or {} }

	os.write_file(os.join_path(src_dir, 'alpha.txt'), 'hello atlas')!
	zip_path := os.join_path(dir, 'bundle.zip')
	create_zip_archive(src_dir, ['alpha.txt'], zip_path)!
	assert os.exists(zip_path)

	count := extract_archive_safe(zip_path, out_dir)!
	assert count == 1
	assert os.read_file(os.join_path(out_dir, 'alpha.txt'))! == 'hello atlas'
}

fn test_copy_missing_source_leaves_no_temp_files() {
	dir := os.join_path(os.temp_dir(), 'atlas_copy_leak_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }

	missing := os.join_path(dir, 'does_not_exist.bin')
	dst := os.join_path(dir, 'dst.bin')
	if _ := copy_file_resumable(missing, dst, '', fn (_ i64, _ i64) {}) {
		assert false, 'expected missing-source copy to fail'
	}
	leftovers := os.ls(dir) or { []string{} }
	assert leftovers.len == 0
	assert !os.exists(dst)
}

fn test_archive_validation_rejects_windows_hazards() {
	for bad in ['CON', 'folder/NUL.txt', 'a/COM1.log', 'trailing.', 'trailing ', 'ads.txt:stream',
		'folder/sub
file.txt', 'ab.txt'] {
		if _ := validate_archive_entry_path(bad) {
			assert false, 'expected rejection for ${bad}'
		}
	}
	// Legitimate names that merely contain reserved prefixes/dots are still allowed.
	assert validate_archive_entry_path('folder/console.txt')! == 'folder/console.txt'
	assert validate_archive_entry_path('a..b/notes.txt')! == 'a..b/notes.txt'
}

fn test_zip_creation_leaves_no_reserved_staging_orphans() {
	dir := os.join_path(os.temp_dir(), 'atlas_zip_orphan_${os.getpid()}')
	src_dir := os.join_path(dir, 'src')
	os.mkdir_all(src_dir)!
	defer { os.rmdir_all(dir) or {} }
	os.write_file(os.join_path(src_dir, 'one.txt'), '1')!
	zip_path := os.join_path(dir, 'out.zip')
	create_zip_archive(src_dir, ['one.txt'], zip_path)!
	os.write_file(os.join_path(src_dir, 'two.txt'), '2')!
	create_zip_archive(src_dir, ['two.txt'], zip_path)!
	assert os.exists(zip_path)
	for name in os.ls(dir) or { []string{} } {
		assert !name.starts_with('.atlas_zip'), 'orphaned zip staging file: ${name}'
	}
}

@[heap]
struct ExtractRaceOutcome {
mut:
	mu    sync.Mutex
	done  bool
	count int
	err   string
}

fn (mut o ExtractRaceOutcome) finish(count int, err_msg string) {
	o.mu.lock()
	o.count = count
	o.err = err_msg
	o.done = true
	o.mu.unlock()
}

fn (mut o ExtractRaceOutcome) state() (bool, int, string) {
	o.mu.lock()
	defer { o.mu.unlock() }
	return o.done, o.count, o.err
}

fn test_archive_extract_snapshot_cleanup_failure_and_replacement_race() {
	dir := os.join_path(os.temp_dir(), 'atlas_arc_snap_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	old_src := os.join_path(dir, 'old_src')
	new_src := os.join_path(dir, 'new_src')
	os.mkdir_all(old_src)!
	os.mkdir_all(new_src)!
	mut old_names := []string{}
	mut new_names := []string{}
	for i in 0 .. 40 {
		on := 'old_${i}.txt'
		nn := 'new_${i}.txt'
		os.write_file(os.join_path(old_src, on), 'OLD-${i}-'.repeat(1024))!
		os.write_file(os.join_path(new_src, nn), 'NEW-${i}-'.repeat(1024))!
		old_names << on
		new_names << nn
	}
	zip_old := os.join_path(dir, 'old.zip')
	zip_new := os.join_path(dir, 'new.zip')
	create_zip_archive(old_src, old_names, zip_old)!
	create_zip_archive(new_src, new_names, zip_new)!

	// Successful extraction cleans up both staging dir and private archive snapshot.
	out1 := os.join_path(dir, 'out1')
	cnt := extract_archive_safe(zip_old, out1)!
	assert cnt == old_names.len
	for name in os.ls(dir) or { []string{} } {
		assert !name.starts_with('.__atlas_ext_'), 'staging leftover: ${name}'
		assert !name.starts_with('.atlas_arc'), 'snapshot leftover: ${name}'
	}

	// Corrupt archive fails cleanly and leaves no staging/snapshot or destination debris.
	garbage := os.join_path(dir, 'garbage.zip')
	os.write_file(garbage, 'this is not a valid archive')!
	garbage_out := os.join_path(dir, 'garbage_out')
	if _ := extract_archive_safe(garbage, garbage_out) {
		assert false, 'expected garbage archive failure'
	}
	assert !os.exists(garbage_out)
	for name in os.ls(dir) or { []string{} } {
		assert !name.starts_with('.__atlas_ext_'), 'staging leftover after failure: ${name}'
		assert !name.starts_with('.atlas_arc'), 'snapshot leftover after failure: ${name}'
	}

	// Replacement race: swapping the archive path while extraction runs must produce one
	// complete immutable snapshot's contents, never a mix.
	race_zip := os.join_path(dir, 'race.zip')
	os.write_file(race_zip, os.read_file(zip_old)!)!
	race_out := os.join_path(dir, 'race_out')
	mut outcome := &ExtractRaceOutcome{}
	spawn fn [mut outcome, race_zip, race_out] () {
		res := extract_archive_safe(race_zip, race_out) or {
			outcome.finish(0, err.msg())
			return
		}
		outcome.finish(res, '')
	}()
	new_bytes := os.read_file(zip_new)!.bytes()
	time.sleep(2 * time.millisecond)
	for _ in 0 .. 100 {
		done, _, _ := outcome.state()
		if done {
			break
		}
		write_file_atomic(race_zip, new_bytes) or {
			time.sleep(1 * time.millisecond)
			continue
		}
		break
	}
	deadline := time.now().unix_milli() + 10000
	mut final_done := false
	mut final_count := 0
	mut final_err := ''
	for {
		final_done, final_count, final_err = outcome.state()
		if final_done || time.now().unix_milli() >= deadline {
			break
		}
		time.sleep(2 * time.millisecond)
	}
	assert final_done
	assert final_err == '', 'race extraction failed: ${final_err}'
	assert final_count == old_names.len
	files := os.ls(race_out) or { []string{} }
	assert files.len == old_names.len
	mut old_count := 0
	mut new_count := 0
	for f in files {
		if f.starts_with('old_') {
			old_count++
		} else if f.starts_with('new_') {
			new_count++
		}
	}
	assert (old_count == old_names.len && new_count == 0) || (new_count == new_names.len && old_count == 0)
	for name in os.ls(dir) or { []string{} } {
		assert !name.starts_with('.__atlas_ext_'), 'staging leftover after race: ${name}'
		assert !name.starts_with('.atlas_arc'), 'snapshot leftover after race: ${name}'
	}
}
