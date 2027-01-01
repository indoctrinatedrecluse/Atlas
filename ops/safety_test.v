module ops

import os
import domain
import fs

struct FaultyFS {
mut:
	inner             &fs.MemoryFS
	fail_copy_substr  string
	fail_remove_match string
	fail_rename_match string
}

fn (f &FaultyFS) id() string { return 'faulty' }
fn (f &FaultyFS) capabilities() domain.Capabilities { return f.inner.capabilities() }
fn (f &FaultyFS) volumes() []domain.Volume { return f.inner.volumes() }
fn (f &FaultyFS) list(path string) ![]domain.Entry { return f.inner.list(path)! }
fn (f &FaultyFS) stat(path string) !domain.Entry { return f.inner.stat(path)! }
fn (f &FaultyFS) exists(path string) bool { return f.inner.exists(path) }
fn (f &FaultyFS) read_bytes(path string, max_bytes int) ![]u8 { return f.inner.read_bytes(path, max_bytes)! }
fn (mut f FaultyFS) mkdir(path string) ! { f.inner.mkdir(path)! }
fn (mut f FaultyFS) write_bytes(path string, data []u8) ! { f.inner.write_bytes(path, data)! }

fn (mut f FaultyFS) rename(old_path string, new_path string) ! {
	if f.fail_rename_match.len > 0 && (old_path.contains(f.fail_rename_match) || new_path.contains(f.fail_rename_match)) {
		return error('injected rename failure')
	}
	f.inner.rename(old_path, new_path)!
}

fn (mut f FaultyFS) remove(path string, recursive bool) ! {
	if f.fail_remove_match.len > 0 && path.contains(f.fail_remove_match) {
		return error('injected remove failure')
	}
	f.inner.remove(path, recursive)!
}

fn (mut f FaultyFS) copy_file(src string, dst string) ! {
	if f.fail_copy_substr.len > 0 && src.contains(f.fail_copy_substr) {
		return error('injected mid-tree copy failure')
	}
	f.inner.copy_file(src, dst)!
}

fn test_staged_dir_copy_cleans_up_on_mid_failure() {
	mut mem := fs.new_demo_memory_fs()
	mem.mkdir('C:/src_tree/sub')!
	mem.write_bytes('C:/src_tree/a.txt', 'ok'.bytes())!
	mem.write_bytes('C:/src_tree/sub/fail_me.txt', 'boom'.bytes())!
	mut prov := domain.FileSystemProvider(&FaultyFS{
		inner:            mem
		fail_copy_substr: 'fail_me.txt'
	})
	if _ := copy_dir_staged(mut prov, 'C:/src_tree', 'C:/dst_tree') {
		assert false, 'expected mid-tree copy failure'
	}
	// Crucial invariant: NO partial dst_tree left behind!
	assert !prov.exists('C:/dst_tree')
}

fn test_cross_volume_move_reports_partial_status() {
	mut mem := fs.new_demo_memory_fs()
	mem.write_bytes('C:/mv_src.txt', 'important-data'.bytes())!
	mut prov := domain.FileSystemProvider(&FaultyFS{
		inner:             mem
		fail_rename_match: 'mv_dst.txt' // forces copy + verify + remove fallback
		fail_remove_match: 'mv_src.txt' // source locked after copy
	})
	mut eng := new_engine()
	job := eng.enqueue(.move, 'C:/mv_src.txt', 'C:/mv_dst.txt', .overwrite)
	res := eng.run_job_by_id(job.id, mut prov) or { panic('expected job result') }
	assert res.status == .partial
	assert prov.exists('C:/mv_dst.txt')
	assert prov.exists('C:/mv_src.txt')
	assert eng.last_recovery_issues.len == 1
}

fn test_grouped_undo_reports_rollback_failure() {
	mut mem := fs.new_demo_memory_fs()
	mem.write_bytes('C:/u/a.txt', '1'.bytes())!
	mem.write_bytes('C:/u/b.txt', '2'.bytes())!
	mut eng := new_engine()
	mut prov := domain.FileSystemProvider(mem)
	g := eng.new_group()
	j1 := eng.enqueue_grouped(g, .rename, 'C:/u/a.txt', 'C:/u/a2.txt', .overwrite)
	j2 := eng.enqueue_grouped(g, .rename, 'C:/u/b.txt', 'C:/u/b2.txt', .overwrite)
	_ = eng.run_job_by_id(j1.id, mut prov)
	_ = eng.run_job_by_id(j2.id, mut prov)

	// Force target failure during undo so rollback triggers.
	mut faulty := domain.FileSystemProvider(&FaultyFS{
		inner:             mem
		fail_rename_match: 'C:/u/a.txt'
	})
	mut undo_err := ''
	eng.undo_last(mut faulty) or { undo_err = err.msg() }
	assert undo_err.len > 0
	assert undo_err.contains('injected rename failure')
	// Both files cleanly restored back to their post-rename names.
	assert prov.exists('C:/u/a2.txt')
	assert prov.exists('C:/u/b2.txt')
}

fn test_transfer_journal_resume_copy_move_and_zip() {
	dir := os.join_path(os.temp_dir(), 'atlas_journal_test_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }

	jpath := os.join_path(dir, 'journal.json')
	src_a := os.join_path(dir, 'a.txt')
	dst_a := os.join_path(dir, 'a_copy.txt')
	src_m := os.join_path(dir, 'm.txt')
	dst_m := os.join_path(dir, 'm_moved.txt')
	zip_out := os.join_path(dir, 'resumed.zip')
	os.write_file(src_a, 'hello-resumable-copy'.repeat(20))!
	os.write_file(src_m, 'move-data-verified')!
	os.write_file('${dst_a}.atlas_part', 'hello-resumable-copy'.repeat(5))!

	// Simulate crash mid-move: copy already verified at dst_m, src_m not yet deleted.
	os.write_file(dst_m, 'move-data-verified')!
	m_hash := fs.file_sha256(src_m)!

	mut entries := [
		JournalEntry{
			kind:     'copy'
			src_path: src_a
			dst_path: dst_a
		},
		JournalEntry{
			kind:       'move'
			src_path:   src_m
			dst_path:   dst_m
			src_sha256: m_hash
			status:     'copy_verified'
		},
		JournalEntry{
			kind:      'zip'
			dst_path:  zip_out
			base_dir:  dir
			rel_names: ['a.txt']
		},
	]
	record_transfer_batch(jpath, mut entries)!
	assert load_journal(jpath).pending_count() == 3

	rep := resume_journal(jpath, fn (_ int, _ int, _ string) {})
	assert rep.failed == 0
	assert rep.completed == 3
	assert os.read_file(dst_a)! == os.read_file(src_a)!
	assert !os.exists(src_m)
	assert os.exists(dst_m)
	assert os.exists(zip_out)
	assert !os.exists(jpath) // auto-cleaned when all entries complete!
}

fn test_staged_dir_copy_overwrite_swaps_existing_destination() {
	dir := os.join_path(os.temp_dir(), 'atlas_dir_overwrite_${os.getpid()}')
	src := os.join_path(dir, 'src')
	dst := os.join_path(dir, 'dst')
	os.mkdir_all(src)!
	os.mkdir_all(dst)!
	defer { os.rmdir_all(dir) or {} }
	os.write_file(os.join_path(src, 'new.txt'), 'fresh')!
	os.write_file(os.join_path(dst, 'old.txt'), 'stale')!

	mut local := fs.new_local_fs()
	local.use_trash = false
	mut prov := domain.FileSystemProvider(local)
	rep := copy_dir_staged_replace(mut prov, src, dst, true)!
	assert rep.copied == 1
	assert rep.cleanup_error.len == 0
	assert os.read_file(os.join_path(dst, 'new.txt'))! == 'fresh'
	assert !os.exists(os.join_path(dst, 'old.txt'))
	for name in os.ls(dir) or { []string{} } {
		assert !name.starts_with('.__atlas_'), 'leftover internal dir: ${name}'
	}
	// Without replace_existing the existing destination is still rejected safely.
	if _ := copy_dir_staged_replace(mut prov, src, dst, false) {
		assert false, 'expected existing destination rejection'
	}
	assert os.read_file(os.join_path(dst, 'new.txt'))! == 'fresh'
}

fn test_journal_failed_entries_clear_pending_and_unverified_move_fails() {
	dir := os.join_path(os.temp_dir(), 'atlas_journal_fail_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	jpath := os.join_path(dir, 'journal.json')
	ghost_src := os.join_path(dir, 'ghost.txt')
	unverified_dst := os.join_path(dir, 'unverified_dst.txt')
	os.write_file(unverified_dst, 'some-other-content')!

	mut entries := [
		JournalEntry{
			kind:     'copy'
			src_path: ghost_src
			dst_path: os.join_path(dir, 'ghost_copy.txt')
		},
		JournalEntry{
			kind:     'move'
			src_path: ghost_src
			dst_path: unverified_dst
		},
	]
	record_transfer_batch(jpath, mut entries)!
	rep := resume_journal(jpath, fn (_ int, _ int, _ string) {})
	assert rep.failed == 2
	assert rep.completed == 0
	assert os.exists(unverified_dst)
	assert os.read_file(unverified_dst)! == 'some-other-content'
	// Failed entries are terminal and must not keep the recovery banner alive forever,
	// while the journal file stays on disk so diagnostics remain inspectable until discarded.
	assert os.exists(jpath)
	failed_j := load_journal(jpath)
	assert failed_j.pending_count() == 0
	assert failed_j.entries.len == 2
	assert failed_j.entries[0].status == 'failed'
	assert failed_j.entries[1].status == 'failed'
}

fn test_journal_resume_directory_entries() {
	dir := os.join_path(os.temp_dir(), 'atlas_journal_dir_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	jpath := os.join_path(dir, 'journal.json')
	src_copy := os.join_path(dir, 'src_copy')
	src_move := os.join_path(dir, 'src_move')
	dst_copy := os.join_path(dir, 'dst_copy')
	dst_move := os.join_path(dir, 'dst_move')
	os.mkdir_all(src_copy)!
	os.mkdir_all(src_move)!
	os.mkdir_all(dst_move)!
	os.write_file(os.join_path(src_copy, 'a.txt'), 'copy-dir')!
	os.write_file(os.join_path(src_move, 'b.txt'), 'move-dir')!
	os.write_file(os.join_path(dst_move, 'b.txt'), 'move-dir')!

	mut entries := [
		JournalEntry{
			kind:     'copy_dir'
			src_path: src_copy
			dst_path: dst_copy
		},
		JournalEntry{
			kind:     'move_dir'
			src_path: src_move
			dst_path: dst_move
			status:   'copy_verified'
		},
	]
	record_transfer_batch(jpath, mut entries)!
	rep := resume_journal(jpath, fn (_ int, _ int, _ string) {})
	assert rep.failed == 0
	assert rep.completed == 2
	assert os.read_file(os.join_path(dst_copy, 'a.txt'))! == 'copy-dir'
	assert os.read_file(os.join_path(dst_move, 'b.txt'))! == 'move-dir'
	assert !os.exists(src_move)
	assert !os.exists(jpath)
}
