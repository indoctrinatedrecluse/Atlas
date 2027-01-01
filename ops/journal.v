@[has_globals]
module ops

import json2
import os
import sync
import time
import fs

__global journal_mu = sync.Mutex{}
__global journal_session_mu = sync.Mutex{}
__global journal_sessions = map[string]bool{}

fn save_journal_locked(path string, j TransferJournal) ! {
	dir := os.dir(path)
	if !os.is_dir(dir) {
		os.mkdir_all(dir)!
	}
	data := json2.encode[TransferJournal](j)
	fs.write_file_atomic(path, data.bytes())!
}

fn persist_journal(path string, j TransferJournal) ! {
	journal_mu.lock()
	defer { journal_mu.unlock() }
	save_journal_locked(path, j)!
}

fn journal_session_key(path string) string {
	clean := path.replace('\\', '/').trim_right('/')
	$if windows {
		return clean.to_lower()
	}
	return clean
}

fn acquire_journal_session(path string) bool {
	key := journal_session_key(path)
	journal_session_mu.lock()
	defer { journal_session_mu.unlock() }
	if journal_sessions[key] {
		return false
	}
	journal_sessions[key] = true
	return true
}

fn release_journal_session(path string) {
	key := journal_session_key(path)
	journal_session_mu.lock()
	defer { journal_session_mu.unlock() }
	journal_sessions.delete(key)
}

// JournalEntry tracks one file, directory, or archive task in ATLAS's crash/power-cut resume journal.
// Saved atomically after every state transition so an unexpected power loss can resume cleanly.
pub struct JournalEntry {
pub mut:
	id          int
	kind        string // 'copy' | 'move' | 'copy_dir' | 'move_dir' | 'zip' | 'unzip'
	src_path    string
	dst_path    string
	base_dir    string
	rel_names   []string
	part_path   string
	bytes_total i64
	bytes_done  i64
	src_mtime   i64
	src_sha256  string
	manifest    []string // deterministic tree manifest: length-prefixed rel path + size + sha256
	status      string = 'pending' // 'pending' | 'in_progress' | 'copy_verified' | 'done' | 'failed'
	error_msg   string
	updated_at  i64
}

pub struct TransferJournal {
pub mut:
	version    int = 1
	entries    []JournalEntry
	corrupt    bool
	load_error string
}

pub fn default_journal_path() string {
	return os.join_path(os.getwd(), '.atlas', 'transfer_journal.json')
}

// load_journal_checked returns a parse error for unreadable/corrupt journal files instead of
// silently treating them as empty; the corrupt file is left untouched for inspection.
pub fn load_journal_checked(path string) !TransferJournal {
	if !os.exists(path) {
		return TransferJournal{}
	}
	raw := os.read_file(path) or { return error('failed to read transfer journal ${path}: ${err.msg()}') }
	if raw.trim_space().len == 0 {
		return error('transfer journal ${path} is empty/corrupt')
	}
	return json2.decode[TransferJournal](raw) or {
		return error('transfer journal ${path} is corrupt: ${err.msg()}')
	}
}

// load_journal is the UI-friendly wrapper: corrupt journals surface as a visible corrupt
// marker with pending_count()>0 so recovery can report them instead of ignoring them.
pub fn load_journal(path string) TransferJournal {
	j := load_journal_checked(path) or {
		return TransferJournal{
			corrupt:    true
			load_error: err.msg()
		}
	}
	return j
}

pub fn save_journal(path string, j TransferJournal) ! {
	journal_mu.lock()
	defer { journal_mu.unlock() }
	save_journal_locked(path, j)!
}

// pending_count reports resumable entries (excludes 'done' and terminally 'failed').
pub fn (j &TransferJournal) pending_count() int {
	if j.corrupt {
		return 1
	}
	mut n := 0
	for e in j.entries {
		if e.status !in ['done', 'failed'] {
			n++
		}
	}
	return n
}

// upsert_journal_entry atomically adds or updates one live transfer entry in the journal.
pub fn upsert_journal_entry(path string, entry JournalEntry) ! {
	if path.len == 0 {
		return
	}
	journal_mu.lock()
	defer { journal_mu.unlock() }
	mut j := load_journal_checked(path)!
	now := time.now().unix()
	mut e := entry
	e.updated_at = now
	if e.kind in ['copy', 'move'] && e.part_path.len == 0 && e.dst_path.len > 0 {
		e.part_path = '${e.dst_path}.atlas_part'
	}
	if e.kind in ['copy', 'move'] && e.bytes_total == 0 && os.is_file(e.src_path) {
		e.bytes_total = i64(os.file_size(e.src_path))
		e.src_mtime = os.file_last_mod_unix(e.src_path)
	}
	mut updated := false
	for i := 0; i < j.entries.len; i++ {
		if j.entries[i].kind == e.kind && j.entries[i].src_path == e.src_path && j.entries[i].dst_path == e.dst_path {
			prev := j.entries[i]
			e.id = prev.id
			if e.bytes_total == 0 {
				e.bytes_total = prev.bytes_total
			}
			if e.src_mtime == 0 {
				e.src_mtime = prev.src_mtime
			}
			if e.src_sha256.len == 0 {
				e.src_sha256 = prev.src_sha256
			}
			if e.manifest.len == 0 {
				e.manifest = prev.manifest.clone()
			}
			j.entries[i] = e
			updated = true
			break
		}
	}
	if !updated {
		e.id = j.entries.len + 1
		j.entries << e
	}
	save_journal_locked(path, j)!
}

// remove_journal_entry removes a completed live transfer entry and deletes the file when empty.
pub fn remove_journal_entry(path string, kind string, src string, dst string) ! {
	if path.len == 0 || !os.exists(path) {
		return
	}
	journal_mu.lock()
	defer { journal_mu.unlock() }
	mut j := load_journal_checked(path)!
	mut kept := []JournalEntry{}
	for e in j.entries {
		if !(e.kind == kind && e.src_path == src && e.dst_path == dst) {
			kept << e
		}
	}
	if kept.len == 0 {
		os.rm(path)!
		return
	}
	j.entries = kept
	save_journal_locked(path, j)!
}

// discard_journal removes leftover `.atlas_part` temp files and deletes the journal file.
pub fn discard_journal(path string) ! {
	journal_mu.lock()
	defer { journal_mu.unlock() }
	j := load_journal(path)
	mut first_err := ''
	for e in j.entries {
		if e.part_path.len > 0 && os.exists(e.part_path) {
			os.rm(e.part_path) or {
				if first_err.len == 0 {
					first_err = err.msg()
				}
			}
		}
	}
	if os.exists(path) {
		os.rm(path) or {
			if first_err.len == 0 {
				first_err = err.msg()
			}
		}
	}
	if first_err.len > 0 {
		return error('failed to discard journal: ${first_err}')
	}
}

// record_transfer_batch persists a fresh list of copy/move/zip/unzip tasks before execution.
pub fn record_transfer_batch(path string, mut entries []JournalEntry) ! {
	journal_mu.lock()
	defer { journal_mu.unlock() }
	now := time.now().unix()
	for i in 0 .. entries.len {
		entries[i].id = i + 1
		entries[i].updated_at = now
		if entries[i].kind in ['copy', 'move'] && entries[i].part_path.len == 0 && entries[i].dst_path.len > 0 {
			entries[i].part_path = '${entries[i].dst_path}.atlas_part'
		}
		if entries[i].kind in ['copy', 'move'] && os.is_file(entries[i].src_path) {
			entries[i].bytes_total = i64(os.file_size(entries[i].src_path))
			entries[i].src_mtime = os.file_last_mod_unix(entries[i].src_path)
		}
	}
	save_journal_locked(path, TransferJournal{
		version: 1
		entries: entries
	})!
}

pub struct ResumeReport {
pub mut:
	completed int
	skipped   int
	failed    int
	errors    []string
}

fn source_metadata_changed(e JournalEntry) bool {
	if !os.is_file(e.src_path) {
		return false
	}
	if e.bytes_total > 0 && i64(os.file_size(e.src_path)) != e.bytes_total {
		return true
	}
	if e.src_mtime > 0 && os.file_last_mod_unix(e.src_path) != e.src_mtime {
		return true
	}
	return false
}

struct RecoverySessionState {
mut:
	persist_failed bool
}

fn persist_diagnostic(path string, j TransferJournal, mut rep ResumeReport, mut st RecoverySessionState, ctx string, writer fn (string, TransferJournal) !) {
	writer(path, j) or {
		st.persist_failed = true
		rep.errors << 'journal diagnostic write failed (${ctx}): ${err.msg()}'
	}
}

// resume_journal finishes any interrupted transfer entries recorded on disk:
// - `copy`: prefix-SHA-verified byte-offset resume via `.atlas_part` (source metadata validated)
// - `move`: never removes source until destination SHA-256 matches current source
// - `copy_dir` / `move_dir`: staged manifest-verified directory copy / move
// - `zip`: restarts into a fresh staged archive (standard ZIP cannot append safely)
// - `unzip`: validates & extracts via staging dir using `extract_archive_safe`
// Journal persistence failures stop recovery before the next destructive step and prevent
// deleting the journal file on completion.
pub fn resume_journal(path string, on_progress fn (int, int, string)) ResumeReport {
	return resume_journal_with_writer(path, on_progress, persist_journal)
}

fn resume_journal_with_writer(path string, on_progress fn (int, int, string), writer fn (string, TransferJournal) !) ResumeReport {
	mut rep := ResumeReport{}
	if !acquire_journal_session(path) {
		rep.failed = 1
		rep.errors << 'journal recovery already in progress for ${path}'
		return rep
	}
	defer { release_journal_session(path) }
	// Cross-process exclusive OS lock (prevents two ATLAS instances from recovering the same journal).
	// Returns `none` only if the parent dir exists and another process currently holds the lock.
	mut os_lock := fs.OsFileLock{}
	mut has_os_lock := false
	lock_path := '${path}.lock'
	if os.is_dir(os.dir(lock_path)) {
		if l := fs.try_acquire_os_lock(lock_path) {
			os_lock = l
			has_os_lock = true
		} else {
			rep.failed = 1
			rep.errors << 'journal recovery is locked by another ATLAS process: ${path}'
			return rep
		}
	}
	defer {
		if has_os_lock {
			os_lock.release()
		}
	}
	journal_mu.lock()
	mut j := load_journal_checked(path) or {
		load_err := err.msg()
		journal_mu.unlock()
		rep.failed = 1
		rep.errors << load_err
		return rep
	}
	journal_mu.unlock()
	total := j.entries.len
	if total == 0 {
		return rep
	}
	mut session_state := RecoverySessionState{}
	for i := 0; i < j.entries.len; i++ {
		mut e := j.entries[i]
		if e.status == 'done' {
			rep.skipped++
			continue
		}
		mut last_persisted := j.entries[i]
		prev_status := e.status
		on_progress(i + 1, total, '${e.kind.to_upper()} ${os.file_name(e.dst_path)}')
		e.status = 'in_progress'
		e.updated_at = time.now().unix()
		j.entries[i] = e
		writer(path, j) or {
			j.entries[i] = last_persisted
			session_state.persist_failed = true
			rep.failed++
			rep.errors << 'journal write failed before resuming ${e.kind} ${e.dst_path}: ${err.msg()}'
			continue
		}
		last_persisted = e
		mut entry_done := false
		match e.kind {
			'copy' {
				if !os.is_file(e.src_path) {
					e.status = 'failed'
					e.error_msg = 'source missing: ${e.src_path}'
					rep.failed++
					rep.errors << e.error_msg
				} else {
					part := if e.part_path.len > 0 { e.part_path } else { '${e.dst_path}.atlas_part' }
					if source_metadata_changed(e) {
						if os.exists(part) {
							os.rm(part) or {}
						}
					}
					hash := fs.copy_file_resumable(e.src_path, e.dst_path, part, fn (_ i64, _ i64) {}) or {
						e.status = 'failed'
						e.error_msg = err.msg()
						rep.failed++
						rep.errors << e.error_msg
						j.entries[i] = e
						persist_diagnostic(path, j, mut rep, mut session_state, 'copy failure ${e.dst_path}', writer)
						continue
					}
					e.src_sha256 = hash
					e.bytes_total = i64(os.file_size(e.src_path))
					e.src_mtime = os.file_last_mod_unix(e.src_path)
					e.bytes_done = e.bytes_total
					e.status = 'done'
					e.error_msg = ''
					entry_done = true
				}
			}
			'copy_dir' {
				if !os.is_dir(e.src_path) {
					e.status = 'failed'
					e.error_msg = 'source directory missing: ${e.src_path}'
					rep.failed++
					rep.errors << e.error_msg
				} else {
					mut lf := fs.new_local_fs()
					lf.use_trash = false
					drep := copy_dir_staged_replace(mut lf, e.src_path, e.dst_path, true) or {
						e.status = 'failed'
						e.error_msg = err.msg()
						rep.failed++
						rep.errors << e.error_msg
						j.entries[i] = e
						persist_diagnostic(path, j, mut rep, mut session_state, 'copy_dir failure ${e.dst_path}', writer)
						continue
					}
					e.manifest = drep.manifest.clone()
					e.status = 'done'
					e.error_msg = ''
					entry_done = true
				}
			}
			'move' {
				mut verified_done := false
				if e.src_sha256.len == 64 && os.is_file(e.dst_path) {
					dst_h := fs.file_sha256(e.dst_path) or { '' }
					if dst_h.len == 64 && dst_h == e.src_sha256 {
						if !os.exists(e.src_path) {
							e.status = 'done'
							e.error_msg = ''
							verified_done = true
						} else {
							src_now := fs.file_sha256(e.src_path) or { '' }
							if src_now.len == 64 && src_now == dst_h {
								os.rm(e.src_path) or {
									e.status = 'copy_verified'
									e.error_msg = 'verified copy exists; source delete failed: ${err.msg()}'
									j.entries[i] = e
									persist_diagnostic(path, j, mut rep, mut session_state, 'move source delete failure ${e.src_path}', writer)
									rep.failed++
									rep.errors << e.error_msg
									continue
								}
								e.status = 'done'
								e.error_msg = ''
								verified_done = true
							}
						}
					}
				}
				if verified_done {
					entry_done = true
				} else if !os.is_file(e.src_path) {
					e.status = 'failed'
					e.error_msg = 'source missing (destination not verified): ${e.src_path}'
					rep.failed++
					rep.errors << e.error_msg
				} else {
					part := if e.part_path.len > 0 { e.part_path } else { '${e.dst_path}.atlas_part' }
					if source_metadata_changed(e) {
						if os.exists(part) {
							os.rm(part) or {}
						}
					}
					hash := fs.copy_file_resumable(e.src_path, e.dst_path, part, fn (_ i64, _ i64) {}) or {
						e.status = 'failed'
						e.error_msg = err.msg()
						rep.failed++
						rep.errors << e.error_msg
						j.entries[i] = e
						persist_diagnostic(path, j, mut rep, mut session_state, 'move copy failure ${e.dst_path}', writer)
						continue
					}
					src_confirm := fs.file_sha256(e.src_path) or { '' }
					e.src_sha256 = hash
					e.bytes_total = i64(os.file_size(e.src_path))
					e.src_mtime = os.file_last_mod_unix(e.src_path)
					if src_confirm.len != 64 || src_confirm != hash {
						e.status = 'copy_verified'
						e.error_msg = 'source changed during move copy; destination kept, source not removed'
						j.entries[i] = e
						persist_diagnostic(path, j, mut rep, mut session_state, 'move source changed ${e.src_path}', writer)
						rep.failed++
						rep.errors << e.error_msg
						continue
					}
					e.status = 'copy_verified'
					j.entries[i] = e
					writer(path, j) or {
						j.entries[i] = last_persisted
						session_state.persist_failed = true
						e.error_msg = 'journal write failed before source removal: ${err.msg()}'
						rep.failed++
						rep.errors << e.error_msg
						continue
					}
					last_persisted = e
					os.rm(e.src_path) or {
						e.error_msg = 'copied & verified; source removal failed: ${err.msg()}'
						j.entries[i] = e
						persist_diagnostic(path, j, mut rep, mut session_state, 'move source removal failure ${e.src_path}', writer)
						rep.failed++
						rep.errors << e.error_msg
						continue
					}
					e.status = 'done'
					e.bytes_done = e.bytes_total
					e.error_msg = ''
					entry_done = true
				}
			}
			'move_dir' {
				mut verified := false
				mut manifest := e.manifest.clone()
				mut lf := fs.new_local_fs()
				lf.use_trash = false
				if prev_status == 'copy_verified' && os.is_dir(e.dst_path) {
					mut dst_valid := true
					dst_m := tree_manifest(mut lf, e.dst_path) or {
						dst_valid = false
						[]string{}
					}
					if dst_valid {
						if manifest.len == 0 {
							if os.is_dir(e.src_path) {
								mut src_valid := true
								src_m := tree_manifest(mut lf, e.src_path) or {
									src_valid = false
									[]string{}
								}
								if src_valid && src_m == dst_m {
									manifest = src_m.clone()
									verified = true
								}
							}
						} else if dst_m == manifest {
							if os.is_dir(e.src_path) {
								mut src_valid := true
								src_m := tree_manifest(mut lf, e.src_path) or {
									src_valid = false
									[]string{}
								}
								if src_valid && src_m == manifest {
									verified = true
								}
							} else {
								verified = true
							}
						}
					}
				}
				if !verified && os.is_dir(e.src_path) {
					drep := copy_dir_staged_replace(mut lf, e.src_path, e.dst_path, true) or {
						e.status = 'failed'
						e.error_msg = err.msg()
						rep.failed++
						rep.errors << e.error_msg
						j.entries[i] = e
						persist_diagnostic(path, j, mut rep, mut session_state, 'move_dir copy failure ${e.dst_path}', writer)
						continue
					}
					manifest = drep.manifest.clone()
					e.manifest = manifest.clone()
					e.status = 'copy_verified'
					j.entries[i] = e
					writer(path, j) or {
						j.entries[i] = last_persisted
						session_state.persist_failed = true
						e.error_msg = 'journal write failed before source removal: ${err.msg()}'
						rep.failed++
						rep.errors << e.error_msg
						continue
					}
					last_persisted = e
					verified = true
				}
				if !verified {
					e.status = 'failed'
					e.error_msg = 'source directory missing and destination could not be verified: ${e.src_path}'
					rep.failed++
					rep.errors << e.error_msg
				} else {
					if os.is_dir(e.src_path) {
						mut cur_valid := true
						cur_m := tree_manifest(mut lf, e.src_path) or {
							cur_valid = false
							[]string{}
						}
						if !cur_valid || cur_m != manifest {
							e.status = 'copy_verified'
							e.error_msg = 'source directory changed after verification; refusing to remove source'
							j.entries[i] = e
							persist_diagnostic(path, j, mut rep, mut session_state, 'move_dir source changed ${e.src_path}', writer)
							rep.failed++
							rep.errors << e.error_msg
							continue
						}
						os.rmdir_all(e.src_path) or {
							e.status = 'copy_verified'
							e.error_msg = 'verified directory copy exists; source delete failed: ${err.msg()}'
							j.entries[i] = e
							persist_diagnostic(path, j, mut rep, mut session_state, 'move_dir source delete failure ${e.src_path}', writer)
							rep.failed++
							rep.errors << e.error_msg
							continue
						}
					}
					e.manifest = manifest.clone()
					e.status = 'done'
					e.error_msg = ''
					entry_done = true
				}
			}
			'zip' {
				fs.create_zip_archive(e.base_dir, e.rel_names, e.dst_path) or {
					e.status = 'failed'
					e.error_msg = err.msg()
					rep.failed++
					rep.errors << e.error_msg
					j.entries[i] = e
					persist_diagnostic(path, j, mut rep, mut session_state, 'zip failure ${e.dst_path}', writer)
					continue
				}
				e.status = 'done'
				e.error_msg = ''
				entry_done = true
			}
			'unzip' {
				_ = fs.extract_archive_safe(e.src_path, e.dst_path) or {
					e.status = 'failed'
					e.error_msg = err.msg()
					rep.failed++
					rep.errors << e.error_msg
					j.entries[i] = e
					persist_diagnostic(path, j, mut rep, mut session_state, 'unzip failure ${e.dst_path}', writer)
					continue
				}
				e.status = 'done'
				e.error_msg = ''
				entry_done = true
			}
			else {
				e.status = 'failed'
				e.error_msg = 'unknown journal kind: ${e.kind}'
				rep.failed++
				rep.errors << e.error_msg
			}
		}
		e.updated_at = time.now().unix()
		j.entries[i] = e
		writer(path, j) or {
			j.entries[i] = last_persisted
			session_state.persist_failed = true
			rep.failed++
			rep.errors << 'journal write failed after ${e.kind} ${e.dst_path}: ${err.msg()}'
			continue
		}
		if entry_done {
			rep.completed++
		}
	}
	mut all_done := true
	for entry in j.entries {
		if entry.status != 'done' {
			all_done = false
			break
		}
	}
	if all_done && !session_state.persist_failed && os.exists(path) {
		journal_mu.lock()
		os.rm(path) or {
			rep.failed++
			rep.errors << 'failed to remove completed journal: ${err.msg()}'
		}
		journal_mu.unlock()
	}
	return rep
}
