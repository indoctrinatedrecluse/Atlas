module ops

import json2
import os
import time
import fs

// JournalEntry tracks one file or archive task in ATLAS's crash/power-cut resume journal.
// Saved atomically after every state transition so an unexpected power loss can resume cleanly.
pub struct JournalEntry {
pub mut:
	id          int
	kind        string // 'copy' | 'move' | 'zip' | 'unzip'
	src_path    string
	dst_path    string
	base_dir    string
	rel_names   []string
	part_path   string
	bytes_total i64
	bytes_done  i64
	src_mtime   i64
	src_sha256  string
	status      string = 'pending' // 'pending' | 'in_progress' | 'copy_verified' | 'done' | 'failed'
	error_msg   string
	updated_at  i64
}

pub struct TransferJournal {
pub mut:
	version int = 1
	entries []JournalEntry
}

pub fn default_journal_path() string {
	return os.join_path(os.getwd(), '.atlas', 'transfer_journal.json')
}

pub fn load_journal(path string) TransferJournal {
	if !os.exists(path) {
		return TransferJournal{}
	}
	raw := os.read_file(path) or { return TransferJournal{} }
	return json2.decode[TransferJournal](raw) or { TransferJournal{} }
}

pub fn save_journal(path string, j TransferJournal) ! {
	dir := os.dir(path)
	if !os.is_dir(dir) {
		os.mkdir_all(dir)!
	}
	data := json2.encode[TransferJournal](j)
	fs.write_file_atomic(path, data.bytes())!
}

// has_resumable returns how many entries are not yet marked 'done'.
pub fn (j &TransferJournal) pending_count() int {
	mut n := 0
	for e in j.entries {
		if e.status != 'done' {
			n++
		}
	}
	return n
}

// upsert_journal_entry atomically adds or updates one live transfer entry in the journal.
pub fn upsert_journal_entry(path string, entry JournalEntry) {
	if path.len == 0 {
		return
	}
	mut j := load_journal(path)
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
			e.id = j.entries[i].id
			j.entries[i] = e
			updated = true
			break
		}
	}
	if !updated {
		e.id = j.entries.len + 1
		j.entries << e
	}
	save_journal(path, j) or {}
}

// remove_journal_entry removes a completed live transfer entry and deletes the file when empty.
pub fn remove_journal_entry(path string, kind string, src string, dst string) {
	if path.len == 0 || !os.exists(path) {
		return
	}
	mut j := load_journal(path)
	mut kept := []JournalEntry{}
	for e in j.entries {
		if !(e.kind == kind && e.src_path == src && e.dst_path == dst) {
			kept << e
		}
	}
	if kept.len == 0 {
		os.rm(path) or {}
		return
	}
	j.entries = kept
	save_journal(path, j) or {}
}

// discard_journal removes leftover `.atlas_part` temp files and deletes the journal file.
pub fn discard_journal(path string) {
	j := load_journal(path)
	for e in j.entries {
		if e.part_path.len > 0 && os.exists(e.part_path) {
			os.rm(e.part_path) or {}
		}
	}
	if os.exists(path) {
		os.rm(path) or {}
	}
}

// record_transfer_batch persists a fresh list of copy/move/zip/unzip tasks before execution.
pub fn record_transfer_batch(path string, mut entries []JournalEntry) ! {
	now := time.now().unix()
	for i := 0; i < entries.len; i++ {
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
	save_journal(path, TransferJournal{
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

// resume_journal finishes any interrupted copy, move, zip, or unzip entries recorded on disk:
// - `copy`: prefix-SHA-verified byte-offset resume via `.atlas_part`
// - `move`: never removes source until destination SHA-256 matches (prevents split-brain)
// - `zip`: restarts into a fresh staged archive (standard ZIP cannot append safely)
// - `unzip`: validates & extracts via staging dir using `extract_archive_safe`
pub fn resume_journal(path string, on_progress fn (int, int, string)) ResumeReport {
	mut j := load_journal(path)
	mut rep := ResumeReport{}
	total := j.entries.len
	if total == 0 {
		return rep
	}
	for i := 0; i < j.entries.len; i++ {
		mut e := j.entries[i]
		if e.status == 'done' {
			rep.skipped++
			continue
		}
		on_progress(i + 1, total, '${e.kind.to_upper()} ${os.file_name(e.dst_path)}')
		e.status = 'in_progress'
		e.updated_at = time.now().unix()
		j.entries[i] = e
		save_journal(path, j) or {}

		match e.kind {
			'copy' {
				if !os.is_file(e.src_path) {
					e.status = 'failed'
					e.error_msg = 'source missing: ${e.src_path}'
					rep.failed++
					rep.errors << e.error_msg
				} else {
					part := if e.part_path.len > 0 { e.part_path } else { '${e.dst_path}.atlas_part' }
					hash := fs.copy_file_resumable(e.src_path, e.dst_path, part, fn (_ i64, _ i64) {}) or {
						e.status = 'failed'
						e.error_msg = err.msg()
						rep.failed++
						rep.errors << err.msg()
						j.entries[i] = e
						save_journal(path, j) or {}
						continue
					}
					e.src_sha256 = hash
					e.bytes_done = e.bytes_total
					e.status = 'done'
					e.error_msg = ''
					rep.completed++
				}
			}
			'move' {
				// If a prior crash left a verified copy at dst, confirm hash before deleting src!
				if e.status == 'copy_verified' || (e.src_sha256.len == 64 && os.is_file(e.dst_path)) {
					dst_h := fs.file_sha256(e.dst_path) or { '' }
					if dst_h.len == 64 && dst_h == e.src_sha256 {
						if os.exists(e.src_path) {
							os.rm(e.src_path) or {
								e.status = 'copy_verified'
								e.error_msg = 'verified copy exists; source delete failed: ${err.msg()}'
								rep.failed++
								rep.errors << e.error_msg
								j.entries[i] = e
								save_journal(path, j) or {}
								continue
							}
						}
						e.status = 'done'
						e.error_msg = ''
						rep.completed++
						e.updated_at = time.now().unix()
						j.entries[i] = e
						save_journal(path, j) or {}
						continue
					}
				}
				if !os.is_file(e.src_path) {
					if os.is_file(e.dst_path) {
						e.status = 'done'
						rep.completed++
					} else {
						e.status = 'failed'
						e.error_msg = 'both source and destination missing'
						rep.failed++
						rep.errors << e.error_msg
					}
				} else {
					part := if e.part_path.len > 0 { e.part_path } else { '${e.dst_path}.atlas_part' }
					hash := fs.copy_file_resumable(e.src_path, e.dst_path, part, fn (_ i64, _ i64) {}) or {
						e.status = 'failed'
						e.error_msg = err.msg()
						rep.failed++
						rep.errors << err.msg()
						j.entries[i] = e
						save_journal(path, j) or {}
						continue
					}
					e.src_sha256 = hash
					e.status = 'copy_verified'
					j.entries[i] = e
					save_journal(path, j) or {}
					os.rm(e.src_path) or {
						e.error_msg = 'copied & verified; source removal failed: ${err.msg()}'
						rep.failed++
						rep.errors << e.error_msg
						j.entries[i] = e
						save_journal(path, j) or {}
						continue
					}
					e.status = 'done'
					e.bytes_done = e.bytes_total
					e.error_msg = ''
					rep.completed++
				}
			}
			'zip' {
				fs.create_zip_archive(e.base_dir, e.rel_names, e.dst_path) or {
					e.status = 'failed'
					e.error_msg = err.msg()
					rep.failed++
					rep.errors << err.msg()
					j.entries[i] = e
					save_journal(path, j) or {}
					continue
				}
				e.status = 'done'
				e.error_msg = ''
				rep.completed++
			}
			'unzip' {
				_ = fs.extract_archive_safe(e.src_path, e.dst_path) or {
					e.status = 'failed'
					e.error_msg = err.msg()
					rep.failed++
					rep.errors << err.msg()
					j.entries[i] = e
					save_journal(path, j) or {}
					continue
				}
				e.status = 'done'
				e.error_msg = ''
				rep.completed++
			}
			else {
				e.status = 'failed'
				e.error_msg = 'unknown journal kind: ${e.kind}'
				rep.failed++
			}
		}
		e.updated_at = time.now().unix()
		j.entries[i] = e
		save_journal(path, j) or {}
	}
	if j.pending_count() == 0 && os.exists(path) {
		os.rm(path) or {}
	}
	return rep
}
