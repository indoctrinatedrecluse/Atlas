module ui_shell

import math
import ui
import domain
import app

// build_shell constructs the root ATLAS window element tree.
pub fn build_shell(state &app.AppState) ui.Element {
	win := ui.bounds()
	w := math.max(960.0, win.width)
	h := math.max(640.0, win.height)
	p := make_palette(state.high_contrast, state.reduced_effects)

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
	if state.modal != .none {
		children << build_modal_overlay(state, w, h, p)
	}

	return ui.screen(p.bg_root, children)
}

fn build_topbar(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	mut kids := [
		ui.view('topbar_accent', ui.rect(0, h - 2, w, 2), box_gradient(p.yellow, p.cyan, 0, 0, p.cyan, 0, p.effects), []ui.Element{}),
		ui.view('brand_box', ui.rect(10, 6, 162, 36), box_glow(p.bg_panel, p.yellow, 5, 1, p.yellow, 0.28, p.effects), [
			if state.icon_path.len > 0 {
				ui.image('brand_logo', state.icon_path, ui.rect(6, 4, 28, 28))
			} else {
				atlas_logo_mark('brand_logo', ui.rect(8, 7, 22, 22), p)
			},
			ui.label('brand_title', 'ATLAS', ui.rect(39, 4, 116, 17), ui.TextStyle{
				color: p.yellow
				size:  14
				bold:  true
			}),
			ui.label('brand_sub', 'NEXT-GEN FILE MANAGER', ui.rect(39, 21, 118, 10), ui.TextStyle{
				color: p.cyan
				size:  7
				bold:  true
			}),
		]),
	]

	mut tx := 178.0
	for m in domain.all_modes {
		active := state.mode == m
		lbl := if m == .operations && state.engine.pending_count() > 0 {
			'OPS (${state.engine.pending_count()})'
		} else {
			m.label()
		}
		tw := if m == .operations { 112.0 } else if m == .browser { 96.0 } else { 90.0 }
		fg := if active { p.on_accent } else { p.ink_muted }
		icon_c := if active { p.on_accent } else { p.cyan }
		kids << ui.button_view(m.id(), ui.rect(tx, 10, tw, 29), box_glow(if active { p.yellow } else { p.bg_panel }, if active { p.yellow } else { p.border }, 4, 1, p.yellow, 0.34, p.effects && active), [
			mode_icon('${m.id()}_ico', m, ui.rect(7, 7, 15, 15), icon_c),
			ui.label('${m.id()}_lbl', lbl, ui.rect(25, 6, tw - 29, 17), ui.TextStyle{
				color:       fg
				size:        9
				font_family: mono_font
				bold:        true
			}),
		])
		tx += tw + 5.0
	}

	// Live telemetry pills (matches Mockup 4 bottom header!)
	if w >= 1260 {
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
			ui.button('insp_qa_tag', '+TAG', ui.rect(10, 71, 44, 18), box_bordered(p.bg_panel_alt, p.magenta, 3, 1), ui.TextStyle{
				color:       p.magenta
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_ren', 'REN', ui.rect(58, 71, 40, 18), box_bordered(p.bg_panel_alt, p.cyan, 3, 1), ui.TextStyle{
				color:       p.cyan
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_cpy', 'CPY', ui.rect(102, 71, 40, 18), box_bordered(p.bg_panel_alt, p.yellow, 3, 1), ui.TextStyle{
				color:       p.yellow
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_del', 'DEL', ui.rect(146, 71, 40, 18), box_bordered(p.bg_panel_alt, p.red, 3, 1), ui.TextStyle{
				color:       p.red
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_hash_btn', 'SHA', ui.rect(190, 71, 42, 18), box_bordered(p.bg_panel_alt, p.green, 3, 1), ui.TextStyle{
				color:       p.green
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_open', 'OPEN', ui.rect(10, 93, 42, 18), box_bordered(p.bg_panel_alt, p.yellow, 3, 1), ui.TextStyle{
				color:       p.yellow
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_code', 'CODE', ui.rect(56, 93, 42, 18), box_bordered(p.bg_panel_alt, p.cyan, 3, 1), ui.TextStyle{
				color:       p.cyan
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('insp_qa_expl', 'EXPL', ui.rect(102, 93, 42, 18), box_bordered(p.bg_panel_alt, p.ink_muted, 3, 1), ui.TextStyle{
				color:       p.ink_muted
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		]
		if is_arc {
			hero_kids << ui.button('insp_qa_ext', 'EXT', ui.rect(148, 93, 40, 18), box_bordered(p.bg_panel_alt, p.green, 3, 1), ui.TextStyle{
				color:       p.green
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			})
			hero_kids << ui.button('insp_qa_ext_other', 'EXT->', ui.rect(192, 93, 44, 18), box_bordered(p.bg_panel_alt, p.green, 3, 1), ui.TextStyle{
				color:       p.green
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			})
		} else {
			hero_kids << ui.button('insp_qa_zip', 'ZIP', ui.rect(148, 93, 40, 18), box_bordered(p.bg_panel_alt, p.amber, 3, 1), ui.TextStyle{
				color:       p.amber
				size:        7
				font_family: mono_font
				bold:        true
				align:       .center
			})
			hero_kids << ui.button('insp_qa_dup', 'DUP', ui.rect(192, 93, 44, 18), box_bordered(p.bg_panel_alt, p.magenta, 3, 1), ui.TextStyle{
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
					ry += 32.0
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
						kids << ui.label('insp_bd_l_${cat}', lbl_name, ui.rect(120, ly, 92, 14), ui.TextStyle{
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
				if state.preview_img_path.len > 0 {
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
				} else if domain.is_text_ext(state.preview_ext) || state.preview_ext in ['v', 'vml', 'py', 'js', 'ts', 'json', 'toml', 'md', 'sql', 'c', 'h', 'go', 'rs'] {
					kids << build_syntax_preview('insp_syntax', state.preview_text, state.preview_ext, ui.rect(10, 162, frame.width - 20, math.max(100.0, frame.height - 174)), p)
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
				kids << ui.label('insp_info_body', 'Ctrl+K      Command palette\nCtrl+A      Select all\nCtrl+T      New workspace tab\nCtrl+G      Toggle Grid / List\nCtrl+1..6   Switch mode tab\nCtrl+Z / Y  Undo / Redo\nCtrl+H      Toggle dotfiles\nCtrl+R      Refresh both panes\nRight-Click Context menu\nUp / Down   Move selection\nEnter       Open / browse archive\nBackspace   Parent directory\nTab         Switch pane (L/R)\nF2          Rename selected\nF5          Copy -> other (batch)\nF6          Move -> other (batch)\nF7          New folder\nF8          Queue delete\nEsc         Close menu / dialog\n\nDrag dividers to resize panes.\nDrag files from Explorer to open.', ui.rect(12, 184, frame.width - 24, sc_h), ui.TextStyle{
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

	dw := 420.0
	dh := 148.0
	dx := (w - dw) / 2.0
	dy := (h - dh) / 2.0
	title := match state.modal {
		.new_folder { 'NEW FOLDER' }
		.new_file { 'NEW EMPTY FILE' }
		.rename { 'RENAME ITEM' }
		.batch_rename { 'BATCH RENAME PATTERN' }
		.add_tag { 'ADD TAG' }
		else { 'DIALOG' }
	}
	accent := match state.modal {
		.new_folder { p.green }
		.new_file { p.cyan }
		.rename { p.cyan }
		.batch_rename { p.yellow }
		.add_tag { p.magenta }
		else { p.yellow }
	}
	placeholder := match state.modal {
		.new_folder { 'Enter folder name...' }
		.new_file { 'e.g. notes.txt, script.v...' }
		.rename { 'Enter new name...' }
		.batch_rename { 'e.g. shot_{n} or {name}_v2' }
		.add_tag { 'e.g. hero, wip, archive...' }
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
	return ui.view('statusbar', frame, ui.BoxStyle{
		bg:           p.bg_surface
		border_color: p.border
		border_top:   1
	}, [
		sparkline_bars('st_spark_cpu', ui.rect(10, 7, 56, 15), state.telemetry.cpu_history, p.cyan, p.bg_panel_alt),
		ui.label('st_msg', state.status, ui.rect(76, 6, math.max(160.0, frame.width - 470), 16), ui.TextStyle{
			color:       p.ink_muted
			size:        9
			font_family: mono_font
		}),
		ui.label('st_cpu', 'CPU ${state.telemetry.cpu_pct}%', ui.rect(frame.width - 376, 6, 56, 16), ui.TextStyle{
			color:       p.cyan
			size:        9
			font_family: mono_font
			bold:        true
			align:       .right
		}),
		sparkline_bars('st_spark_ram', ui.rect(frame.width - 314, 7, 46, 15), state.telemetry.ram_history, p.green, p.bg_panel_alt),
		ui.label('st_ram', 'RAM ${state.telemetry.ram_pct}%', ui.rect(frame.width - 262, 6, 58, 16), ui.TextStyle{
			color:       p.green
			size:        9
			font_family: mono_font
			bold:        true
			align:       .right
		}),
		ui.label('st_right', '${hidden_flag} · P:${if state.active_pane == .left { 'L' } else { 'R' }} · ${worker_flag}', ui.rect(frame.width - 196, 6, 184, 16), ui.TextStyle{
			color:       p.yellow
			size:        9
			font_family: mono_font
			bold:        true
			align:       .right
		}),
	])
}

// handle_event dispatches every UI interaction cleanly back to AppState.
pub fn handle_event(mut state app.AppState, id string) {
	match id {
		'mode_browser' { state.mode = .browser }
		'mode_spatial' { state.mode = .spatial }
		'mode_graph' { state.mode = .graph }
		'mode_search' { state.mode = .search }
		'mode_operations' { state.mode = .operations }
		'mode_plugins' { state.mode = .plugins }
		'open_palette' { state.open_palette() }
		'modal_close' { state.close_modal() }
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
		'insp_hash_btn' { state.compute_selected_hash(); state.inspector_tab = .inspector }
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
		// Context menu actions
		'ctx_dismiss' { state.close_context_menu() }
		'ctx_open' { state.close_context_menu(); state.activate_selected(state.active_pane) }
		'ctx_open_default' { state.close_context_menu(); state.open_selected_default() }
		'ctx_open_with' { state.close_context_menu(); state.open_selected_with() }
		'ctx_open_vscode' { state.close_context_menu(); state.open_selected_vscode() }
		'ctx_reveal' { state.close_context_menu(); state.reveal_selected_explorer(false) }
		'ctx_reveal_dir' { state.close_context_menu(); state.reveal_selected_explorer(true) }
		'ctx_term' { state.close_context_menu(); state.launch_terminal() }
		'ctx_term_sel' { state.close_context_menu(); state.launch_terminal_at_context() }
		'ctx_copy_other' { state.close_context_menu(); state.batch_enqueue_copy() }
		'ctx_move_other' { state.close_context_menu(); state.batch_enqueue_move() }
		'ctx_duplicate' { state.close_context_menu(); state.duplicate_selected_here() }
		'ctx_zip' { state.close_context_menu(); state.compress_selected_to_zip() }
		'ctx_extract_here' { state.close_context_menu(); state.extract_selected_archive(false) }
		'ctx_extract_other' { state.close_context_menu(); state.extract_selected_archive(true) }
		'ctx_rename' { state.close_context_menu(); state.open_rename_modal() }
		'ctx_batch_rename' { state.close_context_menu(); state.open_batch_rename_modal() }
		'ctx_copy_path' {
			state.close_context_menu()
			if sel := state.active_pane_ref().selected_entry() {
				ui.set_clipboard_text(sel.path)
				state.status = 'Copied path to clipboard: ${sel.path}'
			}
		}
		'ctx_copy_name' {
			state.close_context_menu()
			if sel := state.active_pane_ref().selected_entry() {
				ui.set_clipboard_text(sel.name)
				state.status = 'Copied name to clipboard: ${sel.name}'
			}
		}
		'ctx_add_tag' { state.close_context_menu(); state.open_add_tag_modal() }
		'ctx_hash' { state.close_context_menu(); state.compute_selected_hash(); state.inspector_tab = .inspector }
		'ctx_pin' { state.close_context_menu(); state.pin_current_dir(state.active_pane) }
		'ctx_delete' { state.close_context_menu(); state.batch_enqueue_delete() }
		'ctx_mkdir' { state.close_context_menu(); state.open_new_folder_modal() }
		'ctx_newfile' { state.close_context_menu(); state.open_new_file_modal() }
		'ctx_select_all' { state.close_context_menu(); state.select_all_active() }
		'ctx_refresh' { state.close_context_menu(); state.navigate(state.active_pane, state.active_pane_ref().path, false) }
		'ops_run_all' { state.run_queue() }
		'ops_undo', 'tl_undo_0' { state.undo_last_op() }
		'ops_redo', 'tl_redo_0' { state.redo_last_op() }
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
		'sp_prev' {
			if state.spatial_page > 0 {
				state.spatial_page--
			}
		}
		'sp_next' {
			clamp_next_spatial_page(mut state)
		}
		'left_back' { state.go_back(.left) }
		'right_back' { state.go_back(.right) }
		'left_up' { state.go_up(.left) }
		'right_up' { state.go_up(.right) }
		'left_focus' { state.active_pane = .left; state.refresh_graph_edges(); state.refresh_preview() }
		'right_focus' { state.active_pane = .right; state.refresh_graph_edges(); state.refresh_preview() }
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
	ui.refresh()
}

fn run_palette_command(mut state app.AppState, cmd_id string) {
	state.close_modal()
	match cmd_id {
		'cmd_mode_browser' { state.mode = .browser }
		'cmd_mode_spatial' { state.mode = .spatial }
		'cmd_mode_graph' { state.mode = .graph }
		'cmd_mode_search' { state.mode = .search }
		'cmd_mode_operations' { state.mode = .operations }
		'cmd_mode_plugins' { state.mode = .plugins }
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
		'cmd_hash' { state.compute_selected_hash(); state.inspector_tab = .inspector }
		'cmd_index_now' { state.rebuild_index(); state.mode = .search }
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
	if id.starts_with('pal_cmd_') {
		run_palette_command(mut state, id[8..])
	} else if id.starts_with('tab_sel_') {
		state.switch_tab(id[8..].int())
	} else if id.starts_with('tab_cls_') {
		state.close_tab(id[8..].int())
	} else if id.starts_with('sb_tag_') {
		state.set_tag_filter(id[7..])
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
		if state.active_pane == .left && state.left.selected_idx == idx {
			state.activate_selected(.left)
		} else {
			state.select_row(.left, idx)
		}
	} else if id.starts_with('right_row_') {
		idx := id[10..].int()
		if state.active_pane == .right && state.right.selected_idx == idx {
			state.activate_selected(.right)
		} else {
			state.select_row(.right, idx)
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
			state.select_by_path(ranked[idx].path)
		}
	} else if id.starts_with('spatial_tile_') {
		idx := id[13..].int()
		pane := state.active_pane_ref()
		ranked := pane.cached_top_ranked
		if idx >= 0 && idx < ranked.len {
			target := ranked[idx]
			if target.path == pane.selected_path && target.kind == .dir {
				state.navigate(state.active_pane, target.path, true)
			} else {
				state.select_by_path(target.path)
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
		}
	} else if id.starts_with('search_hit_') {
		idx := id[11..].int()
		if idx >= 0 && idx < state.search_results.len {
			hit := state.search_results[idx]
			parent := if hit.kind == .dir { hit.path } else { domain.parent_path(hit.path) }
			state.navigate(state.active_pane, parent, true)
			state.select_by_path(hit.path)
			state.mode = .browser
		}
	} else if id.starts_with('ops_cancel_') {
		job_id := id[11..].int()
		if state.engine.cancel(job_id) {
			state.status = 'Cancelled operation #${job_id}.'
		}
	} else if id.starts_with('saved_q_') {
		idx := id[8..].int()
		if idx >= 0 && idx < state.saved_searches.len {
			state.run_search_with_facets(state.saved_searches[idx])
		}
	} else if id.starts_with('plugin_toggle_') {
		state.toggle_plugin(id[14..])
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
			pw := if id == 'left_scroll' { (center_w - 7.0) * split } else { (center_w - 7.0) * (1.0 - split) }
			cols := math.max(2, int((pw - 8.0) / 106.0))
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

fn clamp_next_spatial_page(mut state app.AppState) {
	win := ui.bounds()
	w := math.max(960.0, win.width)
	h := math.max(640.0, win.height)
	side_w := math.max(150.0, math.min(360.0, state.side_w))
	insp_w := math.max(220.0, math.min(460.0, state.insp_w))
	center_w := math.max(400.0, w - side_w - insp_w - 28.0)
	body_h := math.max(300.0, h - 50.0 - 30.0 - 15.0)
	stage_h := math.max(140.0, body_h - 62.0 - 28.0 - 96.0 - 12.0)
	cols := if center_w >= 820 { 4 } else { 3 }
	rows := math.max(1, math.min(4, int(stage_h / 90.0)))
	page_size := cols * rows
	total_n := state.active_pane_ref().cached_top_ranked.len
	total_pages := math.max(1, (total_n + page_size - 1) / page_size)
	if state.spatial_page + 1 < total_pages {
		state.spatial_page++
	}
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

	// Right-click opens feature-rich floating context menu
	if button == 1 && down && state.modal == .none {
		if x >= center_x && x <= center_x + center_w && y >= body_y && y <= body_y + body_h && state.mode == .browser {
			tab_bar_h := 28.0
			gap := 7.0
			dock_h := if state.show_bottom_dock && body_h > 440 {
				math.max(116.0, math.min(320.0, state.dock_h))
			} else {
				0.0
			}
			pane_split_x := center_x + (center_w - gap) * math.max(0.25, math.min(0.75, state.pane_split))
			state.active_pane = if x < pane_split_x { .left } else { .right }
			// Auto-focus the list row or grid card under the right-click pointer
			pane := state.active_pane_ref()
			pane_x := if state.active_pane == .left { center_x } else { pane_split_x + gap }
			pane_w := if state.active_pane == .left {
				pane_split_x - center_x
			} else {
				(center_x + center_w) - (pane_split_x + gap)
			}
			row_top := body_y + tab_bar_h + 4.0 + 34.0 + 30.0 + (if pane.view_mode == .list { 23.0 } else { 0.0 })
			row_bot := body_y + body_h - dock_h - (if dock_h > 0 { gap } else { 0.0 }) - 24.0
			if y >= row_top && y <= row_bot {
				if pane.view_mode == .list {
					row_h := if state.density == .compact { 26.0 } else { 33.0 }
					idx := pane.scroll_offset + int((y - row_top) / row_h)
					if idx >= 0 && idx < pane.filtered.len {
						state.select_row(state.active_pane, idx)
					}
				} else {
					pad := 8.0
					ggap := 8.0
					cols := math.max(2, int((pane_w - pad * 2.0 + ggap) / 106.0))
					card_w := math.max(82.0, (pane_w - pad * 2.0 - ggap * f64(cols - 1)) / f64(cols))
					card_h := 94.0
					lx := x - pane_x - pad
					ly := y - row_top - pad
					if lx >= 0 && ly >= 0 {
						col := int(lx / (card_w + ggap))
						row := int(ly / (card_h + ggap))
						if col >= 0 && col < cols && row >= 0 {
							idx := pane.scroll_offset + row * cols + col
							if idx >= 0 && idx < pane.filtered.len {
								state.select_row(state.active_pane, idx)
							}
						}
					}
				}
			}
		}
		state.open_context_menu(x, y)
		ui.refresh()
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
			pane_split_x := center_x + (center_w - gap) * math.max(0.25, math.min(0.75, state.pane_split)) + gap / 2.0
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
			._1 { ui.consume_key(); state.mode = .browser; ui.refresh(); return }
			._2 { ui.consume_key(); state.mode = .spatial; ui.refresh(); return }
			._3 { ui.consume_key(); state.mode = .graph; ui.refresh(); return }
			._4 { ui.consume_key(); state.mode = .search; ui.refresh(); return }
			._5 { ui.consume_key(); state.mode = .operations; ui.refresh(); return }
			._6 { ui.consume_key(); state.mode = .plugins; ui.refresh(); return }
			else {}
		}
	}

	if state.modal != .none {
		return
	}

	match ev.code {
		.up { ui.consume_key(); state.move_selection(-1, 14) }
		.down { ui.consume_key(); state.move_selection(1, 14) }
		.page_up {
			ui.consume_key()
			if state.mode == .spatial {
				if state.spatial_page > 0 {
					state.spatial_page--
				}
			} else {
				state.move_selection(-10, 14)
			}
		}
		.page_down {
			ui.consume_key()
			if state.mode == .spatial {
				clamp_next_spatial_page(mut state)
			} else {
				state.move_selection(10, 14)
			}
		}
		.enter { ui.consume_key(); state.activate_selected(state.active_pane) }
		.backspace { ui.consume_key(); state.go_up(state.active_pane) }
		.tab {
			ui.consume_key()
			state.active_pane = if state.active_pane == .left { .right } else { .left }
			state.refresh_graph_edges()
			state.refresh_preview()
		}
		.f2 { ui.consume_key(); state.open_rename_modal() }
		.f5 { ui.consume_key(); state.enqueue_copy_to_other() }
		.f6 { ui.consume_key(); state.enqueue_move_to_other() }
		.f7 { ui.consume_key(); state.open_new_folder_modal() }
		.f8 { ui.consume_key(); state.enqueue_delete_selected() }
		else { return }
	}
	ui.refresh()
}
