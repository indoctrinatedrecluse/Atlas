module ops

import fs

fn test_undo_redo_mkdir_rename_copy() {
	mut mem := fs.new_memory_fs()
	mem.seed_file('D:/src/a.txt', 'hello-atlas', 0, 1700000000, [])
	mut eng := new_engine()

	// 1. mkdir -> undo -> redo
	j1 := eng.enqueue(.mkdir, '', 'D:/src/new_dir', .skip)
	eng.run_job_by_id(j1.id, mut mem)
	assert mem.exists('D:/src/new_dir')
	assert eng.undo_count() == 1

	eng.undo_last(mut mem) or { panic(err) }
	assert !mem.exists('D:/src/new_dir')
	assert eng.redo_count() == 1

	eng.redo_last(mut mem) or { panic(err) }
	assert mem.exists('D:/src/new_dir')

	// 2. rename -> undo -> redo
	j2 := eng.enqueue(.rename, 'D:/src/a.txt', 'D:/src/b.txt', .skip)
	eng.run_job_by_id(j2.id, mut mem)
	assert mem.exists('D:/src/b.txt')
	assert !mem.exists('D:/src/a.txt')

	eng.undo_last(mut mem) or { panic(err) }
	assert mem.exists('D:/src/a.txt')
	assert !mem.exists('D:/src/b.txt')

	eng.redo_last(mut mem) or { panic(err) }
	assert mem.exists('D:/src/b.txt')

	// 3. copy -> undo deletes copy, leaves source intact
	j3 := eng.enqueue(.copy, 'D:/src/b.txt', 'D:/src/c.txt', .skip)
	eng.run_job_by_id(j3.id, mut mem)
	assert mem.exists('D:/src/c.txt')

	eng.undo_last(mut mem) or { panic(err) }
	assert !mem.exists('D:/src/c.txt')
	assert mem.exists('D:/src/b.txt')
}
