module app

import os
import time
import domain
import fs
import ops

// ── Toast with optional 1-click Undo ─────────────────────────────────────

pub fn (mut s AppState) push_toast_undo(msg string, color string) {
	s.toast_msg = msg
	s.toast_color = color
	s.toast_undo = true
	s.toast_expires = time.now().unix() + 6
}

// ── Selection Power Tools ────────────────────────────────────────────────

pub fn (mut s AppState) invert_selection() {
	pane := s.active_pane_ref()
	mut next := map[string]bool{}
	for e in pane.filtered {
		if !s.selected_paths[e.path] {
			next[e.path] = true
		}
	}
	s.selected_paths = next
	s.status = 'Inverted selection: ${s.selected_paths.len} item(s).'
	s.push_toast('${s.selected_paths.len} selected', 'cyan')
}

pub fn (mut s AppState) select_same_ext() {
	pane := s.active_pane_ref()
	sel := pane.selected_entry() or {
		s.status = 'Select a file first.'
		return
	}
	if sel.kind == .dir {
		s.status = 'Select a file to match extension.'
		return
	}
	target_ext := sel.extension.to_lower()
	mut next := map[string]bool{}
	for e in pane.filtered {
		if e.kind != .dir && e.extension.to_lower() == target_ext {
			next[e.path] = true
		}
	}
	s.selected_paths = next
	lbl := if target_ext.len > 0 { '.${target_ext}' } else { 'no-ext' }
	s.status = 'Selected ${next.len} ${lbl} file(s).'
	s.push_toast('${next.len} ${lbl} files', 'yellow')
}

pub fn (mut s AppState) open_pattern_select_modal(deselect bool) {
	s.modal = .pattern_select
	s.modal_input = if deselect { '-*.tmp' } else { '*.png' }
}

pub fn (mut s AppState) apply_pattern_select(raw string) {
	q := raw.trim_space()
	if q.len == 0 {
		return
	}
	deselect := q.starts_with('-')
	pat := if deselect || q.starts_with('+') { q[1..].trim_space() } else { q }
	pane := s.active_pane_ref()
	mut count := 0
	for e in pane.filtered {
		if domain.glob_match(pat, e.name) {
			if deselect {
				s.selected_paths.delete(e.path)
			} else {
				s.selected_paths[e.path] = true
			}
			count++
		}
	}
	verb := if deselect { 'Deselected' } else { 'Matched' }
	s.status = '${verb} ${count} item(s) for "${pat}".'
	s.push_toast('${verb} ${count} items', if deselect { 'magenta' } else { 'yellow' })
}

// ── Dual-Pane & Sort Controls ────────────────────────────────────────────

pub fn (mut s AppState) mirror_pane_to_other() {
	src := s.active_pane_ref().path
	other := if s.active_pane == .left { domain.PaneSide.right } else { domain.PaneSide.left }
	s.navigate(other, src, true)
	s.status = 'Mirrored ${src} to opposite pane.'
	s.push_toast('PANES MIRRORED', 'cyan')
}

pub fn (mut s AppState) toggle_sync_panes() {
	s.sync_panes = !s.sync_panes
	s.config_dirty = true
	lbl := if s.sync_panes { 'Sync Panes: ON' } else { 'Sync Panes: OFF' }
	s.status = lbl
	s.push_toast(lbl.to_upper(), if s.sync_panes { 'green' } else { 'cyan' })
}

pub fn (mut s AppState) toggle_single_instance() {
	s.single_instance = !s.single_instance
	s.config_dirty = true
	if s.single_instance && !s.using_demo {
		if !fs.acquire_single_instance('') {
			s.status = 'Single-Instance Mode: ON (another ATLAS instance is already running)'
			s.push_toast('SINGLE-INSTANCE: ON', 'cyan')
			return
		}
	}
	lbl := if s.single_instance { 'Single-Instance Mode: ON' } else { 'Single-Instance Mode: OFF' }
	s.status = lbl
	s.push_toast(lbl.to_upper(), if s.single_instance { 'green' } else { 'cyan' })
}

pub fn (mut s AppState) toggle_folders_first() {
	s.folders_first = !s.folders_first
	s.apply_filter(.left)
	s.apply_filter(.right)
	s.config_dirty = true
	lbl := if s.folders_first { 'Folders First: ON' } else { 'Folders First: OFF' }
	s.status = lbl
	s.push_toast(lbl.to_upper(), 'yellow')
}

pub fn (mut s AppState) cycle_tab(delta int) {
	if s.tabs.len <= 1 {
		return
	}
	s.sync_active_tab()
	mut next := s.active_tab_idx + delta
	if next < 0 {
		next = s.tabs.len - 1
	} else if next >= s.tabs.len {
		next = 0
	}
	s.switch_tab(next)
}

// ── Per-Folder View Memory ───────────────────────────────────────────────

fn encode_sort_field(f domain.SortField) string {
	return match f {
		.name { 'name' }
		.size { 'size' }
		.modified { 'modified' }
		.kind { 'kind' }
		.ext { 'ext' }
		.count { 'count' }
	}
}

fn decode_sort_field(s string) domain.SortField {
	return match s {
		'size' { .size }
		'modified' { .modified }
		'kind' { .kind }
		'ext' { .ext }
		'count' { .count }
		else { .name }
	}
}

pub fn (mut s AppState) remember_folder_view(side domain.PaneSide) {
	pane := if side == .left { &s.left } else { &s.right }
	key := pane.path.replace('\\', '/').to_lower()
	if key.len == 0 || key.contains('::') {
		return
	}
	val := '${if pane.view_mode == .grid { '1' } else { '0' }}|${encode_sort_field(pane.sort_field)}|${if pane.sort_dir == .desc { 'd' } else { 'a' }}'
	s.folder_views[key] = val
	s.config_dirty = true
}

pub fn (mut s AppState) restore_folder_view(side domain.PaneSide, path string) {
	key := path.replace('\\', '/').to_lower()
	raw := s.folder_views[key] or { return }
	parts := raw.split('|')
	if parts.len < 3 {
		return
	}
	mut pane := if side == .left { &s.left } else { &s.right }
	pane.view_mode = if parts[0] == '1' { .grid } else { .list }
	pane.sort_field = decode_sort_field(parts[1])
	pane.sort_dir = if parts[2] == 'd' { .desc } else { .asc }
}

// ── Flat / Branch View (Ctrl+B) ──────────────────────────────────────────

pub fn (mut s AppState) toggle_flat_view() {
	side := s.active_pane
	root := s.active_pane_ref().path
	is_on := if side == .left { s.flat_view_left } else { s.flat_view_right }
	if is_on {
		s.scan_mu.lock()
		s.flat_req_id++
		s.flat_pending_ready = false
		s.flat_pending_entries = []domain.Entry{}
		s.flat_loading = false
		s.scan_mu.unlock()
		if side == .left {
			s.flat_view_left = false
		} else {
			s.flat_view_right = false
		}
		s.navigate(side, root, false)
		s.push_toast('FLAT VIEW OFF', 'cyan')
		return
	}
	if s.using_demo || root.contains('::') || root.len == 0 {
		s.status = 'Flat view requires a live local folder.'
		return
	}
	if side == .left {
		s.flat_view_left = true
	} else {
		s.flat_view_right = true
	}
	s.scan_mu.lock()
	s.flat_req_id++
	req := s.flat_req_id
	s.flat_loading = true
	s.flat_pending_ready = false
	s.scan_mu.unlock()
	s.status = 'Scanning Flat / Branch View for ${root}...'
	s.push_toast('SCANNING FLAT VIEW...', 'yellow')
	spawn fn [mut s, side, root, req] () {
		entries := walk_flat_limited(root, 1500, 6)
		s.scan_mu.lock()
		if req == s.flat_req_id {
			s.flat_pending_side = side
			s.flat_pending_path = root
			s.flat_pending_entries = entries
			s.flat_pending_req = req
			s.flat_pending_ready = true
			s.flat_loading = false
		}
		s.scan_mu.unlock()
	}()
}

fn walk_flat_limited(root string, max_files int, max_depth int) []domain.Entry {
	mut out := []domain.Entry{}
	mut stack_dir := [root.replace('\\', '/').trim_right('/')]
	mut stack_depth := [0]
	norm_root := root.replace('\\', '/').trim_right('/')
	for stack_dir.len > 0 && out.len < max_files {
		dir := stack_dir.pop()
		depth := stack_depth.pop()
		items, _ := fs.walk_dir_limited(dir, 500) or { continue }
		for it in items {
			if out.len >= max_files {
				break
			}
			full := '${dir}/${it.name}'
			if it.is_dir {
				if depth < max_depth && !it.is_link && it.name.to_lower() !in ['.git', 'node_modules', '\$recycle.bin'] {
					stack_dir << full
					stack_depth << depth + 1
				}
			} else {
				rel := if full.starts_with(norm_root + '/') { full[norm_root.len + 1..] } else { it.name }
				out << domain.Entry{
					provider_id:  'local'
					path:         full
					name:         it.name
					display_name: rel
					kind:         .file
					size:         it.size
					modified:     it.modified
					extension:    domain.file_ext(it.name)
					hidden:       it.hidden
				}
			}
		}
	}
	return out
}

// ── On-Demand Folder Size Calculation (Space) ────────────────────────────

pub fn (mut s AppState) calc_selected_dir_size() {
	entry := s.active_pane_ref().selected_entry() or { return }
	if entry.kind != .dir || s.using_demo || entry.path.contains('::') {
		s.status = 'Select a local folder to calculate its size.'
		return
	}
	target := entry.path
	s.scan_mu.lock()
	mut cached_scanned := false
	mut cached_bytes := i64(0)
	mut cached_items := 0
	if st := s.dir_stats_cache[target] {
		cached_scanned = st.scanned
		cached_bytes = st.total_bytes
		cached_items = st.item_count
	}
	s.scan_mu.unlock()
	if cached_scanned {
		s.status = '${entry.name}: ${domain.format_bytes(cached_bytes)} (${cached_items} items, cached)'
		s.push_toast('${entry.name}: ${domain.format_bytes(cached_bytes)}', 'green')
		return
	}
	s.status = 'Calculating size of ${entry.name}...'
	s.push_toast('SIZING ${entry.name}...', 'cyan')
	spawn fn [mut s, target] () {
		st := fs.scan_dir_stats(target, 25000, 1500)
		s.scan_mu.lock()
		s.dir_stats_cache[target] = st
		s.stats_dirty = true
		s.bg_toast_msg = '${os.file_name(target)}: ${domain.format_bytes(st.total_bytes)} (${st.item_count})'
		s.bg_toast_color = 'green'
		s.bg_toast_undo = false
		s.bg_toast_ready = true
		s.scan_mu.unlock()
	}()
}

// ── Checksum Suite (MD5 / SHA-1 / SHA-256 / SHA-512) ─────────────────────

pub fn (mut s AppState) open_checksum_suite() {
	entry := s.active_pane_ref().selected_entry() or {
		s.status = 'Select a file to checksum.'
		return
	}
	if entry.kind == .dir || entry.kind == .symlink || entry.path.contains('::') {
		s.status = 'Checksums require a regular local file.'
		return
	}
	if s.using_demo {
		s.checksum_suite = ops.ChecksumSuite{
			path:   entry.path
			name:   entry.name
			md5:    'd41d8cd98f00b204e9800998ecf8427e'
			sha1:   'da39a3ee5e6b4b0d3255bfef95601890afd80709'
			sha256: 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'
			sha512: 'cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce...'
		}
		s.checksum_ready = true
		s.modal = .checksum_suite
		return
	}
	if s.checksum_loading {
		s.status = 'Checksum computation already in progress...'
		return
	}
	s.scan_mu.lock()
	s.checksum_req_id++
	req := s.checksum_req_id
	s.checksum_loading = true
	s.checksum_pending_ready = false
	s.scan_mu.unlock()
	path_copy := entry.path
	s.status = 'Computing MD5 / SHA-1 / SHA-256 / SHA-512 for ${entry.name}...'
	s.push_toast('HASHING ${entry.name}...', 'cyan')
	spawn fn [mut s, path_copy, req] () {
		suite := ops.compute_checksums(path_copy) or {
			s.scan_mu.lock()
			if req == s.checksum_req_id {
				s.checksum_pending_req = req
				s.checksum_pending_err = err.msg()
				s.checksum_pending_suite = ops.ChecksumSuite{}
				s.checksum_pending_ready = true
			}
			s.scan_mu.unlock()
			return
		}
		s.scan_mu.lock()
		if req == s.checksum_req_id {
			s.checksum_pending_req = req
			s.checksum_pending_suite = suite
			s.checksum_pending_err = ''
			s.checksum_pending_ready = true
		}
		s.scan_mu.unlock()
	}()
}

pub fn (mut s AppState) export_sha256_sidecar() {
	if !s.checksum_ready || s.checksum_suite.sha256.len != 64 || s.using_demo {
		return
	}
	out := ops.write_sha256_sidecar(s.checksum_suite.path, s.checksum_suite.sha256) or {
		s.status = 'Sidecar error: ${err.msg()}'
		return
	}
	s.reload_both()
	s.status = 'Saved ${os.file_name(out)}'
	s.push_toast('SAVED .SHA256 SIDECAR', 'green')
}

// ── Native OS Actions (Properties, Admin, Symlink, Junction, Recycle Bin) ─

pub fn (mut s AppState) open_selected_properties() {
	target := if sel := s.active_pane_ref().selected_entry() { sel.path } else { s.active_pane_ref().path }
	if s.using_demo || target.contains('::') {
		s.status = 'Properties dialog is available for local files only.'
		return
	}
	msg := fs.show_properties_dialog(target) or {
		s.status = err.msg()
		return
	}
	s.status = msg
}

pub fn (mut s AppState) open_selected_elevated(dir_mode bool) {
	target := if dir_mode {
		s.active_pane_ref().path
	} else if sel := s.active_pane_ref().selected_entry() {
		sel.path
	} else {
		s.active_pane_ref().path
	}
	if s.using_demo || target.contains('::') {
		s.status = 'Elevation is available for local paths only.'
		return
	}
	msg := fs.run_elevated(target, dir_mode || os.is_dir(target)) or {
		s.status = err.msg()
		return
	}
	s.status = msg
	s.push_toast('ELEVATED LAUNCH', 'amber')
}

pub fn (mut s AppState) create_link_from_other(junction bool) {
	if s.using_demo {
		s.status = 'Links require live LocalFS.'
		return
	}
	sel := s.active_pane_ref().selected_entry() or {
		s.status = 'Select a target item first.'
		return
	}
	other_dir := if s.active_pane == .left { s.right.path } else { s.left.path }
	if other_dir.contains('::') || sel.path.contains('::') {
		s.status = 'Cannot link virtual archive entries.'
		return
	}
	link_name := if junction { '${sel.name} (junction)' } else { '${sel.name} (link)' }
	link_path := domain.normalize_join(other_dir, link_name)
	msg := if junction {
		fs.create_junction(link_path, sel.path) or {
			s.status = err.msg()
			s.push_toast('LINK FAILED', 'red')
			return
		}
	} else {
		fs.create_symlink(link_path, sel.path, sel.kind == .dir) or {
			s.status = err.msg()
			s.push_toast('LINK FAILED', 'red')
			return
		}
	}
	s.reload_both()
	s.status = msg
	s.push_toast(if junction { 'JUNCTION CREATED' } else { 'SYMLINK CREATED' }, 'green')
}

pub fn (mut s AppState) open_empty_trash_confirm() {
	s.modal = .confirm_empty_trash
}

pub fn (mut s AppState) confirm_empty_recycle_bin() {
	s.modal = .none
	if s.using_demo {
		s.status = 'Demo mode: Recycle Bin empty simulated.'
		return
	}
	msg := fs.empty_recycle_bin() or {
		s.status = err.msg()
		s.push_toast('EMPTY TRASH FAILED', 'red')
		return
	}
	s.status = msg
	s.push_toast('RECYCLE BIN EMPTY', 'green')
}

// ── Saved Named Layouts / Workspaces ─────────────────────────────────────

pub fn (mut s AppState) open_workspaces_modal() {
	s.modal = .workspaces
}

pub fn (mut s AppState) open_save_layout_modal() {
	s.modal = .save_layout
	s.modal_input = ''
}

pub fn (mut s AppState) save_named_layout(raw_name string) {
	name := raw_name.trim_space().replace('|', ' ').replace('"', "'").replace('\r', ' ').replace('\n', ' ')
	if name.len == 0 {
		s.status = 'Enter a workspace name.'
		return
	}
	mode_str := match s.mode {
		.spatial { 'spatial' }
		.graph { 'graph' }
		.compare { 'compare' }
		.search { 'search' }
		.operations { 'operations' }
		.plugins { 'plugins' }
		else { 'browser' }
	}
	entry := '${name}|${s.left.path}|${s.right.path}|${mode_str}'
	mut next := []string{}
	for l in s.named_layouts {
		if l.all_before('|').to_lower() != name.to_lower() {
			next << l
		}
	}
	next << entry
	s.named_layouts = next
	s.config_dirty = true
	s.persist_config()
	s.status = 'Saved layout "${name}".'
	s.push_toast('SAVED: ${name}', 'yellow')
}

pub fn (mut s AppState) load_named_layout(idx int) {
	if idx < 0 || idx >= s.named_layouts.len {
		return
	}
	parts := s.named_layouts[idx].split('|')
	if parts.len < 4 {
		return
	}
	s.navigate_pair(parts[1], parts[2], true)
	match parts[3] {
		'spatial' { s.set_mode(.spatial) }
		'graph' { s.set_mode(.graph) }
		'compare' { s.set_mode(.compare) }
		'search' { s.set_mode(.search) }
		'operations' { s.set_mode(.operations) }
		'plugins' { s.set_mode(.plugins) }
		else { s.set_mode(.browser) }
	}
	s.modal = .none
	s.status = 'Loaded layout "${parts[0]}".'
	s.push_toast('LAYOUT: ${parts[0]}', 'cyan')
}

pub fn (mut s AppState) delete_named_layout(idx int) {
	if idx < 0 || idx >= s.named_layouts.len {
		return
	}
	name := s.named_layouts[idx].all_before('|')
	s.named_layouts.delete(idx)
	s.config_dirty = true
	s.persist_config()
	s.status = 'Deleted layout "${name}".'
}

// ── Live Batch Rename Builder ────────────────────────────────────────────

pub fn (mut s AppState) refresh_batch_preview() {
	items := s.active_selected_entries()
	s.batch_rule_error = ops.batch_rule_error(s.batch_rule)
	s.batch_preview = ops.preview_batch_rename_checked(items, s.batch_rule, !s.using_demo)
}

pub fn (mut s AppState) apply_batch_rename_live() {
	s.refresh_batch_preview()
	if s.batch_rule_error.len > 0 {
		s.status = s.batch_rule_error
		s.push_toast('INVALID RULE', 'red')
		return
	}
	if s.batch_preview.len == 0 {
		s.status = 'Nothing selected to batch rename.'
		return
	}
	for pv in s.batch_preview {
		if pv.collision {
			s.status = 'Collision detected ("${pv.new_name}") — adjust rule before applying.'
			s.push_toast('RENAME COLLISION', 'red')
			return
		}
	}
	mut changes := []ops.BatchRenamePreview{}
	for pv in s.batch_preview {
		if pv.changed {
			changes << pv
		}
	}
	if changes.len == 0 {
		s.status = 'No names would change.'
		return
	}
	group := s.engine.new_group()
	mut staged := []string{cap: changes.len}
	mut moved_idx := []int{cap: changes.len}
	mut staging_failed := false
	for i, pv in changes {
		dir := domain.parent_path(pv.old_path)
		mut tmp := ''
		for attempt := 0; attempt < 100; attempt++ {
			cand := domain.normalize_join(dir, '.__atlas_br_${group}_${i}_${attempt}.tmp')
			if !s.provider.exists(cand) && !os.exists(cand) {
				tmp = cand
				break
			}
		}
		if tmp.len == 0 {
			s.status = 'Could not allocate staging name for ${pv.old_name}.'
			staging_failed = true
			break
		}
		s.provider.rename(pv.old_path, tmp) or {
			s.status = 'Rename staging failed for ${pv.old_name}: ${err.msg()}'
			staging_failed = true
			break
		}
		staged << tmp
		moved_idx << i
	}
	if staging_failed || moved_idx.len != changes.len {
		for j := moved_idx.len - 1; j >= 0; j-- {
			idx := moved_idx[j]
			s.provider.rename(staged[j], changes[idx].old_path) or {}
		}
		s.push_toast('BATCH RENAME ABORTED', 'red')
		return
	}
	mut renamed := 0
	for i, pv in changes {
		dir := domain.parent_path(pv.old_path)
		dst := domain.normalize_join(dir, pv.new_name)
		tmp := staged[i]
		job := s.engine.enqueue_rename_staged(group, tmp, dst, pv.old_path)
		mut done := false
		if res := s.engine.run_job_by_id(job.id, mut s.provider) {
			if res.status == .completed {
				done = true
			}
		}
		if done {
			renamed++
		} else {
			s.provider.rename(tmp, pv.old_path) or {}
		}
	}
	s.modal = .none
	s.clear_selection()
	s.reload_both()
	s.status = 'Batch renamed ${renamed} item(s).'
	if renamed > 0 {
		s.push_toast_undo('Renamed ${renamed} item(s)', 'green')
	}
}

// ── Multi-file External Drop ─────────────────────────────────────────────

pub fn (mut s AppState) handle_external_drop(paths []string) {
	if paths.len == 0 {
		return
	}
	if paths.len == 1 {
		clean := paths[0].replace('\\', '/')
		if os.is_dir(clean) || domain.is_archive_ext(domain.file_ext(clean)) {
			s.open_external_path(clean)
			return
		}
	}
	// Copy 1+ dropped files (or mixed batch) into the active pane folder!
	dst_dir := s.active_pane_ref().path.replace('\\', '/').trim_right('/')
	if s.using_demo || dst_dir.contains('::') {
		s.open_external_path(paths[0])
		return
	}
	mut clean_paths := []string{}
	mut skipped := 0
	for p in paths {
		c := p.replace('\\', '/').trim_right('/')
		if !os.exists(c) {
			continue
		}
		if c == dst_dir || dst_dir.starts_with(c + '/') {
			skipped++
			continue
		}
		if domain.parent_path(c).replace('\\', '/').trim_right('/').to_lower() == dst_dir.to_lower() {
			skipped++
			continue
		}
		clean_paths << c
	}
	if clean_paths.len == 0 {
		if skipped > 0 {
			s.status = 'Dropped item(s) are already in ${dst_dir}.'
			s.push_toast('ALREADY HERE', 'cyan')
		}
		return
	}
	s.enqueue_transfer_to('copy', clean_paths, dst_dir)
	if s.modal != .conflict {
		extra := if skipped > 0 { ' (${skipped} skipped)' } else { '' }
		s.push_toast('Dropped ${clean_paths.len} item(s) -> copy${extra}', 'green')
	}
}

// ── Quick Filter Helpers ─────────────────────────────────────────────────

pub fn (mut s AppState) set_active_pane_filter(txt string) {
	side := s.active_pane
	mut pane := if side == .left { &s.left } else { &s.right }
	pane.filter_text = txt
	pane.scroll_offset = 0
	s.apply_filter(side)
	s.status = if txt.len > 0 { 'Filter: ${txt}' } else { 'Cleared filter.' }
}
