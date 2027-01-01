module ops

import os
import domain
import fs

fn test_async_worker_single_owner_and_shutdown_barrier() {
	mut mem := fs.new_demo_memory_fs()
	mut eng := new_engine()
	for i in 0 .. 12 {
		mem.write_bytes('C:/wk_src_${i}.txt', 'payload-${i}'.bytes())!
		eng.enqueue(.copy, 'C:/wk_src_${i}.txt', 'C:/wk_dst_${i}.txt', .overwrite)
	}
	mut prov := domain.FileSystemProvider(mem)
	started := eng.run_all_async(mut prov)
	assert started
	// Stop cooperatively and wait cleanly for worker exit.
	eng.request_stop()
	exited := eng.wait_for_worker(3000)
	assert exited
	assert !eng.is_busy()
}

fn test_live_localfs_auto_journal_lifecycle() {
	dir := os.join_path(os.temp_dir(), 'atlas_auto_j_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }

	src := os.join_path(dir, 'src.txt')
	dst := os.join_path(dir, 'dst.txt')
	jpath := os.join_path(dir, 'journal.json')
	os.write_file(src, 'atlas-auto-journal-data')!

	mut eng := new_engine()
	eng.journal_path = jpath
	mut local := fs.new_local_fs()
	local.use_trash = false
	mut prov := domain.FileSystemProvider(local)

	job := eng.enqueue(.copy, src, dst, .overwrite)
	res := eng.run_job_by_id(job.id, mut prov) or { panic('expected copy result') }
	assert res.status == .completed
	assert os.read_file(dst)! == 'atlas-auto-journal-data'
	// Auto-cleaned once the transfer finishes & verifies!
	assert !os.exists(jpath)
	assert !os.exists('${dst}.atlas_part')
}
