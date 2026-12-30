module ops

import fs

fn test_copy_and_conflict_policies() {
	mut mem := fs.new_memory_fs()
	mem.seed_file('D:/src/hello.txt', 'atlas-payload', 0, 1700000000, [])
	mut engine := new_engine()

	engine.enqueue(.copy, 'D:/src/hello.txt', 'D:/dst/hello.txt', .skip)
	job1 := engine.run_next(mut mem) or { panic('expected job1') }
	assert job1.status == .completed
	assert mem.exists('D:/dst/hello.txt')

	engine.enqueue(.copy, 'D:/src/hello.txt', 'D:/dst/hello.txt', .skip)
	job2 := engine.run_next(mut mem) or { panic('expected job2') }
	assert job2.status == .skipped

	engine.enqueue(.copy, 'D:/src/hello.txt', 'D:/dst/hello.txt', .rename_copy)
	job3 := engine.run_next(mut mem) or { panic('expected job3') }
	assert job3.status == .completed
	assert mem.exists('D:/dst/hello_copy1.txt')
}

fn test_cancel_pending_job() {
	mut mem := fs.new_memory_fs()
	mem.seed_file('D:/src/a.txt', 'a', 0, 1700000000, [])
	mut engine := new_engine()
	j := engine.enqueue(.delete, 'D:/src/a.txt', '', .skip)
	assert engine.cancel(j.id)
	assert engine.pending_count() == 0
	assert mem.exists('D:/src/a.txt')
}

fn test_move_and_rename() {
	mut mem := fs.new_memory_fs()
	mem.seed_file('D:/src/old.v', 'module main', 0, 1700000000, [])
	mut engine := new_engine()
	engine.enqueue(.move, 'D:/src/old.v', 'D:/dst/new.v', .overwrite)
	done := engine.run_all(mut mem)
	assert done == 1
	assert !mem.exists('D:/src/old.v')
	assert mem.exists('D:/dst/new.v')
}

fn test_recursive_dir_copy_skips_symlinks() {
	mut mem := fs.new_memory_fs()
	mem.seed_dir('D:/pkg', 0, 2, 1700000000, [])
	mem.seed_file('D:/pkg/main.v', 'fn main(){}', 0, 1700000000, [])
	mem.seed_file('D:/pkg/sub/util.v', 'pub fn hi(){}', 0, 1700000000, [])
	mem.seed_symlink('D:/pkg/ext_link', 'E:/Assets', 1700000000)

	mut engine := new_engine()
	engine.enqueue(.copy, 'D:/pkg', 'D:/pkg_backup', .skip)
	job := engine.run_next(mut mem) or { panic('expected recursive copy job') }
	assert job.status == .completed
	assert mem.exists('D:/pkg_backup/main.v')
	assert mem.exists('D:/pkg_backup/sub/util.v')
	assert !mem.exists('D:/pkg_backup/ext_link')
	assert job.message.contains('1 symlinks skipped')
}
