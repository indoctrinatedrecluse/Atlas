module ops

import time
import domain

// UndoRecord captures the exact reversible forward/inverse filesystem action
// for ATLAS's visual Operations History timeline.
pub struct UndoRecord {
pub:
	job_id     int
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
				kind:       .mkdir
				src_path:   job.src_path
				dst_path:   job.dst_path
				label:      'Created ${job.dst_path.all_after_last('/')}'
				reversible: true
				timestamp:  ts
			}
		}
		.rename {
			return UndoRecord{
				job_id:     job.id
				kind:       .rename
				src_path:   job.src_path
				dst_path:   job.dst_path
				label:      'Renamed ${job.src_path.all_after_last('/')} -> ${job.dst_path.all_after_last('/')}'
				reversible: true
				timestamp:  ts
			}
		}
		.move {
			return UndoRecord{
				job_id:     job.id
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

// undo_last reverts the most recent reversible operation and moves it to redo_stack.
pub fn (mut e OperationEngine) undo_last(mut provider domain.FileSystemProvider) !string {
	e.mu.lock()
	if e.undo_stack.len == 0 {
		e.mu.unlock()
		return error('nothing to undo')
	}
	rec := e.undo_stack[e.undo_stack.len - 1]
	if !rec.reversible {
		e.mu.unlock()
		return error('${rec.label} is not directly undoable (${rec.note})')
	}
	e.undo_stack.delete(e.undo_stack.len - 1)
	e.mu.unlock()

	match rec.kind {
		.mkdir {
			provider.remove(rec.dst_path, false) or {
				e.restore_undo(rec)
				return err
			}
		}
		.copy {
			provider.remove(rec.dst_path, true) or {
				e.restore_undo(rec)
				return err
			}
		}
		.rename, .move {
			provider.rename(rec.dst_path, rec.src_path) or {
				e.restore_undo(rec)
				return err
			}
		}
		.delete {
			e.restore_undo(rec)
			return error('restore deleted items from Recycle Bin')
		}
	}

	e.mu.lock()
	e.redo_stack << rec
	e.dirty_ui = true
	e.log_locked('UNDO ${rec.kind.label()} ${rec.label}')
	e.mu.unlock()
	e.push_activity('Undid', if rec.dst_path.len > 0 { rec.dst_path.all_after_last('/') } else { rec.src_path.all_after_last('/') }, rec.label, rec.kind)
	return 'Undid: ${rec.label}'
}

// redo_last re-applies the most recently undone operation.
pub fn (mut e OperationEngine) redo_last(mut provider domain.FileSystemProvider) !string {
	e.mu.lock()
	if e.redo_stack.len == 0 {
		e.mu.unlock()
		return error('nothing to redo')
	}
	rec := e.redo_stack[e.redo_stack.len - 1]
	e.redo_stack.delete(e.redo_stack.len - 1)
	e.mu.unlock()

	match rec.kind {
		.mkdir {
			provider.mkdir(rec.dst_path) or {
				e.restore_redo(rec)
				return err
			}
		}
		.copy {
			src_stat := provider.stat(rec.src_path) or {
				e.restore_redo(rec)
				return err
			}
			if src_stat.kind == .dir {
				_, _ := copy_dir_recursive(mut provider, rec.src_path, rec.dst_path) or {
					e.restore_redo(rec)
					return err
				}
			} else {
				provider.copy_file(rec.src_path, rec.dst_path) or {
					e.restore_redo(rec)
					return err
				}
			}
		}
		.rename, .move {
			provider.rename(rec.src_path, rec.dst_path) or {
				e.restore_redo(rec)
				return err
			}
		}
		.delete {
			e.restore_redo(rec)
			return error('cannot redo delete automatically')
		}
	}

	e.mu.lock()
	e.undo_stack << rec
	e.dirty_ui = true
	e.log_locked('REDO ${rec.kind.label()} ${rec.label}')
	e.mu.unlock()
	e.push_activity('Redid', if rec.dst_path.len > 0 { rec.dst_path.all_after_last('/') } else { rec.src_path.all_after_last('/') }, rec.label, rec.kind)
	return 'Redid: ${rec.label}'
}

fn (mut e OperationEngine) restore_undo(rec UndoRecord) {
	e.mu.lock()
	e.undo_stack << rec
	e.mu.unlock()
}

fn (mut e OperationEngine) restore_redo(rec UndoRecord) {
	e.mu.lock()
	e.redo_stack << rec
	e.mu.unlock()
}
