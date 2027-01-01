module ops

import os
import domain
import fs

struct FaultyFS {
mut:
	inner                &fs.MemoryFS
	fail_copy_substr     string
	fail_remove_match    string
	fail_rename_match    string
	fail_rename_old_any  []string
	fail_rename_new_any  []string
	fail_rename_skip     int
	tamper_copy_substr   string
	tamper_copy_payload  string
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
	mut matched := f.fail_rename_match.len > 0 && (old_path.contains(f.fail_rename_match) || new_path.contains(f.fail_rename_match))
	for pat in f.fail_rename_old_any {
		if pat.len > 0 && old_path.contains(pat) {
			matched = true
		}
	}
	for pat in f.fail_rename_new_any {
		if pat.len > 0 && new_path.contains(pat) {
			matched = true
		}
	}
	if matched {
		if f.fail_rename_skip > 0 {
			f.fail_rename_skip--
		} else {
			return error('injected rename failure')
		}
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
	if f.tamper_copy_substr.len > 0 && src.contains(f.tamper_copy_substr) {
		f.inner.write_bytes(dst, f.tamper_copy_payload.bytes())!
	}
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

fn find_file_with_content(mut prov domain.FileSystemProvider, dir string, want string) bool {
	entries := prov.list(dir) or { []domain.Entry{} }
	for e in entries {
		if e.kind == .file {
			data := prov.read_bytes(e.path, 0) or { []u8{} }
			if data.bytestr() == want {
				return true
			}
		} else if e.kind == .dir {
			if find_file_with_content(mut prov, e.path, want) {
				return true
			}
		}
	}
	return false
}

fn test_grouped_rename_fault_matrix_undo_and_redo() {
	cases := ['initial_staging', 'first_commit', 'later_commit', 'rollback_committed', 'restore_staged']
	for undo_case in [true, false] {
		for c in cases {
			mut mem := fs.new_demo_memory_fs()
			mem.write_bytes('C:/u/a.txt', 'A'.bytes())!
			mem.write_bytes('C:/u/b.txt', 'B'.bytes())!
			mut eng := new_engine()
			mut prov := domain.FileSystemProvider(mem)
			g := eng.new_group()
			j1 := eng.enqueue_grouped(g, .rename, 'C:/u/a.txt', 'C:/u/a2.txt', .overwrite)
			j2 := eng.enqueue_grouped(g, .rename, 'C:/u/b.txt', 'C:/u/b2.txt', .overwrite)
			_ = eng.run_job_by_id(j1.id, mut prov)
			_ = eng.run_job_by_id(j2.id, mut prov)
			if !undo_case {
				eng.undo_last(mut prov) or { panic(err) }
			}
			cur_a := if undo_case { 'C:/u/a2.txt' } else { 'C:/u/a.txt' }
			cur_b := if undo_case { 'C:/u/b2.txt' } else { 'C:/u/b.txt' }
			tgt_a := if undo_case { 'C:/u/a.txt' } else { 'C:/u/a2.txt' }
			tgt_b := if undo_case { 'C:/u/b.txt' } else { 'C:/u/b2.txt' }
			// Undo pops records in reverse enqueue order (b then a); redo pops (a then b).
			first_cur := if undo_case { cur_b } else { cur_a }
			second_cur := if undo_case { cur_a } else { cur_b }
			first_tgt := if undo_case { tgt_b } else { tgt_a }
			second_tgt := if undo_case { tgt_a } else { tgt_b }
			mut faulty := &FaultyFS{
				inner: mem
			}
			match c {
				'initial_staging' {
					faulty.fail_rename_old_any = [first_cur]
				}
				'first_commit' {
					faulty.fail_rename_new_any = [first_tgt]
				}
				'later_commit' {
					faulty.fail_rename_new_any = [second_tgt]
				}
				'rollback_committed' {
					faulty.fail_rename_new_any = [second_tgt]
					faulty.fail_rename_old_any = [first_tgt]
				}
				'restore_staged' {
					faulty.fail_rename_new_any = [second_tgt, first_cur]
				}
				else {}
			}
			mut fprov := domain.FileSystemProvider(faulty)
			mut err_msg := ''
			if undo_case {
				eng.undo_last(mut fprov) or { err_msg = err.msg() }
			} else {
				eng.redo_last(mut fprov) or { err_msg = err.msg() }
			}
			assert err_msg.contains('injected rename failure'), '${undo_case} ${c} err=${err_msg}'
			if c in ['initial_staging', 'first_commit', 'later_commit'] {
				assert prov.exists(cur_a), '${undo_case} ${c} missing cur_a'
				assert prov.exists(cur_b), '${undo_case} ${c} missing cur_b'
				assert !prov.exists(tgt_a)
				assert !prov.exists(tgt_b)
				assert eng.last_recovery_issues.len == 0, '${undo_case} ${c} issues=${eng.last_recovery_issues.len}'
				assert prov.read_bytes(cur_a, 0)!.bytestr() == 'A'
				assert prov.read_bytes(cur_b, 0)!.bytestr() == 'B'
			} else if c == 'rollback_committed' {
				assert eng.last_recovery_issues.len > 0, '${undo_case} ${c}'
				assert prov.exists(first_tgt), '${undo_case} ${c} first target missing'
				assert prov.exists(second_cur), '${undo_case} ${c} second cur missing'
				assert find_file_with_content(mut prov, 'C:/u', 'A')
				assert find_file_with_content(mut prov, 'C:/u', 'B')
			} else {
				assert eng.last_recovery_issues.len > 0, '${undo_case} ${c}'
				assert prov.exists(second_cur)
				assert find_file_with_content(mut prov, 'C:/u', 'A')
				assert find_file_with_content(mut prov, 'C:/u', 'B')
			}
		}
	}
}

fn test_tree_manifest_rejects_same_size_tampered_dir_copy() {
	mut mem := fs.new_demo_memory_fs()
	mem.mkdir('C:/msrc')!
	mem.write_bytes('C:/msrc/a.txt', 'good'.bytes())!
	mut faulty := &FaultyFS{
		inner:               mem
		tamper_copy_substr:  'a.txt'
		tamper_copy_payload: 'evil'
	}
	mut prov := domain.FileSystemProvider(faulty)
	if _ := copy_dir_staged_replace(mut prov, 'C:/msrc', 'C:/mdst', false) {
		assert false, 'same-size tampered copy must fail manifest verification'
	}
	assert !prov.exists('C:/mdst')
	entries := prov.list('C:/') or { []domain.Entry{} }
	for e in entries {
		assert !e.name.starts_with('.__atlas_stage_'), 'staging leaked: ${e.name}'
	}
}

fn test_move_dir_resume_verifies_content_manifest() {
	dir := os.join_path(os.temp_dir(), 'atlas_manifest_move_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	src_ok := os.join_path(dir, 'src_ok')
	dst_ok := os.join_path(dir, 'dst_ok')
	os.mkdir_all(src_ok)!
	os.write_file(os.join_path(src_ok, 'a.txt'), 'good')!
	mut lf := fs.new_local_fs()
	lf.use_trash = false
	mut lprov := domain.FileSystemProvider(lf)
	rep := copy_dir_staged_replace(mut lprov, src_ok, dst_ok, false)!
	manifest := rep.manifest.clone()
	assert manifest.len == 1
	assert manifest[0].contains('a.txt|4|')
	assert tree_manifest(mut lprov, src_ok)! == manifest

	// Crash-recovery state where destination was tampered to same-size different bytes
	// and source is gone: manifest verification must fail instead of trusting totals.
	src_missing := os.join_path(dir, 'src_missing')
	dst_tampered := os.join_path(dir, 'dst_tampered')
	os.mkdir_all(dst_tampered)!
	os.write_file(os.join_path(dst_tampered, 'a.txt'), 'evil')!
	jpath := os.join_path(dir, 'journal.json')
	entries := [
		JournalEntry{
			kind:     'move_dir'
			src_path: src_missing
			dst_path: dst_tampered
			manifest: manifest
			status:   'copy_verified'
		},
	]
	save_journal(jpath, TransferJournal{
		entries: entries
	})!
	r := resume_journal(jpath, fn (_ int, _ int, _ string) {})
	assert r.failed == 1
	assert r.completed == 0
	assert os.read_file(os.join_path(dst_tampered, 'a.txt'))! == 'evil'
	assert os.exists(jpath)

	// When the source still exists, tampered destination is repaired by a manifest-verified recopy.
	src_repair := os.join_path(dir, 'src_repair')
	dst_repair := os.join_path(dir, 'dst_repair')
	os.mkdir_all(src_repair)!
	os.mkdir_all(dst_repair)!
	os.write_file(os.join_path(src_repair, 'a.txt'), 'good')!
	os.write_file(os.join_path(dst_repair, 'a.txt'), 'evil')!
	j2 := os.join_path(dir, 'journal2.json')
	m2 := tree_manifest(mut lprov, src_repair)!
	entries2 := [
		JournalEntry{
			kind:     'move_dir'
			src_path: src_repair
			dst_path: dst_repair
			manifest: m2
			status:   'copy_verified'
		},
	]
	save_journal(j2, TransferJournal{
		entries: entries2
	})!
	r2 := resume_journal(j2, fn (_ int, _ int, _ string) {})
	assert r2.failed == 0
	assert r2.completed == 1
	assert !os.exists(src_repair)
	assert os.read_file(os.join_path(dst_repair, 'a.txt'))! == 'good'
	assert !os.exists(j2)
}

fn test_journal_corrupt_preserved_visible_and_single_owner() {
	dir := os.join_path(os.temp_dir(), 'atlas_journal_corrupt_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	jpath := os.join_path(dir, 'journal.json')
	raw := '{not valid journal!!!'
	os.write_file(jpath, raw)!
	j := load_journal(jpath)
	assert j.corrupt
	assert j.pending_count() == 1
	assert j.load_error.len > 0
	mut checked_failed := false
	_ := load_journal_checked(jpath) or {
		checked_failed = true
		TransferJournal{}
	}
	assert checked_failed
	mut up_err := ''
	upsert_journal_entry(jpath, JournalEntry{
		kind:     'copy'
		src_path: os.join_path(dir, 's.txt')
		dst_path: os.join_path(dir, 'd.txt')
	}) or { up_err = err.msg() }
	assert up_err.len > 0
	assert os.read_file(jpath)! == raw
	rep := resume_journal(jpath, fn (_ int, _ int, _ string) {})
	assert rep.failed == 1
	assert rep.errors.len > 0
	assert rep.errors[0].contains('corrupt')
	assert os.read_file(jpath)! == raw
	discard_journal(jpath)!
	assert !os.exists(jpath)
	j2 := load_journal(jpath)
	assert !j2.corrupt
	assert j2.pending_count() == 0

	// Single-owner guard: a second resume for the same journal path is rejected.
	jpath2 := os.join_path(dir, 'journal_owner.json')
	assert acquire_journal_session(jpath2)
	rep2 := resume_journal(jpath2, fn (_ int, _ int, _ string) {})
	assert rep2.failed == 1
	assert rep2.errors.len == 1
	assert rep2.errors[0].contains('already in progress')
	release_journal_session(jpath2)
	assert acquire_journal_session(jpath2)
	release_journal_session(jpath2)
}

fn test_journal_write_failure_aborts_before_copy() {
	dir := os.join_path(os.temp_dir(), 'atlas_journal_write_fail_${os.getpid()}')
	src_file := os.join_path(dir, 's.txt')
	dst_file := os.join_path(dir, 'd.txt')
	src_dir := os.join_path(dir, 'srcdir')
	dst_dir := os.join_path(dir, 'dstdir')
	bad_journal := os.join_path(dir, 'journal_is_a_directory')
	os.mkdir_all(src_dir)!
	os.mkdir_all(bad_journal)!
	defer { os.rmdir_all(dir) or {} }
	os.write_file(src_file, 'source-data')!
	os.write_file(os.join_path(src_dir, 'a.txt'), 'dir-data')!

	mut eng := new_engine()
	eng.journal_path = bad_journal
	mut local := fs.new_local_fs()
	local.use_trash = false
	mut prov := domain.FileSystemProvider(local)
	jf := eng.enqueue(.copy, src_file, dst_file, .overwrite)
	rf := eng.run_job_by_id(jf.id, mut prov) or { panic('expected job result') }
	assert rf.status == .failed
	assert !os.exists(dst_file)
	assert os.read_file(src_file)! == 'source-data'
	jd := eng.enqueue(.copy, src_dir, dst_dir, .overwrite)
	rd := eng.run_job_by_id(jd.id, mut prov) or { panic('expected job result') }
	assert rd.status == .failed
	assert !os.exists(dst_dir)
	assert os.read_file(os.join_path(src_dir, 'a.txt'))! == 'dir-data'
}

fn test_journal_source_identity_changed_invalidates_part_and_verifies_move() {
	dir := os.join_path(os.temp_dir(), 'atlas_journal_identity_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	jpath := os.join_path(dir, 'journal.json')
	src := os.join_path(dir, 's.txt')
	dst := os.join_path(dir, 'd.txt')
	part := '${dst}.atlas_part'
	os.write_file(src, 'OLD-CONTENT-1234')!
	os.write_file(part, 'OLD-CONTENT-1234')!
	mut entries := [
		JournalEntry{
			kind:     'copy'
			src_path: src
			dst_path: dst
		},
	]
	record_transfer_batch(jpath, mut entries)!
	// Source changes (different size) after the journal snapshot: stale part must be discarded.
	os.write_file(src, 'NEW-CONTENT-IS-LONGER-THAN-BEFORE')!
	rep := resume_journal(jpath, fn (_ int, _ int, _ string) {})
	assert rep.completed == 1
	assert rep.failed == 0
	assert os.read_file(dst)! == 'NEW-CONTENT-IS-LONGER-THAN-BEFORE'
	assert !os.exists(part)
	assert !os.exists(jpath)

	// Move with stale stored hash: destination hash matches old journal hash, but source changed.
	jpath2 := os.join_path(dir, 'journal_move.json')
	src_m := os.join_path(dir, 'sm.txt')
	dst_m := os.join_path(dir, 'dm.txt')
	os.write_file(src_m, 'NEW-MOVE-CONTENT')!
	os.write_file(dst_m, 'OLD-MOVE-CONTENT')!
	old_hash := fs.file_sha256(dst_m)!
	entries2 := [
		JournalEntry{
			kind:       'move'
			src_path:   src_m
			dst_path:   dst_m
			src_sha256: old_hash
			status:     'copy_verified'
		},
	]
	save_journal(jpath2, TransferJournal{
		entries: entries2
	})!
	rep2 := resume_journal(jpath2, fn (_ int, _ int, _ string) {})
	assert rep2.completed == 1
	assert rep2.failed == 0
	assert !os.exists(src_m)
	assert os.read_file(dst_m)! == 'NEW-MOVE-CONTENT'
	assert !os.exists(jpath2)
}

fn test_resume_journal_keeps_file_when_final_done_write_fails() {
	dir := os.join_path(os.temp_dir(), 'atlas_journal_final_fail_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	jpath := os.join_path(dir, 'journal.json')
	src := os.join_path(dir, 'src.txt')
	dst := os.join_path(dir, 'dst.txt')
	os.write_file(src, 'durable-copy-data')!
	mut entries := [
		JournalEntry{
			kind:     'copy'
			src_path: src
			dst_path: dst
		},
	]
	record_transfer_batch(jpath, mut entries)!

	fail_final_done := fn (p string, j TransferJournal) ! {
		if j.entries.len > 0 && j.entries[0].status == 'done' {
			return error('injected final done persist failure')
		}
		persist_journal(p, j)!
	}
	rep := resume_journal_with_writer(jpath, fn (_ int, _ int, _ string) {}, fail_final_done)
	assert rep.failed == 1
	assert rep.completed == 0
	assert rep.errors.any(it.contains('injected final done persist failure'))
	// Crucial P1 invariant: journal MUST remain on disk with the last persisted state ('in_progress').
	assert os.exists(jpath)
	persisted := load_journal_checked(jpath)!
	assert persisted.entries.len == 1
	assert persisted.entries[0].status == 'in_progress'
	assert os.read_file(dst)! == 'durable-copy-data'
}

fn test_resume_journal_pre_destructive_move_write_failure_keeps_source() {
	dir := os.join_path(os.temp_dir(), 'atlas_journal_move_gate_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	jpath := os.join_path(dir, 'journal.json')
	src := os.join_path(dir, 'src.txt')
	dst := os.join_path(dir, 'dst.txt')
	os.write_file(src, 'precious-move-data')!
	mut entries := [
		JournalEntry{
			kind:     'move'
			src_path: src
			dst_path: dst
		},
	]
	record_transfer_batch(jpath, mut entries)!

	fail_copy_verified := fn (p string, j TransferJournal) ! {
		if j.entries.len > 0 && j.entries[0].status == 'copy_verified' {
			return error('injected pre-delete persist failure')
		}
		persist_journal(p, j)!
	}
	rep := resume_journal_with_writer(jpath, fn (_ int, _ int, _ string) {}, fail_copy_verified)
	assert rep.failed == 1
	assert rep.completed == 0
	assert rep.errors.any(it.contains('injected pre-delete persist failure'))
	// Crucial invariant: source must NOT be deleted when copy_verified wasn't durably persisted!
	assert os.exists(src)
	assert os.read_file(src)! == 'precious-move-data'
	assert os.exists(dst)
	assert os.read_file(dst)! == 'precious-move-data'
	assert os.exists(jpath)
	persisted := load_journal_checked(jpath)!
	assert persisted.entries[0].status == 'in_progress'
}
