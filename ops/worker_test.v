module ops

import os
import time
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

fn job_status_snapshot(eng &OperationEngine, idx int) JobStatus {
	eng.mu.lock()
	defer { eng.mu.unlock() }
	if idx < 0 || idx >= eng.jobs.len {
		return .failed
	}
	return eng.jobs[idx].status
}

fn test_worker_stop_during_large_copy_preserves_atomicity_and_journal() {
	dir := os.join_path(os.temp_dir(), 'atlas_worker_big_${os.getpid()}')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	src := os.join_path(dir, 'big.bin')
	dst := os.join_path(dir, 'big_copy.bin')
	jpath := os.join_path(dir, 'journal.json')
	payload := 'ATLAS-WORKER-STOP-BLOCK-'.repeat(1200000) // ~29MB
	os.write_file(src, payload)!
	src_hash := fs.file_sha256(src)!

	mut eng := new_engine()
	eng.journal_path = jpath
	mut local := fs.new_local_fs()
	local.use_trash = false
	mut prov := domain.FileSystemProvider(local)
	job := eng.enqueue(.copy, src, dst, .overwrite)
	assert eng.run_all_async(mut prov)
	deadline := time.now().unix_milli() + 5000
	for {
		eng.mu.lock()
		st := if eng.jobs.len > 0 { eng.jobs[0].status } else { JobStatus.failed }
		eng.mu.unlock()
		if st == .running {
			break
		}
		if st != .pending || time.now().unix_milli() >= deadline {
			break
		}
		time.sleep(1 * time.millisecond)
	}
	// Wait for the in_progress journal transition to be persisted while copy is live.
	for {
		if os.exists(jpath) {
			j := load_journal(jpath)
			if j.entries.len > 0 && j.entries[0].status == 'in_progress' {
				break
			}
		}
		if time.now().unix_milli() >= deadline {
			break
		}
		time.sleep(1 * time.millisecond)
	}
	eng.request_stop()
	assert eng.wait_for_worker(15000)
	assert !eng.is_busy()
	res := eng.jobs[0]
	assert res.status == .completed
	assert os.exists(dst)
	assert fs.file_sha256(dst)! == src_hash
	assert !os.exists('${dst}.atlas_part')
	assert !os.exists(jpath)
}

fn test_worker_stop_during_directory_traversal_copy_stays_consistent() {
	dir := os.join_path(os.temp_dir(), 'atlas_worker_dir_${os.getpid()}')
	src := os.join_path(dir, 'src')
	dst := os.join_path(dir, 'dst')
	os.mkdir_all(os.join_path(src, 'sub'))!
	defer { os.rmdir_all(dir) or {} }
	for i in 0 .. 24 {
		name := os.join_path(src, 'sub', 'f_${i}.bin')
		os.write_file(name, 'DIR-TRAVERSAL-PAYLOAD-${i}-'.repeat(20000))!
	}
	os.write_file(os.join_path(src, 'root.txt'), 'root-file')!
	jpath := os.join_path(dir, 'journal.json')
	mut lf := fs.new_local_fs()
	lf.use_trash = false
	mut vprov := domain.FileSystemProvider(lf)
	src_manifest := tree_manifest(mut vprov, src)!

	mut eng := new_engine()
	eng.journal_path = jpath
	mut local := fs.new_local_fs()
	local.use_trash = false
	mut prov := domain.FileSystemProvider(local)
	eng.enqueue(.copy, src, dst, .overwrite)
	assert eng.run_all_async(mut prov)
	deadline := time.now().unix_milli() + 5000
	for {
		eng.mu.lock()
		st := if eng.jobs.len > 0 { eng.jobs[0].status } else { JobStatus.failed }
		eng.mu.unlock()
		if st == .running {
			break
		}
		if st != .pending || time.now().unix_milli() >= deadline {
			break
		}
		time.sleep(1 * time.millisecond)
	}
	eng.request_stop()
	assert eng.wait_for_worker(15000)
	res := eng.jobs[0]
	assert res.status == .completed
	assert os.is_dir(dst)
	assert tree_manifest(mut vprov, dst)! == src_manifest
	assert !os.exists(jpath)
	for name in os.ls(dir) or { []string{} } {
		assert !name.starts_with('.__atlas_stage_'), 'staging leftover: ${name}'
		assert !name.starts_with('.__atlas_old_'), 'backup leftover: ${name}'
	}
}
