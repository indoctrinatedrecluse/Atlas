module fs

import os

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
