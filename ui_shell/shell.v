module ui_shell

import math
import time
import ui
import domain
import app
import fs

// build_shell constructs the root ATLAS window element tree (pure read-only view).
pub fn build_shell(state &app.AppState) ui.Element {
	win := ui.bounds()
	w := math.max(960.0, win.width)
	h := math.max(640.0, win.height)
	p := make_palette_accent(state.high_contrast, state.reduced_effects, state.theme_accent)

	top_h := 50.0
	status_h := 30.0
	body_y := top_h + 7.0
	body_h := math.max(300.0, h - top_h - status_h - 15.0)
	side_w := math.max(150.0, math.min(360.0, state.side_w))
	insp_w := math.max(220.0, math.min(460.0, state.insp_w))
	center_x := side_w + 14.0
	center_w := math.max(400.0, w - side_w - insp_w - 28.0)

	center_rect := ui.rect(center_x, body_y, center_w, body_h)
	center_view := match state.mode {
		.browser { build_browser_mode(state, center_rect, p) }
		.spatial { build_spatial_mode(state, center_rect, p) }
		.graph { build_graph_mode(state, center_rect, p) }
		.compare { build_compare_mode(state, center_rect, p) }
		.search { build_search_mode(state, center_rect, p) }
		.operations { build_operations_mode(state, center_rect, p) }
		.plugins { build_plugins_mode(state, center_rect, p) }
	}

	mut children := []ui.Element{}
	if p.effects && state.backdrop_path.len > 0 {
		children << ui.image('root_backdrop', state.backdrop_path, ui.rect(0, 0, w, h))
		// Subtle dark tint veil so rain-lit neon edges glow through glass panels
		children << ui.view('root_veil', ui.rect(0, 0, w, h), ui.BoxStyle{
			bg:      p.bg_root
			opacity: 0.18
		}, []ui.Element{})
	}
	children << build_topbar(state, w, top_h, p)
	children << build_sidebar(state, ui.rect(8, body_y, side_w, body_h), p)
	// Draggable vertical splitter handles (Sidebar | Center | Inspector)
	children << ui.view('split_side', ui.rect(side_w + 9.0, body_y + 18.0, 4.0, body_h - 36.0), box_flat(if state.drag_split == 'side' { p.cyan } else { p.border_soft }, 2), []ui.Element{})
	children << center_view
	children << ui.view('split_insp', ui.rect(w - insp_w - 13.0, body_y + 18.0, 4.0, body_h - 36.0), box_flat(if state.drag_split == 'insp' { p.yellow } else { p.border_soft }, 2), []ui.Element{})
	children << build_inspector(state, ui.rect(w - insp_w - 8, body_y, insp_w, body_h), p)
	children << build_statusbar(state, ui.rect(0, h - status_h, w, status_h), p)

	if state.ctx_open {
		children << build_context_menu(state, w, h, p)
	}
	if state.toast_msg.len > 0 {
		children << build_toast(state, w, h, p)
	}
	if state.modal != .none {
		if state.modal == .updater {
			children << build_updater_modal(state, w, h, p)
		} else if state.modal == .conflict {
			children << build_conflict_modal(state, w, h, p)
		} else if state.modal == .recent_dirs {
			children << build_recent_dirs_modal(state, w, h, p)
		} else {
			children << build_modal_overlay(state, w, h, p)
		}
	}

	return ui.screen(p.bg_root, children)
}

fn build_topbar(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	// Three density tiers so the mode tabs never collide with the right utilities:
	// full (brand + wide tabs), compact (logo-only brand + narrow tabs).
	full_tabs_w := 688.0
	compact_tabs_w := 546.0
	compact := 178.0 + full_tabs_w + 8.0 > w - 354.0
	tabs_start := if compact { 52.0 } else { 178.0 }
	tabs_end := tabs_start + if compact { compact_tabs_w } else { full_tabs_w }

	mut brand_kids := []ui.Element{}
	if compact {
		if state.icon_path.len > 0 {
			brand_kids << ui.image('brand_logo', state.icon_path, ui.rect(3, 2, 28, 28))
		} else {
			atlas_logo_mark('brand_logo', ui.rect(6, 5, 22, 22), p)
		}
	} else {
		brand_kids << if state.icon_path.len > 0 {
			ui.image('brand_logo', state.icon_path, ui.rect(6, 4, 28, 28))
		} else {
			atlas_logo_mark('brand_logo', ui.rect(8, 7, 22, 22), p)
		}
		brand_kids << ui.label('brand_title', 'ATLAS', ui.rect(39, 4, 116, 17), ui.TextStyle{
			color: p.yellow
			size:  14
			bold:  true
		})
		brand_kids << ui.label('brand_sub', 'NEXT-GEN FILE MANAGER', ui.rect(39, 21, 118, 10), ui.TextStyle{
			color: p.cyan
			size:  7
			bold:  true
		})
	}

	mut kids := [
		ui.view('topbar_accent', ui.rect(0, h - 2, w, 2), box_gradient(p.yellow, p.cyan, 0, 0, p.cyan, 0, p.effects), []ui.Element{}),
		ui.view('brand_box', ui.rect(10, if compact { 8 } else { 6 }, if compact { 34 } else { 162 }, if compact { 32 } else { 36 }), box_glow(p.bg_panel, p.yellow, 5, 1, p.yellow, 0.28, p.effects), brand_kids),
	]

	mut tx := tabs_start
	for m in domain.all_modes {
		active := state.mode == m
		lbl := if m == .operations && state.engine.pending_count() > 0 {
			'OPS (${state.engine.pending_count()})'
		} else {
			m.label()
		}
		tw := if compact {
			match m {
				.browser { 74.0 }
				.spatial { 74.0 }
				.graph { 64.0 }
				.compare { 74.0 }
				.search { 68.0 }
				.operations { 94.0 }
				.plugins { 74.0 }
			}
		} else {
			if m == .operations { 112.0 } else if m == .browser { 96.0 } else { 90.0 }
		}
		ico_sz := if compact { 12.0 } else { 15.0 }
		ico_x := if compact { 4.0 } else { 7.0 }
		ico_y := if compact { 9.0 } else { 7.0 }
		lbl_x := if compact { 19.0 } else { 25.0 }
		lbl_y := if compact { 7.0 } else { 6.0 }
		gap := if compact { 4.0 } else { 5.0 }
		fg := if active { p.on_accent } else { p.ink_muted }
		icon_c := if active { p.on_accent } else { p.cyan }
		kids << ui.button_view(m.id(), ui.rect(tx, 10, tw, 29), box_glow(if active { p.yellow } else { p.bg_panel }, if active { p.yellow } else { p.border }, 4, 1, p.yellow, 0.34, p.effects && active), [
			mode_icon('${m.id()}_ico', m, ui.rect(ico_x, ico_y, ico_sz, ico_sz), icon_c),
			ui.label('${m.id()}_lbl', lbl, ui.rect(lbl_x, lbl_y, tw - lbl_x - 3.0, 17), ui.TextStyle{
				color:       fg
				size:        if compact { 8 } else { 9 }
				font_family: mono_font
				bold:        true
			}),
		])
		tx += tw + gap
	}

	// Live telemetry pills (matches Mockup 4 bottom header!)
	if !compact && w - 512.0 >= tabs_end + 8.0 {
		kids << ui.view('tel_pill_cpu', ui.rect(w - 504, 12, 68, 25), box_bordered(p.bg_root, p.border_soft, 4, 1), [
			ui.label('tel_cpu_l', 'CPU ${state.telemetry.cpu_pct}%', ui.rect(4, 5, 60, 15), ui.TextStyle{
				color:       p.cyan
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		])
		kids << ui.view('tel_pill_ram', ui.rect(w - 432, 12, 68, 25), box_bordered(p.bg_root, p.border_soft, 4, 1), [
			ui.label('tel_ram_l', 'RAM ${state.telemetry.ram_pct}%', ui.rect(4, 5, 60, 15), ui.TextStyle{
				color:       p.green
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		])
	}

	// Right utility toggles
	kids << ui.button('open_palette', 'CTRL+K', ui.rect(w - 354, 10, 58, 29), box_bordered(p.bg_panel_alt, p.cyan, 4, 1), ui.TextStyle{
		color:       p.cyan
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('toggle_provider', if state.using_demo { 'DEMO' } else { 'LOCAL' }, ui.rect(w - 291, 10, 58, 29), box_bordered(if state.using_demo { p.yellow_dim } else { p.cyan_dim }, if state.using_demo { p.yellow } else { p.cyan }, 4, 1), ui.TextStyle{
		color:       if state.using_demo { p.yellow } else { p.cyan }
		size:        9
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('toggle_dock', if state.show_bottom_dock { 'DOCK' } else { 'NO DOCK' }, ui.rect(w - 228, 10, 62, 29), box_bordered(p.bg_panel, p.border, 4, 1), ui.TextStyle{
		color:       if state.show_bottom_dock { p.ink } else { p.ink_dim }
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('toggle_effects', if state.reduced_effects { 'FX-' } else { 'FX+' }, ui.rect(w - 161, 10, 44, 29), box_bordered(p.bg_panel, if state.reduced_effects { p.border } else { p.magenta }, 4, 1), ui.TextStyle{
		color:       if state.reduced_effects { p.ink_dim } else { p.magenta }
		size:        9
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('toggle_contrast', if state.high_contrast { 'HC' } else { 'NEON' }, ui.rect(w - 112, 10, 54, 29), box_bordered(p.bg_panel, if state.high_contrast { p.yellow } else { p.border }, 4, 1), ui.TextStyle{
		color:       if state.high_contrast { p.yellow } else { p.ink_muted }
		size:        9
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('toggle_density', if state.density == .compact { 'CMP' } else { 'CMF' }, ui.rect(w - 53, 10, 43, 29), box_bordered(p.bg_panel, p.border, 4, 1), ui.TextStyle{
		color:       p.ink_muted
		size:        9
		font_family: mono_font
		bold:        true
		align:       .center
	})

	return ui.view('topbar', ui.rect(0, 0, w, h), ui.BoxStyle{
		bg:            p.bg_surface
		opacity:       if p.effects { 0.74 } else { 1.0 }
		border_color:  p.border
		border_bottom: 1
	}, kids)
}

fn build_sidebar(state &app.AppState, frame ui.Rect, p Palette) ui.Element {
	mut kids := [
		section_icon('sb_bm_ico', 'workspaces', ui.rect(10, 9, 13, 13), p.cyan),
		ui.label('sb_bm_hdr', 'WORKSPACES', ui.rect(28, 9, frame.width - 36, 15), ui.TextStyle{
			color:       p.cyan
			size:        9
			font_family: mono_font
			bold:        true
		}),
	]
	mut y := 27.0
	for i, bm in state.bookmarks {
		if i >= 6 {
			break
		}
		tag_col := p.category_color(bm.tag)
		kids << ui.button_view('bm_${i}', ui.rect(8, y, frame.width - 16, 25), box_bordered(p.bg_panel_alt, p.border_soft, 4, 1), [
			ui.view('bm_bar_${i}', ui.rect(0, 4, 3, 17), box_flat(tag_col, 1), []ui.Element{}),
			ui.label('bm_lbl_${i}', text_trunc(bm.label, 20), ui.rect(10, 4, frame.width - 34, 16), ui.TextStyle{
				color: p.ink
				size:  10
			}),
		])
		y += 28.0
	}

	y += 6.0
	kids << tech_divider('sb_div_1', ui.rect(10, y, frame.width - 20, 6), p.cyan)
	y += 9.0
	kids << section_icon('sb_vol_ico', 'drives', ui.rect(10, y, 13, 13), p.yellow)
	kids << ui.label('sb_vol_hdr', 'MOUNTED DRIVES', ui.rect(28, y, frame.width - 36, 15), ui.TextStyle{
		color:       p.yellow
		size:        9
		font_family: mono_font
		bold:        true
	})
	y += 19.0
	drive_cols := [p.cyan, p.yellow, p.magenta, p.green]
	for i, vol in state.volumes {
		if i >= 3 {
			break
		}
		ratio := vol.used_ratio()
		col := drive_cols[i]
		bar_w := frame.width - 32.0
		kids << ui.button_view('vol_${i}', ui.rect(8, y, frame.width - 16, 45), box_bordered(p.bg_surface, p.border_soft, 4, 1), [
			ui.label('vol_lbl_${i}', text_trunc(vol.label, 20), ui.rect(8, 4, bar_w, 14), ui.TextStyle{
				color: p.ink
				size:  10
				bold:  true
			}),
			ui.label('vol_sub_${i}', if vol.total_bytes > 0 {
				'${domain.format_bytes(vol.used_bytes())} / ${domain.format_bytes(vol.total_bytes)}'
			} else {
				vol.mount_path
			}, ui.rect(8, 20, bar_w, 12), ui.TextStyle{
				color:       p.ink_dim
				size:        8
				font_family: mono_font
			}),
			ui.view('vol_bar_${i}', ui.rect(8, 36, bar_w, 4), box_flat(p.bg_root, 2), [
				ui.view('vol_fill_${i}', ui.rect(0, 0, math.max(4.0, bar_w * if vol.total_bytes > 0 { ratio } else { 0.14 }), 4), box_flat(col, 2), []ui.Element{}),
			]),
		])
		y += 49.0
	}

	// QUICK ACCESS section (user folders discovered on the active provider)
	if state.quick_dirs.len > 0 && y + 54 < frame.height - 190 {
		y += 6.0
		kids << tech_divider('sb_div_qa', ui.rect(10, y, frame.width - 20, 6), p.green)
		y += 9.0
		kids << section_icon('sb_qa_ico', 'quick', ui.rect(10, y, 13, 13), p.green)
		kids << ui.label('sb_qa_hdr', 'QUICK ACCESS', ui.rect(28, y, frame.width - 36, 15), ui.TextStyle{
			color:       p.green
			size:        9
			font_family: mono_font
			bold:        true
		})
		y += 18.0
		for qi, qd in state.quick_dirs {
			if y + 22 > frame.height - 170 {
				break
			}
			qcol := p.category_color(qd.tag)
			kids << ui.button_view('qa_${qi}', ui.rect(8, y, frame.width - 16, 21), box_bordered(p.bg_surface, p.border_soft, 3, 1), [
				ui.label('qa_ar_${qi}', '>', ui.rect(7, 2, 10, 15), ui.TextStyle{
					color:       qcol
					size:        9
					font_family: mono_font
					bold:        true
				}),
				ui.label('qa_lbl_${qi}', qd.label, ui.rect(21, 3, frame.width - 42, 15), ui.TextStyle{
					color: p.ink_muted
					size:  10
				}),
			])
			y += 23.0
		}
	}

	// TAGS category filter section (directly from Mockup 4!)
	y += 6.0
	kids << tech_divider('sb_div_2', ui.rect(10, y, frame.width - 20, 6), p.magenta)
	y += 9.0
	kids << section_icon('sb_tag_ico', 'tags', ui.rect(10, y, 13, 13), p.magenta)
	kids << ui.label('sb_tag_hdr', 'TAGS  (FILTER)', ui.rect(28, y, frame.width - 36, 15), ui.TextStyle{
		color:       p.magenta
		size:        8
		font_family: mono_font
		bold:        true
	})
	y += 18.0
	counts := state.active_pane_ref().cached_cat_counts
	tag_defs := [
		['dir', 'Folders'],
		['media', 'Assets / Media'],
		['code', 'Source / Code'],
		['archive', 'Archives'],
		['link', 'Symlinks'],
	]
	for td in tag_defs {
		if y + 24 > frame.height - 96 {
			break
		}
		cat := td[0]
		label := td[1]
		cnt := counts[cat] or { 0 }
		active := state.active_tag == cat
		col := p.category_color(cat)
		kids << ui.button_view('sb_tag_${cat}', ui.rect(8, y, frame.width - 16, 21), box_bordered(if active { p.bg_row_active } else { p.bg_surface }, if active { col } else { p.border_soft }, 3, 1), [
			ui.view('sb_td_${cat}', ui.rect(7, 6, 8, 8), box_flat(col, 2), []ui.Element{}),
			ui.label('sb_tl_${cat}', label, ui.rect(21, 3, frame.width - 78, 15), ui.TextStyle{
				color: if active { p.yellow } else { p.ink_muted }
				size:  10
				bold:  active
			}),
			ui.label('sb_tc_${cat}', '${cnt}', ui.rect(frame.width - 54, 3, 30, 15), ui.TextStyle{
				color:       p.ink_dim
				size:        9
				font_family: mono_font
				align:       .right
			}),
		])
		y += 24.0
	}

	// Compact Quick Actions row
	if y + 86 < frame.height {
		y += 8.0
		kids << ui.label('sb_act_hdr', 'QUICK OPS', ui.rect(12, y, frame.width - 24, 14), ui.TextStyle{
			color:       p.green
			size:        8
			font_family: mono_font
			bold:        true
		})
		y += 17.0
		bw := (frame.width - 22.0) / 2.0
		kids << ui.button('act_mkdir', 'F7 +DIR', ui.rect(8, y, bw, 23), box_bordered(p.bg_panel_alt, p.green, 3, 1), ui.TextStyle{
			color:       p.green
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
		kids << ui.button('act_rename', 'F2 REN', ui.rect(14 + bw, y, bw, 23), box_bordered(p.bg_panel_alt, p.cyan, 3, 1), ui.TextStyle{
			color:       p.cyan
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
		y += 27.0
		kids << ui.button('act_copy', 'F5 CPY', ui.rect(8, y, bw, 23), box_bordered(p.bg_panel_alt, p.yellow, 3, 1), ui.TextStyle{
			color:       p.yellow
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
		kids << ui.button('act_move', 'F6 MOV', ui.rect(14 + bw, y, bw, 23), box_bordered(p.bg_panel_alt, p.magenta, 3, 1), ui.TextStyle{
			color:       p.magenta
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
		y += 27.0
		kids << ui.button('act_delete', 'F8 DEL', ui.rect(8, y, bw, 23), box_bordered(p.bg_panel_alt, p.red, 3, 1), ui.TextStyle{
			color:       p.red
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
		kids << ui.button('act_term', 'TERM', ui.rect(14 + bw, y, bw, 23), box_bordered(p.bg_panel_alt, p.cyan, 3, 1), ui.TextStyle{
			color:       p.cyan
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
	}

	return cyber_panel('sidebar', frame, p.border, p.cyan, 0.72, p, kids)
}

fn build_inspector(state &app.AppState, frame ui.Rect, p Palette) ui.Element {
	sel := state.active_pane_ref().selected_entry()
	tab_w := (frame.width - 20.0) / 3.0

	mut kids := [
		ui.button('insp_tab_inspector', 'INSPECTOR', ui.rect(6, 6, tab_w, 24), box_flat(if state.inspector_tab == .inspector { p.yellow } else { p.bg_panel_alt }, 3), ui.TextStyle{
			color:       if state.inspector_tab == .inspector { p.on_accent } else { p.ink_muted }
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('insp_tab_preview', 'PREVIEW', ui.rect(10 + tab_w, 6, tab_w, 24), box_flat(if state.inspector_tab == .preview { p.cyan } else { p.bg_panel_alt }, 3), ui.TextStyle{
			color:       if state.inspector_tab == .preview { p.on_accent } else { p.ink_muted }
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('insp_tab_info', 'INFO', ui.rect(14 + tab_w * 2, 6, tab_w, 24), box_flat(if state.inspector_tab == .info { p.magenta } else { p.bg_panel_alt }, 3), ui.TextStyle{
			color:       if state.inspector_tab == .info { p.on_accent } else { p.ink_muted }
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		}),
	]

	if entry := sel {
		accent := p.entry_color(entry)
		is_arc := entry.kind == .archive
		// Hero card with quick-action rows (OS Open / VS Code / Explorer / Extract / Zip / Hash)
		qb_w := math.max(24.0, (frame.width - 56.0) / 5.0)
		q_b0 := 10.0
		q_b1 := q_b0 + qb_w + 4.0
		q_b2 := q_b1 + qb_w + 4.0
		q_b3 := q_b2 + qb_w + 4.0
		q_b4 := q_b3 + qb_w + 4.0
		mut hero_kids := [
			entry_icon('insp_hero_ico', entry, ui.rect(10, 10, 22, 22), accent),
			ui.label('insp_hero_badge', domain.kind_badge(entry), ui.rect(38, 12, 80, 16), ui.TextStyle{
				color:       accent
				size:        11
				font_family: mono_font
				bold:        true
			}),
			ui.label('insp_hero_name', text_trunc(entry.name, 25), ui.rect(10, 36, frame.width - 40, 18), ui.TextStyle{
				color: p.ink
				size:  12
				bold:  true
			}),
			ui.label('insp_hero_sz', domain.format_bytes(entry.size), ui.rect(10, 54, frame.width - 40, 14), ui.TextStyle{
				color:       p.ink_muted
				size:        9
				font_family: mono_font
			}),
			ui.button('insp_qa_tag', '+TAG', ui.rect(q_b0, 71, qb_w, 18), box_bordered(p.bg_panel_alt, p.magenta, 3, 1), ui.TextStyle{
				color:       p.magenta
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_ren', 'REN', ui.rect(q_b1, 71, qb_w, 18), box_bordered(p.bg_panel_alt, p.cyan, 3, 1), ui.TextStyle{
				color:       p.cyan
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_cpy', 'CPY', ui.rect(q_b2, 71, qb_w, 18), box_bordered(p.bg_panel_alt, p.yellow, 3, 1), ui.TextStyle{
				color:       p.yellow
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_del', 'DEL', ui.rect(q_b3, 71, qb_w, 18), box_bordered(p.bg_panel_alt, p.red, 3, 1), ui.TextStyle{
				color:       p.red
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_hash_btn', 'SHA', ui.rect(q_b4, 71, qb_w, 18), box_bordered(p.bg_panel_alt, p.green, 3, 1), ui.TextStyle{
				color:       p.green
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_open', 'OPEN', ui.rect(q_b0, 93, qb_w, 18), box_bordered(p.bg_panel_alt, p.yellow, 3, 1), ui.TextStyle{
				color:       p.yellow
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_code', 'CODE', ui.rect(q_b1, 93, qb_w, 18), box_bordered(p.bg_panel_alt, p.cyan, 3, 1), ui.TextStyle{
				color:       p.cyan
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_expl', 'EXPL', ui.rect(q_b2, 93, qb_w, 18), box_bordered(p.bg_panel_alt, p.ink_muted, 3, 1), ui.TextStyle{
				color:       p.ink_muted
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		]
		if is_arc {
			hero_kids << ui.button('insp_qa_ext', 'EXT', ui.rect(q_b3, 93, qb_w, 18), box_bordered(p.bg_panel_alt, p.green, 3, 1), ui.TextStyle{
				color:       p.green
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			})
			hero_kids << ui.button('insp_qa_ext_other', 'EXT->', ui.rect(q_b4, 93, qb_w, 18), box_bordered(p.bg_panel_alt, p.green, 3, 1), ui.TextStyle{
				color:       p.green
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			})
		} else {
			hero_kids << ui.button('insp_qa_zip', 'ZIP', ui.rect(q_b3, 93, qb_w, 18), box_bordered(p.bg_panel_alt, p.amber, 3, 1), ui.TextStyle{
				color:       p.amber
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			})
			hero_kids << ui.button('insp_qa_dup', 'DUP', ui.rect(q_b4, 93, qb_w, 18), box_bordered(p.bg_panel_alt, p.magenta, 3, 1), ui.TextStyle{
				color:       p.magenta
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			})
		}
		kids << ui.view('insp_hero', ui.rect(10, 36, frame.width - 20, 118), box_gradient(p.badge_bg(entry), p.bg_surface, 135, 6, accent, 1, p.effects), hero_kids)

		match state.inspector_tab {
			.inspector {
				rows := [
					['TYPE', domain.kind_badge(entry)],
					['SIZE', domain.format_bytes(entry.size)],
					['MODIFIED', entry.formatted_modified()],
					['CATEGORY', domain.asset_category(entry).to_upper()],
				]
				mut ry := 162.0
				for i, r in rows {
					kids << ui.label('insp_rk_${i}', r[0], ui.rect(12, ry, 74, 15), ui.TextStyle{
						color:       p.ink_dim
						size:        8
						font_family: mono_font
						bold:        true
					})
					kids << ui.label('insp_rv_${i}', text_trunc(r[1], 24), ui.rect(88, ry, frame.width - 100, 15), ui.TextStyle{
						color:       p.ink
						size:        9
						font_family: mono_font
						align:       .right
					})
					ry += 19.0
				}
				kids << ui.label('insp_path_val', entry.path, ui.rect(12, ry + 2, frame.width - 24, 30), ui.TextStyle{
					color:       p.cyan
					size:        8
					font_family: mono_font
					lines:       0
					valign:      .top
				})
				ry += 34.0

				tags := state.entry_tags(entry)
				mut tx := 12.0
				for ti, tag in tags {
					tw := math.min(80.0, f64(tag.len) * 6.4 + 14.0)
					if tx + tw > frame.width - 36 {
						break
					}
					kids << ui.view('insp_tag_${ti}', ui.rect(tx, ry, tw, 18), box_bordered(p.magenta_dim, p.magenta, 9, 1), [
						ui.label('insp_tag_t_${ti}', '#${tag}', ui.rect(0, 1, tw, 15), ui.TextStyle{
							color:       p.magenta
							size:        8
							font_family: mono_font
							align:       .center
						}),
					])
					tx += tw + 4.0
				}
				kids << ui.button('insp_tag_plus', '+', ui.rect(tx, ry, 20, 18), box_bordered(p.bg_panel_alt, p.magenta, 9, 1), ui.TextStyle{
					color:       p.magenta
					size:        10
					font_family: mono_font
					bold:        true
					align:       .center
				})
				ry += 26.0

				if state.preview_hash.len > 0 {
					kids << ui.label('insp_hash_val', 'SHA256: ' + state.preview_hash, ui.rect(12, ry, frame.width - 24, 28), ui.TextStyle{
						color:       p.green
						size:        8
						font_family: mono_font
						lines:       0
						valign:      .top
					})
					ry += 30.0
					if state.hash_match_status.len > 0 {
						matched := state.hash_match_status == 'match'
						mcol := if matched { p.green } else { p.red }
						kids << ui.view('insp_hash_badge', ui.rect(12, ry, frame.width - 24, 18), box_bordered(if matched { u32(0x0c2c22) } else { u32(0x2e1318) }, mcol, 4, 1), [
							ui.label('insp_hash_bl', if matched { 'CLIPBOARD SHA-256 MATCH' } else { 'CLIPBOARD SHA-256 MISMATCH' }, ui.rect(6, 2, frame.width - 36, 14), ui.TextStyle{
								color:       mcol
								size:        8
								font_family: mono_font
								bold:        true
								align:       .center
							}),
						])
						ry += 24.0
					}
				}

				// SIZE BREAKDOWN mini Donut Chart (matches Mockup 4 top!)
				if ry + 116 < frame.height - 90 {
					kids << ui.view('insp_div_1', ui.rect(10, ry, frame.width - 20, 1), box_flat(p.border_soft, 0), []ui.Element{})
					ry += 8.0
					kids << ui.label('insp_bd_hdr', 'SIZE BREAKDOWN', ui.rect(12, ry, 180, 14), ui.TextStyle{
						color:       p.cyan
						size:        9
						font_family: mono_font
						bold:        true
					})
					ry += 18.0
					cat_w := state.active_pane_ref().cached_cat_weights
					sum_w := state.active_pane_ref().cached_cat_wsum
					bd_cats := ['dir', 'system', 'binary', 'media', 'code', 'archive', 'other']
					mut bd_slices := []DonutSlice{}
					for cat in bd_cats {
						if val := cat_w[cat] {
							if val > 0 {
								bd_slices << DonutSlice{ value: val, color: p.category_color(cat) }
							}
						}
					}
					tot_sz := state.active_pane_ref().cached_total_bytes
					center_lbl := if tot_sz > 0 {
						short := domain.format_bytes(tot_sz).replace(' ', '')
						if short.len > 6 { '${state.active_pane_ref().filtered.len}it' } else { short }
					} else {
						'${state.active_pane_ref().filtered.len}'
					}
					kids << cyber_donut_chart('insp_donut', ui.rect(4, ry - 4, 98, 98), bd_slices, center_lbl, if tot_sz > 0 { 'SIZE' } else { 'ITEMS' }, p)
					mut ly := ry + 2.0
					mut shown := 0
					for cat in bd_cats {
						if shown >= 5 {
							break
						}
						wt := cat_w[cat] or { 0.0 }
						if wt <= 0 {
							continue
						}
						pct := if sum_w > 0 { int(math.round((wt / sum_w) * 100.0)) } else { 0 }
						lbl_name := match cat {
							'binary' { 'BIN / EXE' }
							'system' { 'SYSTEM' }
							'other' { 'DOCS / OTH' }
							'media' { 'MEDIA' }
							'code' { 'CODE' }
							'archive' { 'ARCHIVE' }
							'dir' { 'FOLDERS' }
							else { cat.to_upper() }
						}
						kids << ui.view('insp_bd_d_${cat}', ui.rect(108, ly + 4, 7, 7), box_flat(p.category_color(cat), 2), []ui.Element{})
						bd_legend_w := math.max(30.0, frame.width - 204.0)
						kids << ui.label('insp_bd_l_${cat}', lbl_name, ui.rect(120, ly, bd_legend_w, 14), ui.TextStyle{
							color:       p.ink_muted
							size:        8
							font_family: mono_font
						})
						kids << ui.label('insp_bd_p_${cat}', '${pct}%', ui.rect(frame.width - 52, ly, 38, 14), ui.TextStyle{
							color:       p.ink
							size:        8
							font_family: mono_font
							bold:        true
							align:       .right
						})
						ly += 17.0
						shown++
					}
					ry += 102.0
				}

				// RECENT ACTIVITY feed (matches Mockup 4 top!)
				if ry + 56 < frame.height {
					kids << tech_divider('insp_div_2', ui.rect(10, ry, frame.width - 20, 6), p.yellow)
					ry += 10.0
					kids << section_icon('insp_act_ico', 'activity', ui.rect(11, ry, 13, 13), p.yellow)
					kids << ui.label('insp_act_hdr', 'RECENT ACTIVITY', ui.rect(28, ry, 180, 14), ui.TextStyle{
						color:       p.yellow
						size:        9
						font_family: mono_font
						bold:        true
					})
					ry += 18.0
					if state.engine.activity.len == 0 {
						kids << ui.label('insp_act_empty', 'No recent operations yet.', ui.rect(12, ry, frame.width - 24, 16), ui.TextStyle{
							color: p.ink_dim
							size:  9
						})
					} else {
						mut ai := 0
						for act in state.engine.activity {
							if ry + 28 > frame.height - 6 || ai >= 4 {
								break
							}
							acol := match act.kind {
								.copy { p.cyan }
								.move { p.magenta }
								.rename { p.yellow }
								.mkdir { p.green }
								.delete { p.red }
							}
							kids << ui.view('insp_ac_d_${ai}', ui.rect(12, ry + 5, 6, 6), box_flat(acol, 3), []ui.Element{})
							kids << ui.label('insp_ac_t_${ai}', '${act.verb}: ${text_trunc(act.target, 22)}', ui.rect(24, ry, frame.width - 74, 14), ui.TextStyle{
								color: p.ink
								size:  9
								bold:  true
							})
							kids << ui.label('insp_ac_ts_${ai}', act.timestamp, ui.rect(frame.width - 50, ry, 38, 14), ui.TextStyle{
								color:       p.ink_dim
								size:        8
								font_family: mono_font
								align:       .right
							})
							kids << ui.label('insp_ac_s_${ai}', text_trunc(act.detail, 28), ui.rect(24, ry + 13, frame.width - 36, 12), ui.TextStyle{
								color:       p.ink_dim
								size:        8
								font_family: mono_font
							})
							ry += 29.0
							ai++
						}
					}
				}
			}
			.preview {
				if state.preview_diff_text.len > 0 {
					kids << build_diff_preview('insp_diff', state.preview_diff_text, ui.rect(10, 162, frame.width - 20, math.max(100.0, frame.height - 174)), p)
				} else if state.preview_img_path.len > 0 {
					img_h := math.min(220.0, math.max(110.0, frame.height - 270.0))
					kids << ui.view('insp_img_wrap', ui.rect(10, 162, frame.width - 20, img_h), box_bordered(p.bg_root, p.magenta, 4, 1), [
						ui.image('insp_img', state.preview_img_path, ui.rect(4, 4, frame.width - 28, img_h - 8)),
					])
					mut meta_y := 170.0 + img_h
					if state.preview_img_meta.len > 0 {
						kids << ui.label('insp_img_dims', state.preview_img_meta, ui.rect(12, meta_y, frame.width - 24, 16), ui.TextStyle{
							color:       p.cyan
							size:        9
							font_family: mono_font
							bold:        true
						})
						meta_y += 20.0
					}
					kids << ui.label('insp_img_meta', state.preview_text, ui.rect(12, meta_y, frame.width - 24, 72), ui.TextStyle{
						color:       p.ink_muted
						size:        9
						font_family: mono_font
						lines:       0
						valign:      .top
					})
				} else if state.preview_ext == 'md' {
					kids << build_markdown_preview('insp_md', state.preview_text, ui.rect(10, 162, frame.width - 20, math.max(100.0, frame.height - 174)), p)
				} else if state.preview_ext in ['csv', 'tsv'] {
					kids << build_csv_preview('insp_csv', state.preview_text, state.preview_ext == 'tsv', ui.rect(10, 162, frame.width - 20, math.max(100.0, frame.height - 174)), p)
				} else if state.preview_ext == 'json' {
					kids << build_json_preview('insp_json', state.preview_text, ui.rect(10, 162, frame.width - 20, math.max(100.0, frame.height - 174)), p)
				} else if domain.is_text_ext(state.preview_ext) || state.preview_ext in ['v', 'vml', 'py', 'js', 'ts', 'toml', 'sql', 'c', 'h', 'go', 'rs'] {
					kids << build_syntax_preview('insp_syntax', state.preview_text, state.preview_ext, ui.rect(10, 162, frame.width - 20, math.max(100.0, frame.height - 174)), p)
				} else if state.preview_hex_bytes.len > 0 {
					kids << build_hex_preview('insp_hex', state.preview_hex_bytes, ui.rect(10, 162, frame.width - 20, math.max(100.0, frame.height - 174)), p)
				} else {
					kids << ui.view('insp_prev_box', ui.rect(10, 162, frame.width - 20, math.max(80.0, frame.height - 174)), box_bordered(p.bg_root, p.border, 4, 1), [
						ui.label('insp_prev_txt', text_trunc(state.preview_text, 1400), ui.rect(8, 8, frame.width - 36, math.max(64.0, frame.height - 190)), ui.TextStyle{
							color:       p.ink_muted
							size:        9
							font_family: mono_font
							lines:       0
							valign:      .top
						}),
					])
				}
			}
			.info {
				kids << ui.label('insp_info_hdr', 'SHORTCUTS & SAFETY', ui.rect(12, 164, frame.width - 24, 16), ui.TextStyle{
					color:       p.yellow
					size:        9
					font_family: mono_font
					bold:        true
				})
				about_h := 112.0
				sc_h := math.max(120.0, frame.height - 196.0 - about_h)
				kids << ui.label('insp_info_body', 'Ctrl+K      Command palette\nCtrl+A      Select all\nCtrl+T      New workspace tab\nCtrl+G      Toggle Grid / List\nCtrl+1..7   Switch mode tab\nCtrl+Z / Y  Undo / Redo\nCtrl+H      Toggle dotfiles\nCtrl+R      Refresh both panes\nCtrl+C / X  Copy / Cut items\nCtrl+V      Paste in folder\nCtrl+L      Go to path / folder\nCtrl+7      Compare / Sync mode\nCtrl+Shift+S Swap L / R panes\nRight-Click Context menu\nUp / Down   Move selection\nEnter       Open / browse archive\nBackspace   Parent directory\nTab         Switch pane (L/R)\nF2          Rename selected\nF5          Copy -> other (batch)\nF6          Move -> other (batch)\nF7          New folder\nF8          Queue delete\nEsc         Close menu / dialog\n\nDrag dividers to resize panes.\nDrag files from Explorer to open.', ui.rect(12, 184, frame.width - 24, sc_h), ui.TextStyle{
					color:       p.ink_muted
					size:        9
					font_family: mono_font
					lines:       0
					valign:      .top
				})
				about_y := frame.height - about_h - 10.0
				bw := (frame.width - 42.0) / 2.0
				kids << ui.view('insp_about_card', ui.rect(10, about_y, frame.width - 20, about_h), box_glow(p.bg_root, p.cyan, 6, 1, p.cyan, 0.22, p.effects), [
					ui.label('about_hdr', 'ABOUT ATLAS', ui.rect(10, 8, frame.width - 40, 14), ui.TextStyle{
						color:       p.yellow
						size:        9
						font_family: mono_font
						bold:        true
					}),
					ui.label('about_msg', 'Made with love by\nindoctrinatedrecluse\n(Abhishek Mitra)', ui.rect(10, 25, frame.width - 40, 42), ui.TextStyle{
						color:  p.ink
						size:   10
						bold:   true
						lines:  0
						valign: .top
					}),
					ui.label('about_lic', 'License: Apache-2.0', ui.rect(10, 68, frame.width - 40, 12), ui.TextStyle{
						color:       p.ink_dim
						size:        8
						font_family: mono_font
					}),
					ui.button('about_github', 'GITHUB', ui.rect(10, 83, bw, 21), box_bordered(p.bg_panel_alt, p.cyan, 4, 1), ui.TextStyle{
						color:       p.cyan
						size:        8
						font_family: mono_font
						bold:        true
						align:       .center
					}),
					ui.button('about_portfolio', 'PORTFOLIO', ui.rect(14 + bw, 83, bw, 21), box_bordered(p.bg_panel_alt, p.magenta, 4, 1), ui.TextStyle{
						color:       p.magenta
						size:        8
						font_family: mono_font
						bold:        true
						align:       .center
					}),
				])
			}
		}
	} else {
		kids << ui.label('insp_none', 'Select a file or folder to inspect.', ui.rect(14, 60, frame.width - 28, 30), ui.TextStyle{
			color: p.ink_dim
			size:  11
			align: .center
		})
	}

	return cyber_panel('inspector_panel', frame, p.border, p.yellow, 0.72, p, kids)
}

fn build_modal_overlay(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	backdrop := ui.view('modal_backdrop', ui.rect(0, 0, w, h), ui.BoxStyle{
		bg:      0x000000
		opacity: 0.62
	}, []ui.Element{})

	if state.modal == .batch_rename {
		return build_batch_rename_modal(state, w, h, p)
	}
	if state.modal == .checksum_suite {
		return build_checksum_suite_modal(state, w, h, p)
	}
	if state.modal == .workspaces {
		return build_workspaces_modal(state, w, h, p)
	}
	if state.modal == .shortcuts {
		return build_shortcuts_modal(w, h, p)
	}
	if state.modal == .confirm_empty_trash {
		return build_confirm_empty_trash_modal(w, h, p)
	}
	if state.modal == .command_palette {
		pw := math.min(540.0, w - 80.0)
		cmds := app.palette_commands(state)
		max_show := math.min(cmds.len, 9)
		ph := 84.0 + f64(math.max(1, max_show)) * 32.0
		px := (w - pw) / 2.0
		py := math.max(68.0, (h - ph) * 0.24)

		mut pkids := [
			ui.label('pal_hdr', 'COMMAND PALETTE', ui.rect(14, 12, 200, 16), ui.TextStyle{
				color:       p.cyan
				size:        10
				font_family: mono_font
				bold:        true
			}),
			ui.button('modal_close', 'ESC', ui.rect(pw - 58, 9, 44, 22), box_bordered(p.bg_panel_alt, p.border, 3, 1), ui.TextStyle{
				color:       p.ink_muted
				size:        9
				font_family: mono_font
				align:       .center
			}),
			ui.text_field_with_change_and_submit('palette_input', 'palette_submit', 'Type a command (e.g. spatial, grid, tab, tag, hash)...', state.palette_query, ui.rect(14, 34, pw - 28, 30), box_bordered(p.bg_root, p.cyan, 4, 1), ui.TextStyle{
				color:       p.ink
				size:        12
				font_family: mono_font
			}, 0),
		]
		mut ry := 74.0
		if max_show == 0 {
			pkids << ui.label('pal_empty', 'No matching commands.', ui.rect(16, ry + 6, pw - 32, 20), ui.TextStyle{
				color: p.ink_dim
				size:  11
				align: .center
			})
		} else {
			for i := 0; i < max_show; i++ {
				c := cmds[i]
				pkids << ui.button_view('pal_cmd_${c.id}', ui.rect(14, ry, pw - 28, 28), box_bordered(if i == 0 { p.bg_row_active } else { p.bg_surface }, if i == 0 { p.yellow } else { p.border_soft }, 4, 1), [
					ui.label('pal_cg_${i}', c.group, ui.rect(8, 6, 44, 16), ui.TextStyle{
						color:       p.cyan
						size:        8
						font_family: mono_font
						bold:        true
					}),
					ui.label('pal_ct_${i}', c.title, ui.rect(56, 5, pw - 160, 18), ui.TextStyle{
						color: if i == 0 { p.yellow } else { p.ink }
						size:  11
					}),
					ui.label('pal_cs_${i}', c.shortcut, ui.rect(pw - 102, 6, 68, 16), ui.TextStyle{
						color:       p.ink_dim
						size:        9
						font_family: mono_font
						align:       .right
					}),
				])
				ry += 32.0
			}
		}

		return ui.view('modal_layer', ui.rect(0, 0, w, h), box_flat_transparent(), [
			backdrop,
			ui.view('palette_card', ui.rect(px, py, pw, ph), box_glow(p.bg_panel, p.cyan, 8, 1, p.cyan, 0.35, p.effects), pkids),
		])
	}

	if state.modal == .confirm_delete {
		dw := 420.0
		dh := 156.0
		dx := (w - dw) / 2.0
		dy := (h - dh) / 2.0
		n := state.pending_delete_paths.len
		sample := if n == 1 {
			text_trunc(state.pending_delete_paths[0].all_after_last('/'), 42)
		} else {
			'${n} selected item(s)'
		}
		dialog := ui.view('dialog_card', ui.rect(dx, dy, dw, dh), box_glow(p.bg_panel, p.red, 8, 1, p.red, 0.35, p.effects), [
			ui.label('dlg_title', 'DELETE PERMANENTLY?', ui.rect(16, 14, dw - 32, 20), ui.TextStyle{
				color:       p.red
				size:        12
				font_family: mono_font
				bold:        true
			}),
			ui.label('dlg_body', 'This bypasses Recycle Bin and cannot be undone:\n${sample}', ui.rect(16, 44, dw - 32, 40), ui.TextStyle{
				color:  p.ink
				size:   10
				lines:  0
				valign: .top
			}),
			ui.button('modal_close', 'CANCEL', ui.rect(dw - 196, 102, 86, 32), box_bordered(p.bg_panel_alt, p.border, 4, 1), ui.TextStyle{
				color:       p.ink_muted
				size:        10
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('modal_confirm', 'DELETE', ui.rect(dw - 102, 102, 86, 32), box_flat(p.red, 4), ui.TextStyle{
				color:       p.ink
				size:        10
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		])
		return ui.view('modal_layer', ui.rect(0, 0, w, h), box_flat_transparent(), [
			backdrop,
			dialog,
		])
	}

	dw := 420.0
	dh := 148.0
	dx := (w - dw) / 2.0
	dy := (h - dh) / 2.0
	title := match state.modal {
		.new_folder { 'NEW FOLDER' }
		.new_file { 'NEW EMPTY FILE' }
		.rename { 'RENAME ITEM' }
		.batch_rename { 'BATCH RENAME PATTERN' }
		.pattern_select { 'PATTERN SELECT (+ / - GLOB)' }
		.save_layout { 'SAVE WORKSPACE LAYOUT' }
		.add_tag { 'ADD TAG' }
		.goto_path { 'GO TO PATH' }
		else { 'DIALOG' }
	}
	accent := match state.modal {
		.new_folder { p.green }
		.new_file { p.cyan }
		.rename { p.cyan }
		.batch_rename { p.yellow }
		.pattern_select { p.yellow }
		.save_layout { p.cyan }
		.add_tag { p.magenta }
		.goto_path { p.cyan }
		else { p.yellow }
	}
	placeholder := match state.modal {
		.new_folder { 'Enter folder name...' }
		.new_file { 'e.g. notes.txt, script.v...' }
		.rename { 'Enter new name...' }
		.batch_rename { 'e.g. shot_{n} or {name}_v2' }
		.pattern_select { 'e.g. *.png or -*.tmp' }
		.save_layout { 'e.g. Atlas Dev, Media Sort...' }
		.add_tag { 'e.g. hero, wip, archive...' }
		.goto_path { 'C:/path/to/folder or archive.zip::inner' }
		else { '' }
	}

	dialog := ui.view('dialog_card', ui.rect(dx, dy, dw, dh), box_glow(p.bg_panel, accent, 8, 1, accent, 0.3, p.effects), [
		ui.label('dlg_title', title, ui.rect(16, 14, 240, 20), ui.TextStyle{
			color:       accent
			size:        12
			font_family: mono_font
			bold:        true
		}),
		ui.text_field_with_change_and_submit('modal_input', 'modal_confirm', placeholder, state.modal_input, ui.rect(16, 44, dw - 32, 34), box_bordered(p.bg_root, accent, 4, 1), ui.TextStyle{
			color:       p.ink
			size:        12
			font_family: mono_font
		}, 0),
		ui.button('modal_close', 'CANCEL', ui.rect(dw - 196, 94, 86, 32), box_bordered(p.bg_panel_alt, p.border, 4, 1), ui.TextStyle{
			color:       p.ink_muted
			size:        10
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('modal_confirm', 'CONFIRM', ui.rect(dw - 102, 94, 86, 32), box_flat(accent, 4), ui.TextStyle{
			color:       p.on_accent
			size:        10
			font_family: mono_font
			bold:        true
			align:       .center
		}),
	])

	return ui.view('modal_layer', ui.rect(0, 0, w, h), box_flat_transparent(), [
		backdrop,
		dialog,
	])
}

fn build_statusbar(state &app.AppState, frame ui.Rect, p Palette) ui.Element {
	hidden_flag := if state.show_hidden { 'HID:ON' } else { 'HID:OFF' }
	worker_flag := if state.engine.is_busy() { 'RUN' } else { 'Q:${state.engine.pending_count()}' }
	clip_flag := if state.clip_paths.len > 0 {
		'CLIP:${if state.clip_op == 'cut' { 'CUT' } else { 'COPY' }} ${state.clip_paths.len}'
	} else {
		'CLIP:-'
	}
	clip_col := if state.clip_paths.len > 0 {
		if state.clip_op == 'cut' { p.magenta } else { p.cyan }
	} else {
		p.ink_dim
	}
	has_upd := state.update_available
	upd_w := if has_upd { 122.0 } else { 0.0 }
	msg_w := math.max(120.0, frame.width - 566 - if has_upd { upd_w + 8.0 } else { 0.0 })
	mut bar_kids := [
		sparkline_bars('st_spark_cpu', ui.rect(10, 7, 56, 15), state.telemetry.cpu_history, p.cyan, p.bg_panel_alt),
		ui.label('st_msg', state.status, ui.rect(76, 6, msg_w, 16), ui.TextStyle{
			color:       p.ink_muted
			size:        9
			font_family: mono_font
		}),
	]
	if has_upd {
		bar_kids << ui.button('st_update_btn', '▲ UPDATE v${state.update_info.latest_ver}', ui.rect(frame.width - 478 - upd_w, 4, upd_w, 22), box_glow(p.yellow_dim, p.yellow, 4, 1, p.yellow, 0.30, p.effects), ui.TextStyle{
			color:       p.yellow
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
	}
	bar_kids << ui.label('st_cpu', 'CPU ${state.telemetry.cpu_pct}%', ui.rect(frame.width - 470, 6, 56, 16), ui.TextStyle{
		color:       p.cyan
		size:        9
		font_family: mono_font
		bold:        true
		align:       .right
	})
	bar_kids << sparkline_bars('st_spark_ram', ui.rect(frame.width - 408, 7, 46, 15), state.telemetry.ram_history, p.green, p.bg_panel_alt)
	bar_kids << ui.label('st_ram', 'RAM ${state.telemetry.ram_pct}%', ui.rect(frame.width - 356, 6, 54, 16), ui.TextStyle{
		color:       p.green
		size:        9
		font_family: mono_font
		bold:        true
		align:       .right
	})
	bar_kids << ui.label('st_clip', clip_flag, ui.rect(frame.width - 298, 6, 90, 16), ui.TextStyle{
		color:       clip_col
		size:        8
		font_family: mono_font
		bold:        state.clip_paths.len > 0
		align:       .right
	})
	bar_kids << ui.label('st_right', '${hidden_flag} · P:${if state.active_pane == .left { 'L' } else { 'R' }} · ${worker_flag}', ui.rect(frame.width - 200, 6, 188, 16), ui.TextStyle{
		color:       p.yellow
		size:        9
		font_family: mono_font
		bold:        true
		align:       .right
	})
	return ui.view('statusbar', frame, ui.BoxStyle{
		bg:           p.bg_surface
		border_color: p.border
		border_top:   1
	}, bar_kids)
}

// handle_event dispatches every UI interaction cleanly back to AppState.
pub fn handle_event(mut state app.AppState, id string) {
	match id {
		'mode_browser' { state.set_mode(.browser) }
		'mode_spatial' { state.set_mode(.spatial) }
		'mode_graph' { state.set_mode(.graph) }
		'mode_compare' { state.set_mode(.compare) }
		'mode_search' { state.set_mode(.search) }
		'mode_operations' { state.set_mode(.operations) }
		'mode_plugins' { state.set_mode(.plugins) }
		'open_palette' { state.open_palette() }
		'modal_close', 'modal_close_btn' { state.close_modal() }
		'st_update_btn' { state.open_updater_modal() }
		'update_recheck' { state.check_updates() }
		'update_install_now' { state.start_update_install() }
		'update_open_release' {
			tag := if state.update_info.manifest.tag.len > 0 { state.update_info.manifest.tag } else { 'v${app.app_version}' }
			state.open_url('https://github.com/indoctrinatedrecluse/Atlas/releases/tag/${tag}')
		}
		'modal_input' { state.modal_input = ui.text('modal_input') }
		'modal_confirm' { state.confirm_modal(ui.text('modal_input')) }
		'palette_input' { state.palette_query = ui.text('palette_input') }
		'palette_submit' {
			cmds := app.palette_commands(state)
			if cmds.len > 0 {
				run_palette_command(mut state, cmds[0].id)
			}
		}
		'tab_new' { state.new_tab() }
		'toggle_provider' { state.switch_provider_mode(!state.using_demo) }
		'toggle_dock' { state.show_bottom_dock = !state.show_bottom_dock; state.persist_config() }
		'toggle_effects' { state.reduced_effects = !state.reduced_effects; state.persist_config() }
		'toggle_contrast' { state.high_contrast = !state.high_contrast; state.persist_config() }
		'toggle_density' { state.density = if state.density == .compact { .comfortable } else { .compact }; state.persist_config() }
		'insp_tab_inspector' { state.inspector_tab = .inspector }
		'insp_tab_preview' { state.inspector_tab = .preview; state.refresh_preview() }
		'insp_tab_info' { state.inspector_tab = .info }
		'about_github' { state.open_url('https://github.com/indoctrinatedrecluse/') }
		'about_portfolio' { state.open_url('https://portfolio-flutter-78bcf.web.app/') }
		'insp_hash_btn' {
			state.compute_selected_hash()
			state.verify_hash_against_clipboard(ui.clipboard_text() or { '' })
			state.inspector_tab = .inspector
		}
		'toast_chip' { state.toast_msg = ''; state.toast_undo = false }
		'toast_undo_btn' { state.toast_msg = ''; state.toast_undo = false; state.undo_last_op() }
		'dlg_cancel', 'dlg_cancel2' { state.close_modal() }
		'et_confirm' { state.confirm_empty_recycle_bin() }
		'ws_save_new' { state.open_save_layout_modal() }
		'cs_copy_md5' { ui.set_clipboard_text(state.checksum_suite.md5); state.push_toast('COPIED MD5', 'cyan') }
		'cs_copy_sha1' { ui.set_clipboard_text(state.checksum_suite.sha1); state.push_toast('COPIED SHA-1', 'cyan') }
		'cs_copy_sha256' { ui.set_clipboard_text(state.checksum_suite.sha256); state.push_toast('COPIED SHA-256', 'green') }
		'cs_copy_sha512' { ui.set_clipboard_text(state.checksum_suite.sha512); state.push_toast('COPIED SHA-512', 'green') }
		'cs_export' { state.export_sha256_sidecar() }
		'br_tog_regex' { state.batch_rule.use_regex = !state.batch_rule.use_regex; state.refresh_batch_preview() }
		'br_tog_ext' { state.batch_rule.ext_only = !state.batch_rule.ext_only; state.refresh_batch_preview() }
		'br_case_keep' { state.batch_rule.case_mode = 'keep'; state.refresh_batch_preview() }
		'br_case_lower' { state.batch_rule.case_mode = 'lower'; state.refresh_batch_preview() }
		'br_case_upper' { state.batch_rule.case_mode = 'upper'; state.refresh_batch_preview() }
		'br_case_title' { state.batch_rule.case_mode = 'title'; state.refresh_batch_preview() }
		'br_pattern' { state.batch_rule.pattern = ui.text('br_pattern'); state.refresh_batch_preview() }
		'br_find' { state.batch_rule.find = ui.text('br_find'); state.refresh_batch_preview() }
		'br_replace' { state.batch_rule.replace = ui.text('br_replace'); state.refresh_batch_preview() }
		'br_refresh' {
			state.batch_rule.pattern = ui.text('br_pattern')
			state.batch_rule.find = ui.text('br_find')
			state.batch_rule.replace = ui.text('br_replace')
			state.refresh_batch_preview()
			state.status = 'Preview updated — click APPLY RENAME to apply.'
		}
		'br_apply' { state.apply_batch_rename_live() }
		'cf_skip' { state.resolve_conflict_choice('skip') }
		'cf_keep_both' { state.resolve_conflict_choice('keep_both') }
		'cf_overwrite' { state.resolve_conflict_choice('overwrite') }
		'cf_apply_all' { state.conflict_apply_all = !state.conflict_apply_all }
		'left_fwd' { state.go_forward(.left) }
		'right_fwd' { state.go_forward(.right) }
		'left_pathbar_edit' { state.active_pane = .left; state.open_goto_path_modal() }
		'right_pathbar_edit' { state.active_pane = .right; state.open_goto_path_modal() }
		'insp_qa_tag', 'insp_tag_plus' { state.open_add_tag_modal() }
		'insp_qa_ren', 'act_rename' { state.open_rename_modal() }
		'insp_qa_open' { state.open_selected_default() }
		'insp_qa_code' { state.open_selected_vscode() }
		'insp_qa_expl' { state.reveal_selected_explorer(false) }
		'insp_qa_zip' { state.compress_selected_to_zip() }
		'insp_qa_dup' { state.duplicate_selected_here() }
		'insp_qa_ext' { state.extract_selected_archive(false) }
		'insp_qa_ext_other' { state.extract_selected_archive(true) }
		'insp_qa_cpy', 'act_copy', 'left_copy', 'right_copy' {
			if id == 'left_copy' { state.active_pane = .left }
			if id == 'right_copy' { state.active_pane = .right }
			state.batch_enqueue_copy()
		}
		'insp_qa_del', 'act_delete' { state.batch_enqueue_delete() }
		'act_mkdir', 'left_mkdir', 'right_mkdir' {
			if id == 'left_mkdir' { state.active_pane = .left }
			if id == 'right_mkdir' { state.active_pane = .right }
			state.open_new_folder_modal()
		}
		'act_move', 'left_move', 'right_move' {
			if id == 'left_move' { state.active_pane = .left }
			if id == 'right_move' { state.active_pane = .right }
			state.batch_enqueue_move()
		}
		'left_batch_zip', 'right_batch_zip' {
			state.active_pane = if id == 'left_batch_zip' { .left } else { .right }
			state.compress_selected_to_zip()
		}
		'left_batch_ren', 'right_batch_ren' {
			state.active_pane = if id == 'left_batch_ren' { .left } else { .right }
			state.open_batch_rename_modal()
		}
		'left_sel_clr', 'right_sel_clr' { state.clear_selection() }
		// Context menu actions (area-aware; capture ctx fields before closing)
		'ctx_dismiss' { state.close_context_menu() }
		'ctx_open' {
			state.close_context_menu()
			state.activate_selected(state.active_pane)
		}
		'ctx_open_default' {
			p := state.ctx_entry_path()
			state.close_context_menu()
			state.open_path_default(p)
		}
		'ctx_open_with' {
			p := state.ctx_entry_path()
			state.close_context_menu()
			state.open_path_with(p)
		}
		'ctx_open_vscode' {
			p := state.ctx_entry_path()
			state.close_context_menu()
			state.open_path_vscode(p)
		}
		'ctx_reveal' {
			p := state.ctx_entry_path()
			state.close_context_menu()
			state.reveal_path_explorer(p)
		}
		'ctx_reveal_dir' {
			mut p := state.ctx_target
			if p.len == 0 {
				p = state.active_pane_ref().path
			}
			state.close_context_menu()
			state.reveal_path_explorer(p)
		}
		'ctx_term' {
			mut dir := state.ctx_target
			match state.ctx_kind {
				.item, .dock_tile, .spatial_tile, .graph_node, .inspector {
					ep := state.ctx_entry_path()
					if e := state.ctx_selected_entry() {
						dir = if e.kind == .dir { ep } else { domain.parent_path(ep) }
					} else if ep.len > 0 {
						dir = domain.parent_path(ep)
					}
				}
				else {}
			}
			if dir.len == 0 {
				dir = state.active_pane_ref().path
			}
			state.close_context_menu()
			state.open_terminal_in(dir)
		}
		'ctx_term_sel' {
			p := state.ctx_entry_path()
			state.close_context_menu()
			state.open_terminal_in(p)
		}
		'ctx_cut' {
			state.close_context_menu()
			state.clip_cut_selected()
		}
		'ctx_copy' {
			state.close_context_menu()
			state.clip_copy_selected()
		}
		'ctx_paste' {
			mut dir := state.ctx_target
			match state.ctx_kind {
				.item, .dock_tile, .spatial_tile, .graph_node, .inspector {
					if e := state.ctx_selected_entry() {
						dir = if e.kind == .dir { e.path } else { domain.parent_path(e.path) }
					} else {
						dir = state.active_pane_ref().path
					}
				}
				else {}
			}
			if dir.len == 0 {
				dir = state.active_pane_ref().path
			}
			state.close_context_menu()
			state.clip_paste_into(dir)
		}
		'ctx_copy_other' { state.close_context_menu(); state.batch_enqueue_copy() }
		'ctx_move_other' { state.close_context_menu(); state.batch_enqueue_move() }
		'ctx_duplicate' { state.close_context_menu(); state.duplicate_selected_here() }
		'ctx_zip' { state.close_context_menu(); state.compress_selected_to_zip() }
		'ctx_extract_here' { state.close_context_menu(); state.extract_selected_archive(false) }
		'ctx_extract_other' { state.close_context_menu(); state.extract_selected_archive(true) }
		'ctx_rename' { state.close_context_menu(); state.open_rename_modal() }
		'ctx_batch_rename' { state.close_context_menu(); state.open_batch_rename_modal() }
		'ctx_copy_path' {
			p := state.ctx_entry_path()
			state.close_context_menu()
			if p.len > 0 {
				ui.set_clipboard_text(p)
				state.push_toast('Copied path to clipboard', 'cyan')
				state.status = 'Copied path to clipboard: ${p}'
			}
		}
		'ctx_copy_name' {
			mut nm := state.ctx_label
			if nm.len == 0 {
				nm = state.ctx_entry_path().all_after_last('/')
			}
			state.close_context_menu()
			if nm.len > 0 {
				ui.set_clipboard_text(nm)
				state.push_toast('Copied "${nm}"', 'cyan')
				state.status = 'Copied name to clipboard: ${nm}'
			}
		}
		'ctx_add_tag' { state.close_context_menu(); state.open_add_tag_modal() }
		'ctx_hash' {
			state.close_context_menu()
			state.compute_selected_hash()
			state.verify_hash_against_clipboard(ui.clipboard_text() or { '' })
			state.inspector_tab = .inspector
		}
		'ctx_inspect' { state.close_context_menu(); state.inspector_tab = .inspector }
		'ctx_pin' {
			mut p := state.ctx_target
			match state.ctx_kind {
				.item, .dock_tile, .spatial_tile, .graph_node, .inspector {
					if e := state.ctx_selected_entry() {
						p = if e.kind == .dir { e.path } else { domain.parent_path(e.path) }
					}
				}
				else {}
			}
			if p.len == 0 {
				p = state.active_pane_ref().path
			}
			state.close_context_menu()
			state.pin_path(p)
		}
		'ctx_delete' { state.close_context_menu(); state.batch_enqueue_delete() }
		'ctx_checksum_suite' { state.close_context_menu(); state.open_checksum_suite() }
		'ctx_calc_size' { state.close_context_menu(); state.calc_selected_dir_size() }
		'ctx_create_junction' { state.close_context_menu(); state.create_link_from_other(true) }
		'ctx_create_symlink' { state.close_context_menu(); state.create_link_from_other(false) }
		'ctx_properties' { state.close_context_menu(); state.open_selected_properties() }
		'ctx_run_elevated' { state.close_context_menu(); state.open_selected_elevated(false) }
		'ctx_sort_ext' { state.close_context_menu(); state.toggle_sort(state.active_pane, .ext) }
		'ctx_sort_count' { state.close_context_menu(); state.toggle_sort(state.active_pane, .count) }
		'ctx_folders_first' { state.close_context_menu(); state.toggle_folders_first() }
		'ctx_flat_view' { state.close_context_menu(); state.toggle_flat_view() }
		'ctx_invert_sel' { state.close_context_menu(); state.invert_selection() }
		'ctx_pattern_sel' { state.close_context_menu(); state.open_pattern_select_modal(false) }
		'ctx_mirror_pane' { state.close_context_menu(); state.mirror_pane_to_other() }
		'ctx_empty_trash' { state.close_context_menu(); state.open_empty_trash_confirm() }
		'ctx_mkdir' { state.close_context_menu(); state.open_new_folder_modal() }
		'ctx_newfile' { state.close_context_menu(); state.open_new_file_modal() }
		'ctx_select_all' { state.close_context_menu(); state.select_all_active() }
		'ctx_deselect' { state.close_context_menu(); state.clear_selection() }
		'ctx_sort_name' { state.close_context_menu(); state.toggle_sort(state.active_pane, .name) }
		'ctx_sort_size' { state.close_context_menu(); state.toggle_sort(state.active_pane, .size) }
		'ctx_sort_mod' { state.close_context_menu(); state.toggle_sort(state.active_pane, .modified) }
		'ctx_sort_kind' { state.close_context_menu(); state.toggle_sort(state.active_pane, .kind) }
		'ctx_view_toggle' { state.close_context_menu(); state.toggle_view_mode(state.active_pane) }
		'ctx_toggle_hidden' {
			state.close_context_menu()
			state.show_hidden = !state.show_hidden
			state.apply_filter(.left)
			state.apply_filter(.right)
			state.persist_config()
			state.status = if state.show_hidden { 'Showing hidden dotfiles.' } else { 'Hiding dotfiles.' }
		}
		'ctx_refresh' { state.close_context_menu(); state.reload_both() }
		// Sidebar bookmark / drive / quick-access / tag menus
		'ctx_bm_open', 'ctx_bm_open_left', 'ctx_bm_open_right' {
			idx := state.ctx_index
			state.close_context_menu()
			if idx >= 0 && idx < state.bookmarks.len {
				side := match id {
					'ctx_bm_open_left' { domain.PaneSide.left }
					'ctx_bm_open_right' { domain.PaneSide.right }
					else { state.active_pane }
				}
				state.navigate(side, state.bookmarks[idx].path, true)
			}
		}
		'ctx_bm_term' {
			idx := state.ctx_index
			state.close_context_menu()
			if idx >= 0 && idx < state.bookmarks.len {
				state.open_terminal_in(state.bookmarks[idx].path)
			}
		}
		'ctx_bm_reveal' {
			idx := state.ctx_index
			state.close_context_menu()
			if idx >= 0 && idx < state.bookmarks.len {
				state.reveal_path_explorer(state.bookmarks[idx].path)
			}
		}
		'ctx_bm_unpin' {
			idx := state.ctx_index
			state.close_context_menu()
			state.unpin_bookmark(idx)
		}
		'ctx_vol_open', 'ctx_vol_open_left', 'ctx_vol_open_right' {
			idx := state.ctx_index
			state.close_context_menu()
			if idx >= 0 && idx < state.volumes.len {
				side := match id {
					'ctx_vol_open_left' { domain.PaneSide.left }
					'ctx_vol_open_right' { domain.PaneSide.right }
					else { state.active_pane }
				}
				state.navigate(side, state.volumes[idx].mount_path, true)
			}
		}
		'ctx_vol_term' {
			idx := state.ctx_index
			state.close_context_menu()
			if idx >= 0 && idx < state.volumes.len {
				state.open_terminal_in(state.volumes[idx].mount_path)
			}
		}
		'ctx_qa_open', 'ctx_qa_open_left', 'ctx_qa_open_right' {
			idx := state.ctx_index
			state.close_context_menu()
			if idx >= 0 && idx < state.quick_dirs.len {
				side := match id {
					'ctx_qa_open_left' { domain.PaneSide.left }
					'ctx_qa_open_right' { domain.PaneSide.right }
					else { state.active_pane }
				}
				state.navigate(side, state.quick_dirs[idx].path, true)
			}
		}
		'ctx_qa_term' {
			idx := state.ctx_index
			state.close_context_menu()
			if idx >= 0 && idx < state.quick_dirs.len {
				state.open_terminal_in(state.quick_dirs[idx].path)
			}
		}
		'ctx_qa_reveal' {
			idx := state.ctx_index
			state.close_context_menu()
			if idx >= 0 && idx < state.quick_dirs.len {
				state.reveal_path_explorer(state.quick_dirs[idx].path)
			}
		}
		'ctx_qa_pin' {
			idx := state.ctx_index
			state.close_context_menu()
			if idx >= 0 && idx < state.quick_dirs.len {
				state.pin_path(state.quick_dirs[idx].path)
			}
		}
		'ctx_tag_filter' {
			cat := state.ctx_id
			state.close_context_menu()
			if cat.len > 0 {
				state.set_tag_filter(cat)
			}
		}
		'ctx_tag_clear' {
			active := state.active_tag
			state.close_context_menu()
			if active.len > 0 {
				state.set_tag_filter(active)
			}
		}
		// Workspace tabs
		'ctx_tab_activate' {
			idx := state.ctx_index
			state.close_context_menu()
			state.switch_tab(idx)
		}
		'ctx_tab_duplicate' {
			idx := state.ctx_index
			state.close_context_menu()
			state.duplicate_tab(if idx >= 0 { idx } else { state.active_tab_idx })
		}
		'ctx_tab_close' {
			idx := if state.ctx_index >= 0 { state.ctx_index } else { state.active_tab_idx }
			state.close_context_menu()
			state.close_tab(idx)
		}
		'ctx_tab_close_others' {
			idx := state.ctx_index
			state.close_context_menu()
			state.close_other_tabs(idx)
		}
		'ctx_tab_send_left' {
			idx := state.ctx_index
			state.close_context_menu()
			if idx >= 0 && idx < state.tabs.len {
				target := if idx == state.active_tab_idx { state.left.path } else { state.tabs[idx].left_path }
				other := if state.active_pane == .left { domain.PaneSide.right } else { domain.PaneSide.left }
				state.navigate(other, target, true)
				state.status = 'Sent "${target}" to ${if other == .left { 'left' } else { 'right' }} pane.'
			}
		}
		'ctx_new_tab' { state.close_context_menu(); state.new_tab() }
		// Topbar / dock / inspector utilities
		'ctx_palette' { state.close_context_menu(); state.open_palette() }
		'ctx_toggle_provider' { state.close_context_menu(); state.switch_provider_mode(!state.using_demo) }
		'ctx_toggle_dock' { state.close_context_menu(); state.show_bottom_dock = !state.show_bottom_dock; state.persist_config() }
		'ctx_dock_hide' { state.close_context_menu(); state.show_bottom_dock = false; state.persist_config(); state.status = 'Bottom dock hidden.' }
		'ctx_toggle_effects' { state.close_context_menu(); state.reduced_effects = !state.reduced_effects; state.persist_config() }
		'ctx_toggle_contrast' { state.close_context_menu(); state.high_contrast = !state.high_contrast; state.persist_config() }
		'ctx_toggle_density' {
			state.close_context_menu()
			state.density = if state.density == .compact { .comfortable } else { .compact }
			state.persist_config()
			state.status = if state.density == .compact { 'Compact rows enabled.' } else { 'Comfortable rows enabled.' }
		}
		'ctx_undo', 'ops_undo', 'tl_undo_0' { state.close_context_menu(); state.undo_last_op() }
		'ctx_redo', 'ops_redo', 'tl_redo_0' { state.close_context_menu(); state.redo_last_op() }
		'ctx_about' {
			state.close_context_menu()
			state.inspector_tab = .info
			state.status = 'Made with love by indoctrinatedrecluse (Abhishek Mitra)'
		}
		'ctx_github' {
			state.close_context_menu()
			state.open_url('https://github.com/indoctrinatedrecluse/')
		}
		'ctx_portfolio' {
			state.close_context_menu()
			state.open_url('https://portfolio-flutter-78bcf.web.app/')
		}
		'ctx_check_update' { state.close_context_menu(); state.check_updates() }
		'ctx_insp_inspector' { state.close_context_menu(); state.inspector_tab = .inspector }
		'ctx_insp_preview' { state.close_context_menu(); state.inspector_tab = .preview; state.refresh_preview() }
		'ctx_insp_info' { state.close_context_menu(); state.inspector_tab = .info }
		// Mode menus
		'ctx_mode_browser' { state.close_context_menu(); state.set_mode(.browser) }
		'ctx_mode_spatial' { state.close_context_menu(); state.set_mode(.spatial) }
		'ctx_mode_graph' { state.close_context_menu(); state.set_mode(.graph) }
		'ctx_sp_drill' { state.close_context_menu(); state.activate_selected(state.active_pane) }
		'ctx_sp_up' { state.close_context_menu(); state.go_up(state.active_pane) }
		'ctx_sp_rescan' { state.close_context_menu(); state.rescan_active_dir() }
		'ctx_sp_prev' {
			state.close_context_menu()
			if state.spatial_page > 0 {
				state.spatial_page--
			}
		}
		'ctx_sp_next' { state.close_context_menu(); clamp_next_spatial_page(mut state) }
		'ctx_gr_refresh' { state.close_context_menu(); state.refresh_graph_edges() }
		'ctx_gr_open' { state.close_context_menu(); state.activate_selected(state.active_pane) }
		// Git Matrix menus
		'ctx_git_copy_hash' {
			h := state.ctx_target
			state.close_context_menu()
			if h.len > 0 {
				ui.set_clipboard_text(h)
				state.status = 'Copied commit hash: ${h}'
			}
		}
		'ctx_git_copy_subject' {
			subj := state.ctx_label
			state.close_context_menu()
			if subj.len > 0 {
				ui.set_clipboard_text(subj)
				state.status = 'Copied commit subject: ${subj}'
			}
		}
		'ctx_git_copy_summary' {
			summ := '${state.ctx_id} ${state.ctx_label}'
			state.close_context_menu()
			ui.set_clipboard_text(summ)
			state.status = 'Copied commit summary.'
		}
		'ctx_git_copy_branch' {
			br := state.git_snapshot.branch
			state.close_context_menu()
			if br.len > 0 {
				ui.set_clipboard_text(br)
				state.status = 'Copied branch name: ${br}'
			}
		}
		'ctx_git_copy_remote' {
			ru := state.git_snapshot.remote_url
			state.close_context_menu()
			if ru.len > 0 {
				ui.set_clipboard_text(ru)
				state.status = 'Copied remote URL: ${ru}'
			}
		}
		'ctx_git_clear' {
			state.close_context_menu()
			state.git_selected_commit = ''
			state.git_commit_files = []
			state.status = 'Commit selection cleared.'
		}
		'ctx_git_refresh' {
			state.close_context_menu()
			state.git_cache_key = ''
			state.refresh_git_view(true)
			state.status = 'Git Matrix refreshed.'
		}
		'ctx_git_relations' { state.close_context_menu(); state.switch_graph_view('graph') }
		'ctx_git_browser' { state.close_context_menu(); state.set_mode(.browser) }
		'ctx_git_term' { state.close_context_menu(); state.open_terminal_in(state.git_snapshot.repo_root) }
		'ctx_git_reveal_dir' { state.close_context_menu(); state.reveal_path_explorer(state.git_snapshot.repo_root) }
		'ctx_git_status_open' {
			idx := state.ctx_index
			p := state.ctx_target
			state.close_context_menu()
			state.git_selected_status = idx
			if p.len > 0 {
				state.open_external_path(p)
			}
		}
		'ctx_git_status_default' {
			p := state.ctx_target
			state.close_context_menu()
			state.open_path_default(p)
		}
		'ctx_git_status_vscode' {
			p := state.ctx_target
			state.close_context_menu()
			state.open_path_vscode(p)
		}
		'ctx_git_status_reveal' {
			p := state.ctx_target
			state.close_context_menu()
			state.reveal_path_explorer(p)
		}
		'ctx_git_status_copy_rel' {
			rel := state.ctx_label
			state.close_context_menu()
			if rel.len > 0 {
				ui.set_clipboard_text(rel)
				state.status = 'Copied relative path: ${rel}'
			}
		}
		// Compare / Sync matrix menus
		'ctx_cmp_open' {
			idx := state.ctx_index
			state.close_context_menu()
			state.compare_open(idx)
		}
		'ctx_cmp_push_l' {
			idx := state.ctx_index
			state.close_context_menu()
			state.compare_push(idx, true)
		}
		'ctx_cmp_push_r' {
			idx := state.ctx_index
			state.close_context_menu()
			state.compare_push(idx, false)
		}
		'ctx_cmp_push_all_l' { state.close_context_menu(); state.compare_sync_missing(true) }
		'ctx_cmp_push_all_r' { state.close_context_menu(); state.compare_sync_missing(false) }
		'ctx_cmp_swap' { state.close_context_menu(); state.swap_panes() }
		'ctx_cmp_rescan' { state.close_context_menu(); state.refresh_compare(); state.status = 'Comparison refreshed.' }
		'ctx_cmp_copy_l' {
			idx := state.ctx_index
			mut target := state.ctx_target
			state.close_context_menu()
			if idx >= 0 && idx < state.compare_rows.len && state.compare_rows[idx].left_path.len > 0 {
				target = state.compare_rows[idx].left_path
			}
			if target.len > 0 {
				ui.set_clipboard_text(target)
				state.status = 'Copied path: ${target}'
			}
		}
		'ctx_cmp_copy_r' {
			idx := state.ctx_index
			mut target := state.ctx_target
			state.close_context_menu()
			if idx >= 0 && idx < state.compare_rows.len && state.compare_rows[idx].right_path.len > 0 {
				target = state.compare_rows[idx].right_path
			}
			if target.len > 0 {
				ui.set_clipboard_text(target)
				state.status = 'Copied path: ${target}'
			}
		}
		'ctx_cmp_reveal_l' {
			idx := state.ctx_index
			mut target := ''
			if idx >= 0 && idx < state.compare_rows.len {
				target = state.compare_rows[idx].left_path
			}
			state.close_context_menu()
			state.reveal_path_explorer(target)
		}
		'ctx_cmp_reveal_r' {
			idx := state.ctx_index
			mut target := ''
			if idx >= 0 && idx < state.compare_rows.len {
				target = state.compare_rows[idx].right_path
			}
			state.close_context_menu()
			state.reveal_path_explorer(target)
		}
		// Search menus
		'ctx_sr_open' {
			idx := state.ctx_index
			state.close_context_menu()
			state.open_search_hit(idx)
		}
		'ctx_sr_default' {
			p := state.ctx_target
			state.close_context_menu()
			state.open_path_default(p)
		}
		'ctx_sr_with' {
			p := state.ctx_target
			state.close_context_menu()
			state.open_path_with(p)
		}
		'ctx_sr_vscode' {
			p := state.ctx_target
			state.close_context_menu()
			state.open_path_vscode(p)
		}
		'ctx_sr_reveal' {
			p := state.ctx_target
			state.close_context_menu()
			state.reveal_path_explorer(p)
		}
		'ctx_sr_pin' {
			mut dir := domain.parent_path(state.ctx_target)
			idx := state.ctx_index
			if idx >= 0 && idx < state.search_results.len && state.search_results[idx].kind == .dir {
				dir = state.search_results[idx].path
			}
			state.close_context_menu()
			state.pin_path(dir)
		}
		'ctx_sr_index' { state.close_context_menu(); state.rebuild_index() }
		'ctx_sr_dups' { state.close_context_menu(); state.scan_duplicates() }
		'ctx_sr_clear' { state.close_context_menu(); state.clear_search() }
		'ctx_sq_run' {
			q := state.ctx_target
			state.close_context_menu()
			state.run_search_with_facets(q)
		}
		'ctx_sq_remove' {
			idx := state.ctx_index
			state.close_context_menu()
			state.remove_saved_search(idx)
		}
		// Operation queue menus
		'ctx_job_cancel' {
			job_id := state.ctx_index
			state.close_context_menu()
			if state.engine.cancel(job_id) {
				state.status = 'Cancelled operation #${job_id}.'
			} else {
				state.status = 'Operation #${job_id} is not pending.'
			}
		}
		'ctx_job_browse' {
			src := state.ctx_target
			state.close_context_menu()
			if src.len > 0 {
				state.set_mode(.browser)
				state.navigate(state.active_pane, domain.parent_path(src), true)
				state.select_by_path(src)
			} else {
				state.status = 'Job has no source path.'
			}
		}
		'ctx_job_reveal' {
			p := state.ctx_target
			state.close_context_menu()
			state.reveal_path_explorer(p)
		}
		'ctx_job_copy_src' {
			p := state.ctx_target
			state.close_context_menu()
			if p.len > 0 {
				ui.set_clipboard_text(p)
				state.status = 'Copied source path: ${p}'
			}
		}
		'ctx_job_reveal_dst' {
			p := state.ctx_id
			state.close_context_menu()
			state.reveal_path_explorer(p)
		}
		'ctx_job_copy_dst' {
			p := state.ctx_id
			state.close_context_menu()
			if p.len > 0 {
				ui.set_clipboard_text(p)
				state.status = 'Copied destination path: ${p}'
			}
		}
		'ctx_ops_run' { state.close_context_menu(); state.run_queue() }
		'ctx_ops_undo' { state.close_context_menu(); state.undo_last_op() }
		'ctx_ops_redo' { state.close_context_menu(); state.redo_last_op() }
		'ctx_ops_trash' { state.close_context_menu(); state.toggle_recycle_bin(); state.persist_config() }
		'ctx_ops_bench' { state.close_context_menu(); state.run_bench_10k() }
		'ctx_ops_copy_audit' {
			txt := state.engine.audit.join('\n')
			n := state.engine.audit.len
			state.close_context_menu()
			if txt.len > 0 {
				ui.set_clipboard_text(txt)
				state.status = 'Copied ${n} audit line(s) to clipboard.'
			} else {
				state.status = 'Audit log is empty.'
			}
		}
		// Plugin menus
		'ctx_pl_toggle' {
			pid := state.ctx_id
			state.close_context_menu()
			state.toggle_plugin(pid)
		}
		'ctx_pl_run' {
			pid := state.ctx_id
			state.close_context_menu()
			state.run_plugin(pid)
		}
		'ctx_pl_copy_id' {
			pid := state.ctx_id
			state.close_context_menu()
			if pid.len > 0 {
				ui.set_clipboard_text(pid)
				state.status = 'Copied plugin/capability id: ${pid}'
			}
		}
		'ctx_pl_copy_desc' {
			pid := state.ctx_id
			mut desc := ''
			for pl in state.plugins {
				if pl.id == pid {
					desc = if !pl.builtin && !pl.available {
						'${pl.description}  ·  Entrypoint missing: ${pl.entrypoint}'
					} else {
						pl.description
					}
					break
				}
			}
			state.close_context_menu()
			if desc.len > 0 {
				ui.set_clipboard_text(desc)
				state.status = 'Copied description to clipboard.'
			}
		}
		'ctx_pl_copy_entry' {
			pid := state.ctx_id
			mut entry := ''
			for pl in state.plugins {
				if pl.id == pid {
					entry = if pl.entrypoint_path.len > 0 { pl.entrypoint_path } else { pl.entrypoint }
					break
				}
			}
			state.close_context_menu()
			if entry.len > 0 {
				ui.set_clipboard_text(entry)
				state.status = 'Copied entrypoint: ${entry}'
			}
		}
		'ctx_pl_open_dir' { state.close_context_menu(); state.reveal_plugin_dir() }
		'ctx_pl_reload' { state.close_context_menu(); state.reload_plugins() }
		'ops_run_all' { state.run_queue() }
		'ops_journal_resume' { state.resume_interrupted_transfers() }
		'ops_journal_discard' { state.discard_interrupted_transfers() }
		'ops_toggle_trash' { state.toggle_recycle_bin(); state.persist_config() }
		'ops_bench_10k' { state.run_bench_10k() }
		'search_index_now' { state.rebuild_index() }
		'search_everything' { state.run_everything_search(ui.text('global_search_input')) }
		'search_save' { state.save_current_search() }
		'search_find_dups' { state.scan_duplicates() }
		'act_term' { state.launch_terminal() }
		'sp_up' { state.go_up(state.active_pane) }
		'sp_rescan' { state.rescan_active_dir() }
		'sp_open' { state.activate_selected(state.active_pane) }
		'sp_filter_clear' { state.spatial_filter = ''; state.spatial_page = 0 }
		'sp_filter_escalate' {
			state.escalate_spatial_search()
			ui.focus('global_search_input')
		}
		'search_scope_clear' { state.clear_search_scope() }
		'sp_prev' {
			if state.spatial_page > 0 {
				state.spatial_page--
			}
		}
		'sp_next' {
			clamp_next_spatial_page(mut state)
		}
		'cmp_rescan' { state.refresh_compare(); state.status = 'Comparison refreshed.' }
		'cmp_swap' { state.swap_panes() }
		'cmp_push_l' { state.compare_sync_missing(true) }
		'cmp_push_r' { state.compare_sync_missing(false) }
		'cmp_prev' {
			if state.compare_page > 0 {
				state.compare_page--
			}
		}
		'cmp_next' { clamp_next_compare_page(mut state) }
		'cmp_f_all' { state.set_compare_filter('') }
		'cmp_f_sync' { state.set_compare_filter('sync') }
		'cmp_f_diff' { state.set_compare_filter('diff') }
		'cmp_f_left' { state.set_compare_filter('left') }
		'cmp_f_right' { state.set_compare_filter('right') }
		'graph_view_rel' { state.switch_graph_view('graph') }
		'graph_view_git' { state.switch_graph_view('git') }
		'git_refresh' {
			state.git_cache_key = ''
			state.refresh_git_view(true)
			if state.mode == .graph {
				state.refresh_graph_edges()
			}
			state.status = if state.using_demo { 'Git Matrix is available for local disk folders.' } else { 'Refreshing Git Matrix...' }
		}
		'git_c_prev' {
			if state.git_commit_page > 0 {
				state.git_commit_page--
				request_git_stats_current(mut state)
			}
		}
		'git_c_next' {
			clamp_next_git_commit_page(mut state)
			request_git_stats_current(mut state)
		}
		'git_st_prev' {
			if state.git_status_page > 0 {
				state.git_status_page--
			}
		}
		'git_st_next' { clamp_next_git_status_page(mut state) }
		'git_clear_sel' {
			if state.git_selected_commit.len > 0 {
				state.git_selected_commit = ''
				state.git_commit_files = []
				state.status = 'Commit selection cleared.'
			} else {
				state.git_cache_key = ''
				state.refresh_git_view(true)
				state.status = 'Git Matrix refreshed.'
			}
		}
		'sr_prev' {
			if state.search_page > 0 {
				state.search_page--
			}
		}
		'sr_next' {
			clamp_next_search_page(mut state)
		}
		'left_back' { state.go_back(.left) }
		'right_back' { state.go_back(.right) }
		'left_up' { state.go_up(.left) }
		'right_up' { state.go_up(.right) }
		'left_focus' { state.focus_pane(.left) }
		'right_focus' { state.focus_pane(.right) }
		'left_pin' { state.pin_current_dir(.left) }
		'right_pin' { state.pin_current_dir(.right) }
		'left_view_mode' { state.toggle_view_mode(.left) }
		'right_view_mode' { state.toggle_view_mode(.right) }
		'left_refresh' { state.navigate(.left, state.left.path, false) }
		'right_refresh' { state.navigate(.right, state.right.path, false) }
		'left_open' { state.activate_selected(.left) }
		'right_open' { state.activate_selected(.right) }
		'left_sort_name' { state.toggle_sort(.left, .name) }
		'left_sort_kind' { state.toggle_sort(.left, .kind) }
		'left_sort_size' { state.toggle_sort(.left, .size) }
		'left_sort_mod' { state.toggle_sort(.left, .modified) }
		'right_sort_name' { state.toggle_sort(.right, .name) }
		'right_sort_kind' { state.toggle_sort(.right, .kind) }
		'right_sort_size' { state.toggle_sort(.right, .size) }
		'right_sort_mod' { state.toggle_sort(.right, .modified) }
		'left_pg_up' { state.left.scroll_offset = math.max(0, state.left.scroll_offset - 8) }
		'left_pg_dn' { state.left.scroll_offset = math.min(math.max(0, state.left.filtered.len - 1), state.left.scroll_offset + 8) }
		'right_pg_up' { state.right.scroll_offset = math.max(0, state.right.scroll_offset - 8) }
		'right_pg_dn' { state.right.scroll_offset = math.min(math.max(0, state.right.filtered.len - 1), state.right.scroll_offset + 8) }
		'left_filter', 'left_filter_submit' {
			state.left.filter_text = ui.text('left_filter')
			state.left.scroll_offset = 0
			state.apply_filter(.left)
		}
		'right_filter', 'right_filter_submit' {
			state.right.filter_text = ui.text('right_filter')
			state.right.scroll_offset = 0
			state.apply_filter(.right)
		}
		'global_search_input', 'global_search_submit', 'global_search_go' {
			q := ui.text('global_search_input')
			state.run_search_with_facets(q)
		}
		else {
			handle_dynamic_event(mut state, id)
		}
	}
	state.double_click = false
	ui.refresh()
}

fn run_palette_command(mut state app.AppState, cmd_id string) {
	state.close_modal()
	match cmd_id {
		'cmd_mode_browser' { state.set_mode(.browser) }
		'cmd_mode_spatial' { state.set_mode(.spatial) }
		'cmd_mode_graph' { state.set_mode(.graph) }
		'cmd_mode_compare' { state.set_mode(.compare) }
		'cmd_goto_path' { state.open_goto_path_modal() }
		'cmd_swap_panes' { state.swap_panes() }
		'cmd_mode_search' { state.set_mode(.search) }
		'cmd_mode_operations' { state.set_mode(.operations) }
		'cmd_mode_plugins' { state.set_mode(.plugins) }
		'cmd_new_tab' { state.new_tab() }
		'cmd_toggle_view' { state.toggle_view_mode(state.active_pane) }
		'cmd_pin_dir' { state.pin_current_dir(state.active_pane) }
		'cmd_new_folder' { state.open_new_folder_modal() }
		'cmd_new_file' { state.open_new_file_modal() }
		'cmd_rename' { state.open_rename_modal() }
		'cmd_batch_rename' { state.open_batch_rename_modal() }
		'cmd_select_all' { state.select_all_active() }
		'cmd_zip' { state.compress_selected_to_zip() }
		'cmd_extract_here' { state.extract_selected_archive(false) }
		'cmd_extract_other' { state.extract_selected_archive(true) }
		'cmd_open_default' { state.open_selected_default() }
		'cmd_open_vscode' { state.open_selected_vscode() }
		'cmd_reveal_explorer' { state.reveal_selected_explorer(false) }
		'cmd_add_tag' { state.open_add_tag_modal() }
		'cmd_copy' { state.batch_enqueue_copy() }
		'cmd_move' { state.batch_enqueue_move() }
		'cmd_delete' { state.batch_enqueue_delete() }
		'cmd_run_queue' { state.run_queue() }
		'cmd_undo' { state.undo_last_op() }
		'cmd_redo' { state.redo_last_op() }
		'cmd_toggle_provider' { state.switch_provider_mode(!state.using_demo) }
		'cmd_toggle_hidden' {
			state.show_hidden = !state.show_hidden
			state.apply_filter(.left)
			state.apply_filter(.right)
			state.persist_config()
			state.status = if state.show_hidden { 'Showing hidden dotfiles.' } else { 'Hiding dotfiles.' }
		}
		'cmd_toggle_dock' { state.show_bottom_dock = !state.show_bottom_dock; state.persist_config() }
		'cmd_toggle_effects' { state.reduced_effects = !state.reduced_effects; state.persist_config() }
		'cmd_toggle_contrast' { state.high_contrast = !state.high_contrast; state.persist_config() }
		'cmd_hash' {
			state.compute_selected_hash()
			state.verify_hash_against_clipboard(ui.clipboard_text() or { '' })
			state.inspector_tab = .inspector
		}
		'cmd_recent_dirs' { state.open_recent_dirs_modal() }
		'cmd_workspaces' { state.open_workspaces_modal() }
		'cmd_save_layout' { state.open_save_layout_modal() }
		'cmd_mirror_pane' { state.mirror_pane_to_other() }
		'cmd_sync_panes' { state.toggle_sync_panes() }
		'cmd_toggle_single_instance' { state.toggle_single_instance() }
		'cmd_flat_view' { state.toggle_flat_view() }
		'cmd_folders_first' { state.toggle_folders_first() }
		'cmd_sort_ext' { state.toggle_sort(state.active_pane, .ext) }
		'cmd_sort_count' { state.toggle_sort(state.active_pane, .count) }
		'cmd_invert_sel' { state.invert_selection() }
		'cmd_sel_same_ext' { state.select_same_ext() }
		'cmd_pattern_sel' { state.open_pattern_select_modal(false) }
		'cmd_calc_dir_size' { state.calc_selected_dir_size() }
		'cmd_properties' { state.open_selected_properties() }
		'cmd_run_elevated' { state.open_selected_elevated(true) }
		'cmd_create_junction' { state.create_link_from_other(true) }
		'cmd_create_symlink' { state.create_link_from_other(false) }
		'cmd_empty_trash' { state.open_empty_trash_confirm() }
		'cmd_checksum_suite' { state.open_checksum_suite() }
		'cmd_shortcuts' { state.modal = .shortcuts }
		'cmd_theme_yellow' { state.set_theme_accent('yellow') }
		'cmd_theme_cyan' { state.set_theme_accent('cyan') }
		'cmd_theme_red' { state.set_theme_accent('red') }
		'cmd_theme_green' { state.set_theme_accent('green') }
		'cmd_index_now' { state.rebuild_index(); state.set_mode(.search) }
		'cmd_find_dups' { state.scan_duplicates() }
		'cmd_open_term' { state.launch_terminal() }
		'cmd_bench_10k' { state.run_bench_10k() }
		'cmd_toggle_trash' { state.toggle_recycle_bin(); state.persist_config() }
		'cmd_check_update' { state.check_updates() }
		'cmd_about' { state.inspector_tab = .info; state.status = 'Made with love by indoctrinatedrecluse (Abhishek Mitra)' }
		'cmd_refresh' { state.reload_both() }
		else {}
	}
}

fn handle_dynamic_event(mut state app.AppState, id string) {
	if id.starts_with('ws_load_') {
		state.load_named_layout(id[8..].int())
	} else if id.starts_with('ws_del_') {
		state.delete_named_layout(id[7..].int())
	} else if id.starts_with('pal_cmd_') {
		run_palette_command(mut state, id[8..])
	} else if id.starts_with('cmp_row_') {
		idx := id[8..].int()
		if idx >= 0 && idx < state.compare_rows.len {
			state.compare_selected = idx
			if state.double_click {
				state.compare_open(idx)
			} else {
				state.status = 'Compare: ${state.compare_rows[idx].name} (double-click or Enter to open)'
			}
		}
	} else if id.starts_with('cmp_send_l_') {
		state.compare_push(id[11..].int(), true)
	} else if id.starts_with('cmp_send_r_') {
		state.compare_push(id[11..].int(), false)
	} else if id.starts_with('tab_sel_') {
		state.switch_tab(id[8..].int())
	} else if id.starts_with('tab_cls_') {
		state.close_tab(id[8..].int())
	} else if id.starts_with('sb_tag_') {
		state.set_tag_filter(id[7..])
	} else if id.starts_with('qa_') {
		idx := id[3..].int()
		if idx >= 0 && idx < state.quick_dirs.len {
			state.navigate(state.active_pane, state.quick_dirs[idx].path, true)
		}
	} else if id.starts_with('left_ratio_') || id.starts_with('right_ratio_') {
		k := (if id.starts_with('left_ratio_') { id[11..] } else { id[12..] }).int()
		if k >= 0 && k <= 4 {
			state.pane_split = 0.25 + f64(k) * 0.125
			state.persist_config()
		}
	} else if id.starts_with('left_chk_') {
		idx := id[9..].int()
		if idx >= 0 && idx < state.left.filtered.len {
			state.active_pane = .left
			state.toggle_select_path(state.left.filtered[idx].path)
		}
	} else if id.starts_with('right_chk_') {
		idx := id[10..].int()
		if idx >= 0 && idx < state.right.filtered.len {
			state.active_pane = .right
			state.toggle_select_path(state.right.filtered[idx].path)
		}
	} else if id.starts_with('facet_') {
		fv := id[6..]
		state.set_search_facet(if fv == 'all' { '' } else { fv })
	} else if id.starts_with('left_row_') {
		idx := id[9..].int()
		ctrl, shift := fs.click_modifiers()
		if state.double_click && !ctrl && !shift {
			state.select_row(.left, idx)
			state.activate_selected(.left)
		} else {
			state.click_row(.left, idx, ctrl, shift)
		}
	} else if id.starts_with('right_row_') {
		idx := id[10..].int()
		ctrl, shift := fs.click_modifiers()
		if state.double_click && !ctrl && !shift {
			state.select_row(.right, idx)
			state.activate_selected(.right)
		} else {
			state.click_row(.right, idx, ctrl, shift)
		}
	} else if id.starts_with('left_crumb_') {
		idx := id[11..].int()
		crumbs := domain.breadcrumbs(state.left.path)
		if idx >= 0 && idx < crumbs.len {
			state.navigate(.left, crumbs[idx].path, true)
		}
	} else if id.starts_with('right_crumb_') {
		idx := id[12..].int()
		crumbs := domain.breadcrumbs(state.right.path)
		if idx >= 0 && idx < crumbs.len {
			state.navigate(.right, crumbs[idx].path, true)
		}
	} else if id.starts_with('bm_') {
		idx := id[3..].int()
		if idx >= 0 && idx < state.bookmarks.len {
			state.navigate(state.active_pane, state.bookmarks[idx].path, true)
		}
	} else if id.starts_with('vol_') {
		idx := id[4..].int()
		if idx >= 0 && idx < state.volumes.len {
			state.navigate(state.active_pane, state.volumes[idx].mount_path, true)
		}
	} else if id.starts_with('dock_tile_') {
		idx := id[10..].int()
		ranked := state.active_pane_ref().cached_top_ranked
		if idx >= 0 && idx < ranked.len {
			target := ranked[idx]
			if state.double_click {
				state.select_by_path(target.path)
				state.activate_selected(state.active_pane)
			} else {
				state.select_by_path(target.path)
			}
		}
	} else if id.starts_with('spatial_tile_') {
		idx := id[13..].int()
		ranked := state.spatial_ranked_entries()
		if idx >= 0 && idx < ranked.len {
			ctrl, shift := fs.click_modifiers()
			if state.double_click && !ctrl && !shift {
				state.clear_selection()
				state.select_path_in_active_pane(ranked[idx].path)
				state.activate_selected(state.active_pane)
			} else {
				state.click_spatial_tile(idx, ctrl, shift)
			}
		}
	} else if id.starts_with('graph_node_') {
		idx := id[11..].int()
		edges := state.graph_edges
		mut nodes := []string{}
		mut seen := map[string]bool{}
		max_edges := math.min(edges.len, 16)
		for i := 0; i < max_edges; i++ {
			if edges[i].from_path !in seen {
				seen[edges[i].from_path] = true
				nodes << edges[i].from_path
			}
		}
		for i := 0; i < max_edges; i++ {
			if edges[i].to_path !in seen {
				seen[edges[i].to_path] = true
				nodes << edges[i].to_path
			}
		}
		if idx >= 0 && idx < nodes.len {
			state.select_by_path(nodes[idx])
			if state.double_click {
				state.activate_selected(state.active_pane)
			}
		}
	} else if id.starts_with('git_commit_') {
		idx := id[11..].int()
		if idx >= 0 && idx < state.git_snapshot.commits.len {
			c := state.git_snapshot.commits[idx]
			state.git_selected_commit = c.hash
			state.git_commit_files = fs.load_git_commit_files(state.git_snapshot.repo_root, c.hash)
			state.status = 'Commit ${c.short_hash} — ${c.subject}'
		}
	} else if id.starts_with('git_status_') {
		idx := id[11..].int()
		if idx >= 0 && idx < state.git_snapshot.status_entries.len {
			se := state.git_snapshot.status_entries[idx]
			state.git_selected_status = idx
			full := '${state.git_snapshot.repo_root}/${se.path}'
			if state.double_click {
				state.open_external_path(full)
			} else {
				state.load_git_diff_preview(se.path)
			}
		}
	} else if id.starts_with('recent_dir_') {
		idx := id[11..].int()
		if idx >= 0 && idx < state.recent_dirs.len {
			target := state.recent_dirs[idx]
			state.close_modal()
			state.navigate(state.active_pane, target, true)
			state.set_mode(.browser)
		}
	} else if id.starts_with('git_repo_') {
		idx := id[9..].int()
		if idx >= 0 && idx < state.git_snapshot.repos.len {
			state.pick_git_repo(state.git_snapshot.repos[idx])
		}
	} else if id.starts_with('search_hit_') {
		idx := id[11..].int()
		if idx >= 0 && idx < state.search_results.len {
			state.search_sel = idx
			if state.double_click {
				state.open_search_hit(idx)
			} else {
				state.status = 'Search hit: ${state.search_results[idx].name} (double-click or Enter to open)'
			}
		}
	} else if id.starts_with('ops_cancel_') {
		job_id := id[11..].int()
		if state.engine.cancel(job_id) {
			state.status = 'Cancelled operation #${job_id}.'
		} else {
			state.status = 'Operation #${job_id} cannot be cancelled (not pending).'
		}
	} else if id.starts_with('tl_undo_') {
		state.undo_steps(id[8..].int() + 1)
	} else if id.starts_with('tl_redo_') {
		state.redo_steps(id[8..].int() + 1)
	} else if id.starts_with('saved_q_') {
		idx := id[8..].int()
		if idx >= 0 && idx < state.saved_searches.len {
			state.run_search_with_facets(state.saved_searches[idx])
		}
	} else if id.starts_with('plugin_toggle_') {
		state.toggle_plugin(id[14..])
	} else if id.starts_with('plugin_run_') {
		state.run_plugin(id[11..])
	}
}

// handle_scroll responds to mouse-wheel scroll events inside either pane viewport.
// Properly scales row index for List vs Grid view modes on large folders.
pub fn handle_scroll(mut state app.AppState, id string) {
	if id == 'left_scroll' || id == 'right_scroll' {
		offset := ui.scroll_offset(id)
		mut pane := if id == 'left_scroll' { &state.left } else { &state.right }
		if pane.view_mode == .grid {
			win := ui.bounds()
			side_w := math.max(150.0, math.min(360.0, state.side_w))
			insp_w := math.max(220.0, math.min(460.0, state.insp_w))
			center_w := math.max(400.0, math.max(960.0, win.width) - side_w - insp_w - 28.0)
			split := math.max(0.25, math.min(0.75, state.pane_split))
			left_w := browser_left_width(center_w, split)
			pw := if id == 'left_scroll' { left_w } else { center_w - left_w - 7.0 }
			cols := math.max(2, int((pw - 2.0 - 16.0 + 8.0) / 106.0))
			row_idx := int(math.max(0.0, offset / 102.0))
			pane.scroll_offset = math.min(row_idx * cols, math.max(0, pane.filtered.len - 1))
		} else {
			row_h := if state.density == .compact { 26.0 } else { 33.0 }
			row_idx := int(math.max(0.0, offset / row_h))
			pane.scroll_offset = math.min(row_idx, math.max(0, pane.filtered.len - 1))
		}
		ui.request_refresh()
	}
}

fn clamp_next_search_page(mut state app.AppState) {
	win := ui.bounds()
	h := math.max(640.0, win.height)
	body_h := math.max(300.0, h - 50.0 - 30.0 - 15.0)
	rows := search_results_page_rows(state, body_h)
	total_pages := math.max(1, (state.search_results.len + rows - 1) / rows)
	if state.search_page + 1 < total_pages {
		state.search_page++
	}
}

fn clamp_prev_search_page(mut state app.AppState) {
	if state.search_page > 0 {
		state.search_page--
	}
}

fn clamp_next_compare_page(mut state app.AppState) {
	win := ui.bounds()
	h := math.max(640.0, win.height)
	body_h := math.max(300.0, h - 50.0 - 30.0 - 15.0)
	rows := compare_page_rows(body_h)
	total_pages := math.max(1, (state.compare_rows.len + rows - 1) / rows)
	if state.compare_page + 1 < total_pages {
		state.compare_page++
	}
}

fn clamp_next_git_commit_page(mut state app.AppState) {
	win := ui.bounds()
	h := math.max(640.0, win.height)
	body_h := math.max(300.0, h - 50.0 - 30.0 - 15.0)
	rows := git_commit_rows(body_h)
	total_pages := math.max(1, (state.git_snapshot.commits.len + rows - 1) / rows)
	if state.git_commit_page + 1 < total_pages {
		state.git_commit_page++
	}
}

// request_git_stats_current fetches shortstats for the currently visible Git Matrix page.
fn request_git_stats_current(mut state app.AppState) {
	win := ui.bounds()
	w := math.max(960.0, win.width)
	h := math.max(640.0, win.height)
	side_w := math.max(150.0, math.min(360.0, state.side_w))
	insp_w := math.max(220.0, math.min(460.0, state.insp_w))
	center_w := math.max(400.0, w - side_w - insp_w - 28.0)
	body_h := math.max(300.0, h - 50.0 - 30.0 - 15.0)
	ensure_git_stats_visible(mut state, center_w, body_h)
}

// ensure_git_stats_visible requests shortstat for the timeline page currently on screen.
fn ensure_git_stats_visible(mut state app.AppState, center_w f64, body_h f64) {
	snap := state.git_snapshot
	if !snap.available || snap.commits.len == 0 {
		return
	}
	mut rows := git_commit_rows(body_h)
	if center_w < 640.0 {
		content_h := math.max(120.0, body_h - 104.0)
		rows = math.max(1, int((content_h * 0.46 - 62.0) / 48.0))
	}
	max_page := (snap.commits.len - 1) / rows
	page := math.min(math.max(0, state.git_commit_page), max_page)
	state.request_git_stats(page * rows, rows)
}

fn sync_git_commit_page(mut state app.AppState) {
	mut idx := 0
	for i, c in state.git_snapshot.commits {
		if c.hash == state.git_selected_commit {
			idx = i
			break
		}
	}
	win := ui.bounds()
	h := math.max(640.0, win.height)
	body_h := math.max(300.0, h - 95.0)
	rows := git_commit_rows(body_h)
	state.git_commit_page = idx / rows
}

fn clamp_next_git_status_page(mut state app.AppState) {
	win := ui.bounds()
	h := math.max(640.0, win.height)
	body_h := math.max(300.0, h - 50.0 - 30.0 - 15.0)
	rows := git_status_rows(body_h)
	total_pages := math.max(1, (state.git_snapshot.status_entries.len + rows - 1) / rows)
	if state.git_status_page + 1 < total_pages {
		state.git_status_page++
	}
}

// active_pane_layout mirrors build_browser_mode geometry so keyboard navigation scrolls correctly.
fn active_pane_layout(state &app.AppState) (int, int) {
	win := ui.bounds()
	w := math.max(960.0, win.width)
	h := math.max(640.0, win.height)
	side_w := math.max(150.0, math.min(360.0, state.side_w))
	insp_w := math.max(220.0, math.min(460.0, state.insp_w))
	center_w := math.max(400.0, w - side_w - insp_w - 28.0)
	body_h := math.max(300.0, h - 50.0 - 30.0 - 15.0)
	gap := 7.0
	split := math.max(0.25, math.min(0.75, state.pane_split))
	left_w := math.max(200.0, math.min(center_w - gap - 200.0, (center_w - gap) * split))
	pane_w := if state.active_pane == .right { center_w - left_w - gap } else { left_w }
	dock_h := if state.show_bottom_dock && body_h > 440 {
		math.max(116.0, math.min(320.0, state.dock_h))
	} else {
		0.0
	}
	top_h := math.max(150.0, body_h - 32.0 - dock_h - if dock_h > 0 { gap } else { 0.0 })
	pane := state.active_pane_ref()
	list_h := math.max(50.0, top_h - 34.0 - 30.0 - if pane.view_mode == .list { 23.0 } else { 0.0 } - 24.0 - 1.0)
	frame_w := pane_w - 2.0
	if pane.view_mode == .list {
		row_h := if state.density == .compact { 26.0 } else { 33.0 }
		return math.max(1, int(list_h / row_h)), 1
	}
	pad := 8.0
	ggap := 8.0
	cols := math.max(2, int((frame_w - pad * 2.0 + ggap) / 106.0))
	rows := math.max(1, int(list_h / (94.0 + ggap)))
	return rows, cols
}

fn spatial_grid_layout(state &app.AppState) (int, int, int) {
	win := ui.bounds()
	w := math.max(960.0, win.width)
	h := math.max(640.0, win.height)
	side_w := math.max(150.0, math.min(360.0, state.side_w))
	insp_w := math.max(220.0, math.min(460.0, state.insp_w))
	center_w := math.max(400.0, w - side_w - insp_w - 28.0)
	body_h := math.max(300.0, h - 50.0 - 30.0 - 15.0)
	filter_h := if state.spatial_filter.len > 0 { 32.0 } else { 0.0 }
	stage_h := math.max(120.0, body_h - 62.0 - filter_h - 28.0 - 96.0 - 12.0)
	cols := if center_w >= 820 { 4 } else { 3 }
	rows := math.max(1, math.min(4, int(stage_h / 90.0)))
	return cols, rows, cols * rows
}

fn clamp_next_spatial_page(mut state app.AppState) {
	_, _, page_size := spatial_grid_layout(state)
	total_n := state.spatial_ranked_entries().len
	total_pages := math.max(1, (total_n + page_size - 1) / page_size)
	if state.spatial_page + 1 < total_pages {
		state.spatial_page++
	}
}

// browser_left_width mirrors build_browser_mode's clamped left-pane width so hit-testing matches layout.
fn browser_left_width(center_w f64, split f64) f64 {
	return math.max(200.0, math.min(center_w - 7.0 - 200.0, (center_w - 7.0) * split))
}

// open_ctx_menu_at hit-tests the window geometry and opens an area-specific
// context menu. Returns false for regions that should not carry a menu.
fn open_ctx_menu_at(mut state app.AppState, x f64, y f64, w f64, h f64, body_y f64, body_h f64, side_w f64, insp_w f64, center_x f64, center_w f64) bool {
	top_h := 50.0
	status_h := 30.0
	// Status bar: no context menu.
	if y >= h - status_h {
		return false
	}
	// Top bar (brand box gets the About/links menu; rest gets utility menu).
	if y <= top_h {
		id := if x >= 10.0 && x <= 172.0 && y >= 6.0 && y <= 42.0 { 'brand' } else { '' }
		state.open_context_menu_for(.topbar, x, y, '', -1, '', id, state.active_pane)
		return true
	}
	// Sidebar
	if x >= 8.0 && x <= 8.0 + side_w && y >= body_y && y <= body_y + body_h {
		lx := x - 8.0
		ly := y - body_y
		mut cy := 27.0
		for i, bm in state.bookmarks {
			if i >= 6 {
				break
			}
			if lx >= 8.0 && lx <= side_w - 8.0 && ly >= cy && ly <= cy + 25.0 {
				state.open_context_menu_for(.sidebar_bm, x, y, bm.path, i, bm.label, '', state.active_pane)
				return true
			}
			cy += 28.0
		}
		cy += 6.0 + 9.0 + 19.0
		for i, vol in state.volumes {
			if i >= 3 {
				break
			}
			if lx >= 8.0 && lx <= side_w - 8.0 && ly >= cy && ly <= cy + 45.0 {
				state.open_context_menu_for(.sidebar_vol, x, y, vol.mount_path, i, vol.label, '', state.active_pane)
				return true
			}
			cy += 49.0
		}
		if state.quick_dirs.len > 0 && cy + 54.0 < body_h - 190.0 {
			cy += 6.0 + 9.0 + 18.0
			for qi, qd in state.quick_dirs {
				if cy + 22.0 > body_h - 170.0 {
					break
				}
				if lx >= 8.0 && lx <= side_w - 8.0 && ly >= cy && ly <= cy + 21.0 {
					state.open_context_menu_for(.sidebar_qa, x, y, qd.path, qi, qd.label, '', state.active_pane)
					return true
				}
				cy += 23.0
			}
		}
		cy += 6.0 + 9.0 + 18.0
		tag_defs := [['dir', 'Folders'], ['media', 'Assets / Media'], ['code', 'Source / Code'], [
			'archive',
			'Archives',
		], ['link', 'Symlinks']]
		for td in tag_defs {
			if cy + 24.0 > body_h - 96.0 {
				break
			}
			if lx >= 8.0 && lx <= side_w - 8.0 && ly >= cy && ly <= cy + 21.0 {
				state.open_context_menu_for(.sidebar_tag, x, y, '', -1, td[1], td[0], state.active_pane)
				return true
			}
			cy += 24.0
		}
		state.open_context_menu_for(.sidebar_blank, x, y, '', -1, '', '', state.active_pane)
		return true
	}
	// Inspector
	insp_x := w - insp_w - 8.0
	if x >= insp_x && x <= insp_x + insp_w && y >= body_y && y <= body_y + body_h {
		lx := x - insp_x
		ly := y - body_y
		tab_w := (insp_w - 20.0) / 3.0
		if ly >= 6.0 && ly <= 30.0 {
			hit := (lx >= 6.0 && lx <= 6.0 + tab_w) || (lx >= 10.0 + tab_w && lx <= 10.0 + tab_w * 2.0) ||
				(lx >= 14.0 + tab_w * 2.0 && lx <= 14.0 + tab_w * 3.0)
			if hit {
				state.open_context_menu_for(.inspector, x, y, '', -1, '', 'tabs', state.active_pane)
				return true
			}
		}
		if state.inspector_tab == .info {
			state.open_context_menu_for(.inspector, x, y, '', -1, '', 'info', state.active_pane)
			return true
		}
		if sel := state.active_pane_ref().selected_entry() {
			state.open_context_menu_for(.inspector, x, y, sel.path, -1, sel.name, 'entry', state.active_pane)
			return true
		}
		return false
	}
	// Center mode panel
	if x < center_x || x > center_x + center_w || y < body_y || y > body_y + body_h {
		return false
	}
	lx := x - center_x
	ly := y - body_y
	match state.mode {
		.browser { return browser_ctx_hit(mut state, x, y, lx, ly, center_w, body_h) }
		.spatial { return spatial_ctx_hit(mut state, x, y, lx, ly, center_w, body_h) }
		.graph { return graph_ctx_hit(mut state, x, y, lx, ly, center_w, body_h) }
		.compare { return compare_ctx_hit(mut state, x, y, lx, ly, center_w, body_h) }
		.search { return search_ctx_hit(mut state, x, y, lx, ly, center_w, body_h) }
		.operations { return operations_ctx_hit(mut state, x, y, lx, ly, center_w, body_h) }
		.plugins { return plugins_ctx_hit(mut state, x, y, lx, ly, center_w, body_h) }
	}
	return false
}

fn browser_ctx_hit(mut state app.AppState, x f64, y f64, lx f64, ly f64, center_w f64, body_h f64) bool {
	if ly < 28.0 {
		mut tx := 0.0
		for i, tab in state.tabs {
			lbl := text_trunc(tab.title, 14)
			tw := math.min(132.0, math.max(76.0, f64(lbl.len) * 7.2 + 34.0))
			if tx + tw + 34.0 > center_w - 146.0 {
				break
			}
			if lx >= tx && lx <= tx + tw && ly >= 1.0 && ly <= 27.0 {
				state.open_context_menu_for(.tab, x, y, tab.left_path, i, tab.title, '', state.active_pane)
				return true
			}
			tx += tw + 4.0
		}
		state.open_context_menu_for(.tabbar_blank, x, y, '', -1, '', '', state.active_pane)
		return true
	}
	gap := 7.0
	dock_h := if state.show_bottom_dock && body_h > 440.0 {
		math.max(116.0, math.min(320.0, state.dock_h))
	} else {
		0.0
	}
	top_y := 32.0
	top_h := math.max(150.0, body_h - top_y - dock_h - if dock_h > 0.0 { gap } else { 0.0 })
	split := math.max(0.25, math.min(0.75, state.pane_split))
	left_w := browser_left_width(center_w, split)
	if ly >= top_y && ly <= top_y + top_h {
		side := if lx < left_w + gap * 0.5 { domain.PaneSide.left } else { domain.PaneSide.right }
		pane_x := if side == .left { 0.0 } else { left_w + gap }
		pane_w := if side == .left { left_w } else { center_w - left_w - gap }
		px := lx - pane_x
		py := ly - top_y
		if px >= 0.0 && px <= pane_w {
			scroll := if side == .left { state.left.scroll_offset } else { state.right.scroll_offset }
			mode := if side == .left { state.left.view_mode } else { state.right.view_mode }
			plen := if side == .left { state.left.filtered.len } else { state.right.filtered.len }
			pane_path := if side == .left { state.left.path } else { state.right.path }
			cols_h := if mode == .list { 23.0 } else { 0.0 }
			list_y := 34.0 + 30.0 + cols_h
			list_h := math.max(50.0, top_h - list_y - 24.0 - 1.0)
			vw := pane_w - 2.0
			vx := px - 1.0
			vy := py - list_y
			if vx >= 0.0 && vx <= vw && vy >= 0.0 && vy <= list_h {
				mut idx := -1
				if mode == .list {
					row_h := if state.density == .compact { 26.0 } else { 33.0 }
					start := math.min(scroll, math.max(0, plen - 1))
					row_idx := int(vy / row_h)
					if vy - f64(row_idx) * row_h <= row_h - 1.0 {
						cand := start + row_idx
						if cand >= 0 && cand < plen {
							idx = cand
						}
					}
				} else {
					pad := 8.0
					ggap := 8.0
					cols := math.max(2, int((vw - pad * 2.0 + ggap) / 106.0))
					card_w := math.max(82.0, (vw - pad * 2.0 - ggap * f64(cols - 1)) / f64(cols))
					card_h := 94.0
					rx := vx - pad
					ry := vy - pad
					if rx >= 0.0 && ry >= 0.0 {
						col := int(rx / (card_w + ggap))
						row := int(ry / (card_h + ggap))
						remx := rx - f64(col) * (card_w + ggap)
						remy := ry - f64(row) * (card_h + ggap)
						visible_rows := math.max(1, int(list_h / (card_h + ggap)))
						if col >= 0 && col < cols && row >= 0 && row < visible_rows && remx <= card_w
							&& remy <= card_h {
							start := math.min(scroll, math.max(0, plen - 1))
							cand := start + row * cols + col
							if cand >= 0 && cand < plen {
								idx = cand
							}
						}
					}
				}
				if idx >= 0 && idx < plen {
					e := if side == .left { state.left.filtered[idx] } else { state.right.filtered[idx] }
					state.active_pane = side
					if !state.selected_paths[e.path] {
						state.clear_selection()
						state.select_row(side, idx)
					}
					state.open_context_menu_for(.item, x, y, e.path, idx, e.name, '', side)
					return true
				}
				state.active_pane = side
				state.open_context_menu_for(.folder_blank, x, y, pane_path, -1, '', '', side)
				return true
			}
		}
		// Header / filter / footer controls: no context menu.
		return false
	}
	if dock_h > 0.0 {
		dock_y := top_y + top_h + gap
		if ly >= dock_y && ly <= dock_y + dock_h {
			dly := ly - dock_y
			storage_w := math.max(220.0, center_w * 0.30)
			remain := center_w - storage_w - 16.0
			map_w := math.max(170.0, remain * 0.50)
			mx := lx - (storage_w + 8.0) - 8.0
			my := dly - 28.0
			ranked := state.active_pane_ref().cached_top_ranked
			if mx >= 0.0 && my >= 0.0 && mx <= map_w - 16.0 && my <= dock_h - 36.0 && ranked.len > 0 {
				max_clusters := math.min(6, ranked.len)
				mcols := math.min(3, max_clusters)
				mrows := if max_clusters > 3 { 2 } else { 1 }
				mgap := 5.0
				tw := (map_w - 16.0 - mgap * f64(mcols - 1)) / f64(mcols)
				th := (dock_h - 36.0 - mgap * f64(mrows - 1)) / f64(mrows)
				for i := 0; i < max_clusters; i++ {
					tx := f64(i % mcols) * (tw + mgap)
					ty := f64(i / mcols) * (th + mgap)
					if mx >= tx && mx <= tx + tw && my >= ty && my <= ty + th {
						e := ranked[i]
						state.clear_selection()
						state.select_by_path(e.path)
						state.open_context_menu_for(.dock_tile, x, y, e.path, i, e.name, '', state.active_pane)
						return true
					}
				}
			}
			state.open_context_menu_for(.dock_blank, x, y, '', -1, '', '', state.active_pane)
			return true
		}
	}
	return false
}

fn spatial_ctx_hit(mut state app.AppState, x f64, y f64, lx f64, ly f64, center_w f64, body_h f64) bool {
	if ly < 50.0 {
		return false
	}
	header_h := 50.0
	pager_h := 28.0
	map_bar_h := 96.0
	stage_y := header_h + 12.0
	stage_h := math.max(140.0, body_h - stage_y - pager_h - map_bar_h - 12.0)
	pad := 14.0
	gap := 10.0
	cols := if center_w >= 820.0 { 4 } else { 3 }
	rows := math.max(1, math.min(4, int(stage_h / 90.0)))
	page_size := cols * rows
	ranked := state.active_pane_ref().cached_top_ranked
	total_pages := math.max(1, (ranked.len + page_size - 1) / page_size)
	cur_page := math.max(0, math.min(state.spatial_page, total_pages - 1))
	start := cur_page * page_size
	end := math.min(ranked.len, start + page_size)
	card_w := math.max(120.0, (center_w - pad * 2.0 - gap * f64(cols - 1)) / f64(cols))
	card_h := math.min(108.0, math.max(72.0, (stage_h - gap * f64(rows - 1)) / f64(rows)))
	if ly >= stage_y && lx >= pad && lx <= center_w - pad {
		for gi := start; gi < end; gi++ {
			slot := gi - start
			col := slot % cols
			row := slot / cols
			cx := pad + f64(col) * (card_w + gap)
			cy := stage_y + f64(row) * (card_h + gap)
			if lx >= cx && lx <= cx + card_w && ly >= cy && ly <= cy + card_h {
				e := ranked[gi]
				state.clear_selection()
				state.select_by_path(e.path)
				state.open_context_menu_for(.spatial_tile, x, y, e.path, gi, e.name, '', state.active_pane)
				return true
			}
		}
	}
	state.open_context_menu_for(.spatial_blank, x, y, '', -1, '', '', state.active_pane)
	return true
}

fn graph_ctx_hit(mut state app.AppState, x f64, y f64, lx f64, ly f64, center_w f64, body_h f64) bool {
	if state.graph_view == 'git' {
		return git_ctx_hit(mut state, x, y, lx, ly, center_w, body_h)
	}
	if ly < 56.0 {
		return false
	}
	edges := state.graph_edges
	if edges.len > 0 {
		header_h := 56.0
		canvas_y := header_h + 10.0
		canvas_h := math.max(160.0, body_h - canvas_y - 16.0)
		node_w := math.min(220.0, math.max(120.0, center_w * 0.30))
		node_h := 34.0
		left_x := 22.0
		right_x := math.max(left_x + node_w + 80.0, center_w - node_w - 22.0)
		max_edges := math.min(edges.len, 16)
		mut left_nodes := []string{}
		mut right_nodes := []string{}
		mut seen_l := map[string]bool{}
		mut seen_r := map[string]bool{}
		for i := 0; i < max_edges; i++ {
			ed := edges[i]
			if ed.from_path !in seen_l {
				seen_l[ed.from_path] = true
				left_nodes << ed.from_path
			}
			if ed.to_path !in seen_r {
				seen_r[ed.to_path] = true
				right_nodes << ed.to_path
			}
		}
		left_step := canvas_h / f64(math.max(1, left_nodes.len))
		for i, path in left_nodes {
			ny := canvas_y + left_step * (f64(i) + 0.5) - node_h * 0.5
			if lx >= left_x && lx <= left_x + node_w && ly >= ny && ly <= ny + node_h {
				state.clear_selection()
				state.select_by_path(path)
				state.open_context_menu_for(.graph_node, x, y, path, i, path.all_after_last('/'), '', state.active_pane)
				return true
			}
		}
		right_step := canvas_h / f64(math.max(1, right_nodes.len))
		for i, path in right_nodes {
			ny := canvas_y + right_step * (f64(i) + 0.5) - node_h * 0.5
			if lx >= right_x && lx <= right_x + node_w && ly >= ny && ly <= ny + node_h {
				state.clear_selection()
				state.select_by_path(path)
				state.open_context_menu_for(.graph_node, x, y, path, left_nodes.len + i, path.all_after_last('/'), '', state.active_pane)
				return true
			}
		}
	}
	state.open_context_menu_for(.graph_blank, x, y, '', -1, '', '', state.active_pane)
	return true
}

fn git_ctx_hit(mut state app.AppState, x f64, y f64, lx f64, ly f64, center_w f64, body_h f64) bool {
	snap := state.git_snapshot
	if snap.available {
		content_y := 94.0
		content_h := math.max(120.0, body_h - content_y - 10.0)
		left_w := math.max(300.0, center_w * 0.56)
		right_x := 10.0 + left_w + 8.0
		right_w := math.max(220.0, center_w - right_x - 10.0)
		right_top_h := math.max(140.0, content_h * 0.40)
		// Commit timeline rows
		if lx >= 18.0 && lx <= 10.0 + left_w - 8.0 && ly >= content_y + 28.0 {
			rows := git_commit_rows(body_h)
			max_page := if snap.commits.len == 0 { 0 } else { (snap.commits.len - 1) / rows }
			page := math.min(math.max(0, state.git_commit_page), max_page)
			start_i := page * rows
			for ri in 0 .. rows {
				gi := start_i + ri
				if gi >= snap.commits.len {
					break
				}
				ry := content_y + 28.0 + f64(ri) * 48.0
				if ly >= ry && ly <= ry + 44.0 {
					c := snap.commits[gi]
					state.git_selected_commit = c.hash
					state.git_commit_files = fs.load_git_commit_files(snap.repo_root, c.hash)
					state.open_context_menu_for(.git_commit, x, y, c.hash, gi, c.subject, c.short_hash, state.active_pane)
					return true
				}
			}
		}
		// Working tree rows
		if snap.status_entries.len > 0 && lx >= right_x + 6.0 && lx <= right_x + right_w - 6.0 && ly >= content_y + 28.0 && ly <= content_y + right_top_h {
			st_rows := git_status_rows(body_h)
			st_max_page := (snap.status_entries.len - 1) / st_rows
			st_page := math.min(math.max(0, state.git_status_page), st_max_page)
			st_start := st_page * st_rows
			for ri in 0 .. st_rows {
				si := st_start + ri
				if si >= snap.status_entries.len {
					break
				}
				ry := content_y + 28.0 + f64(ri) * 22.0
				if ly >= ry && ly <= ry + 20.0 {
					se := snap.status_entries[si]
					state.git_selected_status = si
					full := '${snap.repo_root}/${se.path}'
					state.open_context_menu_for(.git_status, x, y, full, si, se.path, se.code, state.active_pane)
					return true
				}
			}
		}
	}
	state.open_context_menu_for(.git_blank, x, y, snap.repo_root, -1, snap.repo_name, '', state.active_pane)
	return true
}

fn search_ctx_hit(mut state app.AppState, x f64, y f64, lx f64, ly f64, center_w f64, body_h f64) bool {
	if ly < 106.0 {
		return false
	}
	if state.saved_searches.len > 0 && ly >= 136.0 && ly <= 158.0 {
		mut sx := 14.0
		for si, sq in state.saved_searches {
			sw := math.min(120.0, math.max(52.0, f64(sq.len) * 7.0 + 20.0))
			if sx + sw > center_w - 14.0 {
				break
			}
			if lx >= sx && lx <= sx + sw {
				state.open_context_menu_for(.saved_query, x, y, sq, si, sq, '', state.active_pane)
				return true
			}
			sx += sw + 6.0
		}
	}
	mut y_start := 106.0 + 30.0
	if state.saved_searches.len > 0 {
		y_start += 30.0
	}
	rows_cap := search_results_page_rows(state, body_h)
	total_pages := math.max(1, (state.search_results.len + rows_cap - 1) / rows_cap)
	page := math.max(0, math.min(state.search_page, total_pages - 1))
	offset := page * rows_cap
	end := math.min(state.search_results.len, offset + rows_cap)
	for gi := offset; gi < end; gi++ {
		ry := y_start + f64(gi - offset) * 32.0
		if lx >= 14.0 && lx <= center_w - 14.0 && ly >= ry && ly <= ry + 28.0 {
			hit := state.search_results[gi]
			state.search_sel = gi
			state.open_context_menu_for(.search_hit, x, y, hit.path, gi, hit.name, '', state.active_pane)
			return true
		}
	}
	state.open_context_menu_for(.search_blank, x, y, '', -1, '', '', state.active_pane)
	return true
}

fn compare_ctx_hit(mut state app.AppState, x f64, y f64, lx f64, ly f64, center_w f64, body_h f64) bool {
	if ly < 128.0 {
		return false
	}
	rows_cap := compare_page_rows(body_h)
	total_pages := math.max(1, (state.compare_rows.len + rows_cap - 1) / rows_cap)
	page := math.max(0, math.min(state.compare_page, total_pages - 1))
	offset := page * rows_cap
	end := math.min(state.compare_rows.len, offset + rows_cap)
	for gi := offset; gi < end; gi++ {
		ry := 128.0 + f64(gi - offset) * 26.0
		if lx >= 12.0 && lx <= center_w - 12.0 && ly >= ry && ly <= ry + 24.0 {
			r := state.compare_rows[gi]
			target := if r.has_left { r.left_path } else { r.right_path }
			state.compare_selected = gi
			state.open_context_menu_for(.compare_row, x, y, target, gi, r.name, r.status, state.active_pane)
			return true
		}
	}
	state.open_context_menu_for(.compare_blank, x, y, '', -1, '', '', state.active_pane)
	return true
}

fn operations_ctx_hit(mut state app.AppState, x f64, y f64, lx f64, ly f64, center_w f64, body_h f64) bool {
	body_y := 118.0
	audit_h := 112.0
	obody_h := math.max(180.0, body_h - body_y - audit_h - 16.0)
	left_w := math.max(240.0, (center_w - 36.0) * 0.52)
	if lx >= 14.0 && lx <= 14.0 + left_w && ly >= body_y && ly <= body_y + obody_h {
		bx := lx - 14.0
		by := ly - body_y
		max_jobs := math.min(state.engine.jobs.len, math.max(1, int((obody_h - 34.0) / 48.0)))
		for i := 0; i < max_jobs; i++ {
			ry := 28.0 + f64(i) * 48.0
			if bx >= 8.0 && bx <= left_w - 8.0 && by >= ry && by <= ry + 42.0 {
				j := state.engine.jobs[state.engine.jobs.len - 1 - i]
				state.open_context_menu_for(.ops_job, x, y, j.src_path, j.id, '#${j.id} ${j.kind.label()} · ${j.status.label()}', j.dst_path, state.active_pane)
				return true
			}
		}
	}
	state.open_context_menu_for(.ops_blank, x, y, '', -1, '', '', state.active_pane)
	return true
}

fn plugins_ctx_hit(mut state app.AppState, x f64, y f64, lx f64, ly f64, center_w f64, _body_h f64) bool {
	for i, pl in state.plugins {
		cy := 68.0 + f64(i) * 82.0
		if ly >= cy && ly <= cy + 74.0 && lx >= 14.0 && lx <= center_w - 14.0 {
			state.open_context_menu_for(.plugins_card, x, y, pl.entrypoint_path, i, pl.name, pl.id, state.active_pane)
			return true
		}
	}
	state.open_context_menu_for(.plugins_blank, x, y, '', -1, '', '', state.active_pane)
	return true
}

// handle_mouse_button powers draggable pane splitters & right-click context menus.
pub fn handle_mouse_button(mut state app.AppState, button int, down bool, x f64, y f64) {
	win := ui.bounds()
	w := math.max(960.0, win.width)
	h := math.max(640.0, win.height)
	top_h := 50.0
	status_h := 30.0
	body_y := top_h + 7.0
	body_h := math.max(300.0, h - top_h - status_h - 15.0)
	side_w := math.max(150.0, math.min(360.0, state.side_w))
	insp_w := math.max(220.0, math.min(460.0, state.insp_w))
	center_x := side_w + 14.0
	center_w := math.max(400.0, w - side_w - insp_w - 28.0)

	// Right-click opens an area-aware floating context menu (only in valid regions)
	if button == 1 && down {
		if state.modal == .none {
			if !open_ctx_menu_at(mut state, x, y, w, h, body_y, body_h, side_w, insp_w, center_x, center_w) {
				state.close_context_menu()
			}
			ui.refresh()
		}
		return
	}

	// Left press starts splitter dragging if over any divider handle
	if button == 0 && down {
		if math.abs(x - (side_w + 11.0)) <= 6.0 && y >= body_y && y <= body_y + body_h {
			state.drag_split = 'side'
			return
		}
		if math.abs(x - (w - insp_w - 11.0)) <= 6.0 && y >= body_y && y <= body_y + body_h {
			state.drag_split = 'insp'
			return
		}
		if state.mode == .browser && x >= center_x && x <= center_x + center_w && y >= body_y + 32.0 && y <= body_y + body_h {
			dock_h := if state.show_bottom_dock && body_h > 440 {
				math.max(116.0, math.min(320.0, state.dock_h))
			} else {
				0.0
			}
			gap := 7.0
			left_w := browser_left_width(center_w, math.max(0.25, math.min(0.75, state.pane_split)))
			pane_split_x := center_x + left_w + gap / 2.0
			dock_split_y := body_y + body_h - dock_h - gap / 2.0
			if dock_h > 0 && math.abs(y - dock_split_y) <= 6.0 {
				state.drag_split = 'dock'
				return
			}
			if math.abs(x - pane_split_x) <= 6.0 && y < dock_split_y {
				state.drag_split = 'pane'
				return
			}
		}
		now := time.ticks()
		state.double_click = (now - state.last_click_ms) <= 450 && math.abs(x - state.last_click_x) <= 6.0 &&
			math.abs(y - state.last_click_y) <= 6.0
		state.last_click_ms = now
		state.last_click_x = x
		state.last_click_y = y
	}

	// Left release ends splitter drag and persists layout widths
	if button == 0 && !down && state.drag_split.len > 0 {
		state.end_splitter_drag()
		ui.refresh()
	}
}

// handle_pointer_move smoothly updates active splitter drag dimensions.
pub fn handle_pointer_move(mut state app.AppState, x f64, y f64) {
	if state.drag_split.len == 0 {
		return
	}
	win := ui.bounds()
	state.update_splitter_drag(x, y, math.max(960.0, win.width), math.max(640.0, win.height))
	ui.request_refresh()
}

// handle_key_event wires keyboard-first navigation & global shortcuts (§1.1).
pub fn handle_key_event(mut state app.AppState, ev ui.KeyEvent) {
	if ev.code == .escape {
		if state.ctx_open {
			ui.consume_key()
			state.close_context_menu()
			ui.refresh()
			return
		}
		if state.modal != .none {
			ui.consume_key()
			state.close_modal()
			ui.refresh()
			return
		}
		if state.mode == .spatial && state.spatial_filter.len > 0 {
			ui.consume_key()
			state.spatial_filter = ''
			state.spatial_page = 0
			ui.refresh()
			return
		}
		if state.selected_count() > 0 {
			ui.consume_key()
			state.clear_selection()
			ui.refresh()
			return
		}
	}

	if ev.ctrl || ev.cmd {
		match ev.code {
			.a {
				if state.modal == .none {
					ui.consume_key()
					state.select_all_active()
					ui.refresh()
					return
				}
			}
			.k {
				ui.consume_key()
				if state.modal == .command_palette {
					state.close_modal()
				} else {
					state.open_palette()
				}
				ui.refresh()
				return
			}
			.z {
				ui.consume_key()
				if ev.shift {
					state.redo_last_op()
				} else {
					state.undo_last_op()
				}
				ui.refresh()
				return
			}
			.y { ui.consume_key(); state.redo_last_op(); ui.refresh(); return }
			.t { ui.consume_key(); state.new_tab(); ui.refresh(); return }
			.w {
				if state.modal == .none {
					ui.consume_key()
					state.close_tab(state.active_tab_idx)
					ui.refresh()
					return
				}
			}
			.tab {
				ui.consume_key()
				state.cycle_tab(if ev.shift { -1 } else { 1 })
				ui.refresh()
				return
			}
			.i {
				if state.modal == .none {
					ui.consume_key()
					state.invert_selection()
					ui.refresh()
					return
				}
			}
			.b {
				if state.modal == .none {
					ui.consume_key()
					state.toggle_flat_view()
					ui.refresh()
					return
				}
			}
			.d {
				if state.modal == .none {
					ui.consume_key()
					state.pin_path(state.active_pane_ref().path)
					state.push_toast('PINNED FOLDER', 'yellow')
					ui.refresh()
					return
				}
			}
			.equal {
				if state.modal == .none {
					ui.consume_key()
					state.mirror_pane_to_other()
					ui.refresh()
					return
				}
			}
			.g { ui.consume_key(); state.toggle_view_mode(state.active_pane); ui.refresh(); return }
			.h {
				ui.consume_key()
				state.show_hidden = !state.show_hidden
				state.apply_filter(.left)
				state.apply_filter(.right)
				state.persist_config()
				ui.refresh()
				return
			}
			.r { ui.consume_key(); state.reload_both(); ui.refresh(); return }
			.c {
				if state.modal == .none {
					ui.consume_key()
					state.clip_copy_selected()
					ui.refresh()
					return
				}
			}
			.x {
				if state.modal == .none {
					ui.consume_key()
					state.clip_cut_selected()
					ui.refresh()
					return
				}
			}
			.v {
				if state.modal == .none {
					ui.consume_key()
					state.clip_paste_into(state.active_pane_ref().path)
					ui.refresh()
					return
				}
			}
			.l {
				if state.modal == .none {
					ui.consume_key()
					state.open_goto_path_modal()
					ui.refresh()
					return
				}
			}
			.p {
				if state.modal == .none {
					ui.consume_key()
					state.open_recent_dirs_modal()
					ui.refresh()
					return
				}
			}
			.f {
				if state.modal == .none {
					ui.consume_key()
					if state.mode == .search {
						ui.focus('global_search_input')
					} else {
						state.set_mode(.browser)
						fid := if state.active_pane == .left { 'left_filter' } else { 'right_filter' }
						ui.focus(fid)
					}
					ui.refresh()
					return
				}
			}
			.s {
				if ev.shift && state.modal == .none {
					ui.consume_key()
					state.swap_panes()
					ui.refresh()
					return
				}
			}
			._1 { ui.consume_key(); state.set_mode(.browser); ui.refresh(); return }
			._2 { ui.consume_key(); state.set_mode(.spatial); ui.refresh(); return }
			._3 { ui.consume_key(); state.set_mode(.graph); ui.refresh(); return }
			._4 { ui.consume_key(); state.set_mode(.search); ui.refresh(); return }
			._5 { ui.consume_key(); state.set_mode(.operations); ui.refresh(); return }
			._6 { ui.consume_key(); state.set_mode(.plugins); ui.refresh(); return }
			._7 { ui.consume_key(); state.set_mode(.compare); ui.refresh(); return }
			else {}
		}
	}

	if ev.alt && !ev.ctrl && !ev.cmd && state.modal == .none {
		match ev.code {
			.left { ui.consume_key(); state.go_back(state.active_pane); ui.refresh(); return }
			.right { ui.consume_key(); state.go_forward(state.active_pane); ui.refresh(); return }
			.up { ui.consume_key(); state.go_up(state.active_pane); ui.refresh(); return }
			.enter { ui.consume_key(); state.open_selected_properties(); ui.refresh(); return }
			else {}
		}
	}
	if ev.shift && !ev.ctrl && !ev.alt && state.modal == .none && state.mode == .browser {
		if ev.code == .e {
			ui.consume_key()
			state.select_same_ext()
			ui.refresh()
			return
		}
	}
	if state.modal != .none {
		return
	}

	if state.mode == .search {
		match ev.code {
			.page_up { ui.consume_key(); clamp_prev_search_page(mut state); ui.refresh(); return }
			.page_down { ui.consume_key(); clamp_next_search_page(mut state); ui.refresh(); return }
			else {}
		}
	}
	if state.mode == .graph && state.graph_view == 'git' {
		match ev.code {
			.page_up {
				ui.consume_key()
				if state.git_commit_page > 0 {
					state.git_commit_page--
					request_git_stats_current(mut state)
				}
				ui.refresh()
				return
			}
			.page_down {
				ui.consume_key()
				clamp_next_git_commit_page(mut state)
				request_git_stats_current(mut state)
				ui.refresh()
				return
			}
			.up {
				ui.consume_key()
				state.move_git_commit(-1)
				sync_git_commit_page(mut state)
				request_git_stats_current(mut state)
				ui.refresh()
				return
			}
			.down {
				ui.consume_key()
				state.move_git_commit(1)
				sync_git_commit_page(mut state)
				request_git_stats_current(mut state)
				ui.refresh()
				return
			}
			.enter {
				ui.consume_key()
				if state.git_selected_status >= 0 && state.git_selected_status < state.git_snapshot.status_entries.len {
					se := state.git_snapshot.status_entries[state.git_selected_status]
					state.open_external_path('${state.git_snapshot.repo_root}/${se.path}')
				} else if state.git_selected_commit.len == 0 && state.git_snapshot.commits.len > 0 {
					state.move_git_commit(1)
					sync_git_commit_page(mut state)
				}
				ui.refresh()
				return
			}
			else {}
		}
	}
	if state.mode == .compare {
		match ev.code {
			.page_up {
				ui.consume_key()
				if state.compare_page > 0 {
					state.compare_page--
				}
				ui.refresh()
				return
			}
			.page_down { ui.consume_key(); clamp_next_compare_page(mut state); ui.refresh(); return }
			else {}
		}
	}
	// Inline type-to-filter ONLY on the SPATIAL tab (Tab escalates to recursive SEARCH).
	if state.mode == .spatial && !state.ctx_open && !ev.ctrl && !ev.alt && !ev.cmd {
		if state.spatial_filter.len > 0 {
			match ev.code {
				.backspace {
					ui.consume_key()
					state.spatial_filter = state.spatial_filter[..state.spatial_filter.len - 1]
					state.spatial_page = 0
					ui.refresh()
					return
				}
				.tab {
					ui.consume_key()
					state.escalate_spatial_search()
					ui.focus('global_search_input')
					ui.refresh()
					return
				}
				.enter {
					ui.consume_key()
					matches := state.spatial_ranked_entries()
					if matches.len > 0 {
						state.select_path_in_active_pane(matches[0].path)
						state.activate_selected(state.active_pane)
					}
					ui.refresh()
					return
				}
				.space {
					ui.consume_key()
					state.spatial_filter += ' '
					state.spatial_page = 0
					ui.refresh()
					return
				}
				else {}
			}
		}
		ch := spatial_filter_char(ev)
		if ch.len > 0 {
			ui.consume_key()
			state.spatial_filter += ch
			state.spatial_page = 0
			ui.refresh()
			return
		}
	}
	rows, cols := active_pane_layout(state)
	grid := state.active_pane_ref().view_mode == .grid
	step := if grid { cols } else { 1 }
	page_step := rows * step
	sp_cols, _, sp_page_size := spatial_grid_layout(state)
	match ev.code {
		.left {
			if state.mode == .spatial {
				ui.consume_key()
				state.move_spatial_selection(-1, sp_page_size)
			} else if grid {
				ui.consume_key()
				state.move_selection(-1, rows, cols)
			} else {
				return
			}
		}
		.right {
			if state.mode == .spatial {
				ui.consume_key()
				state.move_spatial_selection(1, sp_page_size)
			} else if grid {
				ui.consume_key()
				state.move_selection(1, rows, cols)
			} else {
				return
			}
		}
		.up {
			ui.consume_key()
			if state.mode == .spatial {
				state.move_spatial_selection(-sp_cols, sp_page_size)
			} else {
				state.move_selection(-step, rows, cols)
			}
		}
		.down {
			ui.consume_key()
			if state.mode == .spatial {
				state.move_spatial_selection(sp_cols, sp_page_size)
			} else {
				state.move_selection(step, rows, cols)
			}
		}
		.page_up {
			ui.consume_key()
			if state.mode == .spatial {
				if state.spatial_page > 0 {
					state.spatial_page--
				}
			} else {
				state.move_selection(-page_step, rows, cols)
			}
		}
		.page_down {
			ui.consume_key()
			if state.mode == .spatial {
				clamp_next_spatial_page(mut state)
			} else {
				state.move_selection(page_step, rows, cols)
			}
		}
		.enter {
			ui.consume_key()
			if state.mode == .search {
				if state.search_sel >= 0 && state.search_sel < state.search_results.len {
					state.open_search_hit(state.search_sel)
				}
			} else if state.mode == .compare {
				if state.compare_selected >= 0 && state.compare_selected < state.compare_rows.len {
					state.compare_open(state.compare_selected)
				}
			} else {
				state.activate_selected(state.active_pane)
			}
		}
		.space {
			ui.consume_key()
			if state.mode == .browser || state.mode == .spatial {
				if sel := state.active_pane_ref().selected_entry() {
					state.toggle_select_path(sel.path)
					if sel.kind == .dir {
						state.calc_selected_dir_size()
					}
				}
			}
		}
		.home {
			ui.consume_key()
			if state.mode == .spatial {
				state.move_spatial_selection(-999999, sp_page_size)
			} else if state.mode == .browser {
				state.move_selection(-999999, rows, cols)
			}
		}
		.end {
			ui.consume_key()
			if state.mode == .spatial {
				state.move_spatial_selection(999999, sp_page_size)
			} else if state.mode == .browser {
				state.move_selection(999999, rows, cols)
			}
		}
		.delete {
			ui.consume_key()
			state.delete_selected_now()
		}
		.backspace { ui.consume_key(); state.go_up(state.active_pane) }
		.tab {
			ui.consume_key()
			state.focus_pane(if state.active_pane == .left { .right } else { .left })
		}
		.f1 { ui.consume_key(); state.modal = .shortcuts }
		.f2 { ui.consume_key(); state.open_rename_modal() }
		.f5 { ui.consume_key(); state.enqueue_copy_to_other() }
		.f6 { ui.consume_key(); state.enqueue_move_to_other() }
		.f7 { ui.consume_key(); state.open_new_folder_modal() }
		.f8 { ui.consume_key(); state.enqueue_delete_selected() }
		else { return }
	}
	ui.refresh()
}

fn spatial_filter_char(ev ui.KeyEvent) string {
	code := int(ev.code)
	if code >= int(ui.KeyCode.a) && code <= int(ui.KeyCode.z) {
		return u8(code + 32).ascii_str()
	}
	if code >= int(ui.KeyCode._0) && code <= int(ui.KeyCode._9) {
		return u8(code).ascii_str()
	}
	return match ev.code {
		.period { '.' }
		.minus { if ev.shift { '_' } else { '-' } }
		else { '' }
	}
}
