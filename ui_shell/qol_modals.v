module ui_shell

import math
import ui
import app

// build_batch_rename_modal renders a Total-Commander-tier Batch Rename Builder
// with live BEFORE -> AFTER preview, Find/Replace, Regex, Case, Extension-Only, and collisions.
pub fn build_batch_rename_modal(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	mw := math.min(680.0, w - 40.0)
	mh := math.min(480.0, h - 40.0)
	mx := (w - mw) / 2.0
	my := (h - mh) / 2.0
	mut has_collision := false
	mut changed_n := 0
	for pv in state.batch_preview {
		if pv.collision { has_collision = true }
		if pv.changed { changed_n++ }
	}
	accent := if has_collision || state.batch_rule_error.len > 0 { p.red } else { p.yellow }
	case_mode := state.batch_rule.case_mode
	mut kids := []ui.Element{}
	kids << ui.label('br_title', 'BATCH RENAME BUILDER  ·  ${state.batch_preview.len} ITEM(S)  ·  ${changed_n} CHANGED', ui.rect(16, 12, mw - 90, 20), ui.TextStyle{
		color:       accent
		size:        10
		font_family: mono_font
		bold:        true
	})
	kids << ui.button('dlg_cancel', 'ESC', ui.rect(mw - 64, 10, 48, 22), box_bordered(p.bg_root, p.border_soft, 3, 1), ui.TextStyle{
		color:       p.ink_muted
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})

	// Row 1: Pattern
	kids << ui.label('br_lp', 'PATTERN', ui.rect(16, 42, 62, 16), ui.TextStyle{ color: p.cyan, size: 8, font_family: mono_font, bold: true })
	kids << ui.text_field_with_change_and_submit('br_pattern', 'br_refresh', '{name}_{n}', state.batch_rule.pattern, ui.rect(82, 38, mw - 98, 26), box_bordered(p.bg_root, p.yellow, 4, 1), ui.TextStyle{
		color: p.ink, size: 10, font_family: mono_font
	}, 0)
	// Row 2: Find / Replace
	half := (mw - 178.0) / 2.0
	kids << ui.label('br_lf', 'FIND', ui.rect(16, 76, 62, 16), ui.TextStyle{ color: p.ink_muted, size: 8, font_family: mono_font, bold: true })
	kids << ui.text_field_with_change_and_submit('br_find', 'br_refresh', 'text or regex...', state.batch_rule.find, ui.rect(82, 72, half, 26), box_bordered(p.bg_root, p.border_soft, 4, 1), ui.TextStyle{
		color: p.ink, size: 10, font_family: mono_font
	}, 0)
	kids << ui.label('br_lr', 'REPL', ui.rect(92 + half, 76, 40, 16), ui.TextStyle{ color: p.ink_muted, size: 8, font_family: mono_font, bold: true })
	kids << ui.text_field_with_change_and_submit('br_replace', 'br_refresh', 'replacement...', state.batch_rule.replace, ui.rect(134 + half, 72, half + 28, 26), box_bordered(p.bg_root, p.border_soft, 4, 1), ui.TextStyle{
		color: p.ink, size: 10, font_family: mono_font
	}, 0)

	// Row 3: Option toggles (Regex, Ext-Only, Case presets)
	mut ox := 16.0
	kids << ui.button('br_tog_regex', if state.batch_rule.use_regex { 'REGEX:ON' } else { 'REGEX:OFF' }, ui.rect(ox, 108, 76, 22), box_bordered(if state.batch_rule.use_regex { p.magenta_dim } else { p.bg_root }, if state.batch_rule.use_regex { p.magenta } else { p.border_soft }, 3, 1), ui.TextStyle{
		color: if state.batch_rule.use_regex { p.magenta } else { p.ink_muted }, size: 8, font_family: mono_font, bold: true, align: .center
	})
	ox += 82.0
	kids << ui.button('br_tog_ext', if state.batch_rule.ext_only { 'EXT:ONLY' } else { 'EXT:FULL' }, ui.rect(ox, 108, 74, 22), box_bordered(if state.batch_rule.ext_only { p.cyan_dim } else { p.bg_root }, if state.batch_rule.ext_only { p.cyan } else { p.border_soft }, 3, 1), ui.TextStyle{
		color: if state.batch_rule.ext_only { p.cyan } else { p.ink_muted }, size: 8, font_family: mono_font, bold: true, align: .center
	})
	ox += 88.0
	for cm in ['keep', 'lower', 'upper', 'title'] {
		act := case_mode == cm
		kids << ui.button('br_case_${cm}', cm.to_upper(), ui.rect(ox, 108, 50, 22), box_bordered(if act { p.yellow } else { p.bg_root }, if act { p.yellow } else { p.border_soft }, 3, 1), ui.TextStyle{
			color: if act { p.on_accent } else { p.ink_muted }, size: 8, font_family: mono_font, bold: true, align: .center
		})
		ox += 56.0
	}
	kids << ui.label('br_hint', 'Tokens: {name}  {n}  {ext}', ui.rect(mw - 186, 111, 170, 16), ui.TextStyle{
		color: p.ink_dim, size: 8, font_family: mono_font, align: .right
	})

	// Live preview table
	pv_y := 140.0
	pv_h := mh - pv_y - 52.0
	mut pv_rows := []ui.Element{}
	max_pv := if state.batch_preview.len < 80 { state.batch_preview.len } else { 80 }
	for i := 0; i < max_pv; i++ {
		pv := state.batch_preview[i]
		ry := f64(i) * 20.0 + 4.0
		row_bg := if pv.collision { u32(0x3a1219) } else if pv.changed { p.bg_surface_hi } else { p.bg_root }
		col_after := if pv.collision { p.red } else if pv.changed { p.green } else { p.ink_dim }
		mark := if pv.collision { 'DUP!' } else if pv.changed { '->' } else { '==' }
		pv_rows << ui.view('br_pv_${i}', ui.rect(4, ry, mw - 44, 18), box_flat(row_bg, 2), [
			ui.label('br_old_${i}', text_trunc(pv.old_name, 34), ui.rect(6, 2, (mw - 110) / 2.0, 14), ui.TextStyle{ color: p.ink_muted, size: 8, font_family: mono_font }),
			ui.label('br_mk_${i}', mark, ui.rect((mw - 90) / 2.0, 2, 32, 14), ui.TextStyle{ color: col_after, size: 8, font_family: mono_font, bold: true, align: .center }),
			ui.label('br_new_${i}', text_trunc(pv.new_name, 34), ui.rect((mw - 20) / 2.0, 2, (mw - 100) / 2.0, 14), ui.TextStyle{ color: col_after, size: 8, font_family: mono_font, bold: pv.changed || pv.collision }),
		])
	}
	kids << ui.view('br_pv_box', ui.rect(16, pv_y, mw - 32, pv_h), box_bordered(p.bg_root, if has_collision { p.red } else { p.border_soft }, 4, 1), [
		ui.scroll('br_pv_scroll', ui.rect(2, 2, mw - 36, pv_h - 4), p.bg_root, pv_rows),
	])

	// Footer actions
	has_error := state.batch_rule_error.len > 0
	blocked := has_collision || has_error
	status_txt := if has_error {
		state.batch_rule_error
	} else if has_collision {
		'COLLISION DETECTED — FIX BEFORE APPLYING'
	} else {
		'Ready to rename ${changed_n} item(s)'
	}
	kids << ui.label('br_status', status_txt, ui.rect(16, mh - 36, mw - 230, 18), ui.TextStyle{
		color: if blocked { p.red } else { p.ink_dim }, size: 8, font_family: mono_font, bold: blocked
	})
	kids << ui.button('br_apply', 'APPLY RENAME', ui.rect(mw - 196, mh - 40, 110, 26), box_flat(if blocked { p.bg_surface_hi } else { p.yellow }, 3), ui.TextStyle{
		color: if blocked { p.ink_dim } else { p.on_accent }, size: 9, font_family: mono_font, bold: true, align: .center
	})
	kids << ui.button('dlg_cancel2', 'CANCEL', ui.rect(mw - 80, mh - 40, 64, 26), box_bordered(p.bg_root, p.border_soft, 3, 1), ui.TextStyle{
		color: p.ink_muted, size: 9, font_family: mono_font, bold: true, align: .center
	})

	return ui.view('modal_backdrop', ui.rect(0, 0, w, h), box_flat(u32(0x060a14), 0), [
		ui.view('modal_card', ui.rect(mx, my, mw, mh), box_glow(p.bg_panel, accent, 8, 1.5, accent, 0.35, p.effects), kids),
	])
}

// build_checksum_suite_modal shows MD5, SHA-1, SHA-256, and SHA-512 side by side with copy + sidecar export.
pub fn build_checksum_suite_modal(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	mw := math.min(620.0, w - 40.0)
	mh := 268.0
	mx := (w - mw) / 2.0
	my := (h - mh) / 2.0
	cs := state.checksum_suite
	rows := [
		['MD5', cs.md5, 'cs_copy_md5'],
		['SHA-1', cs.sha1, 'cs_copy_sha1'],
		['SHA-256', cs.sha256, 'cs_copy_sha256'],
		['SHA-512', cs.sha512, 'cs_copy_sha512'],
	]
	mut kids := []ui.Element{}
	kids << ui.label('cs_title', 'CHECKSUM SUITE  ·  ${text_trunc(cs.name, 40)}', ui.rect(16, 14, mw - 90, 20), ui.TextStyle{
		color: p.green, size: 10, font_family: mono_font, bold: true
	})
	kids << ui.button('dlg_cancel', 'CLOSE', ui.rect(mw - 70, 12, 54, 22), box_bordered(p.bg_root, p.border_soft, 3, 1), ui.TextStyle{
		color: p.ink_muted, size: 8, font_family: mono_font, bold: true, align: .center
	})
	for i, r in rows {
		ry := 48.0 + f64(i) * 42.0
		kids << ui.label('cs_l_${i}', r[0], ui.rect(16, ry, 70, 14), ui.TextStyle{
			color: p.cyan, size: 8, font_family: mono_font, bold: true
		})
		kids << ui.label('cs_v_${i}', text_trunc(r[1], 74), ui.rect(16, ry + 14, mw - 102, 16), ui.TextStyle{
			color: p.ink, size: 8, font_family: mono_font
		})
		kids << ui.button(r[2], 'COPY', ui.rect(mw - 74, ry + 8, 58, 22), box_bordered(p.bg_root, p.yellow, 3, 1), ui.TextStyle{
			color: p.yellow, size: 8, font_family: mono_font, bold: true, align: .center
		})
	}
	kids << ui.button('cs_export', 'SAVE .SHA256 SIDECAR', ui.rect(16, mh - 40, 174, 26), box_flat(p.green, 3), ui.TextStyle{
		color: p.on_accent, size: 9, font_family: mono_font, bold: true, align: .center
	})
	return ui.view('modal_backdrop', ui.rect(0, 0, w, h), box_flat(u32(0x060a14), 0), [
		ui.view('modal_card', ui.rect(mx, my, mw, mh), box_glow(p.bg_panel, p.green, 8, 1.5, p.green, 0.35, p.effects), kids),
	])
}

// build_workspaces_modal lets users load, save, and delete named dual-pane layouts.
pub fn build_workspaces_modal(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	mw := math.min(540.0, w - 40.0)
	mh := math.min(390.0, h - 40.0)
	mx := (w - mw) / 2.0
	my := (h - mh) / 2.0
	mut kids := []ui.Element{}
	kids << ui.label('ws_title', 'SAVED WORKSPACES / LAYOUTS', ui.rect(16, 14, mw - 180, 20), ui.TextStyle{
		color: p.yellow, size: 10, font_family: mono_font, bold: true
	})
	kids << ui.button('ws_save_new', '+ SAVE CURRENT', ui.rect(mw - 178, 12, 108, 22), box_flat(p.cyan, 3), ui.TextStyle{
		color: p.on_accent, size: 8, font_family: mono_font, bold: true, align: .center
	})
	kids << ui.button('dlg_cancel', 'ESC', ui.rect(mw - 62, 12, 46, 22), box_bordered(p.bg_root, p.border_soft, 3, 1), ui.TextStyle{
		color: p.ink_muted, size: 8, font_family: mono_font, bold: true, align: .center
	})
	mut rows := []ui.Element{}
	if state.named_layouts.len == 0 {
		rows << ui.label('ws_empty', 'No saved layouts yet. Click "+ SAVE CURRENT" to snapshot both panes + mode.', ui.rect(10, 18, mw - 56, 40), ui.TextStyle{
			color: p.ink_dim, size: 9
		})
	} else {
		for i, raw in state.named_layouts {
			parts := raw.split('|')
			name := if parts.len > 0 { parts[0] } else { 'Layout' }
			desc := if parts.len >= 4 { '${parts[3].to_upper()} · ${text_trunc(parts[1], 24)} | ${text_trunc(parts[2], 24)}' } else { raw }
			ry := f64(i) * 44.0 + 6.0
			rows << ui.view('ws_row_${i}', ui.rect(6, ry, mw - 48, 38), box_bordered(p.bg_surface_hi, p.border_soft, 4, 1), [
				ui.button_view('ws_load_${i}', ui.rect(0, 0, mw - 96, 38), box_flat(p.bg_surface_hi, 4), [
					ui.label('ws_n_${i}', name, ui.rect(10, 4, mw - 116, 16), ui.TextStyle{ color: p.yellow, size: 9, bold: true }),
					ui.label('ws_d_${i}', desc, ui.rect(10, 20, mw - 116, 14), ui.TextStyle{ color: p.ink_dim, size: 8, font_family: mono_font }),
				]),
				ui.button('ws_del_${i}', 'X', ui.rect(mw - 86, 8, 28, 22), box_bordered(p.bg_root, p.red, 3, 1), ui.TextStyle{
					color: p.red, size: 8, font_family: mono_font, bold: true, align: .center
				}),
			])
		}
	}
	kids << ui.view('ws_box', ui.rect(16, 46, mw - 32, mh - 62), box_bordered(p.bg_root, p.border_soft, 4, 1), [
		ui.scroll('ws_scroll', ui.rect(2, 2, mw - 36, mh - 66), p.bg_root, rows),
	])
	return ui.view('modal_backdrop', ui.rect(0, 0, w, h), box_flat(u32(0x060a14), 0), [
		ui.view('modal_card', ui.rect(mx, my, mw, mh), box_glow(p.bg_panel, p.yellow, 8, 1.5, p.yellow, 0.35, p.effects), kids),
	])
}

// build_shortcuts_modal renders the F1 keyboard cheat sheet.
pub fn build_shortcuts_modal(w f64, h f64, p Palette) ui.Element {
	mw := math.min(620.0, w - 40.0)
	mh := 384.0
	mx := (w - mw) / 2.0
	my := (h - mh) / 2.0
	left_col := [
		['Ctrl+K', 'Command Palette'],
		['Ctrl+1..7', 'Switch Mode'],
		['Ctrl+L', 'Go To Path'],
		['Ctrl+P', 'Recent Folders'],
		['Ctrl+F', 'Focus Filter / Search'],
		['Ctrl+T / W', 'New / Close Tab'],
		['Ctrl+Tab', 'Next / Prev Tab'],
		['Alt+Left/Right', 'History Back / Forward'],
		['Alt+Up', 'Parent Folder'],
		['Ctrl+=', 'Mirror Pane'],
		['Ctrl+Shift+S', 'Swap Left/Right Panes'],
		['Ctrl+D', 'Pin Folder'],
	]
	right_col := [
		['Ctrl+B', 'Flat / Branch View'],
		['Ctrl+G', 'Grid / List View'],
		['Ctrl+H', 'Toggle Hidden Files'],
		['Ctrl+A / I', 'Select All / Invert'],
		['Shift+E', 'Select Same Extension'],
		['+ / -', 'Glob Pattern Select'],
		['Space', 'Toggle Select / Folder Size'],
		['F2', 'Rename Item'],
		['F5 / F6 / F8', 'Copy / Move / Delete'],
		['Ctrl+Z / Y', 'Undo / Redo'],
		['Alt+Enter', 'Windows Properties'],
		['F1', 'This Cheat Sheet'],
	]
	mut kids := []ui.Element{}
	kids << ui.label('sc_title', 'ATLAS KEYBOARD SHORTCUTS  (F1)', ui.rect(16, 14, mw - 90, 20), ui.TextStyle{
		color: p.cyan, size: 10, font_family: mono_font, bold: true
	})
	kids << ui.button('dlg_cancel', 'ESC', ui.rect(mw - 62, 12, 46, 22), box_bordered(p.bg_root, p.border_soft, 3, 1), ui.TextStyle{
		color: p.ink_muted, size: 8, font_family: mono_font, bold: true, align: .center
	})
	col_w := (mw - 48.0) / 2.0
	for i, r in left_col {
		ry := 48.0 + f64(i) * 26.0
		kids << ui.label('scl_k_${i}', r[0], ui.rect(18, ry, 108, 18), ui.TextStyle{ color: p.yellow, size: 8, font_family: mono_font, bold: true })
		kids << ui.label('scl_v_${i}', r[1], ui.rect(128, ry, col_w - 114, 18), ui.TextStyle{ color: p.ink, size: 9 })
	}
	for i, r in right_col {
		ry := 48.0 + f64(i) * 26.0
		rx := 28.0 + col_w
		kids << ui.label('scr_k_${i}', r[0], ui.rect(rx, ry, 108, 18), ui.TextStyle{ color: p.yellow, size: 8, font_family: mono_font, bold: true })
		kids << ui.label('scr_v_${i}', r[1], ui.rect(rx + 110, ry, col_w - 114, 18), ui.TextStyle{ color: p.ink, size: 9 })
	}
	return ui.view('modal_backdrop', ui.rect(0, 0, w, h), box_flat(u32(0x060a14), 0), [
		ui.view('modal_card', ui.rect(mx, my, mw, mh), box_glow(p.bg_panel, p.cyan, 8, 1.5, p.cyan, 0.35, p.effects), kids),
	])
}

// build_confirm_empty_trash_modal guards permanent Recycle Bin emptying.
pub fn build_confirm_empty_trash_modal(w f64, h f64, p Palette) ui.Element {
	mw := 420.0
	mh := 156.0
	mx := (w - mw) / 2.0
	my := (h - mh) / 2.0
	return ui.view('modal_backdrop', ui.rect(0, 0, w, h), box_flat(u32(0x060a14), 0), [
		ui.view('modal_card', ui.rect(mx, my, mw, mh), box_glow(p.bg_panel, p.red, 8, 1.5, p.red, 0.40, p.effects), [
			ui.label('et_title', 'EMPTY WINDOWS RECYCLE BIN?', ui.rect(16, 16, mw - 32, 20), ui.TextStyle{ color: p.red, size: 11, font_family: mono_font, bold: true }),
			ui.label('et_body', 'All items currently inside the Recycle Bin will be permanently deleted. This cannot be undone.', ui.rect(16, 44, mw - 32, 46), ui.TextStyle{ color: p.ink_muted, size: 9, lines: 0, valign: .top }),
			ui.button('et_confirm', 'EMPTY BIN', ui.rect(16, mh - 42, 108, 28), box_flat(p.red, 3), ui.TextStyle{ color: p.on_accent, size: 9, font_family: mono_font, bold: true, align: .center }),
			ui.button('dlg_cancel', 'CANCEL', ui.rect(134, mh - 42, 86, 28), box_bordered(p.bg_root, p.border_soft, 3, 1), ui.TextStyle{ color: p.ink_muted, size: 9, font_family: mono_font, bold: true, align: .center }),
		]),
	])
}
