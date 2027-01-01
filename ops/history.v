module ops

import time
import domain

// UndoRecord captures the exact reversible forward/inverse filesystem action
// for ATLAS's visual Operations History timeline.
pub struct UndoRecord {
pub:
	job_id     int
	group      int
	kind       JobKind
	src_path   string
	dst_path   string
	label      string
	reversible bool
	note       string
	timestamp  string
}

fn make_undo_record(job OperationJob) UndoRecord {
	t := time.now()
	ts := '${t.hour:02d}:${t.minute:02d}:${t.second:02d}'
	match job.kind {
		.mkdir {
			return UndoRecord{
				job_id:     job.id
				group:      job.group
				kind:       .mkdir
				src_path:   job.src_path
				dst_path:   job.dst_path
				label:      'Created ${job.dst_path.all_after_last('/')}'
				reversible: true
				timestamp:  ts
			}
		}
		.rename {
			osrc := if job.undo_src.len > 0 { job.undo_src } else { job.src_path }
			return UndoRecord{
				job_id:     job.id
				group:      job.group
				kind:       .rename
				src_path:   osrc
				dst_path:   job.dst_path
				label:      'Renamed ${osrc.all_after_last('/')} -> ${job.dst_path.all_after_last('/')}'
				reversible: true
				timestamp:  ts
			}
		}
		.move {
			return UndoRecord{
				job_id:     job.id
				group:      job.group
				kind:       .move
				src_path:   job.src_path
				dst_path:   job.dst_path
				label:      'Moved ${job.src_path.all_after_last('/')}'
				reversible: true
				timestamp:  ts
			}
		}
		.copy {
			return UndoRecord{
				job_id:     job.id
				group:      job.group
				kind:       .copy
				src_path:   job.src_path
				dst_path:   job.dst_path
				label:      'Copied ${job.dst_path.all_after_last('/')}'
				reversible: true
				timestamp:  ts
			}
		}
		.delete {
			return UndoRecord{
				job_id:     job.id
				group:      job.group
				kind:       .delete
				src_path:   job.src_path
				dst_path:   job.dst_path
				label:      'Deleted ${job.src_path.all_after_last('/')}'
				reversible: false
				note:       'Restore from Recycle Bin'
				timestamp:  ts
			}
		}
	}
}

pub fn (mut e OperationEngine) undo_count() int {
	e.mu.lock()
	defer { e.mu.unlock() }
	mut n := 0
	for rec in e.undo_stack {
		if rec.reversible {
			n++
		}
	}
	return n
}

pub fn (mut e OperationEngine) redo_count() int {
	e.mu.lock()
	defer { e.mu.unlock() }
	return e.redo_stack.len
}

fn undo_action(rec UndoRecord, mut provider domain.FileSystemProvider) ! {
	match rec.kind {
		.mkdir {
			provider.remove(rec.dst_path, false) or { return error(err.msg()) }
		}
		.copy {
			provider.remove(rec.dst_path, true) or { return error(err.msg()) }
		}
		.rename, .move {
			provider.rename(rec.dst_path, rec.src_path) or { return error(err.msg()) }
		}
		.delete {
			return error('restore deleted items from Recycle Bin')
		}
	}
}

fn redo_action(rec UndoRecord, mut provider domain.FileSystemProvider) ! {
	match rec.kind {
		.mkdir {
			provider.mkdir(rec.dst_path) or { return error(err.msg()) }
		}
		.copy {
			src_stat := provider.stat(rec.src_path) or { return error(err.msg()) }
			if src_stat.kind == .dir {
				_, _ := copy_dir_recursive(mut provider, rec.src_path, rec.dst_path) or {
					return error(err.msg())
				}
			} else {
				provider.copy_file(rec.src_path, rec.dst_path) or { return error(err.msg()) }
			}
		}
		.rename, .move {
			provider.rename(rec.src_path, rec.dst_path) or { return error(err.msg()) }
		}
		.delete {
			return error('cannot redo delete automatically')
		}
	}
}

struct BatchOutcome {
mut:
	succeeded       []UndoRecord
	failed          []UndoRecord
	recovery_issues []RecoveryIssue
	err_msg         string
}

fn format_recovery_issues(issues []RecoveryIssue) string {
	if issues.len == 0 {
		return ''
	}
	mut parts := []string{cap: issues.len}
	for iss in issues {
		parts << '${iss.from_path} -> ${iss.to_path} (${iss.reason})'
	}
	return 'partial recovery needed: ' + parts.join('; ')
}

fn stage_candidate(dir string, idx int, attempt int) string {
	return domain.normalize_join(dir, '.__atlas_stage_${idx}_${attempt}.tmp')
}

fn (mut e OperationEngine) apply_batch(recs []UndoRecord, undo bool, mut provider domain.FileSystemProvider) BatchOutcome {
	mut ok := map[int]bool{}
	mut err_msg := ''
	mut issues := []RecoveryIssue{}
	mut rename_recs := []UndoRecord{}
	for rec in recs {
		if rec.kind == .rename || rec.kind == .move {
			rename_recs << rec
		}
	}
	if rename_recs.len == 1 {
		rec := rename_recs[0]
		from := if undo { rec.dst_path } else { rec.src_path }
		to := if undo { rec.src_path } else { rec.dst_path }
		provider.rename(from, to) or { err_msg = err.msg() }
		if err_msg.len == 0 {
			ok[rec.job_id] = true
		}
	} else if rename_recs.len > 1 {
		mut tmps := []string{cap: rename_recs.len}
		mut staged_all := true
		for i, rec in rename_recs {
			cur := if undo { rec.dst_path } else { rec.src_path }
			dir := domain.parent_path(cur)
			mut tmp := ''
			for attempt := 0; attempt < 100; attempt++ {
				cand := stage_candidate(dir, i, attempt)
				if !provider.exists(cand) {
					tmp = cand
					break
				}
			}
			if tmp.len == 0 {
				staged_all = false
				err_msg = 'could not allocate staging name'
				break
			}
			provider.rename(cur, tmp) or {
				staged_all = false
				err_msg = err.msg()
				break
			}
			tmps << tmp
		}
		if !staged_all {
			for j := tmps.len - 1; j >= 0; j-- {
				cur := if undo { rename_recs[j].dst_path } else { rename_recs[j].src_path }
				provider.rename(tmps[j], cur) or {
					issues << RecoveryIssue{
						from_path: tmps[j]
						to_path:   cur
						reason:    err.msg()
					}
				}
			}
		} else {
			for i, rec in rename_recs {
				target := if undo { rec.src_path } else { rec.dst_path }
				provider.rename(tmps[i], target) or {
					err_msg = err.msg()
					// Roll back already-committed renames (0..i-1) via tmps, then restore all cur paths.
					// Never swallow rollback failures: record every path requiring manual attention.
					for k := i - 1; k >= 0; k-- {
						committed_target := if undo { rename_recs[k].src_path } else { rename_recs[k].dst_path }
						provider.rename(committed_target, tmps[k]) or {
							issues << RecoveryIssue{
								from_path: committed_target
								to_path:   tmps[k]
								reason:    err.msg()
							}
						}
						ok.delete(rename_recs[k].job_id)
					}
					for j := rename_recs.len - 1; j >= 0; j-- {
						cur := if undo { rename_recs[j].dst_path } else { rename_recs[j].src_path }
						provider.rename(tmps[j], cur) or {
							issues << RecoveryIssue{
								from_path: tmps[j]
								to_path:   cur
								reason:    err.msg()
							}
						}
					}
					break
				}
				ok[rec.job_id] = true
			}
		}
	}
	if err_msg.len == 0 {
		for rec in recs {
			if rec.kind == .rename || rec.kind == .move {
				continue
			}
			if undo {
				undo_action(rec, mut provider) or {
					err_msg = err.msg()
					break
				}
			} else {
				redo_action(rec, mut provider) or {
					err_msg = err.msg()
					break
				}
			}
			ok[rec.job_id] = true
		}
	}
	mut out := BatchOutcome{
		recovery_issues: issues
		err_msg:         err_msg
	}
	for rec in recs {
		if ok[rec.job_id] {
			out.succeeded << rec
		} else {
			out.failed << rec
		}
	}
	return out
}

// undo_last reverts the most recent reversible operation (or whole operation group)
// and moves it to redo_stack.
pub fn (mut e OperationEngine) undo_last(mut provider domain.FileSystemProvider) !string {
	e.mu.lock()
	if e.undo_stack.len == 0 {
		e.mu.unlock()
		return error('nothing to undo')
	}
	last := e.undo_stack[e.undo_stack.len - 1]
	if !last.reversible {
		e.mu.unlock()
		return error('${last.label} is not directly undoable (${last.note})')
	}
	mut recs := []UndoRecord{}
	recs << e.undo_stack.pop()
	if last.group > 0 {
		for e.undo_stack.len > 0 && e.undo_stack[e.undo_stack.len - 1].group == last.group {
			recs << e.undo_stack.pop()
		}
	}
	e.mu.unlock()

	out := e.apply_batch(recs, true, mut provider)
	e.mu.lock()
	for rec in out.succeeded {
		e.redo_stack << rec
		e.dirty_ui = true
		e.log_locked('UNDO ${rec.kind.label()} ${rec.label}')
	}
	for i := out.failed.len - 1; i >= 0; i-- {
		e.undo_stack << out.failed[i]
	}
	if out.recovery_issues.len > 0 {
		e.last_recovery_issues = out.recovery_issues.clone()
		e.log_locked('UNDO RECOVERY NEEDED: ${format_recovery_issues(out.recovery_issues)}')
	}
	e.mu.unlock()
	for rec in out.succeeded {
		e.push_activity('Undid', if rec.dst_path.len > 0 { rec.dst_path.all_after_last('/') } else { rec.src_path.all_after_last('/') }, rec.label, rec.kind)
	}
	if out.recovery_issues.len > 0 {
		return error('undo failed: ${out.err_msg} (${format_recovery_issues(out.recovery_issues)})')
	}
	if out.err_msg.len > 0 {
		return error('undo failed: ${out.err_msg}')
	}
	if out.succeeded.len == 1 {
		return 'Undid: ${out.succeeded[0].label}'
	}
	return 'Undid ${out.succeeded.len} operations'
}

// redo_last re-applies the most recently undone operation (or whole operation group).
pub fn (mut e OperationEngine) redo_last(mut provider domain.FileSystemProvider) !string {
	e.mu.lock()
	if e.redo_stack.len == 0 {
		e.mu.unlock()
		return error('nothing to redo')
	}
	last := e.redo_stack[e.redo_stack.len - 1]
	mut recs := []UndoRecord{}
	recs << e.redo_stack.pop()
	if last.group > 0 {
		for e.redo_stack.len > 0 && e.redo_stack[e.redo_stack.len - 1].group == last.group {
			recs << e.redo_stack.pop()
		}
	}
	e.mu.unlock()

	out := e.apply_batch(recs, false, mut provider)
	e.mu.lock()
	for rec in out.succeeded {
		e.undo_stack << rec
		e.dirty_ui = true
		e.log_locked('REDO ${rec.kind.label()} ${rec.label}')
	}
	for i := out.failed.len - 1; i >= 0; i-- {
		e.redo_stack << out.failed[i]
	}
	if out.recovery_issues.len > 0 {
		e.last_recovery_issues = out.recovery_issues.clone()
		e.log_locked('REDO RECOVERY NEEDED: ${format_recovery_issues(out.recovery_issues)}')
	}
	e.mu.unlock()
	for rec in out.succeeded {
		e.push_activity('Redid', if rec.dst_path.len > 0 { rec.dst_path.all_after_last('/') } else { rec.src_path.all_after_last('/') }, rec.label, rec.kind)
	}
	if out.recovery_issues.len > 0 {
		return error('redo failed: ${out.err_msg} (${format_recovery_issues(out.recovery_issues)})')
	}
	if out.err_msg.len > 0 {
		return error('redo failed: ${out.err_msg}')
	}
	if out.succeeded.len == 1 {
		return 'Redid: ${out.succeeded[0].label}'
	}
	return 'Redid ${out.succeeded.len} operations'
}
