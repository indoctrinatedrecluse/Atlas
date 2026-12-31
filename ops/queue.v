module ops

import sync
import time
import domain
import fs

pub enum JobKind {
	copy
	move
	rename
	delete
	mkdir
}

pub fn (k JobKind) label() string {
	return match k {
		.copy { 'COPY' }
		.move { 'MOVE' }
		.rename { 'RENAME' }
		.delete { 'DELETE' }
		.mkdir { 'MKDIR' }
	}
}

pub enum JobStatus {
	pending
	running
	completed
	skipped
	cancelled
	failed
}

pub fn (s JobStatus) label() string {
	return match s {
		.pending { 'PENDING' }
		.running { 'RUNNING' }
		.completed { 'DONE' }
		.skipped { 'SKIPPED' }
		.cancelled { 'CANCELLED' }
		.failed { 'FAILED' }
	}
}

pub enum ConflictPolicy {
	skip
	overwrite
	rename_copy
}

pub struct ActivityItem {
pub:
	verb      string // 'Added', 'Modified', 'Moved', 'Copied', 'Renamed', 'Deleted'
	target    string
	detail    string
	timestamp string
	kind      JobKind
}

pub struct OperationJob {
pub mut:
	id          int
	kind        JobKind
	src_path    string
	dst_path    string
	undo_src    string
	group       int
	policy      ConflictPolicy = .skip
	status      JobStatus      = .pending
	progress    f64 // 0.0 .. 1.0
	message     string
	created_at  i64
	finished_at i64
}

@[heap]
pub struct OperationEngine {
pub mut:
	mu          sync.Mutex
	next_id     int = 1
	next_group  int = 1
	jobs        []OperationJob
	audit       []string
	activity    []ActivityItem
	undo_stack  []UndoRecord
	redo_stack  []UndoRecord
	worker_busy bool
	dirty_ui    bool
}

pub fn new_engine() OperationEngine {
	return OperationEngine{
		next_id:    1
		next_group: 1
		jobs:       []OperationJob{}
		audit:      []string{}
		activity:   []ActivityItem{}
		undo_stack: []UndoRecord{}
		redo_stack: []UndoRecord{}
	}
}

pub fn (mut e OperationEngine) new_group() int {
	e.mu.lock()
	defer { e.mu.unlock() }
	g := e.next_group
	e.next_group++
	return g
}

pub fn (mut e OperationEngine) enqueue(kind JobKind, src string, dst string, policy ConflictPolicy) OperationJob {
	return e.enqueue_internal(0, kind, src, dst, policy, '')
}

pub fn (mut e OperationEngine) enqueue_grouped(group int, kind JobKind, src string, dst string, policy ConflictPolicy) OperationJob {
	return e.enqueue_internal(group, kind, src, dst, policy, '')
}

pub fn (mut e OperationEngine) enqueue_rename_staged(group int, src string, dst string, undo_src string) OperationJob {
	return e.enqueue_internal(group, .rename, src, dst, .skip, undo_src)
}

fn (mut e OperationEngine) enqueue_internal(group int, kind JobKind, src string, dst string, policy ConflictPolicy, undo_src string) OperationJob {
	e.mu.lock()
	defer { e.mu.unlock() }
	job := OperationJob{
		id:         e.next_id
		kind:       kind
		src_path:   src
		dst_path:   dst
		undo_src:   undo_src
		group:      group
		policy:     policy
		status:     .pending
		created_at: time.now().unix()
		message:    'Queued'
	}
	e.next_id++
	e.jobs << job
	return job
}

pub fn (mut e OperationEngine) cancel(job_id int) bool {
	e.mu.lock()
	defer { e.mu.unlock() }
	for i := 0; i < e.jobs.len; i++ {
		if e.jobs[i].id == job_id && e.jobs[i].status == .pending {
			e.jobs[i].status = .cancelled
			e.jobs[i].message = 'Cancelled before execution'
			e.jobs[i].finished_at = time.now().unix()
			e.log_locked('#${job_id} CANCELLED ${e.jobs[i].src_path}')
			return true
		}
	}
	return false
}

// run_next executes the oldest pending job through the FileSystemProvider abstraction.
pub fn (mut e OperationEngine) run_next(mut provider domain.FileSystemProvider) ?OperationJob {
	mut idx := -1
	e.mu.lock()
	for i, job in e.jobs {
		if job.status == .pending {
			idx = i
			e.jobs[i].status = .running
			e.jobs[i].progress = 0.15
			break
		}
	}
	mut job := if idx >= 0 { e.jobs[idx] } else { OperationJob{} }
	e.mu.unlock()
	if idx < 0 {
		return none
	}
	return e.execute_job(idx, mut job, mut provider)
}

// run_job_by_id executes a specific pending job immediately without firing
// unrelated jobs waiting earlier in the queue (used by instant mkdir / rename).
pub fn (mut e OperationEngine) run_job_by_id(job_id int, mut provider domain.FileSystemProvider) ?OperationJob {
	mut idx := -1
	e.mu.lock()
	for i, job in e.jobs {
		if job.id == job_id && job.status == .pending {
			idx = i
			e.jobs[i].status = .running
			e.jobs[i].progress = 0.15
			break
		}
	}
	mut job := if idx >= 0 { e.jobs[idx] } else { OperationJob{} }
	e.mu.unlock()
	if idx < 0 {
		return none
	}
	return e.execute_job(idx, mut job, mut provider)
}

fn (mut e OperationEngine) execute_job(idx int, mut job OperationJob, mut provider domain.FileSystemProvider) OperationJob {
	match job.kind {
		.mkdir {
			provider.mkdir(job.dst_path) or {
				job = fail_job(job, err.msg())
				e.commit_job(idx, job, '#${job.id} FAIL MKDIR ${job.dst_path}: ${err.msg()}')
				return job
			}
			job = complete_job(job, 'Folder created')
			e.push_activity('Created', job.dst_path.all_after_last('/'), 'Directory', .mkdir)
		}
		.rename {
			if provider.exists(job.dst_path) && job.policy == .skip {
				job.status = .skipped
				job.progress = 1.0
				job.message = 'Target exists (skipped)'
				job.finished_at = time.now().unix()
			} else {
				provider.rename(job.src_path, job.dst_path) or {
					job = fail_job(job, err.msg())
					e.commit_job(idx, job, '#${job.id} FAIL RENAME ${job.src_path}: ${err.msg()}')
					return job
				}
				job = complete_job(job, 'Renamed')
				e.push_activity('Renamed', job.dst_path.all_after_last('/'), 'from ${job.src_path.all_after_last('/')}', .rename)
			}
		}
		.delete {
			provider.remove(job.src_path, true) or {
				job = fail_job(job, err.msg())
				e.commit_job(idx, job, '#${job.id} FAIL DELETE ${job.src_path}: ${err.msg()}')
				return job
			}
			job = complete_job(job, 'Removed')
			e.push_activity('Deleted', job.src_path.all_after_last('/'), job.src_path, .delete)
		}
		.copy {
			target := resolve_conflict(provider, job.dst_path, job.policy) or {
				job.status = .skipped
				job.progress = 1.0
				job.message = 'Conflict skipped'
				job.finished_at = time.now().unix()
				e.commit_job(idx, job, '#${job.id} SKIP COPY ${job.src_path} -> ${job.dst_path}')
				return job
			}
			src_stat := provider.stat(job.src_path) or {
				job = fail_job(job, err.msg())
				e.commit_job(idx, job, '#${job.id} FAIL STAT ${job.src_path}: ${err.msg()}')
				return job
			}
			if src_stat.kind == .dir {
				copied, skipped_links := copy_dir_recursive(mut provider, job.src_path, target) or {
					job = fail_job(job, err.msg())
					e.commit_job(idx, job, '#${job.id} FAIL COPY DIR ${job.src_path}: ${err.msg()}')
					return job
				}
				job.dst_path = target
				msg := if skipped_links > 0 {
					'Copied ${copied} files (${skipped_links} symlinks skipped)'
				} else {
					'Copied dir (${copied} files)'
				}
				job = complete_job(job, msg)
				e.push_activity('Copied', target.all_after_last('/'), '${copied} files', .copy)
			} else {
				if mut provider is fs.LocalFS {
					mut eng_ref := e
					job_idx := idx
					fs.copy_file_streaming(job.src_path, target, fn [mut eng_ref, job_idx] (done i64, total i64) {
						if total > 0 {
							pct := f64(done) / f64(total)
							eng_ref.mu.lock()
							if job_idx >= 0 && job_idx < eng_ref.jobs.len {
								eng_ref.jobs[job_idx].progress = pct * 0.90
							}
							eng_ref.mu.unlock()
						}
					}) or {
						job = fail_job(job, err.msg())
						e.commit_job(idx, job, '#${job.id} FAIL COPY ${job.src_path}: ${err.msg()}')
						return job
					}
				} else {
					provider.copy_file(job.src_path, target) or {
						job = fail_job(job, err.msg())
						e.commit_job(idx, job, '#${job.id} FAIL COPY ${job.src_path}: ${err.msg()}')
						return job
					}
				}
				job.dst_path = target
				job = complete_job(job, 'Copied & SHA-256 verified')
				e.push_activity('Copied', target.all_after_last('/'), domain.format_bytes(src_stat.size), .copy)
			}
		}
		.move {
			target := resolve_conflict(provider, job.dst_path, job.policy) or {
				job.status = .skipped
				job.progress = 1.0
				job.message = 'Conflict skipped'
				job.finished_at = time.now().unix()
				e.commit_job(idx, job, '#${job.id} SKIP MOVE ${job.src_path} -> ${job.dst_path}')
				return job
			}
			// Cross-volume safety: model move as copy + verify + delete if rename fails (§7.2).
			provider.rename(job.src_path, target) or {
				src_stat := provider.stat(job.src_path) or {
					job = fail_job(job, err.msg())
					e.commit_job(idx, job, '#${job.id} FAIL MOVE ${job.src_path}: ${err.msg()}')
					return job
				}
				if src_stat.kind == .dir {
					_, _ := copy_dir_recursive(mut provider, job.src_path, target) or {
						job = fail_job(job, err.msg())
						e.commit_job(idx, job, '#${job.id} FAIL MOVE DIR ${job.src_path}: ${err.msg()}')
						return job
					}
				} else {
					provider.copy_file(job.src_path, target) or {
						job = fail_job(job, err.msg())
						e.commit_job(idx, job, '#${job.id} FAIL MOVE ${job.src_path}: ${err.msg()}')
						return job
					}
				}
				provider.remove(job.src_path, true) or {
					job = fail_job(job, 'Copied, failed to remove source: ${err.msg()}')
					e.commit_job(idx, job, '#${job.id} PARTIAL MOVE ${job.src_path}: ${err.msg()}')
					return job
				}
			}
			job.dst_path = target
			job = complete_job(job, 'Moved')
			e.push_activity('Moved', target.all_after_last('/'), '-> ${domain.parent_path(target)}', .move)
		}
	}
	e.commit_job(idx, job, '#${job.id} ${job.status.label()} ${job.kind.label()} ${job.src_path}')
	return job
}

// copy_dir_recursive copies directories safely without blindly following symlinks (§7.2).
pub fn copy_dir_recursive(mut provider domain.FileSystemProvider, src_root string, dst_root string) !(int, int) {
	provider.mkdir(dst_root)!
	mut copied := 0
	mut skipped_links := 0
	entries := provider.list(src_root)!
	for entry in entries {
		child_dst := domain.normalize_join(dst_root, entry.name)
		match entry.kind {
			.symlink {
				skipped_links++
			}
			.dir {
				c, s := copy_dir_recursive(mut provider, entry.path, child_dst)!
				copied += c
				skipped_links += s
			}
			else {
				provider.copy_file(entry.path, child_dst)!
				copied++
			}
		}
	}
	return copied, skipped_links
}

pub fn (mut e OperationEngine) run_all(mut provider domain.FileSystemProvider) int {
	mut count := 0
	for {
		if _ := e.run_next(mut provider) {
			count++
		} else {
			break
		}
	}
	return count
}

// run_all_async drains pending jobs on a background thread so the UI never freezes.
pub fn (mut e OperationEngine) run_all_async(mut provider domain.FileSystemProvider) bool {
	e.mu.lock()
	if e.worker_busy {
		e.mu.unlock()
		return false
	}
	e.worker_busy = true
	e.mu.unlock()

	spawn fn (mut eng OperationEngine, mut prov domain.FileSystemProvider) {
		for {
			if _ := eng.run_next(mut prov) {
				eng.mu.lock()
				eng.dirty_ui = true
				eng.mu.unlock()
			} else {
				break
			}
		}
		eng.mu.lock()
		eng.worker_busy = false
		eng.dirty_ui = true
		eng.mu.unlock()
	}(mut e, mut provider)
	return true
}

pub fn (mut e OperationEngine) consume_dirty_ui() bool {
	e.mu.lock()
	defer { e.mu.unlock() }
	if e.dirty_ui {
		e.dirty_ui = false
		return true
	}
	return false
}

pub fn (mut e OperationEngine) pending_count() int {
	e.mu.lock()
	defer { e.mu.unlock() }
	mut n := 0
	for j in e.jobs {
		if j.status == .pending {
			n++
		}
	}
	return n
}

pub fn (mut e OperationEngine) is_busy() bool {
	e.mu.lock()
	defer { e.mu.unlock() }
	return e.worker_busy
}

fn (mut e OperationEngine) commit_job(idx int, job OperationJob, log_line string) {
	e.mu.lock()
	defer { e.mu.unlock() }
	e.jobs[idx] = job
	if job.status == .completed {
		e.undo_stack << make_undo_record(job)
		if e.undo_stack.len > 40 {
			mut cut := e.undo_stack.len - 40
			if job.group > 0 {
				for cut > 0 && e.undo_stack[cut - 1].group == job.group {
					cut--
				}
			}
			e.undo_stack = e.undo_stack[cut..].clone()
		}
		e.redo_stack = []UndoRecord{}
	}
	e.dirty_ui = true
	e.log_locked(log_line)
}

fn (mut e OperationEngine) push_activity(verb string, target string, detail string, kind JobKind) {
	e.mu.lock()
	defer { e.mu.unlock() }
	t := time.now()
	ts := '${t.hour:02d}:${t.minute:02d}'
	mut next := [ActivityItem{
		verb:      verb
		target:    target
		detail:    detail
		timestamp: ts
		kind:      kind
	}]
	next << e.activity
	if next.len > 16 {
		next = next[..16].clone()
	}
	e.activity = next
}

fn resolve_conflict(provider domain.FileSystemProvider, dst string, policy ConflictPolicy) ?string {
	if !provider.exists(dst) {
		return dst
	}
	return match policy {
		.skip { none }
		.overwrite { dst }
		.rename_copy { unique_copy_path(provider, dst) }
	}
}

fn unique_copy_path(provider domain.FileSystemProvider, dst string) string {
	dir := domain.parent_path(dst)
	name := dst.all_after_last('/')
	ext := domain.file_ext(name)
	stem := if ext.len > 0 { name[..name.len - ext.len - 1] } else { name }
	for i := 1; i < 1000; i++ {
		candidate_name := if ext.len > 0 { '${stem}_copy${i}.${ext}' } else { '${stem}_copy${i}' }
		candidate := domain.normalize_join(dir, candidate_name)
		if !provider.exists(candidate) {
			return candidate
		}
	}
	return '${dst}.copy'
}

fn complete_job(job OperationJob, msg string) OperationJob {
	return OperationJob{
		...job
		status:      .completed
		progress:    1.0
		message:     msg
		finished_at: time.now().unix()
	}
}

fn fail_job(job OperationJob, msg string) OperationJob {
	return OperationJob{
		...job
		status:      .failed
		progress:    0.0
		message:     msg
		finished_at: time.now().unix()
	}
}

fn (mut e OperationEngine) log_locked(line string) {
	t := time.now()
	e.audit << '[${t.hour:02d}:${t.minute:02d}:${t.second:02d}] ${line}'
	if e.audit.len > 200 {
		e.audit = e.audit[e.audit.len - 200..].clone()
	}
}
