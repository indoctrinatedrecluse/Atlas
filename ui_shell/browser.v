module ui_shell

import math
import ui
import domain
import app

// build_browser_mode renders Mockup 4 bottom's signature workstation layout:
// Multi-tab bar + dual independent panes (Grid/List!) + draggable splitters + 3-card bottom insight dock.
pub fn build_browser_mode(state &app.AppState, bounds ui.Rect, p Palette) ui.Element {
	tab_bar_h := 28.0
	dock_h := if state.show_bottom_dock && bounds.height > 440 {
		math.max(116.0, math.min(320.0, state.dock_h))
	} else {
		0.0
	}
	gap := 7.0
	top_y := tab_bar_h + 4.0
	top_h := math.max(150.0, bounds.height - top_y - dock_h - if dock_h > 0 { gap } else { 0.0 })
	split := math.max(0.25, math.min(0.75, state.pane_split))
	pane_w := math.max(200.0, math.min(bounds.width - gap - 200.0, (bounds.width - gap) * split))
	pane_drag := state.drag_split == 'pane'
	dock_drag := state.drag_split == 'dock'

	mut children := [
		build_tab_bar(state, ui.rect(0, 0, bounds.width, tab_bar_h), p),
		build_pane('left', .left, state.left, state.active_pane == .left, state.selected_paths, state.density, state.using_demo, state.pane_split, ui.rect(0, top_y, pane_w, top_h), p),
		// Draggable vertical pane divider handle
		ui.view('split_pane', ui.rect(pane_w + 1.0, top_y + 10.0, gap - 2.0, top_h - 20.0), box_flat(if pane_drag { p.cyan } else { p.border_soft }, 2), []ui.Element{}),
		build_pane('right', .right, state.right, state.active_pane == .right, state.selected_paths, state.density, state.using_demo, state.pane_split, ui.rect(pane_w + gap, top_y, bounds.width - pane_w - gap, top_h), p),
	]

	if dock_h > 0 {
		// Draggable horizontal bottom-dock divider handle
		children << ui.view('split_dock', ui.rect(18.0, top_y + top_h + 1.0, math.max(40.0, bounds.width - 36.0), gap - 2.0), box_flat(if dock_drag { p.yellow } else { p.border_soft }, 2), []ui.Element{})
		children << build_bottom_dock(state, ui.rect(0, top_y + top_h + gap, bounds.width, dock_h), p)
	}

	return ui.view('browser_mode', bounds, box_flat_transparent(), children)
}

fn build_tab_bar(state &app.AppState, frame ui.Rect, p Palette) ui.Element {
	mut kids := []ui.Element{}
	mut tx := 0.0
	for i, tab in state.tabs {
		active := i == state.active_tab_idx
		lbl := text_trunc(tab.title, 14)
		tw := math.min(132.0, math.max(76.0, f64(lbl.len) * 7.2 + 34.0))
		if tx + tw + 34.0 > frame.width - 146.0 {
			break
		}
		kids << ui.button_view('tab_sel_${i}', ui.rect(tx, 1, tw, frame.height - 2), box_bordered(if active { p.bg_panel } else { p.bg_surface }, if active { p.cyan } else { p.border_soft }, 4, 1), [
			ui.view('tab_bar_${i}', ui.rect(0, 0, tw, if active { 2.0 } else { 0.0 }), box_flat(p.yellow, 1), []ui.Element{}),
			ui.label('tab_lbl_${i}', lbl, ui.rect(8, 4, tw - 28, frame.height - 10), ui.TextStyle{
				color:       if active { p.yellow } else { p.ink_muted }
				size:        10
				font_family: mono_font
				bold:        active
			}),
			ui.button('tab_cls_${i}', 'x', ui.rect(tw - 20, 4, 16, 17), box_flat_transparent(), ui.TextStyle{
				color:       p.ink_dim
				size:        9
				font_family: mono_font
				align:       .center
			}),
		])
		tx += tw + 4.0
	}
	kids << ui.button('tab_new', '+', ui.rect(tx, 1, 26, frame.height - 2), box_bordered(p.bg_panel_alt, p.border, 4, 1), ui.TextStyle{
		color:       p.cyan
		size:        12
		font_family: mono_font
		bold:        true
		align:       .center
	})
	undo_n := state.engine.undo_count()
	redo_n := state.engine.redo_count()
	kids << ui.button('ops_undo', '< UNDO${if undo_n > 0 { ' ${undo_n}' } else { '' }}', ui.rect(frame.width - 140, 2, 66, frame.height - 4), box_bordered(if undo_n > 0 { p.cyan_dim } else { p.bg_surface }, if undo_n > 0 { p.cyan } else { p.border_soft }, 4, 1), ui.TextStyle{
		color:       if undo_n > 0 { p.cyan } else { p.ink_dim }
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('ops_redo', 'REDO${if redo_n > 0 { ' ${redo_n}' } else { '' }} >', ui.rect(frame.width - 70, 2, 70, frame.height - 4), box_bordered(if redo_n > 0 { p.magenta_dim } else { p.bg_surface }, if redo_n > 0 { p.magenta } else { p.border_soft }, 4, 1), ui.TextStyle{
		color:       if redo_n > 0 { p.magenta } else { p.ink_dim }
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})
	return ui.view('tab_bar', frame, box_flat_transparent(), kids)
}

fn build_pane(prefix string, side domain.PaneSide, pane app.PaneState, is_active bool, multi_sel map[string]bool, density domain.ViewDensity, using_demo bool, split f64, frame ui.Rect, p Palette) ui.Element {
	border_col := if is_active { p.border_focus } else { p.border }
	header_h := 34.0
	filter_h := 30.0
	cols_h := if pane.view_mode == .list { 23.0 } else { 0.0 }
	footer_h := 24.0

	mut kids := []ui.Element{}

	if is_active {
		kids << ui.view('${prefix}_accent_bar', ui.rect(1, 1, frame.width - 2, 2), box_gradient(p.yellow, p.cyan, 0, 1, p.yellow, 0, p.effects), []ui.Element{})
	}
	kids << ui.view('${prefix}_hdr_bg', ui.rect(1, 3, frame.width - 2, header_h - 3), box_gradient(p.bg_surface_hi, p.bg_surface, 90, 0, p.border_soft, 0, p.effects), []ui.Element{})

	kids << ui.button('${prefix}_back', '<', ui.rect(6, 6, 22, 23), box_bordered(p.bg_panel_alt, p.border, 4, 1), ui.TextStyle{
		color:       p.ink
		size:        10
		font_family: mono_font
		bold:        true
		align:       .center
	})
	can_fwd := pane.history_pos >= 0 && pane.history_pos + 1 < pane.history.len
	kids << ui.button('${prefix}_fwd', '>', ui.rect(30, 6, 22, 23), box_bordered(p.bg_panel_alt, if can_fwd { p.cyan } else { p.border_soft }, 4, 1), ui.TextStyle{
		color:       if can_fwd { p.cyan } else { p.ink_dim }
		size:        10
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('${prefix}_up', '^', ui.rect(54, 6, 22, 23), box_bordered(p.bg_panel_alt, p.border, 4, 1), ui.TextStyle{
		color:       p.ink
		size:        10
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('${prefix}_focus', if side == .left { 'L' } else { 'R' }, ui.rect(78, 6, 20, 23), box_glow(if is_active { p.yellow } else { p.bg_panel_alt }, if is_active { p.yellow } else { p.border }, 4, 1, p.yellow, 0.25, p.effects && is_active), ui.TextStyle{
		color:       if is_active { p.on_accent } else { p.ink_muted }
		size:        9
		font_family: mono_font
		bold:        true
		align:       .center
	})

	crumbs := domain.breadcrumbs(pane.path)
	mut cx := 103.0
	max_cx := frame.width - 106.0
	if max_cx > cx + 10.0 {
		// Invisible click-to-edit pathbar strip behind breadcrumbs (opens Ctrl+L Go To Path)
		kids << ui.button('${prefix}_pathbar_edit', '', ui.rect(cx, 6, max_cx - cx, 23), box_flat_transparent(), ui.TextStyle{
			size: 1
		})
	}
	start_crumb := if crumbs.len > 4 { crumbs.len - 4 } else { 0 }
	for i := start_crumb; i < crumbs.len; i++ {
		c := crumbs[i]
		lbl := text_trunc(c.label, 12)
		bw := math.min(112.0, math.max(30.0, f64(lbl.len) * 6.8 + 14.0))
		if cx + bw > max_cx {
			break
		}
		is_last := i == crumbs.len - 1
		kids << ui.button('${prefix}_crumb_${i}', lbl, ui.rect(cx, 6, bw, 23), box_bordered(if is_last { p.cyan_dim } else { p.bg_surface }, if is_last { p.cyan } else { p.border_soft }, 4, 1), ui.TextStyle{
			color:       if is_last { p.cyan } else { p.ink_muted }
			size:        9
			font_family: mono_font
			bold:        is_last
			align:       .center
		})
		cx += bw + 3.0
	}

	// Star (pin), Grid/List toggle, Refresh — right side of Mockup 4 pathbar!
	kids << ui.button('${prefix}_pin', '*', ui.rect(frame.width - 98, 6, 24, 23), box_bordered(p.bg_panel_alt, p.yellow, 4, 1), ui.TextStyle{
		color:       p.yellow
		size:        12
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('${prefix}_view_mode', if pane.view_mode == .grid { 'LIST' } else { 'GRID' }, ui.rect(frame.width - 71, 6, 38, 23), box_bordered(p.bg_panel_alt, p.cyan, 4, 1), ui.TextStyle{
		color:       p.cyan
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('${prefix}_refresh', 'R', ui.rect(frame.width - 30, 6, 24, 23), box_bordered(p.bg_panel_alt, p.border, 4, 1), ui.TextStyle{
		color:       p.ink_muted
		size:        9
		font_family: mono_font
		bold:        true
		align:       .center
	})

	// Filter + quick action bar (filter collapses when the pane is too narrow)
	show_filter := frame.width >= 300.0
	narrow_bw := math.max(30.0, (frame.width - 12.0 - 9.0) / 4.0)
	mk_x := if show_filter { frame.width - 194.0 } else { 6.0 }
	open_x := if show_filter { frame.width - 147.0 } else { 6.0 + narrow_bw + 3.0 }
	cpy_x := if show_filter { frame.width - 99.0 } else { 6.0 + narrow_bw * 2.0 + 6.0 }
	mov_x := if show_filter { frame.width - 51.0 } else { 6.0 + narrow_bw * 3.0 + 9.0 }
	mk_w := if show_filter { 44.0 } else { narrow_bw }
	act_w := if show_filter { 45.0 } else { narrow_bw }
	if show_filter {
		kids << ui.text_field_with_change_and_submit('${prefix}_filter', '${prefix}_filter_submit', 'Filter ${prefix} pane...', pane.filter_text, ui.rect(6, header_h + 3, math.max(90.0, frame.width - 206), 23), box_bordered(p.bg_root, p.border, 4, 1), ui.TextStyle{
			color:       p.ink
			size:        10
			font_family: mono_font
		}, 0)
	}

	kids << ui.button('${prefix}_mkdir', '+DIR', ui.rect(mk_x, header_h + 3, mk_w, 23), box_bordered(p.bg_panel_alt, p.green, 4, 1), ui.TextStyle{
		color:       p.green
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('${prefix}_open', 'OPEN', ui.rect(open_x, header_h + 3, act_w, 23), box_bordered(p.bg_panel_alt, p.cyan, 4, 1), ui.TextStyle{
		color:       p.cyan
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('${prefix}_copy', 'CPY', ui.rect(cpy_x, header_h + 3, act_w, 23), box_bordered(p.bg_panel_alt, p.yellow, 4, 1), ui.TextStyle{
		color:       p.yellow
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('${prefix}_move', 'MOV', ui.rect(mov_x, header_h + 3, act_w, 23), box_bordered(p.bg_panel_alt, p.magenta, 4, 1), ui.TextStyle{
		color:       p.magenta
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})

	list_y := header_h + filter_h + cols_h
	list_h := math.max(50.0, frame.height - list_y - footer_h - 1.0)

	if pane.view_mode == .list {
		name_w := math.max(90.0, frame.width - 208.0)
		type_x := 28.0 + name_w
		size_x := type_x + 48.0
		mod_x := size_x + 66.0
		mod_w := math.max(40.0, frame.width - mod_x - 8.0)

		kids << ui.view('${prefix}_col_bar', ui.rect(1, header_h + filter_h, frame.width - 2, cols_h), ui.BoxStyle{
			bg:            p.bg_surface
			border_color:  p.border_soft
			border_top:    1
			border_bottom: 1
		}, [
			sort_header('${prefix}_sort_name', 'NAME', pane.sort_field == .name, pane.sort_dir, ui.rect(44, 1, math.max(70.0, name_w - 20), 20), p),
			sort_header('${prefix}_sort_kind', 'TYPE', pane.sort_field == .kind, pane.sort_dir, ui.rect(type_x - 2, 1, 46, 20), p),
			sort_header('${prefix}_sort_size', 'SIZE', pane.sort_field == .size, pane.sort_dir, ui.rect(size_x - 2, 1, 64, 20), p),
			sort_header('${prefix}_sort_mod', 'MODIFIED', pane.sort_field == .modified, pane.sort_dir, ui.rect(mod_x - 2, 1, mod_w, 20), p),
		])

		kids << build_list_viewport(prefix, pane, multi_sel, density, ui.rect(1, list_y, frame.width - 2, list_h), p)
	} else {
		kids << build_grid_viewport(prefix, pane, multi_sel, using_demo, ui.rect(1, list_y, frame.width - 2, list_h), p)
	}

	// Footer strip (+ batch action badges when multi-selected!) — uses O(1) cached counts!
	mut pane_sel_n := 0
	if multi_sel.len > 0 {
		for e in pane.filtered {
			if multi_sel[e.path] { pane_sel_n++ }
		}
	}
	sel_info := if e := pane.selected_entry() { text_trunc(if e.display_name.len > 0 { e.display_name } else { e.name }, 16) } else { '—' }
	mut foot_kids := [
		ui.label('${prefix}_ft_count', '${pane.cached_dir_count}d · ${pane.cached_file_count}f · ${domain.format_bytes(pane.cached_total_bytes)}', ui.rect(8, 4, math.min(152.0, frame.width - 78.0), 16), ui.TextStyle{
			color:       p.ink_muted
			size:        9
			font_family: mono_font
		}),
	]
	if pane_sel_n > 0 && frame.width >= 420 {
		foot_kids << ui.label('${prefix}_ft_ms', '${pane_sel_n} SEL', ui.rect(162, 4, 42, 16), ui.TextStyle{
			color:       p.cyan
			size:        8
			font_family: mono_font
			bold:        true
		})
		foot_kids << ui.button('${prefix}_batch_zip', 'ZIP', ui.rect(206, 2, 32, 19), box_bordered(p.bg_panel_alt, p.amber, 3, 1), ui.TextStyle{
			color:       p.amber
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
		foot_kids << ui.button('${prefix}_batch_ren', 'B-REN', ui.rect(240, 2, 44, 19), box_bordered(p.bg_panel_alt, p.cyan, 3, 1), ui.TextStyle{
			color:       p.cyan
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
		foot_kids << ui.button('${prefix}_sel_clr', 'CLR', ui.rect(286, 2, 30, 19), box_bordered(p.bg_panel_alt, p.border, 3, 1), ui.TextStyle{
			color:       p.ink_muted
			size:        8
			font_family: mono_font
			align:       .center
		})
	} else if frame.width >= 250 {
		sel_w := math.max(20.0, math.min(120.0, frame.width - 246.0))
		foot_kids << ui.label('${prefix}_ft_sel', if pane_sel_n > 0 { '${pane_sel_n} SEL' } else { sel_info }, ui.rect(164, 4, sel_w, 16), ui.TextStyle{
			color: if pane_sel_n > 0 { p.cyan } else { p.yellow }
			size:  9
			bold:  true
		})
	}
	// Interactive pane-split ratio track (5 presets: 25% .. 75%) — mirrors the golden split knob!
	if frame.width >= 470 {
		ratio_x := frame.width - 146.0
		split_idx := int(math.max(0.0, math.min(4.0, math.round((math.max(0.25, math.min(0.75, split)) - 0.25) / 0.125))))
		for k := 0; k < 5; k++ {
			seg_col := if k == split_idx { p.yellow } else { p.border_soft }
			foot_kids << ui.button('${prefix}_ratio_${k}', '', ui.rect(ratio_x + f64(k) * 14.0, 6.0, 12.0, 12.0), box_flat(seg_col, 2), ui.TextStyle{
				size: 1
			})
		}
	}
	foot_kids << ui.button('${prefix}_pg_up', 'Pg-', ui.rect(frame.width - 66, 2, 29, 19), box_bordered(p.bg_panel_alt, p.border, 3, 1), ui.TextStyle{
		color:       p.ink_muted
		size:        8
		font_family: mono_font
		align:       .center
	})
	foot_kids << ui.button('${prefix}_pg_dn', 'Pg+', ui.rect(frame.width - 35, 2, 29, 19), box_bordered(p.bg_panel_alt, p.border, 3, 1), ui.TextStyle{
		color:       p.ink_muted
		size:        8
		font_family: mono_font
		align:       .center
	})
	kids << ui.view('${prefix}_footer', ui.rect(1, frame.height - footer_h, frame.width - 2, footer_h - 1), ui.BoxStyle{
		bg:           p.bg_panel
		border_color: p.border_soft
		border_top:   1
	}, foot_kids)

	return cyber_panel('${prefix}_pane', frame, border_col, if is_active { p.yellow } else { p.cyan }, 0.72, p, kids)
}

fn build_list_viewport(prefix string, pane app.PaneState, multi_sel map[string]bool, density domain.ViewDensity, frame ui.Rect, p Palette) ui.Element {
	row_h := if density == .compact { 26.0 } else { 33.0 }
	name_w := math.max(90.0, frame.width - 208.0)
	type_x := 28.0 + name_w
	size_x := type_x + 48.0
	mod_x := size_x + 66.0
	mod_w := math.max(40.0, frame.width - mod_x - 8.0)

	visible_cap := math.max(1, int(frame.height / row_h))
	start := math.min(pane.scroll_offset, math.max(0, pane.filtered.len - 1))
	end := math.min(pane.filtered.len, start + visible_cap)

	mut row_els := []ui.Element{}
	if pane.error_msg.len > 0 {
		row_els << ui.label('${prefix}_err', 'Error: ${pane.error_msg}', ui.rect(12, 16, frame.width - 24, 48), ui.TextStyle{
			color:  p.red
			size:   11
			lines:  0
			valign: .top
		})
	} else if pane.filtered.len == 0 {
		row_els << ui.label('${prefix}_empty', 'Empty folder or no matching filter.', ui.rect(12, 24, frame.width - 24, 24), ui.TextStyle{
			color: p.ink_dim
			size:  11
			align: .center
		})
	} else {
		for idx := start; idx < end; idx++ {
			e := pane.filtered[idx]
			ry := f64(idx - start) * row_h
			selected := idx == pane.selected_idx
			checked := multi_sel[e.path]
			row_bg := if checked {
				p.cyan_dim
			} else if selected {
				p.bg_row_active
			} else if idx % 2 == 1 {
				p.bg_panel
			} else {
				p.bg_surface
			}
			size_str := if e.kind == .dir {
				if e.size > 0 {
					domain.format_bytes(e.size)
				} else if e.item_count > 0 {
					'${e.item_count} it'
				} else {
					'<DIR>'
				}
			} else {
				domain.format_bytes(e.size)
			}
			icon_y := (row_h - 14.0) / 2.0
			chk_y := (row_h - 14.0) / 2.0
			row_els << ui.button_view('${prefix}_row_${idx}', ui.rect(2, ry, frame.width - 6, row_h - 1), ui.BoxStyle{
				bg:           row_bg
				radius:       2
				border_color: if checked { p.cyan } else if selected { p.yellow } else { 0x000000 }
				border_left:  if checked || selected { 3.0 } else { 0.0 }
			}, [
				ui.button('${prefix}_chk_${idx}', if checked { 'x' } else { '' }, ui.rect(7, chk_y, 14, 14), box_bordered(if checked { p.cyan } else { p.bg_root }, if checked { p.cyan } else { p.border_soft }, 2, 1), ui.TextStyle{
					color:       p.on_accent
					size:        8
					font_family: mono_font
					bold:        true
					align:       .center
				}),
				entry_icon('${prefix}_ri_${idx}', e, ui.rect(26, icon_y, 14, 14), if checked { p.cyan } else if selected { p.yellow } else { p.entry_color(e) }),
				ui.label('${prefix}_rn_${idx}', text_trunc(if e.display_name.len > 0 { e.display_name } else { e.name }, 30), ui.rect(44, 2, math.max(50.0, name_w - 22), row_h - 5), ui.TextStyle{
					color: if checked { p.cyan } else if selected { p.yellow } else { p.ink }
					size:  11
					bold:  checked || selected || e.kind == .dir
				}),
				ui.view('${prefix}_rtb_${idx}', ui.rect(type_x - 2, (row_h - 16.0) / 2.0, 42, 16), box_flat(p.badge_bg(e), 3), [
					ui.label('${prefix}_rt_${idx}', domain.kind_badge(e), ui.rect(0, 0, 42, 16), ui.TextStyle{
						color:       p.entry_color(e)
						size:        8
						font_family: mono_font
						bold:        true
						align:       .center
					}),
				]),
				ui.label('${prefix}_rs_${idx}', size_str, ui.rect(size_x - 2, 2, 62, row_h - 5), ui.TextStyle{
					color:       if selected { p.ink } else { p.ink_muted }
					size:        9
					font_family: mono_font
					align:       .right
				}),
				ui.label('${prefix}_rm_${idx}', e.formatted_modified(), ui.rect(mod_x, 2, mod_w, row_h - 5), ui.TextStyle{
					color:       p.ink_dim
					size:        8
					font_family: mono_font
					align:       .right
				}),
			])
		}
	}

	return ui.scroll('${prefix}_scroll', frame, p.bg_surface, row_els)
}

// build_grid_viewport renders Mockup 4 bottom's signature glowing folder & thumbnail cards!
fn build_grid_viewport(prefix string, pane app.PaneState, multi_sel map[string]bool, using_demo bool, frame ui.Rect, p Palette) ui.Element {
	pad := 8.0
	gap := 8.0
	cols := math.max(2, int((frame.width - pad * 2 + gap) / 106.0))
	card_w := math.max(82.0, (frame.width - pad * 2 - gap * f64(cols - 1)) / f64(cols))
	card_h := 94.0
	visible_rows := math.max(1, int(frame.height / (card_h + gap)))
	start := math.min(pane.scroll_offset, math.max(0, pane.filtered.len - 1))
	end := math.min(pane.filtered.len, start + visible_rows * cols)

	mut card_els := []ui.Element{}
	if pane.error_msg.len > 0 {
		card_els << ui.label('${prefix}_err', 'Error: ${pane.error_msg}', ui.rect(12, 16, frame.width - 24, 48), ui.TextStyle{
			color:  p.red
			size:   11
			lines:  0
			valign: .top
		})
	} else if pane.filtered.len == 0 {
		card_els << ui.label('${prefix}_empty', 'Empty folder or no matching filter.', ui.rect(12, 24, frame.width - 24, 24), ui.TextStyle{
			color: p.ink_dim
			size:  11
			align: .center
		})
	} else {
		for i := start; i < end; i++ {
			e := pane.filtered[i]
			slot := i - start
			col := slot % cols
			row := slot / cols
			cx := pad + f64(col) * (card_w + gap)
			cy := pad + f64(row) * (card_h + gap)
			selected := i == pane.selected_idx
			checked := multi_sel[e.path]
			accent := if checked { p.cyan } else if selected { p.yellow } else { p.entry_color(e) }
			card_bg := if checked { p.cyan_dim } else if selected { p.bg_row_active } else { p.bg_surface_hi }
			sub_txt := if e.kind == .dir {
				if e.item_count > 0 && e.size > 0 { '${e.item_count} it · ${domain.format_bytes(e.size)}' } else if e.item_count > 0 { '${e.item_count} items' } else { 'folder' }
			} else {
				domain.format_bytes(e.size)
			}

			mut visual := ui.Element{}
			if e.kind == .dir {
				visual = glow_folder_card('${prefix}_fg_${i}', ui.rect((card_w - 60) / 2.0, 5, 60, 48), accent, p.badge_bg(e), selected, p.effects)
			} else if !using_demo && e.extension in ['png', 'jpg', 'jpeg', 'bmp', 'gif'] && e.size <= 12 * 1024 * 1024 {
				visual = ui.view('${prefix}_th_${i}', ui.rect(7, 6, card_w - 14, 46), box_bordered(p.bg_root, accent, 3, 1), [
					ui.image('${prefix}_img_${i}', e.path, ui.rect(2, 2, card_w - 18, 42)),
				])
			} else {
				visual = ui.view('${prefix}_fb_${i}', ui.rect((card_w - 54) / 2.0, 8, 54, 42), box_gradient(p.badge_bg(e), p.bg_root, 135, 5, accent, 1, p.effects), [
					entry_icon('${prefix}_fi_${i}', e, ui.rect(17, 6, 20, 20), accent),
					ui.label('${prefix}_fx_${i}', domain.kind_badge(e), ui.rect(2, 27, 50, 11), ui.TextStyle{
						color:       accent
						size:        7
						font_family: mono_font
						bold:        true
						align:       .center
					}),
				])
			}

			card_els << ui.button_view('${prefix}_row_${i}', ui.rect(cx, cy, card_w, card_h), ui.BoxStyle{
				bg:            card_bg
				radius:        5
				opacity:       if p.effects { 0.76 } else { 1.0 }
				border_color:  if checked { p.cyan } else if selected { p.yellow } else { p.border_soft }
				border_left:   if checked || selected { 1.5 } else { 1.0 }
				border_top:    if checked || selected { 1.5 } else { 1.0 }
				border_right:  if checked || selected { 1.5 } else { 1.0 }
				border_bottom: if checked || selected { 1.5 } else { 1.0 }
				shadow:        if p.effects && (checked || selected) { ui.BoxShadow{ color: accent, opacity: 0.30, blur: 10.0 } } else { ui.BoxShadow{} }
			}, [
				visual,
				ui.button('${prefix}_chk_${i}', if checked { 'x' } else { '' }, ui.rect(5, 5, 14, 14), box_bordered(if checked { p.cyan } else { p.bg_root }, if checked { p.cyan } else { p.border_soft }, 2, 1), ui.TextStyle{
					color:       p.on_accent
					size:        8
					font_family: mono_font
					bold:        true
					align:       .center
				}),
				ui.label('${prefix}_rn_${i}', text_trunc(if e.display_name.len > 0 { e.display_name } else { e.name }, 16), ui.rect(3, 56, card_w - 6, 17), ui.TextStyle{
					color: if checked { p.cyan } else if selected { p.yellow } else { p.ink }
					size:  9
					bold:  checked || selected || e.kind == .dir
					align: .center
				}),
				ui.label('${prefix}_rs_${i}', sub_txt, ui.rect(4, 73, card_w - 8, 13), ui.TextStyle{
					color:       p.ink_dim
					size:        8
					font_family: mono_font
					align:       .center
				}),
			])
		}
	}

	return ui.scroll('${prefix}_scroll', frame, p.bg_surface, card_els)
}

fn sort_header(id string, title string, active bool, dir domain.SortDir, frame ui.Rect, p Palette) ui.Element {
	suffix := if active {
		if dir == .asc { ' ^' } else { ' v' }
	} else {
		''
	}
	return ui.button(id, title + suffix, frame, box_flat(p.bg_surface, 2), ui.TextStyle{
		color:       if active { p.cyan } else { p.ink_dim }
		size:        8
		font_family: mono_font
		bold:        true
	})
}

fn build_bottom_dock(state &app.AppState, frame ui.Rect, p Palette) ui.Element {
	gap := 8.0
	compact_dock := frame.width < 580.0
	storage_w := if compact_dock { math.max(130.0, frame.width * 0.36) } else { math.max(220.0, frame.width * 0.30) }
	remain := frame.width - storage_w - gap * 2.0
	map_w := if compact_dock { math.max(130.0, remain * 0.52) } else { math.max(170.0, remain * 0.50) }
	graph_w := if compact_dock { math.max(110.0, remain - map_w) } else { math.max(170.0, remain - map_w) }

	active_pane := state.active_pane_ref()
	edges := state.graph_edges

	// 1. STORAGE OVERVIEW (Donut Chart + drive table + TOTAL/FREE footer)
	mut total_cap := i64(0)
	mut total_used := i64(0)
	mut slices := []DonutSlice{}
	drive_colors := [p.cyan, p.yellow, p.magenta, p.green]
	for i, v in state.volumes {
		if v.total_bytes > 0 {
			total_cap += v.total_bytes
			used := v.used_bytes()
			total_used += used
			if i < 4 {
				slices << DonutSlice{ value: f64(used), color: drive_colors[i] }
			}
		}
	}
	free_total := math.max(0.0, f64(total_cap - total_used))
	if free_total > 0 {
		slices << DonutSlice{ value: free_total, color: p.bg_panel_alt }
	}
	used_pct := if total_cap > 0 { int((f64(total_used) / f64(total_cap)) * 100.0) } else { 0 }

	mut storage_kids := [
		ui.label('dock_st_title', 'STORAGE OVERVIEW', ui.rect(10, 7, storage_w - 20, 15), ui.TextStyle{
			color:       p.cyan
			size:        9
			font_family: mono_font
			bold:        true
		}),
	]
	show_dock_donut := storage_w >= 205.0
	if show_dock_donut {
		storage_kids << cyber_donut_chart('dock_donut', ui.rect(6, 24, 112, 112), slices, '${used_pct}%', 'USED', p)
	}
	mut vy := if show_dock_donut { 32.0 } else { 28.0 }
	lx := if show_dock_donut { 118.0 } else { 10.0 }
	lw := math.max(50.0, storage_w - lx - if show_dock_donut { 10.0 } else { 10.0 })
	for i, v in state.volumes {
		if i >= 3 || vy + 20.0 > frame.height - 28.0 {
			break
		}
		ratio := v.used_ratio()
		col := drive_colors[i]
		pct := int(ratio * 100.0)
		lbl := if v.total_bytes > 0 { '${v.mount_path}  ${domain.format_bytes(v.used_bytes())}' } else { v.mount_path }
		storage_kids << ui.label('dock_vl_${i}', lbl, ui.rect(lx, vy, lw - 32, 13), ui.TextStyle{
			color:       col
			size:        9
			font_family: mono_font
			bold:        true
		})
		storage_kids << ui.label('dock_vp_${i}', if v.total_bytes > 0 { '${pct}%' } else { '' }, ui.rect(lx + lw - 32, vy, 32, 13), ui.TextStyle{
			color:       p.ink_muted
			size:        8
			font_family: mono_font
			align:       .right
		})
		storage_kids << ui.view('dock_vb_${i}', ui.rect(lx, vy + 16, lw, 5), box_flat(p.bg_root, 2), [
			ui.view('dock_vf_${i}', ui.rect(0, 0, math.max(4.0, lw * if v.total_bytes > 0 { ratio } else { 0.12 }), 5), box_flat(col, 2), []ui.Element{}),
		])
		vy += 31.0
	}
	storage_kids << ui.view('dock_st_line', ui.rect(10, frame.height - 26, storage_w - 20, 1), box_flat(p.border_soft, 0), []ui.Element{})
	storage_kids << ui.label('dock_st_foot', 'TOTAL ${domain.format_bytes(total_cap)}   FREE ${domain.format_bytes(i64(free_total))}', ui.rect(10, frame.height - 20, storage_w - 20, 14), ui.TextStyle{
		color:       p.ink_muted
		size:        8
		font_family: mono_font
		bold:        true
	})

	// 2. SPATIAL MAP (vibrant balanced cluster grid + proportional sizes so folders stay visible!)
	map_box := ui.rect(8, 28, map_w - 16, frame.height - 36)
	mut map_kids := [
		ui.label('dock_mp_title', 'SPATIAL MAP', ui.rect(10, 7, 110, 15), ui.TextStyle{
			color:       p.yellow
			size:        9
			font_family: mono_font
			bold:        true
		}),
		ui.label('dock_mp_sub', text_trunc(active_pane.path, 22), ui.rect(96, 7, map_w - 106, 15), ui.TextStyle{
			color:       p.ink_dim
			size:        8
			font_family: mono_font
			align:       .right
		}),
	]
	// Use precomputed cached_top_ranked (zero per-frame clone/sort!).
	ranked := active_pane.cached_top_ranked
	max_clusters := math.min(6, ranked.len)
	if max_clusters > 0 {
		max_cols := if map_box.width < 170.0 { 2 } else { 3 }
		mcols := math.min(max_cols, max_clusters)
		mrows := int(math.ceil(f64(max_clusters) / f64(mcols)))
		mgap := 5.0
		tw := (map_box.width - mgap * f64(mcols - 1)) / f64(mcols)
		th := (map_box.height - mgap * f64(mrows - 1)) / f64(mrows)
		total_sz := active_pane.cached_total_bytes
		for i := 0; i < max_clusters; i++ {
			e := ranked[i]
			mc := i % mcols
			mr := i / mcols
			tx := map_box.x + f64(mc) * (tw + mgap)
			ty := map_box.y + f64(mr) * (th + mgap)
			sel := e.path == active_pane.selected_path
			accent := if sel { p.yellow } else { p.entry_color(e) }
			tbg := if sel { p.yellow_dim } else { tile_color(e, p) }
			pct := if total_sz > 0 && e.size > 0 { int(math.round(f64(e.size) / f64(total_sz) * 100.0)) } else { 0 }
			map_kids << iso_cluster_card('dock_tile_${i}', ui.rect(tx, ty, tw, th), e, accent, tbg, sel, pct, p)
		}
	}

	// 3. GRAPH — File Relationships (signature yellow hub + Bezier spokes + legend!)
	hub_name := if sel := active_pane.selected_entry() { sel.name } else { active_pane.path.all_after_last('/') }
	graph_kids := [
		ui.label('dock_gr_title', 'GRAPH — File Relationships', ui.rect(10, 7, graph_w - 20, 15), ui.TextStyle{
			color:       p.magenta
			size:        9
			font_family: mono_font
			bold:        true
		}),
		mini_hub_graph('dock_hub', ui.rect(4, 24, graph_w - 8, frame.height - 46), hub_name, edges, p),
		ui.label('dock_gr_leg', 'CYN: Ext/Dir   MAG: Stem   YEL: Link (${edges.len})', ui.rect(10, frame.height - 19, graph_w - 20, 13), ui.TextStyle{
			color:       p.ink_dim
			size:        8
			font_family: mono_font
		}),
	]

	return ui.view('bottom_dock', frame, box_flat_transparent(), [
		cyber_panel('dock_storage', ui.rect(0, 0, storage_w, frame.height), p.border, p.cyan, 0.74, p, storage_kids),
		cyber_panel('dock_spatial', ui.rect(storage_w + gap, 0, map_w, frame.height), p.border, p.yellow, 0.74, p, map_kids),
		cyber_panel('dock_graph', ui.rect(storage_w + gap + map_w + gap, 0, graph_w, frame.height), p.border, p.magenta, 0.74, p, graph_kids),
	])
}
