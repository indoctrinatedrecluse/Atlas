module ops

import os
import domain
import fs

fn test_glob_match() {
	assert domain.glob_match('*.png', 'hero.PNG')
	assert domain.glob_match('*.png', 'shot.png')
	assert !domain.glob_match('*.png', 'shot.jpg')
	assert domain.glob_match('file_?.txt', 'file_3.txt')
	assert !domain.glob_match('file_?.txt', 'file_30.txt')
	assert domain.glob_match('*', 'anything')
}

fn test_sort_ext_count_and_folders_first() {
	mut entries := [
		domain.Entry{ name: 'z_file.aaa', kind: .file, extension: 'aaa', size: 10 },
		domain.Entry{ name: 'a_dir', kind: .dir, item_count: 5 },
		domain.Entry{ name: 'b_file.zzz', kind: .file, extension: 'zzz', size: 20 },
	]
	domain.sort_entries_with_options(mut entries, .ext, .asc, true)
	assert entries[0].name == 'a_dir'
	assert entries[1].name == 'z_file.aaa'
	assert entries[2].name == 'b_file.zzz'

	domain.sort_entries_with_options(mut entries, .name, .asc, false)
	assert entries[0].name == 'a_dir'
	assert entries[1].name == 'b_file.zzz'
	assert entries[2].name == 'z_file.aaa'

	domain.sort_entries_with_options(mut entries, .count, .desc, false)
	assert entries[0].name == 'a_dir'
}

fn test_batch_rename_preview_and_collision() {
	entries := [
		domain.Entry{ path: 'C:/a/Foo Bar.PNG', name: 'Foo Bar.PNG', kind: .file, extension: 'png' },
		domain.Entry{ path: 'C:/a/Baz.PNG', name: 'Baz.PNG', kind: .file, extension: 'png' },
	]
	pvs := preview_batch_rename(entries, BatchRenameRule{
		pattern:       'shot_{n}'
		case_mode:     'lower'
		counter_start: 1
		counter_pad:   2
	})
	assert pvs.len == 2
	assert pvs[0].new_name == 'shot_01.png'
	assert pvs[1].new_name == 'shot_02.png'
	assert !pvs[0].collision

	// Collision check when find/replace collapses two files to the same name
	dups := preview_batch_rename(entries, BatchRenameRule{
		find:    'Foo Bar'
		replace: 'Baz'
	})
	assert dups[0].new_name == 'Baz.PNG'
	assert dups[1].new_name == 'Baz.PNG'
	assert dups[0].collision
	assert dups[1].collision

	// Static literal pattern auto-numbers safely when no token is provided
	lit := preview_batch_rename(entries, BatchRenameRule{
		pattern: 'clip'
	})
	assert lit[0].new_name == 'clip_01.PNG'
	assert lit[1].new_name == 'clip_02.PNG'

	// Find/replace + ext_only
	exts := preview_batch_rename(entries, BatchRenameRule{
		find:      'PNG'
		replace:   'webp'
		ext_only:  true
		case_mode: 'lower'
	})
	assert exts[0].new_name == 'Foo Bar.webp'
	assert exts[1].new_name == 'Baz.webp'

	// Windows reserved device names and trailing dots are rejected as collisions
	resv := preview_batch_rename([entries[0]], BatchRenameRule{
		pattern: 'CON.{ext}'
	})
	assert resv[0].collision
	assert !resv[0].changed

	trail := preview_batch_rename([entries[0]], BatchRenameRule{
		pattern: '{name}.{ext}.'
	})
	assert trail[0].collision
}

fn test_batch_rename_invalid_regex_and_names() {
	bad := BatchRenameRule{
		use_regex: true
		find:      '['
		replace:   'x'
	}
	assert batch_rule_error(bad).len > 0
	good := BatchRenameRule{
		use_regex: true
		find:      '[0-9]+'
		replace:   'n'
	}
	assert batch_rule_error(good).len == 0
	entry := [domain.Entry{ path: 'C:/a/a1.txt', name: 'a1.txt', kind: .file, extension: 'txt' }]
	pvs := preview_batch_rename_checked(entry, good, false)
	assert pvs[0].new_name == 'an.txt'
	assert !pvs[0].collision

	// Separators in generated names must be flagged as collisions.
	slash := preview_batch_rename_checked(entry, BatchRenameRule{
		find:    'a1'
		replace: 'a/b'
	}, false)
	assert slash[0].new_name == 'a/b.txt'
	assert slash[0].collision
	assert !slash[0].changed
}

fn test_batch_rename_disk_collision() {
	tmp_dir := os.join_path(os.temp_dir(), 'atlas_br_disk_test')
	os.mkdir_all(tmp_dir)!
	defer {
		os.rmdir_all(tmp_dir) or {}
	}
	a_path := os.join_path(tmp_dir, 'a.txt')
	b_path := os.join_path(tmp_dir, 'b.txt')
	os.write_file(a_path, 'a')!
	os.write_file(b_path, 'b')!
	entries := [domain.Entry{
		path:      a_path.replace('\\', '/')
		name:      'a.txt'
		kind:      .file
		extension: 'txt'
	}]
	rule := BatchRenameRule{
		find:    'a'
		replace: 'b'
	}
	with_disk := preview_batch_rename_checked(entries, rule, true)
	assert with_disk[0].new_name == 'b.txt'
	assert with_disk[0].collision
	pure := preview_batch_rename_checked(entries, rule, false)
	assert pure[0].new_name == 'b.txt'
	assert !pure[0].collision
}

fn test_grouped_swap_rename_undo_redo() {
	mut mem := fs.new_memory_fs()
	mem.seed_file('D:/src/a.txt', 'AAA', 0, 0, [])
	mem.seed_file('D:/src/b.txt', 'BBB', 0, 0, [])
	mut eng := new_engine()
	group := eng.new_group()
	mem.rename('D:/src/a.txt', 'D:/src/t1') or { panic(err) }
	mem.rename('D:/src/b.txt', 'D:/src/t2') or { panic(err) }
	j1 := eng.enqueue_rename_staged(group, 'D:/src/t1', 'D:/src/b.txt', 'D:/src/a.txt')
	r1 := eng.run_job_by_id(j1.id, mut mem) or { panic('job1 missing') }
	assert r1.status == .completed
	j2 := eng.enqueue_rename_staged(group, 'D:/src/t2', 'D:/src/a.txt', 'D:/src/b.txt')
	r2 := eng.run_job_by_id(j2.id, mut mem) or { panic('job2 missing') }
	assert r2.status == .completed
	assert mem.read_bytes('D:/src/b.txt', 10)! == 'AAA'.bytes()
	assert mem.read_bytes('D:/src/a.txt', 10)! == 'BBB'.bytes()

	eng.undo_last(mut mem) or { panic(err) }
	assert mem.exists('D:/src/a.txt') && mem.exists('D:/src/b.txt')
	assert mem.read_bytes('D:/src/a.txt', 10)! == 'AAA'.bytes()
	assert mem.read_bytes('D:/src/b.txt', 10)! == 'BBB'.bytes()

	eng.redo_last(mut mem) or { panic(err) }
	assert mem.read_bytes('D:/src/b.txt', 10)! == 'AAA'.bytes()
	assert mem.read_bytes('D:/src/a.txt', 10)! == 'BBB'.bytes()
}

fn test_checksum_suite_and_sidecar() {
	tmp := os.join_path(os.temp_dir(), 'atlas_cs_test.txt')
	os.write_file(tmp, 'atlas')!
	defer {
		os.rm(tmp) or {}
		os.rm('${tmp}.sha256') or {}
	}
	cs := compute_checksums(tmp)!
	assert cs.md5.len == 32
	assert cs.sha1.len == 40
	assert cs.sha256.len == 64
	assert cs.sha512.len == 128
	sidecar := write_sha256_sidecar(tmp, cs.sha256)!
	assert os.exists(sidecar)
	txt := os.read_file(sidecar)!
	assert txt.starts_with(cs.sha256)
}
