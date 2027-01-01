module app

import os
import domain
import fs
import ops
import plugins

// ── Multi-selection & Batch Ops ───────────────────────────────────────────

pub fn (s &AppState) is_path_selected(path string) bool {
	return s.selected_paths[path]
}

pub fn (s &AppState) selected_count() int {
	return s.selected_paths.len
}

pub fn (mut s AppState) toggle_select_path(path string) {
	if s.selected_paths[path] {
		s.selected_paths.delete(path)
	} else {
		s.selected_paths[path] = true
	}
	s.status = '${s.selected_paths.len} item(s) selected.'
}

// click_row implements Windows Explorer click semantics: plain selects, Ctrl toggles,
// Shift extends the range from the previous anchor.
pub fn (mut s AppState) click_row(side domain.PaneSide, idx int, ctrl bool, shift bool) {
	n := if side == .left { s.left.filtered.len } else { s.right.filtered.len }
	if idx < 0 || idx >= n {
		return
	}
	target_path := if side == .left { s.left.filtered[idx].path } else { s.right.filtered[idx].path }
	if ctrl {
		s.active_pane = side
		s.toggle_select_path(target_path)
		mut pane := if side == .left { &s.left } else { &s.right }
		pane.selected_idx = idx
		pane.selected_path = target_path
		s.preview_hash = ''
		s.refresh_preview()
		return
	}
	if shift {
		s.active_pane = side
		s.select_range_to(side, idx)
		mut pane := if side == .left { &s.left } else { &s.right }
		pane.selected_idx = idx
		pane.selected_path = target_path
		s.preview_hash = ''
		s.refresh_preview()
		return
	}
	s.select_row(side, idx)
}

pub fn (mut s AppState) select_range_to(side domain.PaneSide, target_idx int) {
	pane := if side == .left { &s.left } else { &s.right }
	if target_idx < 0 || target_idx >= pane.filtered.len {
		return
	}
	anchor := if pane.selected_idx >= 0 { pane.selected_idx } else { target_idx }
	lo := if anchor < target_idx { anchor } else { target_idx }
	hi := if anchor > target_idx { anchor } else { target_idx }
	for i := lo; i <= hi; i++ {
		s.selected_paths[pane.filtered[i].path] = true
	}
	s.status = 'Range selected ${s.selected_paths.len} item(s).'
}

pub fn (mut s AppState) select_all_active() {
	for e in s.active_visible_entries() {
		s.selected_paths[e.path] = true
	}
	cnt := s.active_selected_count()
	s.status = 'Selected all ${cnt} item(s).'
	if s.mode == .spatial && cnt > 0 {
		s.push_toast('Selected ${cnt} item(s)', 'cyan')
	}
}

pub fn (mut s AppState) clear_selection() {
	s.selected_paths = map[string]bool{}
}

pub fn (s &AppState) active_visible_entries() []domain.Entry {
	if s.mode == .spatial {
		return s.spatial_ranked_entries()
	}
	return s.active_pane_ref().filtered
}

pub fn (s &AppState) active_selected_count() int {
	if s.selected_paths.len == 0 {
		return 0
	}
	mut n := 0
	for e in s.active_pane_ref().filtered {
		if s.selected_paths[e.path] {
			n++
		}
	}
	return n
}

pub fn (mut s AppState) select_path_in_active_pane(path string) bool {
	side := s.active_pane
	mut idx := -1
	for i, e in s.active_pane_ref().filtered {
		if e.path == path {
			idx = i
			break
		}
	}
	if idx < 0 {
		return false
	}
	s.select_row(side, idx)
	return true
}

pub fn (s &AppState) active_selected_entries() []domain.Entry {
	pane := s.active_pane_ref()
	mut out := []domain.Entry{}
	if s.selected_paths.len > 0 {
		for e in pane.filtered {
			if s.selected_paths[e.path] {
				out << e
			}
		}
	}
	if out.len == 0 {
		if sel := pane.selected_entry() {
			out << sel
		}
	}
	return out
}

// move_spatial_selection steps through spatial_ranked_entries() (size-ranked & filtered),
// syncing spatial_page, pane.selected_path, and Inspector preview.
pub fn (mut s AppState) move_spatial_selection(delta int, page_size int) {
	ranked := s.spatial_ranked_entries()
	if ranked.len == 0 {
		return
	}
	cur_path := s.active_pane_ref().selected_path
	mut cur_idx := 0
	mut found := false
	for i, e in ranked {
		if e.path == cur_path {
			cur_idx = i
			found = true
			break
		}
	}
	mut next := if found {
		cur_idx + delta
	} else if delta >= 999999 {
		ranked.len - 1
	} else {
		0
	}
	if next < 0 {
		next = 0
	}
	if next >= ranked.len {
		next = ranked.len - 1
	}
	ps := if page_size > 0 { page_size } else { 1 }
	s.spatial_page = next / ps
	target := ranked[next]
	s.select_path_in_active_pane(target.path)
	s.status = 'Selected: ${target.name}'
}

// click_spatial_tile supports plain select, Ctrl toggle, and Shift range select in Spatial view.
pub fn (mut s AppState) click_spatial_tile(idx int, ctrl bool, shift bool) {
	ranked := s.spatial_ranked_entries()
	if idx < 0 || idx >= ranked.len {
		return
	}
	target := ranked[idx]
	if ctrl {
		s.toggle_select_path(target.path)
		s.select_path_in_active_pane(target.path)
		return
	}
	if shift {
		cur_path := s.active_pane_ref().selected_path
		mut anchor := idx
		for i, e in ranked {
			if e.path == cur_path {
				anchor = i
				break
			}
		}
		lo := if anchor < idx { anchor } else { idx }
		hi := if anchor > idx { anchor } else { idx }
		for i := lo; i <= hi; i++ {
			s.selected_paths[ranked[i].path] = true
		}
		s.select_path_in_active_pane(target.path)
		s.status = 'Range selected ${s.selected_paths.len} item(s).'
		return
	}
	s.clear_selection()
	s.select_path_in_active_pane(target.path)
}

pub fn (mut s AppState) batch_enqueue_copy() {
	items := s.active_selected_entries()
	if items.len == 0 {
		s.status = 'Nothing selected to copy.'
		return
	}
	s.enqueue_transfer_checked('copy', items.map(it.path))
}

pub fn (mut s AppState) batch_enqueue_move() {
	items := s.active_selected_entries()
	if items.len == 0 {
		s.status = 'Nothing selected to move.'
		return
	}
	s.enqueue_transfer_checked('move', items.map(it.path))
}

pub fn (mut s AppState) batch_enqueue_delete() {
	items := s.active_selected_entries()
	if items.len == 0 {
		s.status = 'Nothing selected to delete.'
		return
	}
	for e in items {
		s.engine.enqueue(.delete, e.path, '', .skip)
	}
	s.clear_selection()
	s.status = 'Queued DELETE for ${items.len} item(s) (review in OPERATIONS).'
}

// ── New File / Duplicate / Batch Rename Pattern Builder ──────────────────

pub fn (mut s AppState) open_new_file_modal() {
	s.modal = .new_file
	s.modal_input = 'notes.txt'
	s.status = 'Enter new filename.'
}

pub fn (mut s AppState) open_batch_rename_modal() {
	items := s.active_selected_entries()
	if items.len == 0 {
		s.status = 'Select one or more items first.'
		return
	}
	s.batch_rule = ops.BatchRenameRule{
		pattern:       '{name}'
		case_mode:     'keep'
		counter_start: 1
		counter_pad:   2
	}
	s.refresh_batch_preview()
	s.modal = .batch_rename
	s.modal_input = 'item_{n}'
	s.status = 'Batch Rename Builder: ${items.len} item(s) — live preview ready.'
}

pub fn (mut s AppState) apply_batch_rename(pattern string) {
	items := s.active_selected_entries()
	pat := pattern.trim_space()
	if pat.len == 0 || items.len == 0 {
		return
	}
	mut renamed := 0
	for i, e in items {
		dot_idx := e.name.last_index('.') or { -1 }
		has_ext := e.kind != .dir && dot_idx > 0
		ext := if has_ext { e.name[dot_idx + 1..] } else { '' }
		stem := if has_ext { e.name[..dot_idx] } else { e.name }
		num := '${i + 1:02d}'
		mut new_stem := pat.replace('{n}', num).replace('{name}', stem)
		if !pat.contains('{n}') && !pat.contains('{name}') {
			new_stem = '${pat}_${num}'
		}
		new_name := if has_ext { '${new_stem}.${ext}' } else { new_stem }
		dst := domain.normalize_join(domain.parent_path(e.path), new_name)
		if dst == e.path {
			continue
		}
		job := s.engine.enqueue(.rename, e.path, dst, .skip)
		if res := s.engine.run_job_by_id(job.id, mut s.provider) {
			if res.status == .completed {
				renamed++
			}
		}
	}
	s.clear_selection()
	s.reload_both()
	s.status = 'Batch renamed ${renamed} item(s) with pattern "${pat}" (Undoable!).'
}

pub fn (mut s AppState) create_empty_file(name string) {
	trimmed := name.trim_space()
	if trimmed.len == 0 {
		return
	}
	dst := domain.normalize_join(s.active_pane_ref().path, trimmed)
	if s.provider.exists(dst) {
		s.status = '"${trimmed}" already exists.'
		return
	}
	s.provider.write_bytes(dst, []u8{}) or {
		s.status = 'Failed to create file: ${err.msg()}'
		return
	}
	s.reload_both()
	s.select_by_path(dst)
	s.status = 'Created empty file "${trimmed}".'
}

pub fn (mut s AppState) duplicate_selected_here() {
	entry := s.active_pane_ref().selected_entry() or { return }
	dst := domain.normalize_join(domain.parent_path(entry.path), entry.name)
	job := s.engine.enqueue(.copy, entry.path, dst, .rename_copy)
	s.engine.run_job_by_id(job.id, mut s.provider)
	s.reload_both()
	s.status = 'Duplicated ${entry.name} (Undoable!).'
}

// ── Archive Compress & Extract ───────────────────────────────────────────

pub fn (mut s AppState) compress_selected_to_zip() {
	if s.using_demo {
		s.status = 'Zip creation requires LOCAL FS.'
		return
	}
	if s.engine.is_busy() || s.journal_resuming {
		s.status = 'Background operations are running — wait for the queue to finish before compressing.'
		return
	}
	items := s.active_selected_entries()
	if items.len == 0 {
		s.status = 'Select files/folders to compress.'
		return
	}
	base_dir := s.active_pane_ref().path
	names := items.map(it.name)
	stem := if items.len == 1 {
		if items[0].kind == .file && domain.is_archive_ext(domain.file_ext(items[0].name)) {
			items[0].name.all_before_last('.')
		} else {
			items[0].name
		}
	} else {
		'atlas_bundle_${items.len}'
	}
	mut zip_name := '${stem}.zip'
	mut out_zip := domain.normalize_join(base_dir, zip_name)
	mut suffix := 1
	for s.provider.exists(out_zip) && suffix < 100 {
		zip_name = '${stem}_archive${suffix}.zip'
		out_zip = domain.normalize_join(base_dir, zip_name)
		suffix++
	}
	jpath := ops.default_journal_path()
	ops.upsert_journal_entry(jpath, ops.JournalEntry{
		kind:      'zip'
		dst_path:  out_zip
		base_dir:  base_dir
		rel_names: names
		status:    'in_progress'
	}) or {
		s.status = 'Zip aborted — journal write failed: ${err.msg()}'
		return
	}
	fs.create_zip_archive(base_dir, names, out_zip) or {
		ops.upsert_journal_entry(jpath, ops.JournalEntry{
			kind:      'zip'
			dst_path:  out_zip
			base_dir:  base_dir
			rel_names: names
			status:    'failed'
			error_msg: err.msg()
		}) or {}
		s.journal_pending = ops.load_journal(jpath).pending_count()
		s.status = 'Zip failed: ${err.msg()}'
		return
	}
	mut zip_cleanup := ''
	ops.remove_journal_entry(jpath, 'zip', '', out_zip) or { zip_cleanup = ' (journal cleanup pending: ${err.msg()})' }
	s.journal_pending = ops.load_journal(jpath).pending_count()
	s.reload_both()
	s.select_by_path(out_zip)
	s.status = 'Compressed ${items.len} item(s) -> ${zip_name}${zip_cleanup}'
}

pub fn (mut s AppState) extract_selected_archive(to_other bool) {
	if s.using_demo {
		s.status = 'Archive extraction requires LOCAL FS.'
		return
	}
	if s.engine.is_busy() || s.journal_resuming {
		s.status = 'Background operations are running — wait for the queue to finish before extracting.'
		return
	}
	entry := s.active_pane_ref().selected_entry() or { return }
	if entry.kind != .archive {
		s.status = 'Select an archive file first.'
		return
	}
	base_name := archive_base_name(entry.name)
	target_parent := if to_other { s.other_pane_ref().path } else { domain.parent_path(entry.path) }
	dst_dir := domain.normalize_join(target_parent, base_name)
	jpath := ops.default_journal_path()
	ops.upsert_journal_entry(jpath, ops.JournalEntry{
		kind:     'unzip'
		src_path: entry.path
		dst_path: dst_dir
		status:   'in_progress'
	}) or {
		s.status = 'Extract aborted — journal write failed: ${err.msg()}'
		return
	}
	fs.extract_archive(entry.path, dst_dir) or {
		ops.upsert_journal_entry(jpath, ops.JournalEntry{
			kind:      'unzip'
			src_path:  entry.path
			dst_path:  dst_dir
			status:    'failed'
			error_msg: err.msg()
		}) or {}
		s.journal_pending = ops.load_journal(jpath).pending_count()
		s.status = 'Extract failed: ${err.msg()}'
		return
	}
	mut ext_cleanup := ''
	ops.remove_journal_entry(jpath, 'unzip', entry.path, dst_dir) or { ext_cleanup = ' (journal cleanup pending: ${err.msg()})' }
	s.journal_pending = ops.load_journal(jpath).pending_count()
	s.reload_both()
	s.status = 'Extracted ${entry.name} -> ${dst_dir}${ext_cleanup}'
}

pub fn (mut s AppState) resume_interrupted_transfers() {
	if s.journal_resuming {
		return
	}
	if s.engine.is_busy() {
		s.status = 'Wait for background operations to finish before resuming transfers.'
		return
	}
	jpath := ops.default_journal_path()
	if ops.load_journal(jpath).pending_count() == 0 {
		s.journal_pending = 0
		return
	}
	s.journal_resuming = true
	s.status = 'Resuming interrupted transfers in background...'
	s.push_toast('RESUMING TRANSFERS...', 'cyan')
	spawn fn [mut s, jpath] () {
		rep := ops.resume_journal(jpath, fn (_ int, _ int, _ string) {})
		err_msg := if rep.errors.len > 0 { rep.errors[0] } else { '' }
		s.scan_mu.lock()
		s.journal_resume_completed = rep.completed
		s.journal_resume_skipped = rep.skipped
		s.journal_resume_failed = rep.failed
		s.journal_resume_error = err_msg
		s.journal_resume_ready = true
		s.scan_mu.unlock()
	}()
}

pub fn (mut s AppState) discard_interrupted_transfers() {
	if s.journal_resuming {
		s.status = 'Resume in progress — wait for it to finish before discarding.'
		return
	}
	if s.engine.is_busy() {
		s.status = 'Wait for background operations to finish before discarding the journal.'
		return
	}
	jpath := ops.default_journal_path()
	had_journal := ops.load_journal(jpath).entries.len > 0 || os.exists(jpath)
	mut discard_msg := ''
	if had_journal {
		ops.discard_journal(jpath) or {
			discard_msg = err.msg()
		}
	}
	if discard_msg.len > 0 {
		s.journal_corrupt = ops.load_journal(jpath).corrupt
		s.journal_pending = ops.load_journal(jpath).pending_count()
		s.status = 'Discard failed: ${discard_msg}'
		s.push_toast('JOURNAL DISCARD FAILED', 'red')
		return
	}
	s.journal_pending = 0
	s.journal_corrupt = false
	s.engine.clear_recovery_issues()
	s.recovery_issues = []ops.RecoveryIssue{}
	if had_journal {
		s.status = 'Cleared interrupted transfer journal and temp files.'
		s.push_toast('JOURNAL CLEARED', 'cyan')
	} else {
		s.status = 'Cleared recovery warnings (details remain in the Operations audit log).'
		s.push_toast('RECOVERY WARNINGS CLEARED', 'cyan')
	}
}

fn archive_base_name(name string) string {
	lower := name.to_lower()
	for compound in ['.tar.gz', '.tar.bz2', '.tar.xz', '.tar.zst', '.tgz'] {
		if lower.ends_with(compound) && name.len > compound.len {
			return name[..name.len - compound.len]
		}
	}
	base := name.all_before_last('.')
	return if base.len > 0 { base } else { name }
}

// ── Context Menu & OS Shell Actions ──────────────────────────────────────

pub fn (mut s AppState) open_context_menu(x f64, y f64) {
	s.ctx_x = x
	s.ctx_y = y
	s.ctx_open = true
}

pub fn (mut s AppState) open_context_menu_for(kind CtxKind, x f64, y f64, target string, index int, label string, id string, side domain.PaneSide) {
	s.ctx_kind = kind
	s.ctx_target = target
	s.ctx_index = index
	s.ctx_label = label
	s.ctx_id = id
	s.ctx_side = side
	s.open_context_menu(x, y)
}

pub fn (mut s AppState) close_context_menu() {
	s.ctx_open = false
	s.ctx_kind = .none
	s.ctx_target = ''
	s.ctx_index = -1
	s.ctx_label = ''
	s.ctx_id = ''
}

// ctx_entry_path resolves the target path captured when the context menu opened,
// falling back to the active pane selection for item menus.
pub fn (s &AppState) ctx_entry_path() string {
	if s.ctx_target.len > 0 {
		return s.ctx_target
	}
	if sel := s.active_pane_ref().selected_entry() {
		return sel.path
	}
	return ''
}

// ctx_selected_entry returns the entry under the context menu when available.
pub fn (s &AppState) ctx_selected_entry() ?domain.Entry {
	if s.ctx_target.len > 0 {
		pane := s.active_pane_ref()
		for e in pane.filtered {
			if e.path == s.ctx_target {
				return e
			}
		}
		for e in pane.entries {
			if e.path == s.ctx_target {
				return e
			}
		}
		if s.ctx_label.len > 0 {
			return domain.Entry{
				path:      s.ctx_target
				name:      s.ctx_label
				kind:      if s.ctx_target.ends_with('/') { .dir } else { .file }
				extension: domain.file_ext(s.ctx_target)
			}
		}
	}
	return s.active_pane_ref().selected_entry()
}

pub fn (mut s AppState) open_path_default(path string) {
	if path.len == 0 {
		return
	}
	msg := fs.open_default_app(path) or {
		s.status = 'Open failed: ${err.msg()}'
		return
	}
	s.status = msg
}

pub fn (mut s AppState) open_path_with(path string) {
	if path.len == 0 {
		return
	}
	msg := fs.open_with_dialog(path) or {
		s.status = 'Open With failed: ${err.msg()}'
		return
	}
	s.status = msg
}

pub fn (mut s AppState) open_path_vscode(path string) {
	if path.len == 0 {
		return
	}
	msg := fs.open_in_vscode(path) or {
		s.status = 'VS Code: ${err.msg()}'
		return
	}
	s.status = msg
}

pub fn (mut s AppState) reveal_path_explorer(path string) {
	if path.len == 0 {
		return
	}
	msg := fs.reveal_in_explorer(path) or {
		s.status = 'Explorer: ${err.msg()}'
		return
	}
	s.status = msg
}

// open_terminal_in launches the detected terminal inside path (or the active
// folder in demo mode, where virtual paths do not exist on disk).
pub fn (mut s AppState) open_terminal_in(path string) {
	mut target := path
	if s.using_demo || target.len == 0 {
		target = os.getwd()
	} else if target.contains('::') {
		target = domain.parent_path(target.all_before('::'))
	}
	msg := fs.open_terminal_at(target) or {
		s.status = 'Terminal launch failed: ${err.msg()}'
		return
	}
	s.status = msg
}

pub fn (mut s AppState) open_selected_default() {
	entry := s.active_pane_ref().selected_entry() or { return }
	s.open_path_default(entry.path)
}

pub fn (mut s AppState) open_selected_with() {
	entry := s.active_pane_ref().selected_entry() or { return }
	s.open_path_with(entry.path)
}

pub fn (mut s AppState) open_selected_vscode() {
	entry := s.active_pane_ref().selected_entry() or { return }
	s.open_path_vscode(entry.path)
}

pub fn (mut s AppState) reveal_selected_explorer(use_dir bool) {
	target := if use_dir {
		s.active_pane_ref().path
	} else if sel := s.active_pane_ref().selected_entry() {
		sel.path
	} else {
		s.active_pane_ref().path
	}
	s.reveal_path_explorer(target)
}

// ── Clipboard (Cut / Copy / Paste) ───────────────────────────────────────

pub fn (mut s AppState) clip_copy_selected() {
	items := s.active_selected_entries()
	if items.len == 0 {
		s.status = 'Select one or more items to copy.'
		return
	}
	s.clip_paths = items.map(it.path)
	s.clip_op = 'copy'
	os_ok := if !s.using_demo { fs.set_clipboard_files(s.clip_paths, false) } else { false }
	suffix := if os_ok { ' + OS clipboard' } else { '' }
	s.status = 'Copied ${items.len} item(s) to ATLAS clipboard${suffix} (Ctrl+V to paste).'
	s.push_toast('Copied ${items.len} item(s)', 'yellow')
}

pub fn (mut s AppState) clip_cut_selected() {
	items := s.active_selected_entries()
	if items.len == 0 {
		s.status = 'Select one or more items to cut.'
		return
	}
	s.clip_paths = items.map(it.path)
	s.clip_op = 'cut'
	os_ok := if !s.using_demo { fs.set_clipboard_files(s.clip_paths, true) } else { false }
	suffix := if os_ok { ' + OS clipboard' } else { '' }
	s.status = 'Cut ${items.len} item(s)${suffix} — paste into a folder to move.'
	s.push_toast('Cut ${items.len} item(s)', 'magenta')
}

pub fn (mut s AppState) clip_clear() {
	s.clip_paths = []string{}
	s.clip_op = ''
}

fn normalize_clip_path(p string) string {
	return p.replace('\\', '/').trim_right('/').to_lower()
}

fn clip_paths_match(a []string, b []string) bool {
	if a.len != b.len {
		return false
	}
	mut b_set := map[string]int{}
	for p in b {
		k := normalize_clip_path(p)
		b_set[k] = (b_set[k] or { 0 }) + 1
	}
	for p in a {
		k := normalize_clip_path(p)
		cnt := b_set[k] or { 0 }
		if cnt <= 0 {
			return false
		}
		b_set[k] = cnt - 1
	}
	return true
}

pub fn (mut s AppState) clip_paste_into(dir string) {
	mut src_paths := s.clip_paths.clone()
	mut cut := s.clip_op == 'cut'
	mut from_os := false
	if !s.using_demo {
		if os_clip := fs.get_clipboard_files() {
			if os_clip.paths.len > 0 {
				internal_pair := s.clip_paths.len > 0 && os_clip.cut == cut
					&& clip_paths_match(s.clip_paths, os_clip.paths)
				if !internal_pair {
					src_paths = os_clip.paths.clone()
					cut = os_clip.cut
					from_os = true
				}
			}
		}
	}
	if src_paths.len == 0 {
		s.status = 'Clipboard is empty.'
		return
	}
	if dir.len == 0 || dir.contains('::') {
		s.status = 'Cannot paste into a virtual archive path.'
		return
	}
	group := s.engine.new_group()
	mut pasted := 0
	mut skipped := 0
	for src in src_paths {
		name := src.all_after_last('/')
		if name.len == 0 {
			continue
		}
		if dir == src || dir.starts_with(src + '/') {
			skipped++
			continue
		}
		dst := domain.normalize_join(dir, name)
		if dst == src {
			skipped++
			continue
		}
		job := if cut {
			s.engine.enqueue_grouped(group, .move, src, dst, .skip)
		} else {
			s.engine.enqueue_grouped(group, .copy, src, dst, .rename_copy)
		}
		if res := s.engine.run_job_by_id(job.id, mut s.provider) {
			if res.status == .completed {
				pasted++
			}
		}
	}
	if cut && pasted > 0 && !from_os {
		s.clip_clear()
	}
	if pasted > 0 {
		s.clear_selection()
		s.reload_both()
	}
	verb := if cut { 'Moved' } else { 'Pasted' }
	if pasted > 0 {
		extra := if skipped > 0 { ' (${skipped} skipped)' } else { '' }
		s.status = '${verb} ${pasted} item(s) -> ${dir}${extra}'
		s.push_toast_undo('${verb} ${pasted} item(s)', 'green')
	} else if skipped > 0 {
		s.status = 'Cannot paste a folder into itself.'
	} else {
		s.status = 'Nothing pasted (target may already exist).'
	}
}

// ── Workspace Tabs & Bookmarks ────────────────────────────────────────────

pub fn (mut s AppState) duplicate_tab(idx int) {
	if idx < 0 || idx >= s.tabs.len {
		return
	}
	s.sync_active_tab()
	src := s.tabs[idx]
	s.tabs << WorkspaceTab{
		title:      src.title
		left_path:  src.left_path
		right_path: src.right_path
	}
	s.active_tab_idx = s.tabs.len - 1
	s.navigate_pair(src.left_path, src.right_path, false)
	s.status = 'Duplicated tab "${src.title}".'
}

pub fn (mut s AppState) close_other_tabs(idx int) {
	if idx < 0 || idx >= s.tabs.len || s.tabs.len <= 1 {
		return
	}
	s.sync_active_tab()
	keep := s.tabs[idx]
	s.tabs = [keep]
	s.active_tab_idx = 0
	s.navigate_pair(keep.left_path, keep.right_path, false)
	s.status = 'Closed other tabs.'
}

pub fn (mut s AppState) pin_path(path string) {
	if path.len == 0 {
		return
	}
	for bm in s.bookmarks {
		if bm.path == path {
			s.status = '${bm.label} is already pinned.'
			return
		}
	}
	label := path.all_after_last('/')
	s.bookmarks << domain.Bookmark{
		label: if label.len > 0 { label } else { path }
		path:  path
		tag:   'dir'
	}
	s.status = 'Pinned "${label}" to Workspaces.'
}

pub fn (mut s AppState) unpin_bookmark(idx int) {
	if idx < 0 || idx >= s.bookmarks.len {
		return
	}
	bm := s.bookmarks[idx]
	s.bookmarks.delete(idx)
	s.status = 'Unpinned "${bm.label}" from Workspaces.'
}

// ── Search History & Results ──────────────────────────────────────────────

pub fn (mut s AppState) remove_saved_search(idx int) {
	if idx < 0 || idx >= s.saved_searches.len {
		return
	}
	q := s.saved_searches[idx]
	s.saved_searches.delete(idx)
	if s.idx_ready {
		s.idx.delete_search(q) or {}
	}
	s.status = 'Removed saved search "${q}".'
}

pub fn (mut s AppState) clear_search() {
	s.search_query = ''
	s.search_results = []domain.Entry{}
	s.search_page = 0
	s.search_facet = ''
	s.dup_summary = ''
	s.dup_groups = []ops.DuplicateGroup{}
	s.status = 'Cleared search results.'
}

pub fn (mut s AppState) open_search_hit(idx int) {
	if idx < 0 || idx >= s.search_results.len {
		return
	}
	hit := s.search_results[idx]
	parent := if hit.kind == .dir { hit.path } else { domain.parent_path(hit.path) }
	s.navigate(s.active_pane, parent, true)
	s.select_by_path(hit.path)
	s.set_mode(.browser)
}

// ── Plugins ───────────────────────────────────────────────────────────────

pub fn (mut s AppState) reload_plugins() {
	mut prev := map[string]bool{}
	for pl in s.plugins {
		if !pl.builtin {
			prev[pl.id] = pl.enabled
		}
	}
	s.plugins = fs.probe_system_capabilities(s.idx.has_fts5)
	mut users := plugins.load_installed_manifests()
	for i in 0..users.len {
		if users[i].available && (prev[users[i].id] or { false }) {
			users[i] = domain.PluginManifest{
				...users[i]
				enabled: true
			}
		}
	}
	s.plugins << users
	s.status = 'Reloaded plugins & capabilities (${s.plugins.len} entries).'
}

pub fn (mut s AppState) reveal_plugin_dir() {
	dir := plugins.default_manifest_dir()
	if dir.len == 0 {
		s.status = 'No plugins/manifests folder found.'
		return
	}
	abs_dir := if os.is_abs_path(dir) { dir } else { os.join_path(os.getwd(), dir) }
	s.reveal_path_explorer(abs_dir.replace('\\', '/'))
}

// ── Operation History Stepping ────────────────────────────────────────────

pub fn (mut s AppState) undo_steps(n int) {
	if n <= 0 {
		return
	}
	mut done := 0
	mut last := ''
	for _ in 0..n {
		msg := s.engine.undo_last(mut s.provider) or { break }
		last = msg
		done++
	}
	if done > 0 {
		s.reload_both()
		s.status = if done == 1 { last } else { 'Undid ${done} operation(s): ${last}' }
	} else {
		s.status = 'Nothing to undo.'
	}
}

pub fn (mut s AppState) redo_steps(n int) {
	if n <= 0 {
		return
	}
	mut done := 0
	mut last := ''
	for _ in 0..n {
		msg := s.engine.redo_last(mut s.provider) or { break }
		last = msg
		done++
	}
	if done > 0 {
		s.reload_both()
		s.status = if done == 1 { last } else { 'Redid ${done} operation(s): ${last}' }
	} else {
		s.status = 'Nothing to redo.'
	}
}

// ── Search Facets ────────────────────────────────────────────────────────

pub fn (mut s AppState) set_search_facet(facet string) {
	s.search_facet = if s.search_facet == facet { '' } else { facet }
	s.run_search_with_facets(s.search_query)
}

// spatial_ranked_entries returns active pane's cached ranked list, narrowed live
// by spatial_filter when the user types inside the SPATIAL tab.
pub fn (s &AppState) spatial_ranked_entries() []domain.Entry {
	ranked := s.active_pane_ref().cached_top_ranked
	q := s.spatial_filter.trim_space().to_lower()
	if q.len == 0 {
		return ranked
	}
	return ranked.filter(it.name.to_lower().contains(q) || it.extension.to_lower().contains(q))
}

// escalate_spatial_search promotes the Spatial inline filter into the SEARCH tab
// with the current Spatial folder locked as a recursive search target root.
pub fn (mut s AppState) escalate_spatial_search() {
	root := s.active_pane_ref().path
	query := s.spatial_filter.trim_space()
	s.spatial_filter = ''
	s.search_scope_root = root
	s.set_mode(.search)
	s.run_search_with_facets(query)
}

pub fn (mut s AppState) clear_search_scope() {
	s.search_scope_root = ''
	s.run_search_with_facets(s.search_query)
}

fn (s &AppState) run_scoped_recursive_search(root string, query string, exts []string, min_sz i64) []domain.Entry {
	q := query.trim_space().to_lower()
	mut hits := []domain.Entry{}
	mut visited := map[string]bool{}
	mut queue := [root]
	mut head := 0
	mut scanned := 0
	for head < queue.len && scanned < 600 && hits.len < 200 {
		dir := queue[head]
		head++
		if visited[dir] {
			continue
		}
		visited[dir] = true
		scanned++
		entries := s.provider.list(dir) or { continue }
		for e in entries {
			if e.name in ['node_modules', '.git', 'target', '.dart_tool', '\$RECYCLE.BIN', '\$Recycle.Bin', 'System Volume Information'] {
				continue
			}
			if e.kind == .dir && queue.len - head < 512 {
				queue << e.path
			}
			if q.len > 0 && !e.name.to_lower().contains(q) && !e.extension.to_lower().contains(q) {
				continue
			}
			if exts.len > 0 && e.extension !in exts {
				continue
			}
			if min_sz > 0 && e.size < min_sz {
				continue
			}
			hits << e
			if hits.len >= 200 {
				break
			}
		}
	}
	return hits
}

fn scoped_recursive_search_local(root string, query string, exts []string, min_sz i64) []domain.Entry {
	q := query.trim_space().to_lower()
	local := fs.new_local_fs()
	mut hits := []domain.Entry{}
	mut visited := map[string]bool{}
	mut queue := [root]
	mut head := 0
	mut scanned := 0
	for head < queue.len && scanned < 600 && hits.len < 200 {
		dir := queue[head]
		head++
		if visited[dir] {
			continue
		}
		visited[dir] = true
		scanned++
		entries := local.list(dir) or { continue }
		for e in entries {
			if e.name in ['node_modules', '.git', 'target', '.dart_tool', '\$RECYCLE.BIN', '\$Recycle.Bin', 'System Volume Information'] {
				continue
			}
			if e.kind == .dir && queue.len - head < 512 {
				queue << e.path
			}
			if q.len > 0 && !e.name.to_lower().contains(q) && !e.extension.to_lower().contains(q) {
				continue
			}
			if exts.len > 0 && e.extension !in exts {
				continue
			}
			if min_sz > 0 && e.size < min_sz {
				continue
			}
			hits << e
			if hits.len >= 200 {
				break
			}
		}
	}
	return hits
}

pub fn (mut s AppState) run_search_with_facets(query string) {
	s.invalidate_scoped_search()
	s.search_sel = -1
	s.search_query = query
	mut exts := []string{}
	mut min_sz := i64(0)
	match s.search_facet {
		'code' { exts = ['v', 'vml', 'py', 'js', 'ts', 'go', 'rs', 'c', 'h', 'json', 'toml', 'sql'] }
		'media' { exts = ['png', 'jpg', 'jpeg', 'gif', 'bmp', 'webp', 'exr', 'mp4', 'mkv', 'mp3', 'wav', 'flac'] }
		'archive' { exts = ['zip', '7z', 'tar', 'gz', 'rar', 'xz', 'iso'] }
		'docs' { exts = ['md', 'txt', 'pdf', 'docx', 'csv'] }
		'big1m' { min_sz = 1024 * 1024 }
		'big100m' { min_sz = 100 * 1024 * 1024 }
		else {}
	}
	if s.search_scope_root.len > 0 {
		root := s.search_scope_root
		scope_name := root.all_after_last('/')
		scope_label := if scope_name.len > 0 { scope_name } else { root }
		if s.using_demo {
			hits := s.run_scoped_recursive_search(root, query, exts, min_sz)
			s.search_results = hits
			s.search_page = 0
			s.status = 'Recursive search in ${scope_label}: ${hits.len} match(es).'
			return
		}
		s.search_results = []domain.Entry{}
		s.search_page = 0
		s.scan_mu.lock()
		s.search_req_id++
		req := s.search_req_id
		s.search_loading = true
		s.scan_mu.unlock()
		s.status = 'Searching ${scope_label} recursively...'
		spawn fn (mut st AppState, my_req int, target string, q string, e_list []string, min_bytes i64) {
			hits := scoped_recursive_search_local(target, q, e_list, min_bytes)
			st.scan_mu.lock()
			if my_req == st.search_req_id {
				st.search_pending_hits = hits
				st.search_pending_req = my_req
				st.search_pending_ready = true
				st.search_loading = false
			}
			st.scan_mu.unlock()
		}(mut s, req, root, query, exts, min_sz)
		return
	}
	if s.idx_ready && s.indexed_count > 0 {
		q := domain.Query{
			text:       query
			extensions: exts
			min_size:   min_sz
		}
		hits := s.idx.search_all_facets(q)
		s.search_results = hits
		s.search_page = 0
		mode_lbl := if s.idx.has_fts5 { 'FTS5' } else { 'SQL' }
		s.status = '${mode_lbl} search: ${hits.len} match(es) (facet: ${if s.search_facet.len > 0 { s.search_facet.to_upper() } else { 'ALL' }}).'
		return
	}
	s.run_search(query)
}
