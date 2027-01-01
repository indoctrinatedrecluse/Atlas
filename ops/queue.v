module ops

import os
import rand
import sync
import time
import crypto.sha256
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
	partial
	skipped
	cancelled
	failed
}

pub fn (s JobStatus) label() string {
	return match s {
		.pending { 'PENDING' }
		.running { 'RUNNING' }
		.completed { 'DONE' }
		.partial { 'PARTIAL' }
		.skipped { 'SKIPPED' }
		.cancelled { 'CANCELLED' }
		.failed { 'FAILED' }
	}
}

// OperationPlan captures validated intent before execution (decoupled from queue mechanics).
pub struct OperationPlan {
pub:
	kind     JobKind
	src_path string
	dst_path string
	policy   ConflictPolicy = .skip
}

// RecoveryIssue records an exact path requiring manual attention after partial failure/rollback.
pub struct RecoveryIssue {
pub:
	from_path string
	to_path   string
	reason    string
}

// OperationResult summarizes an executed operation including recovery details when partial.
pub struct OperationResult {
pub:
	status   JobStatus
	message  string
	dst_path string
	issues   []RecoveryIssue
}

pub struct DirCopyReport {
pub:
	copied        int
	skipped_links int
	total_bytes   i64
	manifest      []string
	cleanup_error string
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
	audit                []string
	activity             []ActivityItem
	undo_stack           []UndoRecord
	redo_stack           []UndoRecord
	last_recovery_issues []RecoveryIssue
	journal_path         string
	worker_busy          bool
	stop_requested       bool
	dirty_ui             bool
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
	if idx >= 0 {
		e.last_recovery_issues = []RecoveryIssue{}
	}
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
				use_dir_journal := e.journal_path.len > 0 && (provider is fs.LocalFS)
				if use_dir_journal {
					upsert_journal_entry(e.journal_path, JournalEntry{
						kind:     'copy_dir'
						src_path: job.src_path
						dst_path: target
						status:   'in_progress'
					}) or {
						job = fail_job(job, 'journal write failed before copy: ${err.msg()}')
						e.commit_job(idx, job, '#${job.id} FAIL COPY DIR ${job.src_path}: ${err.msg()}')
						return job
					}
				}
				rep := copy_dir_staged_replace(mut provider, job.src_path, target, job.policy == .overwrite) or {
					mut fmsg := err.msg()
					if use_dir_journal {
						upsert_journal_entry(e.journal_path, JournalEntry{
							kind:      'copy_dir'
							src_path:  job.src_path
							dst_path:  target
							status:    'failed'
							error_msg: fmsg
						}) or {
							fmsg = '${fmsg} (journal update failed: ${err.msg()})'
						}
					}
					job = fail_job(job, fmsg)
					e.commit_job(idx, job, '#${job.id} FAIL COPY DIR ${job.src_path}: ${fmsg}')
					return job
				}
				job.dst_path = target
				mut msg := if rep.skipped_links > 0 {
					'Copied ${rep.copied} files (${rep.skipped_links} symlinks skipped)'
				} else {
					'Copied & verified dir (${rep.copied} files)'
				}
				if rep.cleanup_error.len > 0 {
					msg = '${msg} (old destination cleanup pending: ${rep.cleanup_error})'
				}
				if use_dir_journal {
					remove_journal_entry(e.journal_path, 'copy_dir', job.src_path, target) or {
						msg = '${msg} (journal cleanup pending: ${err.msg()})'
					}
				}
				job = complete_job(job, msg)
				e.push_activity('Copied', target.all_after_last('/'), '${rep.copied} files', .copy)
			} else {
				if mut provider is fs.LocalFS {
					mut eng_ref := e
					job_idx := idx
					part_p := if e.journal_path.len > 0 { '${target}.atlas_part' } else { '' }
					if e.journal_path.len > 0 {
						upsert_journal_entry(e.journal_path, JournalEntry{
							kind:      'copy'
							src_path:  job.src_path
							dst_path:  target
							part_path: part_p
							status:    'in_progress'
						}) or {
							job = fail_job(job, 'journal write failed before copy: ${err.msg()}')
							e.commit_job(idx, job, '#${job.id} FAIL COPY ${job.src_path}: ${err.msg()}')
							return job
						}
					}
					mut copy_msg := ''
					fs.copy_file_resumable(job.src_path, target, part_p, fn [mut eng_ref, job_idx] (done i64, total i64) {
						if total > 0 {
							pct := f64(done) / f64(total)
							eng_ref.mu.lock()
							if job_idx >= 0 && job_idx < eng_ref.jobs.len {
								eng_ref.jobs[job_idx].progress = pct * 0.90
							}
							eng_ref.mu.unlock()
						}
					}) or {
						copy_msg = err.msg()
					}
					if copy_msg.len > 0 {
						if e.journal_path.len > 0 {
							upsert_journal_entry(e.journal_path, JournalEntry{
								kind:      'copy'
								src_path:  job.src_path
								dst_path:  target
								part_path: part_p
								status:    'failed'
								error_msg: copy_msg
							}) or {}
						}
						job = fail_job(job, copy_msg)
						e.commit_job(idx, job, '#${job.id} FAIL COPY ${job.src_path}: ${copy_msg}')
						return job
					}
					if e.journal_path.len > 0 {
						remove_journal_entry(e.journal_path, 'copy', job.src_path, target) or {
							job.dst_path = target
							job = complete_job(job, 'Copied & SHA-256 verified (journal cleanup pending: ${err.msg()})')
							e.push_activity('Copied', target.all_after_last('/'), domain.format_bytes(src_stat.size), .copy)
							e.commit_job(idx, job, '#${job.id} ${job.status.label()} ${job.kind.label()} ${job.src_path}')
							return job
						}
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
			// Cross-volume safety: stage + verify + commit + remove source (§7.2).
			provider.rename(job.src_path, target) or {
				src_stat := provider.stat(job.src_path) or {
					job = fail_job(job, err.msg())
					e.commit_job(idx, job, '#${job.id} FAIL MOVE ${job.src_path}: ${err.msg()}')
					return job
				}
				if src_stat.kind == .dir {
					use_dir_journal := e.journal_path.len > 0 && (provider is fs.LocalFS)
					if use_dir_journal {
						upsert_journal_entry(e.journal_path, JournalEntry{
							kind:     'move_dir'
							src_path: job.src_path
							dst_path: target
							status:   'in_progress'
						}) or {
							job = fail_job(job, 'journal write failed before move: ${err.msg()}')
							e.commit_job(idx, job, '#${job.id} FAIL MOVE DIR ${job.src_path}: ${err.msg()}')
							return job
						}
					}
					drep := copy_dir_staged_replace(mut provider, job.src_path, target, job.policy == .overwrite) or {
						mut fmsg := err.msg()
						if use_dir_journal {
							upsert_journal_entry(e.journal_path, JournalEntry{
								kind:      'move_dir'
								src_path:  job.src_path
								dst_path:  target
								status:    'failed'
								error_msg: fmsg
							}) or {
								fmsg = '${fmsg} (journal update failed: ${err.msg()})'
							}
						}
						job = fail_job(job, fmsg)
						e.commit_job(idx, job, '#${job.id} FAIL MOVE DIR ${job.src_path}: ${fmsg}')
						return job
					}
					if use_dir_journal {
						upsert_journal_entry(e.journal_path, JournalEntry{
							kind:     'move_dir'
							src_path: job.src_path
							dst_path: target
							manifest: drep.manifest
							status:   'copy_verified'
						}) or {
							job.dst_path = target
							job.status = .partial
							job.progress = 0.90
							job.message = 'Verified directory copy at ${target}, but journal update failed; source left intact: ${err.msg()}'
							job.finished_at = time.now().unix()
							e.mu.lock()
							e.last_recovery_issues = [
								RecoveryIssue{
									from_path: job.src_path
									to_path:   target
									reason:    'verified directory copy; journal verification write failed: ${err.msg()}'
								},
							]
							e.mu.unlock()
							e.commit_job(idx, job, '#${job.id} PARTIAL MOVE DIR ${job.src_path} -> ${target}: ${err.msg()}')
							return job
						}
					}
				} else {
					mut use_local_journal := false
					if mut provider is fs.LocalFS {
						use_local_journal = e.journal_path.len > 0
					}
					if use_local_journal {
						part_p := '${target}.atlas_part'
						upsert_journal_entry(e.journal_path, JournalEntry{
							kind:      'move'
							src_path:  job.src_path
							dst_path:  target
							part_path: part_p
							status:    'in_progress'
						}) or {
							job = fail_job(job, 'journal write failed before move: ${err.msg()}')
							e.commit_job(idx, job, '#${job.id} FAIL MOVE ${job.src_path}: ${err.msg()}')
							return job
						}
						mut eng_ref := e
						job_idx := idx
						mut copy_msg := ''
						hash := fs.copy_file_resumable(job.src_path, target, part_p, fn [mut eng_ref, job_idx] (done i64, total i64) {
							if total > 0 {
								pct := f64(done) / f64(total)
								eng_ref.mu.lock()
								if job_idx >= 0 && job_idx < eng_ref.jobs.len {
									eng_ref.jobs[job_idx].progress = pct * 0.85
								}
								eng_ref.mu.unlock()
							}
						}) or {
							copy_msg = err.msg()
							''
						}
						if copy_msg.len > 0 {
							upsert_journal_entry(e.journal_path, JournalEntry{
								kind:      'move'
								src_path:  job.src_path
								dst_path:  target
								part_path: part_p
								status:    'failed'
								error_msg: copy_msg
							}) or {}
							job = fail_job(job, copy_msg)
							e.commit_job(idx, job, '#${job.id} FAIL MOVE ${job.src_path}: ${copy_msg}')
							return job
						}
						src_confirm := fs.file_sha256(job.src_path) or { '' }
						if src_confirm.len != 64 || src_confirm != hash {
							upsert_journal_entry(e.journal_path, JournalEntry{
								kind:       'move'
								src_path:   job.src_path
								dst_path:   target
								part_path:  part_p
								src_sha256: hash
								status:     'copy_verified'
								error_msg:  'source changed during move copy; destination kept, source not removed'
							}) or {}
							job.dst_path = target
							job.status = .partial
							job.progress = 0.90
							job.message = 'Destination ${target} has earlier copy; source changed during copy and was kept'
							job.finished_at = time.now().unix()
							e.mu.lock()
							e.last_recovery_issues = [
								RecoveryIssue{
									from_path: job.src_path
									to_path:   target
									reason:    'source changed during move copy; destination kept, source not removed'
								},
							]
							e.mu.unlock()
							e.commit_job(idx, job, '#${job.id} PARTIAL MOVE ${job.src_path} -> ${target}: source changed')
							return job
						}
						upsert_journal_entry(e.journal_path, JournalEntry{
							kind:       'move'
							src_path:   job.src_path
							dst_path:   target
							part_path:  part_p
							src_sha256: hash
							status:     'copy_verified'
						}) or {
							job.dst_path = target
							job.status = .partial
							job.progress = 0.90
							job.message = 'Verified copy at ${target}, but journal update failed; source left intact: ${err.msg()}'
							job.finished_at = time.now().unix()
							e.mu.lock()
							e.last_recovery_issues = [
								RecoveryIssue{
									from_path: job.src_path
									to_path:   target
									reason:    'verified file copy; journal verification write failed: ${err.msg()}'
								},
							]
							e.mu.unlock()
							e.commit_job(idx, job, '#${job.id} PARTIAL MOVE ${job.src_path} -> ${target}: ${err.msg()}')
							return job
						}
					} else {
						provider.copy_file(job.src_path, target) or {
							job = fail_job(job, err.msg())
							e.commit_job(idx, job, '#${job.id} FAIL MOVE ${job.src_path}: ${err.msg()}')
							return job
						}
					}
				}
				remove_move_source(mut provider, job.src_path, true) or {
					job.dst_path = target
					job.status = .partial
					job.progress = 0.90
					job.message = 'Copied & verified to ${target}, failed to remove source: ${err.msg()}'
					job.finished_at = time.now().unix()
					e.mu.lock()
					e.last_recovery_issues = [
						RecoveryIssue{
							from_path: job.src_path
							to_path:   target
							reason:    'verified copy at destination; source removal failed: ${err.msg()}'
						},
					]
					e.mu.unlock()
					e.commit_job(idx, job, '#${job.id} PARTIAL MOVE ${job.src_path} -> ${target}: ${err.msg()}')
					return job
				}
				move_kind := if src_stat.kind == .dir { 'move_dir' } else { 'move' }
				mut jwarn := ''
				remove_journal_entry(e.journal_path, move_kind, job.src_path, target) or {
					jwarn = ' (journal cleanup pending: ${err.msg()})'
				}
				job.dst_path = target
				job = complete_job(job, 'Moved${jwarn}')
			}
			e.push_activity('Moved', target.all_after_last('/'), '-> ${domain.parent_path(target)}', .move)
		}
	}
	e.commit_job(idx, job, '#${job.id} ${job.status.label()} ${job.kind.label()} ${job.src_path}')
	return job
}

// copy_dir_recursive performs a staged, verified recursive directory copy (§7.2).
pub fn copy_dir_recursive(mut provider domain.FileSystemProvider, src_root string, dst_root string) !(int, int) {
	rep := copy_dir_staged(mut provider, src_root, dst_root)!
	return rep.copied, rep.skipped_links
}

fn copy_tree_into(mut provider domain.FileSystemProvider, src_root string, dst_root string) !(int, int, i64) {
	provider.mkdir(dst_root)!
	mut copied := 0
	mut skipped_links := 0
	mut total_bytes := i64(0)
	entries := provider.list(src_root)!
	for entry in entries {
		child_dst := domain.normalize_join(dst_root, entry.name)
		match entry.kind {
			.symlink {
				skipped_links++
			}
			.dir {
				c, s, b := copy_tree_into(mut provider, entry.path, child_dst)!
				copied += c
				skipped_links += s
				total_bytes += b
			}
			else {
				provider.copy_file(entry.path, child_dst)!
				copied++
				total_bytes += entry.size
			}
		}
	}
	return copied, skipped_links, total_bytes
}

fn tree_totals(provider domain.FileSystemProvider, root string) !(int, i64) {
	mut files := 0
	mut bytes := i64(0)
	entries := provider.list(root)!
	for entry in entries {
		match entry.kind {
			.symlink {}
			.dir {
				f, b := tree_totals(provider, entry.path)!
				files += f
				bytes += b
			}
			else {
				files++
				bytes += entry.size
			}
		}
	}
	return files, bytes
}

fn file_manifest_digest(mut provider domain.FileSystemProvider, path string) !(i64, string) {
	if mut provider is fs.LocalFS {
		sz := i64(os.file_size(path))
		digest := fs.file_sha256(path)!
		return sz, digest
	}
	data := provider.read_bytes(path, 0)!
	mut h := sha256.new()
	h.write(data)!
	return i64(data.len), h.sum([]).hex()
}

fn collect_tree_manifest(mut provider domain.FileSystemProvider, root string, prefix string, mut out []string) ! {
	entries := provider.list(root)!
	for entry in entries {
		rel := if prefix.len > 0 { '${prefix}/${entry.name}' } else { entry.name }
		match entry.kind {
			.symlink {}
			.dir { collect_tree_manifest(mut provider, entry.path, rel, mut out)! }
			else {
				sz, digest := file_manifest_digest(mut provider, entry.path)!
				out << '${rel.len}:${rel}|${sz}|${digest}'
			}
		}
	}
}

// tree_manifest builds a deterministic, sorted content manifest (rel path, size, SHA-256)
// so directory copy and move recovery verify exact file contents rather than aggregate totals.
pub fn tree_manifest(mut provider domain.FileSystemProvider, root string) ![]string {
	mut out := []string{}
	collect_tree_manifest(mut provider, root, '', mut out)!
	out.sort()
	return out
}

fn manifests_match(a []string, b []string) bool {
	if a.len != b.len {
		return false
	}
	for i in 0 .. a.len {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

// cleanup_internal_path removes internal staging/backup directories permanently
// (never via the user's Recycle Bin preference).
fn cleanup_internal_path(mut provider domain.FileSystemProvider, path string) string {
	if mut provider is fs.LocalFS {
		if os.is_link(path) {
			os.rm(path) or { return err.msg() }
			return ''
		}
		if os.is_dir(path) {
			os.rmdir_all(path) or { return err.msg() }
			return ''
		}
		if os.exists(path) {
			os.rm(path) or { return err.msg() }
		}
		return ''
	}
	if !provider.exists(path) {
		return ''
	}
	provider.remove(path, true) or { return err.msg() }
	return ''
}

// remove_move_source deletes the source after a verified cross-volume move copy;
// unlike a user DELETE this is always permanent, never routed to the Recycle Bin.
fn remove_move_source(mut provider domain.FileSystemProvider, path string, recursive bool) ! {
	if mut provider is fs.LocalFS {
		if os.is_link(path) {
			os.rm(path)!
			return
		}
		if os.is_dir(path) {
			if recursive {
				os.rmdir_all(path)!
			} else {
				os.rmdir(path)!
			}
			return
		}
		os.rm(path)!
		return
	}
	provider.remove(path, recursive)!
}

// copy_dir_staged copies into a unique sibling staging dir and commits safely only
// when no destination exists (never overwrites).
pub fn copy_dir_staged(mut provider domain.FileSystemProvider, src_root string, dst_root string) !DirCopyReport {
	return copy_dir_staged_replace(mut provider, src_root, dst_root, false)
}

// copy_dir_staged_replace copies into a unique sibling staging dir, verifies file count &
// total bytes, and commits to `dst_root` only after verification succeeds. When
// replace_existing is true, an existing destination is atomically swapped to a backup and
// removed only after the new tree is committed; on failure the backup is restored.
pub fn copy_dir_staged_replace(mut provider domain.FileSystemProvider, src_root string, dst_root string, replace_existing bool) !DirCopyReport {
	src_manifest := tree_manifest(mut provider, src_root) or {
		return error('failed to build source tree manifest: ${err.msg()}')
	}
	parent := domain.parent_path(dst_root)
	mut stage := ''
	for _ in 0 .. 32 {
		cand := domain.normalize_join(parent, '.__atlas_stage_${os.getpid()}_${time.now().unix_nano()}_${rand.hex(6)}')
		if !provider.exists(cand) {
			stage = cand
			break
		}
	}
	if stage.len == 0 {
		return error('could not allocate unique staging directory in ${parent}')
	}

	copied, skipped_links, src_bytes := copy_tree_into(mut provider, src_root, stage) or {
		orig := err.msg()
		cl_err := cleanup_internal_path(mut provider, stage)
		if cl_err.len > 0 {
			return error('${orig} (cleanup failed for ${stage}: ${cl_err})')
		}
		return error(orig)
	}
	dst_files, dst_bytes := tree_totals(provider, stage) or {
		orig := 'verification failed: ${err.msg()}'
		cl_err := cleanup_internal_path(mut provider, stage)
		if cl_err.len > 0 {
			return error('${orig} (cleanup failed for ${stage}: ${cl_err})')
		}
		return error(orig)
	}
	if dst_files != copied || dst_bytes != src_bytes {
		cl_err := cleanup_internal_path(mut provider, stage)
		base := 'directory copy verification mismatch (src=${copied}f/${src_bytes}B, dst=${dst_files}f/${dst_bytes}B)'
		if cl_err.len > 0 {
			return error('${base} (cleanup failed for ${stage}: ${cl_err})')
		}
		return error(base)
	}
	stage_manifest := tree_manifest(mut provider, stage) or {
		orig := 'failed to build staging tree manifest: ${err.msg()}'
		cl_err := cleanup_internal_path(mut provider, stage)
		if cl_err.len > 0 {
			return error('${orig} (cleanup failed for ${stage}: ${cl_err})')
		}
		return error(orig)
	}
	if !manifests_match(src_manifest, stage_manifest) {
		cl_err := cleanup_internal_path(mut provider, stage)
		base := 'directory copy content manifest mismatch between source and staging tree'
		if cl_err.len > 0 {
			return error('${base} (cleanup failed for ${stage}: ${cl_err})')
		}
		return error(base)
	}
	mut backup := ''
	if provider.exists(dst_root) {
		if !replace_existing {
			cl_err := cleanup_internal_path(mut provider, stage)
			base := 'destination directory already exists: ${dst_root}'
			if cl_err.len > 0 {
				return error('${base} (cleanup failed for ${stage}: ${cl_err})')
			}
			return error(base)
		}
		for _ in 0 .. 32 {
			cand := domain.normalize_join(parent, '.__atlas_old_${os.getpid()}_${time.now().unix_nano()}_${rand.hex(6)}')
			if !provider.exists(cand) {
				backup = cand
				break
			}
		}
		if backup.len == 0 {
			cl_err := cleanup_internal_path(mut provider, stage)
			return error('could not allocate backup directory in ${parent} (cleanup failed for ${stage}: ${cl_err})')
		}
		provider.rename(dst_root, backup) or {
			orig := 'could not move existing destination aside: ${err.msg()}'
			cl_err := cleanup_internal_path(mut provider, stage)
			if cl_err.len > 0 {
				return error('${orig} (cleanup failed for ${stage}: ${cl_err})')
			}
			return error(orig)
		}
	}
	provider.rename(stage, dst_root) or {
		mut orig := 'staging commit failed (${stage} -> ${dst_root}): ${err.msg()}'
		if backup.len > 0 {
			provider.rename(backup, dst_root) or {
				orig = '${orig}; restoring previous destination failed: ${err.msg()} (backup kept at ${backup})'
			}
		}
		cl_err := cleanup_internal_path(mut provider, stage)
		if cl_err.len > 0 {
			orig = '${orig} (cleanup failed for ${stage}: ${cl_err})'
		}
		return error(orig)
	}
	mut cleanup_error := ''
	if backup.len > 0 {
		cleanup_error = cleanup_internal_path(mut provider, backup)
	}
	return DirCopyReport{
		copied:        copied
		skipped_links: skipped_links
		total_bytes:   src_bytes
		manifest:      src_manifest
		cleanup_error: cleanup_error
	}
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
// Strictly enforces one execution owner per provider instance.
pub fn (mut e OperationEngine) run_all_async(mut provider domain.FileSystemProvider) bool {
	e.mu.lock()
	if e.worker_busy {
		e.mu.unlock()
		return false
	}
	e.stop_requested = false
	e.worker_busy = true
	e.last_recovery_issues = []RecoveryIssue{}
	e.mu.unlock()

	spawn fn (mut eng OperationEngine, mut prov domain.FileSystemProvider) {
		for {
			eng.mu.lock()
			stopping := eng.stop_requested
			eng.mu.unlock()
			if stopping {
				break
			}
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

// request_stop asks the active async worker to stop cleanly after the current job completes.
pub fn (mut e OperationEngine) request_stop() {
	e.mu.lock()
	e.stop_requested = true
	e.mu.unlock()
}

// wait_for_worker blocks up to `timeout_ms` for the async worker to exit cleanly on shutdown.
pub fn (mut e OperationEngine) wait_for_worker(timeout_ms int) bool {
	deadline := time.now().unix_milli() + i64(timeout_ms)
	for {
		if !e.is_busy() {
			return true
		}
		if time.now().unix_milli() >= deadline {
			return false
		}
		time.sleep(5 * time.millisecond)
	}
	return false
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

// recovery_issues returns a lock-protected copy of paths needing manual attention.
pub fn (mut e OperationEngine) recovery_issues() []RecoveryIssue {
	e.mu.lock()
	defer { e.mu.unlock() }
	return e.last_recovery_issues.clone()
}

// clear_recovery_issues clears the manual-attention list (audit log keeps history).
pub fn (mut e OperationEngine) clear_recovery_issues() {
	e.mu.lock()
	e.last_recovery_issues = []RecoveryIssue{}
	e.mu.unlock()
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
