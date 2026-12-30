module ui_shell

import math
import ui
import app

struct CtxItem {
	id       string
	label    string
	shortcut string
	color    u32
	sep      bool
}

// build_context_menu renders ATLAS's feature-rich floating right-click menu
// clamped cleanly inside the window bounds.
pub fn build_context_menu(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	sel := state.active_pane_ref().selected_entry()
	multi_n := state.selected_count()
	is_arc := if e := sel { e.kind == .archive } else { false }
	is_dir := if e := sel { e.kind == .dir } else { false }
	has_sel := sel != none

	term_lbl := if state.terminal_label.len > 0 { state.terminal_label } else { 'Terminal' }
	mut items := []CtxItem{}
	if has_sel {
		items << CtxItem{ id: 'ctx_open', label: if is_arc { 'Browse Archive Inside' } else { 'Open / Preview' }, shortcut: 'Enter', color: p.yellow }
		items << CtxItem{ id: 'ctx_open_default', label: 'Open in Default App', shortcut: '', color: p.ink }
		items << CtxItem{ id: 'ctx_open_with', label: 'Open With...', shortcut: '', color: p.ink }
		items << CtxItem{ id: 'ctx_open_vscode', label: 'Open in VS Code', shortcut: '', color: p.cyan }
		items << CtxItem{ id: 'ctx_reveal', label: 'Reveal in Explorer', shortcut: '', color: p.ink_muted }
		if is_dir {
			items << CtxItem{ id: 'ctx_term_sel', label: 'Open ${term_lbl} in Folder', shortcut: '', color: p.cyan }
		}
		items << CtxItem{ id: 'ctx_term', label: 'Open ${term_lbl} Here', shortcut: '', color: p.cyan, sep: true }

		lbl_suffix := if multi_n > 1 { ' (${multi_n})' } else { '' }
		items << CtxItem{ id: 'ctx_copy_other', label: 'Copy to Other Pane${lbl_suffix}', shortcut: 'F5', color: p.yellow }
		items << CtxItem{ id: 'ctx_move_other', label: 'Move to Other Pane${lbl_suffix}', shortcut: 'F6', color: p.magenta }
		items << CtxItem{ id: 'ctx_duplicate', label: 'Duplicate Here', shortcut: '', color: p.ink }
		items << CtxItem{ id: 'ctx_zip', label: 'Compress to .zip${lbl_suffix}', shortcut: '', color: p.amber }
		if is_arc {
			items << CtxItem{ id: 'ctx_extract_here', label: 'Extract Here', shortcut: '', color: p.green }
			items << CtxItem{ id: 'ctx_extract_other', label: 'Extract to Other Pane', shortcut: '', color: p.green }
		}
		items << CtxItem{ id: 'ctx_rename', label: 'Rename', shortcut: 'F2', color: p.cyan, sep: true }
		items << CtxItem{ id: 'ctx_batch_rename', label: 'Batch Rename Pattern...', shortcut: '', color: p.cyan }
		items << CtxItem{ id: 'ctx_copy_path', label: 'Copy Full Path', shortcut: '', color: p.ink_muted }
		items << CtxItem{ id: 'ctx_copy_name', label: 'Copy Name', shortcut: '', color: p.ink_muted }
		items << CtxItem{ id: 'ctx_add_tag', label: 'Add Tag...', shortcut: '', color: p.magenta }
		items << CtxItem{ id: 'ctx_hash', label: 'Compute SHA-256', shortcut: '', color: p.green }
		items << CtxItem{ id: 'ctx_pin', label: 'Pin Folder to Workspaces', shortcut: '', color: p.yellow, sep: true }
		items << CtxItem{ id: 'ctx_delete', label: 'Delete${lbl_suffix} (${if state.use_trash { 'Trash' } else { 'Perm' }})', shortcut: 'F8', color: p.red }
	} else {
		items << CtxItem{ id: 'ctx_mkdir', label: 'New Folder', shortcut: 'F7', color: p.green }
		items << CtxItem{ id: 'ctx_newfile', label: 'New Empty File', shortcut: '', color: p.cyan }
		items << CtxItem{ id: 'ctx_term', label: 'Open ${term_lbl} Here', shortcut: '', color: p.cyan, sep: true }
		items << CtxItem{ id: 'ctx_select_all', label: 'Select All', shortcut: 'Ctrl+A', color: p.yellow }
		items << CtxItem{ id: 'ctx_refresh', label: 'Refresh Pane', shortcut: 'Ctrl+R', color: p.ink }
		items << CtxItem{ id: 'ctx_reveal_dir', label: 'Reveal Folder in Explorer', shortcut: '', color: p.ink_muted }
	}

	mw := 268.0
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
			ui.label('ctxl_${i}', it.label, ui.rect(8, 3, mw - 78, 15), ui.TextStyle{
				color: it.color
				size:  10
			}),
			ui.label('ctxs_${i}', it.shortcut, ui.rect(mw - 68, 4, 52, 14), ui.TextStyle{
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
