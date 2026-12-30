module app

import domain
import fs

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
	for e in s.active_pane_ref().filtered {
		s.selected_paths[e.path] = true
	}
	s.status = 'Selected all ${s.selected_paths.len} item(s).'
}

pub fn (mut s AppState) clear_selection() {
	s.selected_paths = map[string]bool{}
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

pub fn (mut s AppState) batch_enqueue_copy() {
	items := s.active_selected_entries()
	if items.len == 0 {
		s.status = 'Nothing selected to copy.'
		return
	}
	dst_dir := s.other_pane_ref().path
	for e in items {
		dst := domain.normalize_join(dst_dir, e.name)
		s.engine.enqueue(.copy, e.path, dst, .rename_copy)
	}
	s.status = 'Queued COPY for ${items.len} item(s) -> ${dst_dir}'
}

pub fn (mut s AppState) batch_enqueue_move() {
	items := s.active_selected_entries()
	if items.len == 0 {
		s.status = 'Nothing selected to move.'
		return
	}
	dst_dir := s.other_pane_ref().path
	for e in items {
		dst := domain.normalize_join(dst_dir, e.name)
		s.engine.enqueue(.move, e.path, dst, .skip)
	}
	s.status = 'Queued MOVE for ${items.len} item(s) -> ${dst_dir}'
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
	s.modal = .batch_rename
	s.modal_input = 'item_{n}'
	s.status = 'Pattern for ${items.len} item(s): use {n} for numbering, {name} for original stem.'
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
		s.engine.run_job_by_id(job.id, mut s.provider)
		renamed++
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
	items := s.active_selected_entries()
	if items.len == 0 {
		s.status = 'Select files/folders to compress.'
		return
	}
	base_dir := s.active_pane_ref().path
	names := items.map(it.name)
	zip_name := if items.len == 1 { '${items[0].name}.zip' } else { 'atlas_bundle_${items.len}.zip' }
	out_zip := domain.normalize_join(base_dir, zip_name)
	fs.create_zip_archive(base_dir, names, out_zip) or {
		s.status = 'Zip failed: ${err.msg()}'
		return
	}
	s.reload_both()
	s.select_by_path(out_zip)
	s.status = 'Compressed ${items.len} item(s) -> ${zip_name}'
}

pub fn (mut s AppState) extract_selected_archive(to_other bool) {
	if s.using_demo {
		s.status = 'Archive extraction requires LOCAL FS.'
		return
	}
	entry := s.active_pane_ref().selected_entry() or { return }
	if entry.kind != .archive {
		s.status = 'Select an archive file first.'
		return
	}
	base_name := entry.name.all_before_last('.')
	target_parent := if to_other { s.other_pane_ref().path } else { domain.parent_path(entry.path) }
	dst_dir := domain.normalize_join(target_parent, base_name)
	fs.extract_archive(entry.path, dst_dir) or {
		s.status = 'Extract failed: ${err.msg()}'
		return
	}
	s.reload_both()
	s.status = 'Extracted ${entry.name} -> ${dst_dir}'
}

// ── Context Menu & OS Shell Actions ──────────────────────────────────────

pub fn (mut s AppState) open_context_menu(x f64, y f64) {
	s.ctx_x = x
	s.ctx_y = y
	s.ctx_open = true
}

pub fn (mut s AppState) close_context_menu() {
	s.ctx_open = false
}

pub fn (mut s AppState) open_selected_default() {
	entry := s.active_pane_ref().selected_entry() or { return }
	msg := fs.open_default_app(entry.path) or {
		s.status = 'Open failed: ${err.msg()}'
		return
	}
	s.status = msg
}

pub fn (mut s AppState) open_selected_with() {
	entry := s.active_pane_ref().selected_entry() or { return }
	msg := fs.open_with_dialog(entry.path) or {
		s.status = 'Open With failed: ${err.msg()}'
		return
	}
	s.status = msg
}

pub fn (mut s AppState) open_selected_vscode() {
	entry := s.active_pane_ref().selected_entry() or { return }
	msg := fs.open_in_vscode(entry.path) or {
		s.status = 'VS Code: ${err.msg()}'
		return
	}
	s.status = msg
}

pub fn (mut s AppState) reveal_selected_explorer(use_dir bool) {
	target := if use_dir {
		s.active_pane_ref().path
	} else if sel := s.active_pane_ref().selected_entry() {
		sel.path
	} else {
		s.active_pane_ref().path
	}
	msg := fs.reveal_in_explorer(target) or {
		s.status = 'Explorer: ${err.msg()}'
		return
	}
	s.status = msg
}

// ── Search Facets ────────────────────────────────────────────────────────

pub fn (mut s AppState) set_search_facet(facet string) {
	s.search_facet = if s.search_facet == facet { '' } else { facet }
	s.run_search_with_facets(s.search_query)
}

pub fn (mut s AppState) run_search_with_facets(query string) {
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
	if s.idx_ready && s.indexed_count > 0 {
		q := domain.Query{
			text:       query
			extensions: exts
			min_size:   min_sz
		}
		hits := s.idx.search_all_facets(q)
		s.search_results = hits
		mode_lbl := if s.idx.has_fts5 { 'FTS5' } else { 'SQL' }
		s.status = '${mode_lbl} search: ${hits.len} match(es) (facet: ${if s.search_facet.len > 0 { s.search_facet.to_upper() } else { 'ALL' }}).'
		return
	}
	s.run_search(query)
}
