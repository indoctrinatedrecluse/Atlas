module ui_shell

import math
import ui
import app
import domain

struct CtxItem {
	id       string
	label    string
	shortcut string
	color    u32
	sep      bool
}

fn ctx_item(id string, label string, shortcut string, color u32) CtxItem {
	return CtxItem{
		id:       id
		label:    label
		shortcut: shortcut
		color:    color
	}
}

fn ctx_sep(id string, label string, shortcut string, color u32) CtxItem {
	return CtxItem{
		id:       id
		label:    label
		shortcut: shortcut
		color:    color
		sep:      true
	}
}

fn term_label(state &app.AppState) string {
	return if state.terminal_label.len > 0 { state.terminal_label } else { 'Terminal' }
}

fn item_items(state &app.AppState, p Palette) []CtxItem {
	sel := state.ctx_selected_entry()
	e := sel or { return folder_items(state, p) }
	multi_n := state.selected_count()
	is_arc := e.kind == .archive
	is_dir := e.kind == .dir
	term_lbl := term_label(state)
	suffix := if multi_n > 1 { ' (${multi_n})' } else { '' }
	mut items := []CtxItem{}
	items << ctx_item('ctx_open', if is_arc { 'Browse Archive Inside' } else { 'Open / Preview' }, 'Enter', p.yellow)
	items << ctx_item('ctx_open_default', 'Open in Default App', '', p.ink)
	items << ctx_item('ctx_open_with', 'Open With...', '', p.ink)
	items << ctx_item('ctx_open_vscode', 'Open in VS Code', '', p.cyan)
	items << ctx_item('ctx_reveal', 'Reveal in Explorer', '', p.ink_muted)
	if is_dir {
		items << ctx_item('ctx_term_sel', 'Open ${term_lbl} in Folder', '', p.cyan)
	}
	items << ctx_sep('ctx_term', 'Open ${term_lbl} Here', '', p.cyan)
	items << ctx_sep('ctx_cut', 'Cut${suffix}', 'Ctrl+X', p.magenta)
	items << ctx_item('ctx_copy', 'Copy${suffix}', 'Ctrl+C', p.yellow)
	if state.clip_paths.len > 0 {
		items << ctx_item('ctx_paste', if is_dir { 'Paste Into Folder (${state.clip_paths.len})' } else { 'Paste Here (${state.clip_paths.len})' }, 'Ctrl+V', p.green)
	}
	items << ctx_item('ctx_copy_other', 'Copy to Other Pane${suffix}', 'F5', p.yellow)
	items << ctx_item('ctx_move_other', 'Move to Other Pane${suffix}', 'F6', p.magenta)
	if multi_n <= 1 {
		items << ctx_item('ctx_duplicate', 'Duplicate Here', '', p.ink)
	}
	items << ctx_item('ctx_zip', 'Compress to .zip${suffix}', '', p.amber)
	if is_arc && multi_n <= 1 {
		items << ctx_item('ctx_extract_here', 'Extract Here', '', p.green)
		items << ctx_item('ctx_extract_other', 'Extract to Other Pane', '', p.green)
	}
	items << ctx_sep('ctx_rename', 'Rename', 'F2', p.cyan)
	items << ctx_item('ctx_batch_rename', 'Batch Rename Pattern...', '', p.cyan)
	items << ctx_item('ctx_copy_path', 'Copy Full Path', '', p.ink_muted)
	items << ctx_item('ctx_copy_name', 'Copy Name', '', p.ink_muted)
	if multi_n <= 1 {
		items << ctx_item('ctx_add_tag', 'Add Tag...', '', p.magenta)
	}
	if !is_dir && e.kind != .symlink && multi_n <= 1 {
		items << ctx_item('ctx_hash', 'Compute SHA-256', '', p.green)
		items << ctx_item('ctx_checksum_suite', 'Checksums (MD5/SHA-1/256/512)', '', p.green)
	}
	if is_dir && multi_n <= 1 {
		items << ctx_item('ctx_calc_size', 'Calculate Folder Size', 'Space', p.cyan)
		items << ctx_item('ctx_create_junction', 'Create Junction in Other Pane', '', p.magenta)
	}
	if multi_n <= 1 {
		items << ctx_item('ctx_create_symlink', 'Create Symlink in Other Pane', '', p.magenta)
		items << ctx_item('ctx_properties', 'Properties...', 'Alt+Enter', p.ink)
		items << ctx_item('ctx_run_elevated', 'Open Elevated (Admin)', '', p.amber)
	}
	items << ctx_item('ctx_inspect', 'Show in Inspector', '', p.cyan)
	items << ctx_sep('ctx_pin', if is_dir { 'Pin Folder to Workspaces' } else { 'Pin Containing Folder' }, '', p.yellow)
	items << ctx_sep('ctx_delete', 'Delete${suffix} (${if state.use_trash { 'Trash' } else { 'Perm' }})', 'F8', p.red)
	return items
}

fn folder_items(state &app.AppState, p Palette) []CtxItem {
	pane := state.active_pane_ref()
	term_lbl := term_label(state)
	mut items := []CtxItem{}
	items << ctx_item('ctx_mkdir', 'New Folder', 'F7', p.green)
	items << ctx_item('ctx_newfile', 'New Empty File', '', p.cyan)
	if state.clip_paths.len > 0 {
		items << ctx_item('ctx_paste', 'Paste ${state.clip_paths.len} Item(s) Here', 'Ctrl+V', p.green)
	}
	items << ctx_sep('ctx_term', 'Open ${term_lbl} Here', '', p.cyan)
	items << ctx_item('ctx_select_all', 'Select All', 'Ctrl+A', p.yellow)
	if state.selected_count() > 0 {
		items << ctx_item('ctx_deselect', 'Clear Selection', 'Esc', p.ink_muted)
	}
	items << ctx_sep('ctx_sort_name', 'Sort by Name', '', p.ink)
	items << ctx_item('ctx_sort_size', 'Sort by Size', '', p.ink)
	items << ctx_item('ctx_sort_mod', 'Sort by Modified', '', p.ink)
	items << ctx_item('ctx_sort_kind', 'Sort by Type', '', p.ink)
	items << ctx_item('ctx_sort_ext', 'Sort by Extension', '', p.ink)
	items << ctx_item('ctx_sort_count', 'Sort by Item Count', '', p.ink)
	items << ctx_item('ctx_folders_first', if state.folders_first { 'Folders First: ON' } else { 'Folders First: OFF' }, '', p.yellow)
	items << ctx_sep('ctx_flat_view', 'Toggle Flat / Branch View', 'Ctrl+B', p.cyan)
	items << ctx_item('ctx_invert_sel', 'Invert Selection', 'Ctrl+I', p.yellow)
	items << ctx_item('ctx_pattern_sel', 'Select by Glob Pattern...', '+', p.yellow)
	items << ctx_item('ctx_mirror_pane', 'Mirror Pane to Other', 'Ctrl+=', p.cyan)
	items << ctx_item('ctx_empty_trash', 'Empty Recycle Bin...', '', p.red)
	items << ctx_item('ctx_view_toggle', if pane.view_mode == .grid { 'Switch to List View' } else { 'Switch to Grid View' }, 'Ctrl+G', p.cyan)
	items << ctx_item('ctx_toggle_hidden', if state.show_hidden { 'Hide Hidden Files' } else { 'Show Hidden Files' }, 'Ctrl+H', p.magenta)
	items << ctx_sep('ctx_refresh', 'Refresh Pane', 'Ctrl+R', p.ink)
	items << ctx_item('ctx_reveal_dir', 'Reveal Folder in Explorer', '', p.ink_muted)
	items << ctx_item('ctx_pin', 'Pin Folder to Workspaces', '', p.yellow)
	return items
}

fn sidebar_bm_items(state &app.AppState, p Palette) []CtxItem {
	term_lbl := term_label(state)
	mut items := []CtxItem{}
	items << ctx_item('ctx_bm_open', 'Open in Active Pane', 'Enter', p.yellow)
	items << ctx_item('ctx_bm_open_left', 'Open in Left Pane', '', p.cyan)
	items << ctx_item('ctx_bm_open_right', 'Open in Right Pane', '', p.cyan)
	items << ctx_sep('ctx_bm_term', 'Open ${term_lbl} Here', '', p.cyan)
	items << ctx_item('ctx_bm_reveal', 'Reveal in Explorer', '', p.ink_muted)
	items << ctx_item('ctx_copy_path', 'Copy Path', '', p.ink_muted)
	items << ctx_sep('ctx_bm_unpin', 'Unpin from Workspaces', '', p.red)
	return items
}

fn sidebar_vol_items(state &app.AppState, p Palette) []CtxItem {
	term_lbl := term_label(state)
	mut items := []CtxItem{}
	items << ctx_item('ctx_vol_open', 'Open Drive in Active Pane', 'Enter', p.yellow)
	items << ctx_item('ctx_vol_open_left', 'Open in Left Pane', '', p.cyan)
	items << ctx_item('ctx_vol_open_right', 'Open in Right Pane', '', p.cyan)
	items << ctx_sep('ctx_vol_term', 'Open ${term_lbl} at Drive Root', '', p.cyan)
	items << ctx_item('ctx_copy_path', 'Copy Mount Path', '', p.ink_muted)
	return items
}

fn sidebar_qa_items(state &app.AppState, p Palette) []CtxItem {
	term_lbl := term_label(state)
	mut items := []CtxItem{}
	items << ctx_item('ctx_qa_open', 'Open in Active Pane', 'Enter', p.yellow)
	items << ctx_item('ctx_qa_open_left', 'Open in Left Pane', '', p.cyan)
	items << ctx_item('ctx_qa_open_right', 'Open in Right Pane', '', p.cyan)
	items << ctx_sep('ctx_qa_term', 'Open ${term_lbl} Here', '', p.cyan)
	items << ctx_item('ctx_qa_reveal', 'Reveal in Explorer', '', p.ink_muted)
	items << ctx_item('ctx_qa_pin', 'Pin to Workspaces', '', p.yellow)
	return items
}

fn sidebar_tag_items(state &app.AppState, p Palette) []CtxItem {
	cat := state.ctx_id
	lbl := if cat.len > 0 { cat.to_upper() } else { 'TAG' }
	mut items := []CtxItem{}
	items << ctx_item('ctx_tag_filter', if state.active_tag == cat { 'Clear ${lbl} Filter' } else { 'Filter by ${lbl}' }, '', p.magenta)
	if state.active_tag.len > 0 && state.active_tag != cat {
		items << ctx_item('ctx_tag_clear', 'Clear Active Tag Filter', '', p.ink_muted)
	}
	items << ctx_sep('ctx_select_all', 'Select All in Active Pane', 'Ctrl+A', p.yellow)
	items << ctx_item('ctx_refresh', 'Refresh Panes', 'Ctrl+R', p.ink)
	return items
}

fn tab_items(state &app.AppState, idx int, p Palette) []CtxItem {
	mut items := []CtxItem{}
	if idx >= 0 && idx < state.tabs.len {
		t := state.tabs[idx]
		if idx != state.active_tab_idx {
			items << ctx_sep('ctx_tab_activate', 'Switch to Tab "${text_trunc(t.title, 18)}"', 'Enter', p.yellow)
		}
		items << ctx_item('ctx_tab_duplicate', 'Duplicate Tab', '', p.cyan)
		if state.tabs.len > 1 {
			items << ctx_item('ctx_tab_close', 'Close Tab', '', p.red)
			items << ctx_sep('ctx_tab_close_others', 'Close Other Tabs', '', p.magenta)
		}
		items << ctx_item('ctx_tab_send_left', 'Send Left Path to Other Pane', '', p.cyan)
		items << ctx_item('ctx_copy_path', 'Copy Tab Left Path', '', p.ink_muted)
	}
	if items.len == 0 {
		items << ctx_item('ctx_new_tab', 'New Workspace Tab', 'Ctrl+T', p.green)
	}
	return items
}

fn tabbar_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_new_tab', 'New Workspace Tab', 'Ctrl+T', p.green)
	if state.tabs.len > 1 {
		items << ctx_item('ctx_tab_close', 'Close Current Tab', '', p.red)
		items << ctx_item('ctx_tab_close_others', 'Close Other Tabs', '', p.magenta)
	}
	items << ctx_sep('ctx_tab_duplicate', 'Duplicate Current Tab', '', p.cyan)
	items << ctx_item('ctx_undo', 'Undo Last Operation', 'Ctrl+Z', p.cyan)
	items << ctx_item('ctx_redo', 'Redo Last Operation', 'Ctrl+Y', p.magenta)
	items << ctx_sep('ctx_toggle_dock', if state.show_bottom_dock { 'Hide Bottom Dock' } else { 'Show Bottom Dock' }, '', p.ink)
	return items
}

fn dock_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_dock_hide', 'Hide Bottom Dock', '', p.red)
	items << ctx_sep('ctx_mode_spatial', 'Open Spatial Workspace', '', p.yellow)
	items << ctx_item('ctx_mode_graph', 'Open Relationship Graph', '', p.magenta)
	items << ctx_sep('ctx_refresh', 'Refresh Panes', 'Ctrl+R', p.cyan)
	items << ctx_item('ctx_toggle_effects', if state.reduced_effects { 'Enable Neon Effects' } else { 'Reduce Neon Effects' }, '', p.ink)
	return items
}

fn topbar_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	if state.ctx_id == 'brand' {
		items << ctx_item('ctx_about', 'About ATLAS', '', p.yellow)
		items << ctx_item('ctx_github', 'Open Author GitHub', '', p.cyan)
		items << ctx_item('ctx_portfolio', 'Open Portfolio', '', p.magenta)
		items << ctx_sep('ctx_check_update', 'Check for Updates', '', p.green)
		return items
	}
	items << ctx_item('ctx_palette', 'Open Command Palette', 'Ctrl+K', p.cyan)
	items << ctx_sep('ctx_toggle_provider', if state.using_demo { 'Switch to Local Disk (LOCAL)' } else { 'Switch to Demo MemoryFS' }, '', p.yellow)
	items << ctx_item('ctx_toggle_dock', if state.show_bottom_dock { 'Hide Bottom Dock' } else { 'Show Bottom Dock' }, '', p.ink)
	items << ctx_item('ctx_toggle_effects', if state.reduced_effects { 'Enable Neon Effects' } else { 'Reduce Neon Effects' }, '', p.magenta)
	items << ctx_item('ctx_toggle_contrast', if state.high_contrast { 'Use Neon Graphite Theme' } else { 'Use High-Contrast Theme' }, '', p.yellow)
	items << ctx_item('ctx_toggle_density', if state.density == .compact { 'Use Comfortable Rows' } else { 'Use Compact Rows' }, '', p.ink)
	items << ctx_item('ctx_toggle_hidden', if state.show_hidden { 'Hide Hidden Files' } else { 'Show Hidden Files' }, 'Ctrl+H', p.magenta)
	items << ctx_sep('ctx_undo', 'Undo Last Operation', 'Ctrl+Z', p.cyan)
	items << ctx_item('ctx_redo', 'Redo Last Operation', 'Ctrl+Y', p.magenta)
	items << ctx_sep('ctx_check_update', 'Check for Updates', '', p.green)
	return items
}

fn inspector_tabs_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_insp_inspector', if state.inspector_tab == .inspector { '✓ INSPECTOR (Active)' } else { 'Show INSPECTOR Tab' }, '', p.yellow)
	items << ctx_item('ctx_insp_preview', if state.inspector_tab == .preview { '✓ PREVIEW (Active)' } else { 'Show PREVIEW Tab' }, '', p.cyan)
	items << ctx_sep('ctx_insp_info', if state.inspector_tab == .info { '✓ INFO (Active)' } else { 'Show INFO Tab' }, '', p.magenta)
	items << ctx_item('ctx_palette', 'Open Command Palette', 'Ctrl+K', p.ink)
	return items
}

fn inspector_info_items(p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_about', 'About ATLAS', '', p.yellow)
	items << ctx_item('ctx_github', 'Open Author GitHub', '', p.cyan)
	items << ctx_item('ctx_portfolio', 'Open Portfolio', '', p.magenta)
	items << ctx_sep('ctx_check_update', 'Check for Updates', '', p.green)
	return items
}

fn spatial_items(state &app.AppState, p Palette) []CtxItem {
	pane := state.active_pane_ref()
	mut items := []CtxItem{}
	items << ctx_item('ctx_sp_drill', 'Drill Into Selected', 'Enter', p.yellow)
	items << ctx_item('ctx_sp_up', 'Up One Level', 'Backspace', p.cyan)
	items << ctx_sep('ctx_sp_rescan', 'Rescan Folder Sizes', '', p.magenta)
	if state.spatial_page > 0 {
		items << ctx_item('ctx_sp_prev', 'Previous Page', 'PgUp', p.cyan)
	}
	items << ctx_item('ctx_sp_next', 'Next Page', 'PgDn', p.cyan)
	items << ctx_sep('ctx_mode_browser', 'Switch to Browser Mode', 'Ctrl+1', p.green)
	items << ctx_item('ctx_select_all', 'Select All in Active Pane', 'Ctrl+A', p.yellow)
	items << ctx_item('ctx_pin', 'Pin Folder to Workspaces', '', p.yellow)
	items << ctx_sep('ctx_term', 'Open ${term_label(state)} Here', '', p.cyan)
	items << ctx_item('ctx_reveal_dir', 'Reveal Folder in Explorer', '', p.ink_muted)
	_ = pane
	return items
}

fn graph_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_gr_refresh', 'Refresh Relationships', '', p.magenta)
	items << ctx_item('ctx_gr_open', 'Open Selected', 'Enter', p.yellow)
	items << ctx_sep('ctx_mode_browser', 'Switch to Browser Mode', 'Ctrl+1', p.green)
	items << ctx_item('ctx_mode_spatial', 'Switch to Spatial Mode', 'Ctrl+2', p.yellow)
	items << ctx_item('ctx_select_all', 'Select All in Active Pane', 'Ctrl+A', p.ink)
	items << ctx_item('ctx_pin', 'Pin Folder to Workspaces', '', p.yellow)
	items << ctx_sep('ctx_term', 'Open ${term_label(state)} Here', '', p.cyan)
	items << ctx_item('ctx_reveal_dir', 'Reveal Folder in Explorer', '', p.ink_muted)
	return items
}

fn search_hit_items(_state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_sr_open', 'Open in Browser', 'Enter', p.yellow)
	items << ctx_item('ctx_sr_default', 'Open in Default App', '', p.ink)
	items << ctx_item('ctx_sr_with', 'Open With...', '', p.ink)
	items << ctx_item('ctx_sr_vscode', 'Open in VS Code', '', p.cyan)
	items << ctx_item('ctx_sr_reveal', 'Reveal in Explorer', '', p.ink_muted)
	items << ctx_sep('ctx_copy_path', 'Copy Full Path', '', p.ink_muted)
	items << ctx_item('ctx_copy_name', 'Copy Name', '', p.ink_muted)
	items << ctx_sep('ctx_sr_pin', 'Pin Parent Folder to Workspaces', '', p.yellow)
	return items
}

fn search_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_sr_index', 'Index Active Folders Now', '', p.yellow)
	items << ctx_item('ctx_sr_dups', 'Find Duplicates in Active Pane', '', p.amber)
	if state.search_results.len > 0 || state.search_query.len > 0 {
		items << ctx_item('ctx_sr_clear', 'Clear Search Results', '', p.red)
	}
	items << ctx_sep('ctx_mode_browser', 'Switch to Browser Mode', 'Ctrl+1', p.green)
	return items
}

fn saved_query_items(_state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_sq_run', 'Run Saved Search', 'Enter', p.yellow)
	items << ctx_sep('ctx_sq_remove', 'Remove Saved Search', '', p.red)
	return items
}

fn operations_job_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	mut found := false
	mut j_src := ''
	mut j_dst := ''
	mut j_pending := false
	for j in state.engine.jobs {
		if j.id == state.ctx_index {
			found = true
			j_src = j.src_path
			j_dst = j.dst_path
			j_pending = j.status == .pending
			break
		}
	}
	if !found {
		return operations_items(state, p)
	}
	if j_pending {
		items << ctx_sep('ctx_job_cancel', 'Cancel Pending Job #${state.ctx_index}', '', p.red)
	}
	if j_src.len > 0 {
		items << ctx_item('ctx_job_browse', 'Browse Source in Browser', '', p.yellow)
		items << ctx_item('ctx_job_reveal', 'Reveal Source in Explorer', '', p.ink_muted)
		items << ctx_item('ctx_job_copy_src', 'Copy Source Path', '', p.ink)
	}
	if j_dst.len > 0 {
		items << ctx_sep('ctx_job_reveal_dst', 'Reveal Destination in Explorer', '', p.ink_muted)
		items << ctx_item('ctx_job_copy_dst', 'Copy Destination Path', '', p.ink)
	}
	return items
}

fn operations_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_ops_run', 'Run Queued Operations', '', p.yellow)
	items << ctx_sep('ctx_ops_undo', 'Undo Last Operation', 'Ctrl+Z', p.cyan)
	items << ctx_item('ctx_ops_redo', 'Redo Last Operation', 'Ctrl+Y', p.magenta)
	items << ctx_sep('ctx_ops_trash', if state.use_trash { 'Delete Mode: Trash (Switch to Perm)' } else { 'Delete Mode: Perm (Switch to Trash)' }, '', p.red)
	items << ctx_item('ctx_ops_bench', 'Run 10K Virtualization Benchmark', '', p.green)
	items << ctx_sep('ctx_ops_copy_audit', 'Copy Audit Log to Clipboard', '', p.ink_muted)
	return items
}

fn plugin_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	mut pl := domain.PluginManifest{}
	mut found := false
	for entry in state.plugins {
		if entry.id == state.ctx_id {
			pl = entry
			found = true
			break
		}
	}
	if !found {
		return []CtxItem{}
	}
	if pl.builtin {
		items << ctx_item('ctx_pl_copy_id', 'Copy Capability ID', '', p.cyan)
		items << ctx_item('ctx_pl_copy_desc', 'Copy Capability Description', '', p.ink_muted)
		items << ctx_sep('ctx_pl_reload', 'Refresh System Capabilities', '', p.yellow)
		return items
	}
	if pl.available {
		items << ctx_item('ctx_pl_toggle', if pl.enabled { 'Disable Plugin' } else { 'Enable Plugin' }, '', if pl.enabled { p.red } else { p.green })
		if pl.enabled && 'report_export' in pl.capabilities {
			items << ctx_item('ctx_pl_run', 'Run Plugin (Disk Report)', '', p.yellow)
		}
	} else {
		items << ctx_item('ctx_pl_copy_desc', 'Copy Missing Entrypoint: ${pl.entrypoint}', '', p.amber)
	}
	items << ctx_sep('ctx_pl_copy_id', 'Copy Plugin ID', '', p.cyan)
	items << ctx_item('ctx_pl_copy_entry', 'Copy Entrypoint Path', '', p.ink_muted)
	items << ctx_sep('ctx_pl_open_dir', 'Reveal Manifests Folder', '', p.ink_muted)
	items << ctx_item('ctx_pl_reload', 'Reload Plugin Manifests', '', p.yellow)
	return items
}

fn plugins_items(_state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_pl_open_dir', 'Reveal Manifests Folder', '', p.cyan)
	items << ctx_sep('ctx_pl_reload', 'Reload Plugins & Capabilities', '', p.yellow)
	items << ctx_item('ctx_about', 'About ATLAS', '', p.ink_muted)
	return items
}

fn compare_row_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	if state.ctx_index < 0 || state.ctx_index >= state.compare_rows.len {
		return compare_items(state, p)
	}
	r := state.compare_rows[state.ctx_index]
	items << ctx_item('ctx_cmp_open', 'Open ${r.name} in Browser', 'Enter', p.yellow)
	if r.status != 'sync' && r.has_left {
		items << ctx_item('ctx_cmp_push_l', 'Push LEFT -> RIGHT (Overwrite)', '', p.cyan)
	}
	if r.status != 'sync' && r.has_right {
		items << ctx_item('ctx_cmp_push_r', 'Push RIGHT -> LEFT (Overwrite)', '', p.magenta)
	}
	items << ctx_sep('ctx_cmp_copy_l', 'Copy Left Path', '', p.ink_muted)
	if r.has_right {
		items << ctx_item('ctx_cmp_copy_r', 'Copy Right Path', '', p.ink_muted)
	}
	if r.has_left {
		items << ctx_sep('ctx_cmp_reveal_l', 'Reveal Left in Explorer', '', p.ink_muted)
	}
	if r.has_right {
		items << ctx_item('ctx_cmp_reveal_r', 'Reveal Right in Explorer', '', p.ink_muted)
	}
	items << ctx_sep('ctx_cmp_swap', 'Swap Left / Right Panes', 'Ctrl+Shift+S', p.cyan)
	items << ctx_item('ctx_cmp_rescan', 'Recalculate Comparison', '', p.green)
	return items
}

fn compare_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_cmp_push_all_l', 'Push All LEFT -> RIGHT (Overwrite)', '', p.cyan)
	items << ctx_item('ctx_cmp_push_all_r', 'Push All RIGHT -> LEFT (Overwrite)', '', p.magenta)
	items << ctx_sep('ctx_cmp_swap', 'Swap Left / Right Panes', 'Ctrl+Shift+S', p.yellow)
	items << ctx_item('ctx_cmp_rescan', 'Recalculate Comparison', '', p.green)
	items << ctx_sep('ctx_mode_browser', 'Switch to Browser Mode', 'Ctrl+1', p.green)
	items << ctx_item('ctx_select_all', 'Select All in Active Pane', 'Ctrl+A', p.ink)
	items << ctx_item('ctx_pin', 'Pin Folder to Workspaces', '', p.yellow)
	items << ctx_sep('ctx_term', 'Open ${term_label(state)} Here', '', p.cyan)
	items << ctx_item('ctx_reveal_dir', 'Reveal Folder in Explorer', '', p.ink_muted)
	return items
}

fn git_commit_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_git_copy_hash', 'Copy Commit Hash', '', p.yellow)
	items << ctx_item('ctx_git_copy_subject', 'Copy Commit Subject', '', p.ink)
	items << ctx_item('ctx_git_copy_summary', 'Copy Commit Summary', '', p.ink_muted)
	items << ctx_sep('ctx_git_clear', 'Clear Commit Selection', '', p.ink_muted)
	items << ctx_item('ctx_git_refresh', 'Refresh Repository', '', p.cyan)
	items << ctx_item('ctx_git_relations', 'Switch to Relationships View', '', p.magenta)
	items << ctx_sep('ctx_git_browser', 'Switch to Browser Mode', 'Ctrl+1', p.green)
	items << ctx_item('ctx_git_term', 'Open ${term_label(state)} in Repo', '', p.cyan)
	items << ctx_item('ctx_git_reveal_dir', 'Reveal Repo in Explorer', '', p.ink_muted)
	return items
}

fn git_status_items(state &app.AppState, p Palette) []CtxItem {
	mut items := []CtxItem{}
	items << ctx_item('ctx_git_status_open', 'Open in Browser', 'Enter', p.yellow)
	items << ctx_item('ctx_git_status_default', 'Open in Default App', '', p.ink)
	items << ctx_item('ctx_git_status_vscode', 'Open in VS Code', '', p.cyan)
	items << ctx_item('ctx_git_status_reveal', 'Reveal in Explorer', '', p.ink_muted)
	items << ctx_sep('ctx_copy_path', 'Copy Full Path', '', p.ink_muted)
	items << ctx_item('ctx_git_status_copy_rel', 'Copy Relative Path', '', p.ink_muted)
	items << ctx_sep('ctx_git_clear', 'Clear Commit Selection', '', p.ink_muted)
	items << ctx_item('ctx_git_refresh', 'Refresh Repository', '', p.green)
	items << ctx_item('ctx_git_relations', 'Switch to Relationships View', '', p.magenta)
	items << ctx_sep('ctx_git_browser', 'Switch to Browser Mode', 'Ctrl+1', p.green)
	items << ctx_item('ctx_git_term', 'Open ${term_label(state)} in Repo', '', p.cyan)
	items << ctx_item('ctx_git_reveal_dir', 'Reveal Repo in Explorer', '', p.ink_muted)
	return items
}

fn git_blank_items(state &app.AppState, p Palette) []CtxItem {
	snap := state.git_snapshot
	mut items := []CtxItem{}
	items << ctx_item('ctx_git_refresh', 'Refresh Repository', '', p.green)
	if snap.available {
		if snap.branch.len > 0 {
			items << ctx_item('ctx_git_copy_branch', 'Copy Branch Name (${text_trunc(snap.branch, 18)})', '', p.yellow)
		}
		if snap.remote_url.len > 0 {
			items << ctx_item('ctx_git_copy_remote', 'Copy Remote URL', '', p.cyan)
		}
	}
	items << ctx_sep('ctx_git_relations', 'Switch to Relationships View', '', p.magenta)
	items << ctx_sep('ctx_mode_browser', 'Switch to Browser Mode', 'Ctrl+1', p.green)
	items << ctx_item('ctx_select_all', 'Select All in Active Pane', 'Ctrl+A', p.ink)
	items << ctx_item('ctx_pin', 'Pin Folder to Workspaces', '', p.yellow)
	if snap.available {
		items << ctx_sep('ctx_git_term', 'Open ${term_label(state)} in Repo', '', p.cyan)
		items << ctx_item('ctx_git_reveal_dir', 'Reveal Repo in Explorer', '', p.ink_muted)
	} else {
		items << ctx_sep('ctx_term', 'Open ${term_label(state)} Here', '', p.cyan)
		items << ctx_item('ctx_reveal_dir', 'Reveal Folder in Explorer', '', p.ink_muted)
	}
	return items
}

fn build_ctx_items(state &app.AppState, p Palette) []CtxItem {
	return match state.ctx_kind {
		.item, .dock_tile, .spatial_tile, .graph_node { item_items(state, p) }
		.folder_blank { folder_items(state, p) }
		.tabbar_blank { tabbar_items(state, p) }
		.tab { tab_items(state, state.ctx_index, p) }
		.dock_blank { dock_items(state, p) }
		.sidebar_bm { sidebar_bm_items(state, p) }
		.sidebar_vol { sidebar_vol_items(state, p) }
		.sidebar_qa { sidebar_qa_items(state, p) }
		.sidebar_tag { sidebar_tag_items(state, p) }
		.sidebar_blank { folder_items(state, p) }
		.topbar { topbar_items(state, p) }
		.inspector {
			if state.ctx_id == 'tabs' {
				inspector_tabs_items(state, p)
			} else if state.ctx_id == 'info' {
				inspector_info_items(p)
			} else {
				item_items(state, p)
			}
		}
		.spatial_blank { spatial_items(state, p) }
		.graph_blank { graph_items(state, p) }
		.git_commit { git_commit_items(state, p) }
		.git_status { git_status_items(state, p) }
		.git_blank { git_blank_items(state, p) }
		.compare_row { compare_row_items(state, p) }
		.compare_blank { compare_items(state, p) }
		.search_hit { search_hit_items(state, p) }
		.search_blank { search_items(state, p) }
		.saved_query { saved_query_items(state, p) }
		.ops_job { operations_job_items(state, p) }
		.ops_blank { operations_items(state, p) }
		.plugins_card { plugin_items(state, p) }
		.plugins_blank { plugins_items(state, p) }
		else { []CtxItem{} }
	}
}

// build_context_menu renders ATLAS's area-aware floating right-click menu
// clamped cleanly inside the window bounds.
pub fn build_context_menu(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	items := build_ctx_items(state, p)
	if items.len == 0 {
		return ui.view('ctx_layer', ui.rect(0, 0, w, h), box_flat_transparent(), [])
	}

	mw := 284.0
	item_h := 22.0
	sep_h := 6.0
	mut total_h := 12.0
	for it in items {
		total_h += item_h
		if it.sep {
			total_h += sep_h
		}
	}
	mx := math.max(8.0, math.min(state.ctx_x, w - mw - 8.0))
	my := math.max(8.0, math.min(state.ctx_y, h - total_h - 8.0))

	mut kids := []ui.Element{}
	mut y := 6.0
	for i, it in items {
		kids << ui.button_view(it.id, ui.rect(5, y, mw - 10, item_h - 1), box_flat(p.bg_panel, 3), [
			ui.label('ctxl_${i}', it.label, ui.rect(8, 3, mw - 84, 15), ui.TextStyle{
				color: it.color
				size:  10
			}),
			ui.label('ctxs_${i}', it.shortcut, ui.rect(mw - 74, 4, 58, 14), ui.TextStyle{
				color:       p.ink_dim
				size:        8
				font_family: mono_font
				align:       .right
			}),
		])
		y += item_h
		if it.sep {
			kids << ui.view('ctxsep_${i}', ui.rect(10, y + 2, mw - 20, 1), box_flat(p.border_soft, 0), []ui.Element{})
			y += sep_h
		}
	}

	return ui.view('ctx_layer', ui.rect(0, 0, w, h), box_flat_transparent(), [
		// Invisible click-catcher dismisses the menu when clicking anywhere outside
		ui.button_view('ctx_dismiss', ui.rect(0, 0, w, h), ui.BoxStyle{ bg: 0x000000, opacity: 0.08 }, []ui.Element{}),
		ui.view('ctx_card', ui.rect(mx, my, mw, total_h), box_glow(p.bg_panel, p.cyan, 6, 1.2, p.cyan, 0.35, p.effects), kids),
	])
}
