module ui_shell

import math
import ui
import domain
import app

// build_spatial_mode renders the Page 4 (top) Spatial Workspace vision:
// Balanced, readable glowing 3D cluster cards (never crushing small folders to 6px slivers!)
// paired with a true linear-proportional SIZE MAP stacked bar underneath (§3.4).
pub fn build_spatial_mode(state &app.AppState, bounds ui.Rect, p Palette) ui.Element {
	pane := state.active_pane_ref()
	header_h := 50.0
	map_bar_h := 96.0

	// Use cached ranked list filtered live by Spatial type-to-filter (zero per-frame sort!).
	ranked := state.spatial_ranked_entries()
	mut total_bytes := i64(0)
	mut max_bytes := i64(0)
	for e in ranked {
		total_bytes += e.size
		if e.size > max_bytes {
			max_bytes = e.size
		}
	}

	sel_count := state.active_selected_count()
	sel_badge := if sel_count > 0 { ' · ${sel_count} SEL' } else { '' }
	status_lbl := if state.scanning_active {
		'SCANNING...${sel_badge}'
	} else {
		'${ranked.len} ITEMS · ${domain.format_bytes(total_bytes)}${sel_badge}'
	}

	sp_narrow := bounds.width < 560.0
	sp_open_w := if sp_narrow { 66.0 } else { 78.0 }
	sp_up_w := if sp_narrow { 38.0 } else { 68.0 }
	sp_rs_w := if sp_narrow { 56.0 } else { 66.0 }
	sp_open_x := bounds.width - 12.0 - sp_open_w
	sp_up_x := sp_open_x - 4.0 - sp_up_w
	sp_rs_x := sp_up_x - 4.0 - sp_rs_w
	sp_hdr_tw := math.max(80.0, sp_rs_x - 8.0 - 36.0)
	sp_title_txt := if sp_narrow {
		text_trunc('SPATIAL WORKSPACE · ${pane.path}', int(sp_hdr_tw / 8.2))
	} else {
		'SPATIAL WORKSPACE · ${text_trunc(pane.path, 34)}'
	}

	mut kids := [
		cyber_grid_floor('sp_grid_floor', ui.rect(0, header_h, bounds.width, bounds.height - header_h), p.cyan),
		ui.view('sp_hdr', ui.rect(1, 1, bounds.width - 2, header_h - 1), box_gradient(p.bg_surface_hi, p.bg_panel, 90, 5, p.border_soft, 0, p.effects), [
			mode_icon('sp_hdr_ico', .spatial, ui.rect(12, 16, 18, 18), p.yellow),
			ui.label('sp_title', sp_title_txt, ui.rect(36, 6, sp_hdr_tw, 19), ui.TextStyle{
				color:       p.yellow
				size:        if sp_narrow { 11 } else { 12 }
				font_family: mono_font
				bold:        true
			}),
			ui.label('sp_stat', status_lbl, ui.rect(36, 26, sp_hdr_tw, 14), ui.TextStyle{
				color:       if state.scanning_active { p.magenta } else { p.cyan }
				size:        8
				font_family: mono_font
				bold:        true
			}),
			ui.button('sp_rescan', 'RESCAN', ui.rect(sp_rs_x, 11, sp_rs_w, 28), box_bordered(p.bg_panel_alt, p.magenta, 4, 1), ui.TextStyle{
				color:       p.magenta
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('sp_up', 'UP', ui.rect(sp_up_x, 11, sp_up_w, 28), box_bordered(p.bg_panel_alt, p.cyan, 4, 1), ui.TextStyle{
				color:       p.cyan
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('sp_open', 'DRILL IN', ui.rect(sp_open_x, 11, sp_open_w, 28), box_glow(p.yellow, p.yellow, 4, 1, p.yellow, 0.25, p.effects), ui.TextStyle{
				color:       p.on_accent
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		]),
	]

	// Balanced 4-column glowing cluster cards with clean pagination across ALL items!
	filter_on := state.spatial_filter.len > 0
	filter_h := if filter_on { 32.0 } else { 0.0 }
	pager_h := 28.0
	stage_y := header_h + 12.0
	stage_h := math.max(120.0, bounds.height - stage_y - filter_h - pager_h - map_bar_h - 12.0)
	pad := 14.0
	gap := 10.0
	cols := if bounds.width >= 820 { 4 } else { 3 }
	rows := math.max(1, math.min(4, int(stage_h / 90.0)))
	page_size := cols * rows
	total_pages := math.max(1, (ranked.len + page_size - 1) / page_size)
	cur_page := math.max(0, math.min(state.spatial_page, total_pages - 1))
	start_idx := cur_page * page_size
	end_idx := math.min(ranked.len, start_idx + page_size)
	card_w := math.max(120.0, (bounds.width - pad * 2.0 - gap * f64(cols - 1)) / f64(cols))
	card_h := math.min(108.0, math.max(72.0, (stage_h - gap * f64(rows - 1)) / f64(rows)))

	for gi := start_idx; gi < end_idx; gi++ {
		e := ranked[gi]
		slot := gi - start_idx
		col := slot % cols
		row := slot / cols
		cx := pad + f64(col) * (card_w + gap)
		cy := stage_y + f64(row) * (card_h + gap)
		sel := e.path == pane.selected_path
		checked := state.selected_paths[e.path]
		accent := if checked { p.cyan } else if sel { p.yellow } else { p.entry_color(e) }
		card_bg := if checked { p.cyan_dim } else if sel { p.yellow_dim } else { tile_color(e, p) }
		scanned, truncated := state.is_dir_scanned(e.path)
		pct := if total_bytes > 0 { int(math.round(f64(e.size) / f64(total_bytes) * 100.0)) } else { 0 }
		bar_ratio := if max_bytes > 0 && e.size > 0 {
			// Gentle square-root visual scale so mid-size folders remain visibly distinct
			math.min(1.0, math.max(0.05, math.sqrt(f64(e.size) / f64(max_bytes))))
		} else {
			0.04
		}
		sz_txt := if e.kind == .dir {
			if !scanned {
				if state.scanning_active { 'scanning…' } else { '—' }
			} else if truncated && e.size > 0 {
				'${domain.format_bytes(e.size)}+'
			} else if e.size > 0 {
				domain.format_bytes(e.size)
			} else if truncated {
				'skipped/sys'
			} else {
				'empty'
			}
		} else {
			domain.format_bytes(e.size)
		}
		sub_txt := if e.kind == .dir {
			if e.item_count > 0 { '${e.item_count} items' } else { 'folder' }
		} else {
			domain.kind_badge(e)
		}

		mut tile_kids := [
			ui.view('sp_c_top_${gi}', ui.rect(0, 0, card_w, 2), box_flat(accent, 1), []ui.Element{}),
			entry_icon('sp_c_ic_${gi}', e, ui.rect(10, 10, 16, 16), accent),
		]
		if checked {
			tile_kids << ui.view('sp_c_chk_${gi}', ui.rect(30, 11, 14, 14), box_flat(p.cyan, 2), [
				ui.label('sp_c_cx_${gi}', 'x', ui.rect(0, 0, 14, 14), ui.TextStyle{ color: p.on_accent, size: 8, font_family: mono_font, bold: true, align: .center }),
			])
		}
		tile_kids << ui.label('sp_c_pct_${gi}', if total_bytes > 0 && e.size > 0 { '${pct}%' } else { '' }, ui.rect(card_w - 46, 10, 36, 15), ui.TextStyle{
			color:       accent
			size:        9
			font_family: mono_font
			bold:        true
			align:       .right
		})
		tile_kids << ui.label('sp_c_nm_${gi}', text_trunc(e.name, 18), ui.rect(10, 31, card_w - 20, 18), ui.TextStyle{
			color: if checked { p.cyan } else if sel { p.yellow } else { p.ink }
			size:  11
			bold:  true
		})
		tile_kids << ui.label('sp_c_sz_${gi}', '${sz_txt} · ${sub_txt}', ui.rect(10, 50, card_w - 20, 14), ui.TextStyle{
			color:       p.ink_muted
			size:        8
			font_family: mono_font
		})
		tile_kids << ui.view('sp_c_tr_${gi}', ui.rect(10, card_h - 14, card_w - 20, 5), box_flat(p.bg_root, 2), [
			ui.view('sp_c_fl_${gi}', ui.rect(0, 0, math.max(3.0, (card_w - 20.0) * bar_ratio), 5), box_flat(accent, 2), []ui.Element{}),
		])

		kids << ui.button_view('spatial_tile_${gi}', ui.rect(cx, cy, card_w, card_h), ui.BoxStyle{
			bg:            card_bg
			radius:        6
			opacity:       if p.effects { 0.80 } else { 1.0 }
			border_color:  accent
			border_left:   if checked || sel { 2.0 } else { 1.2 }
			border_top:    if checked || sel { 2.0 } else { 1.2 }
			border_right:  if checked || sel { 2.0 } else { 1.2 }
			border_bottom: if checked || sel { 2.0 } else { 1.2 }
			shadow:        if p.effects && (checked || sel) { ui.BoxShadow{ color: accent, opacity: 0.32, blur: 12.0 } } else { ui.BoxShadow{} }
		}, tile_kids)
	}

	if ranked.len == 0 {
		empty_msg := if filter_on {
			'No matches for "${state.spatial_filter}" here — press Tab for recursive Search.'
		} else {
			'No entries in this folder to visualize.'
		}
		kids << ui.label('sp_empty', empty_msg, ui.rect(20, 110, bounds.width - 40, 28), ui.TextStyle{
			color: if filter_on { p.yellow } else { p.ink_dim }
			size:  12
			align: .center
		})
	}

	// Neon inline type-to-filter HUD bar (SPATIAL only — Tab escalates to recursive SEARCH!)
	if filter_on {
		fb_y := bounds.height - map_bar_h - pager_h - filter_h - 4.0
		fb_w := bounds.width - 28.0
		esc_w := if bounds.width >= 560.0 { 166.0 } else { 112.0 }
		esc_lbl := if bounds.width >= 560.0 { 'TAB -> RECURSIVE SEARCH' } else { 'TAB -> SEARCH' }
		kids << ui.view('sp_filter_bar', ui.rect(14, fb_y, fb_w, filter_h - 4), box_glow(p.bg_panel, p.cyan, 5, 1, p.cyan, 0.30, p.effects), [
			ui.view('sp_fb_accent', ui.rect(0, 0, 3, filter_h - 4), box_flat(p.yellow, 2), []ui.Element{}),
			ui.label('sp_fb_tag', 'FILTER:', ui.rect(10, 6, 54, 16), ui.TextStyle{
				color:       p.cyan
				size:        9
				font_family: mono_font
				bold:        true
			}),
			ui.label('sp_fb_txt', '${state.spatial_filter}_', ui.rect(64, 5, math.max(60.0, fb_w - esc_w - 172), 18), ui.TextStyle{
				color:       p.yellow
				size:        11
				font_family: mono_font
				bold:        true
			}),
			ui.label('sp_fb_cnt', '${ranked.len} match${if ranked.len == 1 { '' } else { 'es' }}', ui.rect(fb_w - esc_w - 104, 6, 68, 16), ui.TextStyle{
				color:       if ranked.len > 0 { p.green } else { p.red }
				size:        8
				font_family: mono_font
				bold:        true
				align:       .right
			}),
			ui.button('sp_filter_escalate', esc_lbl, ui.rect(fb_w - esc_w - 28, 3, esc_w, 22), box_bordered(p.magenta_dim, p.magenta, 4, 1), ui.TextStyle{
				color:       p.magenta
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('sp_filter_clear', 'x', ui.rect(fb_w - 24, 3, 20, 22), box_bordered(p.bg_panel_alt, p.border, 4, 1), ui.TextStyle{
				color:       p.ink_muted
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		])
	}

	// Neon pagination bar directly beneath the cluster grid (with PgUp / PgDn support!)
	pg_y := bounds.height - map_bar_h - pager_h - 4.0
	can_prev := cur_page > 0
	can_next := cur_page + 1 < total_pages
	shown_range := if ranked.len > 0 { '${start_idx + 1}–${end_idx} of ${ranked.len}' } else { '0 items' }
	kids << ui.view('sp_pager', ui.rect(14, pg_y, bounds.width - 28, pager_h - 4), box_flat_transparent(), [
		ui.button('sp_prev', '< PREV', ui.rect(0, 0, 74, 22), box_bordered(if can_prev { p.bg_panel_alt } else { p.bg_surface }, if can_prev { p.cyan } else { p.border_soft }, 4, 1), ui.TextStyle{
			color:       if can_prev { p.cyan } else { p.ink_dim }
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.label('sp_page_lbl', 'PAGE ${cur_page + 1} / ${total_pages}  ·  ${shown_range}' + if bounds.width >= 680.0 { '  (Ctrl+A/X/C/V · Del · type to filter)' } else if bounds.width >= 560.0 { '  (type to filter · PgUp/PgDn)' } else { '' }, ui.rect(84, 3, math.max(120.0, bounds.width - 194), 16), ui.TextStyle{
			color:       if total_pages > 1 { p.yellow } else { p.ink_dim }
			size:        9
			font_family: mono_font
			bold:        total_pages > 1
			align:       .center
		}),
		ui.button('sp_next', 'NEXT >', ui.rect(bounds.width - 102, 0, 74, 22), box_bordered(if can_next { p.bg_panel_alt } else { p.bg_surface }, if can_next { p.cyan } else { p.border_soft }, 4, 1), ui.TextStyle{
			color:       if can_next { p.cyan } else { p.ink_dim }
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		}),
	])

	// Bottom Strip: TRUE linear-proportional SIZE MAP (matches Page 4 top's PROJECTS SIZE MAP!)
	mb_y := bounds.height - map_bar_h - 2.0
	mut map_kids := [
		ui.label('sp_mb_hdr', 'PROPORTIONAL SIZE MAP · ${domain.format_bytes(total_bytes)}', ui.rect(12, 8, bounds.width - 52, 14), ui.TextStyle{
			color:       p.cyan
			size:        9
			font_family: mono_font
			bold:        true
		}),
	]
	bar_x := 12.0
	bar_w := math.max(100.0, bounds.width - 52.0)
	if total_bytes > 0 {
		mut cur_x := bar_x
		seg_count := math.min(5, ranked.len)
		mut used_b := i64(0)
		for si := 0; si < seg_count; si++ {
			se := ranked[si]
			if se.size <= 0 {
				continue
			}
			used_b += se.size
			sw := math.max(4.0, (f64(se.size) / f64(total_bytes)) * bar_w)
			scol := p.entry_color(se)
			map_kids << ui.view('sp_seg_${si}', ui.rect(cur_x, 26, math.max(2.0, sw - 2.0), 18), box_flat(scol, 3), []ui.Element{})
			cur_x += sw
		}
		rest_b := total_bytes - used_b
		if rest_b > 0 && cur_x < bar_x + bar_w {
			map_kids << ui.view('sp_seg_rest', ui.rect(cur_x, 26, math.max(2.0, bar_x + bar_w - cur_x), 18), box_flat(p.border, 3), []ui.Element{})
		}
	} else {
		map_kids << ui.view('sp_seg_empty', ui.rect(bar_x, 26, bar_w, 18), box_flat(p.bg_root, 3), []ui.Element{})
	}
	// Compact legend row showing exact top sizes & percentages (4 columns when narrow)
	leg_n := math.min(if bounds.width >= 520.0 { 5 } else { 4 }, ranked.len)
	if leg_n > 0 {
		lw := bar_w / f64(leg_n)
		for li := 0; li < leg_n; li++ {
			le := ranked[li]
			lx := bar_x + f64(li) * lw
			lpct := if total_bytes > 0 { int(math.round(f64(le.size) / f64(total_bytes) * 100.0)) } else { 0 }
			lcol := p.entry_color(le)
			map_kids << ui.view('sp_ld_${li}', ui.rect(lx, 54, 7, 7), box_flat(lcol, 2), []ui.Element{})
			map_kids << ui.label('sp_ln_${li}', text_trunc(le.name, 14), ui.rect(lx + 11, 51, math.max(20.0, lw - 16), 14), ui.TextStyle{
				color: p.ink
				size:  9
				bold:  true
			})
			map_kids << ui.label('sp_ls_${li}', if le.size > 0 { '${domain.format_bytes(le.size)} · ${lpct}%' } else { '—' }, ui.rect(lx + 11, 66, math.max(20.0, lw - 16), 13), ui.TextStyle{
				color:       lcol
				size:        8
				font_family: mono_font
			})
		}
	}
	kids << ui.view('sp_map_box', ui.rect(14, mb_y, bounds.width - 28, map_bar_h - 10), box_bordered(p.bg_surface_hi, p.border_soft, 5, 1), map_kids)

	return cyber_panel('spatial_mode', bounds, p.border, p.yellow, 0.72, p, kids)
}

struct GraphNodePos {
	path  string
	name  string
	x     f64
	y     f64
	col   u32
	is_l  bool
}

// build_graph_mode renders a REAL visual node-and-edge canvas using curved cubic
// Bezier vector paths for deterministic stem pairs, symlinks & size matches (§3.4).
pub fn build_graph_mode(state &app.AppState, bounds ui.Rect, p Palette) ui.Element {
	if state.graph_view == 'git' {
		return build_git_view(state, bounds, p)
	}
	pane := state.active_pane_ref()
	edges := state.graph_edges
	header_h := 56.0

	mut kids := [
		cyber_grid_floor('gr_grid_floor', ui.rect(0, header_h, bounds.width, bounds.height - header_h), p.magenta),
		ui.view('gr_hdr', ui.rect(1, 1, bounds.width - 2, header_h - 1), box_gradient(p.bg_surface_hi, p.bg_panel, 90, 5, p.border_soft, 0, p.effects), [
			mode_icon('gr_hdr_ico', .graph, ui.rect(12, 10, 18, 18), p.magenta),
			ui.label('gr_title', 'RELATIONSHIP GRAPH · ${text_trunc(pane.path, 26)}', ui.rect(36, 10, bounds.width - 260, 20), ui.TextStyle{
				color:       p.magenta
				size:        13
				font_family: mono_font
				bold:        true
			}),
			ui.label('gr_sub', '${edges.len} real link(s)  ·  MAGENTA: imports / stems   YELLOW: symlinks   AMBER: duplicates   CYAN: ext clusters', ui.rect(14, 32, bounds.width - 28, 16), ui.TextStyle{
				color: p.ink_muted
				size:  10
			}),
		]),
	]
	kids << graph_view_toggle(bounds.width, 8.0, 'graph', p)

	if edges.len == 0 {
		kids << ui.label('gr_empty', 'No source imports, symlinks, stem pairs, or duplicate-size files detected in this folder.\n\nNavigate to a project, asset, or code directory to inspect real dependency links.', ui.rect(36, 110, math.max(120.0, bounds.width - 72), 80), ui.TextStyle{
			color:  p.ink_dim
			size:   12
			align:  .center
			lines:  0
			valign: .top
		})
		return cyber_panel('graph_mode', bounds, p.border, p.magenta, 0.78, p, kids)
	}

	// Collect unique left (source/anchor) and right (linked) nodes
	mut left_nodes := []string{}
	mut right_nodes := []string{}
	mut seen_l := map[string]bool{}
	mut seen_r := map[string]bool{}
	max_edges := math.min(edges.len, 16)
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

	canvas_y := header_h + 10.0
	canvas_h := math.max(160.0, bounds.height - canvas_y - 16.0)
	node_w := math.min(220.0, math.max(120.0, bounds.width * 0.30))
	node_h := 34.0
	left_x := 22.0
	right_x := math.max(left_x + node_w + 80.0, bounds.width - node_w - 22.0)

	mut pos_map := map[string]GraphNodePos{}
	left_step := canvas_h / f64(math.max(1, left_nodes.len))
	for i, path in left_nodes {
		ny := canvas_y + left_step * (f64(i) + 0.5) - node_h / 2.0
		pos_map[path] = GraphNodePos{
			path: path
			name: path.all_after_last('/')
			x:    left_x
			y:    ny
			col:  p.cyan
			is_l: true
		}
	}
	right_step := canvas_h / f64(math.max(1, right_nodes.len))
	for i, path in right_nodes {
		ny := canvas_y + right_step * (f64(i) + 0.5) - node_h / 2.0
		pos_map[path] = GraphNodePos{
			path: path
			name: path.all_after_last('/')
			x:    right_x
			y:    ny
			col:  p.magenta
			is_l: false
		}
	}

	// Draw subtle curved Bezier connectors underneath node cards
	mut link_cmds := []ui.Element{}
	for i := 0; i < max_edges; i++ {
		ed := edges[i]
		src := pos_map[ed.from_path] or { continue }
		dst := pos_map[ed.to_path] or { continue }
		ecol := match ed.kind {
			.stem_pair { p.magenta }
			.symlink_target { p.yellow }
			.duplicate_size { p.amber }
			.same_extension { p.cyan }
		}
		x1 := src.x + node_w
		y1 := src.y + node_h / 2.0
		x2 := dst.x
		y2 := dst.y + node_h / 2.0
		mid_x := (x1 + x2) / 2.0
		curve := [
			ui.path_move_to(x1, y1),
			ui.path_cubic_to(mid_x, y1, mid_x, y2, x2, y2),
		]
		link_cmds << ui.shape('gr_curve_${i}', ui.rect(0, 0, bounds.width, bounds.height), curve, ui.ShapeStyle{
			stroke:         ecol
			stroke_width:   2.0
			stroke_opacity: 0.85
		})
	}
	kids << ui.view('gr_wires', ui.rect(0, 0, bounds.width, bounds.height), box_flat_transparent(), link_cmds)

	// Draw clickable node pills on left & right columns
	mut ni := 0
	for i, path in left_nodes {
		n := pos_map[path]
		sel := path == pane.selected_path
		kids << ui.button_view('graph_node_${ni}', ui.rect(n.x, n.y, node_w, node_h), box_glow(p.bg_surface_hi, if sel { p.yellow } else { p.cyan }, 6, if sel { 2.0 } else { 1.0 }, if sel { p.yellow } else { p.cyan }, 0.25, p.effects), [
			ui.label('graph_nl_${ni}', text_trunc(n.name, 26), ui.rect(10, 7, node_w - 20, 20), ui.TextStyle{
				color:       if sel { p.yellow } else { p.cyan }
				size:        10
				font_family: mono_font
				bold:        true
			}),
		])
		_ = i
		ni++
	}
	for i, path in right_nodes {
		n := pos_map[path]
		sel := path == pane.selected_path
		kids << ui.button_view('graph_node_${ni}', ui.rect(n.x, n.y, node_w, node_h), box_glow(p.bg_surface_hi, if sel { p.yellow } else { p.magenta }, 6, if sel { 2.0 } else { 1.0 }, if sel { p.yellow } else { p.magenta }, 0.22, p.effects), [
			ui.label('graph_nl_${ni}', text_trunc(n.name, 26), ui.rect(10, 7, node_w - 20, 20), ui.TextStyle{
				color:       if sel { p.yellow } else { p.ink }
				size:        10
				font_family: mono_font
				bold:        sel
			}),
		])
		_ = i
		ni++
	}

	return cyber_panel('graph_mode', bounds, p.border, p.magenta, 0.78, p, kids)
}

// build_search_mode provides incremental bounded search across active pane roots.
pub fn build_search_mode(state &app.AppState, bounds ui.Rect, p Palette) ui.Element {
	sr_narrow := bounds.width < 560.0
	go_w := if sr_narrow { 58.0 } else { 72.0 }
	evr_w := if sr_narrow { 36.0 } else { 52.0 }
	save_w := if sr_narrow { 42.0 } else { 58.0 }
	dups_w := if sr_narrow { 72.0 } else { 96.0 }
	idx_w := if sr_narrow { 78.0 } else { 132.0 }
	idx_x := bounds.width - 14.0 - idx_w
	dups_x := idx_x - 4.0 - dups_w
	save_x := dups_x - 4.0 - save_w
	evr_x := save_x - 4.0 - evr_w
	go_x := evr_x - 4.0 - go_w
	sr_btn_fs := if sr_narrow { 8 } else { 9 }

	mut kids := [
		ui.label('sr_title', 'SEARCH & DISCOVERY', ui.rect(14, 14, bounds.width - 28, 22), ui.TextStyle{
			color:       p.cyan
			size:        13
			font_family: mono_font
			bold:        true
		}),
		ui.text_field_with_change_and_submit('global_search_input', 'global_search_submit', 'Search filename, extension or tag (e.g. wall, png, atlas)...', state.search_query, ui.rect(14, 44, math.max(80.0, go_x - 6.0 - 14.0), 32), box_bordered(p.bg_root, p.cyan, 4, 1), ui.TextStyle{
			color:       p.ink
			size:        12
			font_family: mono_font
		}, 0),
		ui.button('global_search_go', 'SEARCH', ui.rect(go_x, 44, go_w, 32), box_glow(p.cyan, p.cyan, 4, 1, p.cyan, 0.28, p.effects), ui.TextStyle{
			color:       p.on_accent
			size:        sr_btn_fs
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('search_everything', if state.everything.available { 'EVR' } else { 'EVR-' }, ui.rect(evr_x, 44, evr_w, 32), box_bordered(p.bg_panel_alt, if state.everything.available { p.green } else { p.border_soft }, 4, 1), ui.TextStyle{
			color:       if state.everything.available { p.green } else { p.ink_dim }
			size:        sr_btn_fs
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('search_save', 'SAVE', ui.rect(save_x, 44, save_w, 32), box_bordered(p.bg_panel_alt, p.magenta, 4, 1), ui.TextStyle{
			color:       p.magenta
			size:        sr_btn_fs
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('search_find_dups', 'FIND DUPS', ui.rect(dups_x, 44, dups_w, 32), box_bordered(p.bg_panel_alt, p.amber, 4, 1), ui.TextStyle{
			color:       p.amber
			size:        sr_btn_fs
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('search_index_now', 'INDEX NOW', ui.rect(idx_x, 44, idx_w, 32), box_bordered(p.bg_panel_alt, p.yellow, 4, 1), ui.TextStyle{
			color:       p.yellow
			size:        sr_btn_fs
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.label('sr_meta', '${state.search_results.len} match(es)  ·  SQLite ${if state.idx.has_fts5 { 'FTS5' } else { 'SQL' }}: ${state.indexed_count} indexed  ·  EVR: ${if state.everything.available { 'READY' } else { 'OFF' }}${if state.dup_summary.len > 0 { '  ·  ${state.dup_summary}' } else { '' }}', ui.rect(14, 84, bounds.width - 28, 18), ui.TextStyle{
			color:       p.ink_dim
			size:        9
			font_family: mono_font
		}),
	]

	mut y := 106.0
	// Facet filter pills (extension / size filters powered by SQLite FTS5 + SQL facets)
	facet_vals := ['', 'code', 'media', 'archive', 'docs', 'big1m', 'big100m']
	facet_lbls := ['ALL', 'CODE', 'MEDIA', 'ARCHIVE', 'DOCS', '> 1 MB', '> 100 MB']
	facet_cols := [p.ink_muted, p.green, p.magenta, p.amber, p.cyan, p.yellow, p.red]
	mut fx := 14.0
	for fi, fval in facet_vals {
		flbl := facet_lbls[fi]
		fcol := facet_cols[fi]
		fid := if fval.len == 0 { 'all' } else { fval }
		active := state.search_facet == fval
		fw := math.max(46.0, f64(flbl.len) * 6.8 + 16.0)
		if fx + fw > bounds.width - 14 {
			break
		}
		kids << ui.button('facet_${fid}', flbl, ui.rect(fx, y, fw, 22), box_bordered(if active { fcol } else { p.bg_panel_alt }, if active { fcol } else { p.border_soft }, 11, 1), ui.TextStyle{
			color:       if active { p.on_accent } else { fcol }
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
		fx += fw + 6.0
	}
	if state.search_scope_root.len > 0 {
		sn := state.search_scope_root.all_after_last('/')
		slbl := 'SCOPE: ${text_trunc(if sn.len > 0 { sn } else { state.search_scope_root }, 16)} (rec) x'
		sw := math.min(bounds.width - 14.0 - fx, math.max(110.0, f64(slbl.len) * 6.4 + 16.0))
		if sw >= 96.0 {
			kids << ui.button('search_scope_clear', slbl, ui.rect(fx, y, sw, 22), box_bordered(p.yellow_dim, p.yellow, 11, 1), ui.TextStyle{
				color:       p.yellow
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			})
		}
	}
	y += 30.0
	if state.saved_searches.len > 0 {
		mut sx := 14.0
		for si, sq in state.saved_searches {
			sw := math.min(120.0, math.max(52.0, f64(sq.len) * 7.0 + 20.0))
			if sx + sw > bounds.width - 14 {
				break
			}
			kids << ui.button('saved_q_${si}', '# ${text_trunc(sq, 14)}', ui.rect(sx, y, sw, 22), box_bordered(p.bg_panel_alt, p.magenta, 11, 1), ui.TextStyle{
				color:       p.magenta
				size:        9
				font_family: mono_font
				align:       .center
			})
			sx += sw + 6.0
		}
		y += 30.0
	}

	rows_cap := search_results_page_rows(state, bounds.height)
	total_pages := math.max(1, (state.search_results.len + rows_cap - 1) / rows_cap)
	page := math.max(0, math.min(state.search_page, total_pages - 1))
	offset := page * rows_cap
	end := math.min(state.search_results.len, offset + rows_cap)
	for gi := offset; gi < end; gi++ {
		e := state.search_results[gi]
		sr_sel := gi == state.search_sel
		kids << ui.button_view('search_hit_${gi}', ui.rect(14, y, bounds.width - 28, 28), box_glow(if sr_sel { p.bg_row_active } else { p.bg_surface }, if sr_sel { p.yellow } else { p.border_soft }, 4, if sr_sel { 1.6 } else { 1.0 }, p.yellow, if sr_sel { 0.25 } else { 0.0 }, p.effects), [
			entry_icon('search_hi_${gi}', e, ui.rect(8, 7, 14, 14), p.entry_color(e)),
			ui.label('search_hn_${gi}', text_trunc(e.name, 26), ui.rect(28, 5, 200, 18), ui.TextStyle{
				color: p.entry_color(e)
				size:  11
				bold:  true
			}),
			ui.label('search_hp_${gi}', text_trunc(e.path, 58), ui.rect(236, 6, math.max(60.0, bounds.width - 370), 16), ui.TextStyle{
				color:       p.ink_muted
				size:        9
				font_family: mono_font
			}),
			ui.label('search_hs_${gi}', domain.format_bytes(e.size), ui.rect(bounds.width - 122, 6, 84, 16), ui.TextStyle{
				color:       p.ink_dim
				size:        10
				font_family: mono_font
				align:       .right
			}),
		])
		y += 32.0
	}

	pager_y := bounds.height - 32.0
	if state.search_results.len == 0 {
		kids << ui.label('sr_empty', 'No matches yet — type a query and press SEARCH, or INDEX NOW to build the SQLite FTS5 index.', ui.rect(14, pager_y + 4, bounds.width - 28, 18), ui.TextStyle{
			color: p.ink_dim
			size:  10
			align: .center
		})
	} else {
		can_prev := page > 0
		can_next := page + 1 < total_pages
		kids << ui.button('sr_prev', '< PREV', ui.rect(14, pager_y, 74, 22), box_bordered(if can_prev { p.bg_panel_alt } else { p.bg_surface }, if can_prev { p.cyan } else { p.border_soft }, 4, 1), ui.TextStyle{
			color:       if can_prev { p.cyan } else { p.ink_dim }
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
		kids << ui.label('sr_page', 'PAGE ${page + 1} / ${total_pages}  ·  ${offset + 1}-${end} OF ${state.search_results.len}' + if sr_narrow { '' } else { '  ·  PGUP/PGDN' }, ui.rect(94, pager_y + 3, math.max(80.0, bounds.width - 200), 16), ui.TextStyle{
			color:       p.ink_muted
			size:        8
			font_family: mono_font
			align:       .center
		})
		kids << ui.button('sr_next', 'NEXT >', ui.rect(bounds.width - 88, pager_y, 74, 22), box_bordered(if can_next { p.bg_panel_alt } else { p.bg_surface }, if can_next { p.cyan } else { p.border_soft }, 4, 1), ui.TextStyle{
			color:       if can_next { p.cyan } else { p.ink_dim }
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
	}

	return cyber_panel('search_mode', bounds, p.border, p.cyan, 0.84, p, kids)
}

// search_results_page_rows returns how many 32px result rows fit on the current search page.
pub fn search_results_page_rows(state &app.AppState, bounds_h f64) int {
	mut y := 106.0 + 30.0
	if state.saved_searches.len > 0 {
		y += 30.0
	}
	return math.max(1, int((bounds_h - y - 44.0) / 32.0))
}

// build_operations_mode renders the cyberpunk Operations Centre & visual Undo/Redo Timeline (§2.1, §7.2).
pub fn build_operations_mode(state &app.AppState, bounds ui.Rect, p Palette) ui.Element {
	pending := state.engine.pending_count()
	undo_n := state.engine.undo_count()
	redo_n := state.engine.redo_count()
	mut done_n := 0
	mut fail_n := 0
	for j in state.engine.jobs {
		if j.status == .completed {
			done_n++
		} else if j.status in [.failed, .partial, .skipped, .cancelled] {
			fail_n++
		}
	}

	op_narrow := bounds.width < 620.0
	hdr_h := if op_narrow { 80.0 } else { 48.0 }
	btn_y := if op_narrow { 44.0 } else { 10.0 }
	btn_gap := 4.0
	undo_bw := if op_narrow { 74.0 } else { 88.0 }
	redo_bw := if op_narrow { 72.0 } else { 88.0 }
	trash_bw := if op_narrow { 86.0 } else { 92.0 }
	bench_bw := if op_narrow { 70.0 } else { 88.0 }
	run_bw := if op_narrow { 88.0 } else { 108.0 }
	run_bx := bounds.width - 12.0 - run_bw
	bench_bx := run_bx - btn_gap - bench_bw
	trash_bx := bench_bx - btn_gap - trash_bw
	redo_bx := trash_bx - btn_gap - redo_bw
	undo_bx := redo_bx - btn_gap - undo_bw
	op_title_w := if op_narrow { bounds.width - 48.0 } else { math.max(60.0, undo_bx - 42.0) }
	op_title_txt := text_trunc('OPERATIONS & HISTORY', int(op_title_w / 7.4))

	mut kids := [
		ui.view('op_hdr', ui.rect(1, 1, bounds.width - 2, hdr_h), box_gradient(p.bg_surface_hi, p.bg_panel, 90, 5, p.border_soft, 0, p.effects), [
			mode_icon('op_hdr_ico', .operations, ui.rect(12, if op_narrow { 16.0 } else { 15.0 }, 17, 17), p.yellow),
			ui.label('op_title', op_title_txt, ui.rect(34, 14, op_title_w, 20), ui.TextStyle{
				color:       p.yellow
				size:        12
				font_family: mono_font
				bold:        true
			}),
			ui.button('ops_undo', '< UNDO (${undo_n})', ui.rect(undo_bx, btn_y, undo_bw, 28), box_glow(if undo_n > 0 { p.cyan_dim } else { p.bg_panel_alt }, if undo_n > 0 { p.cyan } else { p.border }, 4, 1, p.cyan, 0.22, p.effects && undo_n > 0), ui.TextStyle{
				color:       if undo_n > 0 { p.cyan } else { p.ink_dim }
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('ops_redo', 'REDO (${redo_n}) >', ui.rect(redo_bx, btn_y, redo_bw, 28), box_glow(if redo_n > 0 { p.magenta_dim } else { p.bg_panel_alt }, if redo_n > 0 { p.magenta } else { p.border }, 4, 1, p.magenta, 0.22, p.effects && redo_n > 0), ui.TextStyle{
				color:       if redo_n > 0 { p.magenta } else { p.ink_dim }
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('ops_toggle_trash', if state.use_trash { 'TRASH: ON' } else { 'TRASH: PERM' }, ui.rect(trash_bx, btn_y, trash_bw, 28), box_bordered(p.bg_panel_alt, if state.use_trash { p.green } else { p.red }, 4, 1), ui.TextStyle{
				color:       if state.use_trash { p.green } else { p.red }
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('ops_bench_10k', 'BENCH 10K', ui.rect(bench_bx, btn_y, bench_bw, 28), box_bordered(p.bg_panel_alt, p.cyan, 4, 1), ui.TextStyle{
				color:       p.cyan
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('ops_run_all', 'RUN QUEUE', ui.rect(run_bx, btn_y, run_bw, 28), box_glow(p.yellow, p.yellow, 4, 1, p.yellow, 0.25, p.effects), ui.TextStyle{
				color:       p.on_accent
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		]),
	]

	// 4 glowing KPI stat cards
	kpi_y := hdr_h + 8.0
	kpi_h := 52.0
	kpi_gap := 8.0
	kpi_w := (bounds.width - 28.0 - kpi_gap * 3.0) / 4.0
	kpi_labels := ['PENDING', 'COMPLETED', 'UNDOABLE', 'REDO / ERR']
	kpi_vals := ['${pending}', '${done_n}', '${undo_n}', '${redo_n} / ${fail_n}']
	kpi_cols := [p.yellow, p.green, p.cyan, p.magenta]
	for ki := 0; ki < 4; ki++ {
		kx := 14.0 + f64(ki) * (kpi_w + kpi_gap)
		kcol := kpi_cols[ki]
		kids << ui.view('op_kpi_${ki}', ui.rect(kx, kpi_y, kpi_w, kpi_h), box_bordered(p.bg_surface_hi, p.border_soft, 5, 1), [
			ui.view('op_kb_${ki}', ui.rect(0, 0, 3, kpi_h), box_flat(kcol, 2), []ui.Element{}),
			ui.label('op_kl_${ki}', kpi_labels[ki], ui.rect(12, 8, kpi_w - 20, 13), ui.TextStyle{
				color:       p.ink_dim
				size:        8
				font_family: mono_font
				bold:        true
			}),
			ui.label('op_kv_${ki}', kpi_vals[ki], ui.rect(12, 23, kpi_w - 20, 22), ui.TextStyle{
				color:       kcol
				size:        15
				font_family: mono_font
				bold:        true
			}),
		])
	}

	// Optional crash-recovery / rollback warning banner
	mut body_y := kpi_y + kpi_h + 10.0
	if state.journal_pending > 0 || state.recovery_issues.len > 0 {
		ban_h := 34.0
		ban_col := if state.journal_corrupt || state.recovery_issues.len > 0 { p.red } else { p.amber }
		ban_msg := if state.journal_corrupt {
			'TRANSFER JOURNAL CORRUPT — file preserved for inspection; discard to clear'
		} else if state.journal_pending > 0 {
			'INTERRUPTED JOURNAL: ${state.journal_pending} unfinished transfer(s) — resume safely with SHA-256 verification'
		} else {
			'RECOVERY NEEDED: ${state.recovery_issues.len} path(s) require attention (see Audit Log)'
		}
		mut ban_kids := [
			ui.view('op_ban_bar', ui.rect(0, 0, 3, ban_h), box_flat(ban_col, 2), []ui.Element{}),
			ui.label('op_ban_txt', text_trunc(ban_msg, 72), ui.rect(12, 9, math.max(120.0, bounds.width - 216), 16), ui.TextStyle{
				color:       ban_col
				size:        9
				font_family: mono_font
				bold:        true
			}),
			ui.button('ops_journal_discard', 'DISCARD', ui.rect(bounds.width - 102, 6, 66, 22), box_bordered(p.bg_root, p.border_soft, 3, 1), ui.TextStyle{
				color:       p.ink_muted
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		]
		if state.journal_pending > 0 && !state.journal_corrupt {
			ban_kids << ui.button('ops_journal_resume', 'RESUME', ui.rect(bounds.width - 174, 6, 66, 22), box_flat(ban_col, 3), ui.TextStyle{
				color:       p.on_accent
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			})
		}
		kids << ui.view('op_ban', ui.rect(14, body_y, bounds.width - 28, ban_h), box_glow(p.bg_surface_hi, ban_col, 5, 1, ban_col, 0.25, p.effects), ban_kids)
		body_y += ban_h + 8.0
	}

	// Split main body: Left = Job Queue, Right = Visual Undo/Redo Timeline
	audit_h := 112.0
	body_h := math.max(180.0, bounds.height - body_y - audit_h - 16.0)
	left_w := if op_narrow { (bounds.width - 36.0) * 0.50 } else { math.max(240.0, (bounds.width - 36.0) * 0.52) }
	right_x := 14.0 + left_w + 8.0
	right_w := math.max(140.0, bounds.width - right_x - 14.0)

	// Left: Job Queue
	mut qkids := [
		ui.label('op_q_hdr', 'JOB QUEUE (${state.engine.jobs.len})', ui.rect(10, 8, left_w - 20, 14), ui.TextStyle{
			color:       p.cyan
			size:        9
			font_family: mono_font
			bold:        true
		}),
	]
	if state.engine.jobs.len == 0 {
		qkids << ui.label('op_q_empty', 'No queued operations yet.\nUse F2 Rename, F5 Copy, F6 Move, F7 +Dir, or F8 Delete.', ui.rect(14, 48, left_w - 28, 48), ui.TextStyle{
			color:  p.ink_dim
			size:   10
			align:  .center
			lines:  0
			valign: .top
		})
	} else {
		mut qy := 28.0
		max_jobs := math.min(state.engine.jobs.len, math.max(1, int((body_h - 34.0) / 48.0)))
		for i := 0; i < max_jobs; i++ {
			j := state.engine.jobs[state.engine.jobs.len - 1 - i]
			scol := match j.status {
				.completed { p.green }
				.running { p.cyan }
				.pending { p.yellow }
				.partial { p.amber }
				.skipped { p.amber }
				.cancelled { p.ink_dim }
				.failed { p.red }
			}
			bar_w := math.max(60.0, left_w - 94.0)
			qkids << ui.view('op_job_${j.id}', ui.rect(8, qy, left_w - 16, 42), box_bordered(p.bg_surface, scol, 4, 1), [
				ui.label('op_jk_${j.id}', '#${j.id} ${j.kind.label()} · ${j.status.label()}', ui.rect(8, 4, left_w - 90, 14), ui.TextStyle{
					color:       scol
					size:        9
					font_family: mono_font
					bold:        true
				}),
				ui.label('op_jp_${j.id}', text_trunc('${j.src_path.all_after_last('/')} -> ${j.dst_path.all_after_last('/')}', 42), ui.rect(8, 18, left_w - 90, 13), ui.TextStyle{
					color:       p.ink_dim
					size:        8
					font_family: mono_font
				}),
				ui.view('op_pbg_${j.id}', ui.rect(8, 34, bar_w, 3), box_flat(p.bg_root, 2), [
					ui.view('op_pfg_${j.id}', ui.rect(0, 0, bar_w * j.progress, 3), box_flat(scol, 2), []ui.Element{}),
				]),
				ui.button('ops_cancel_${j.id}', if j.status == .pending { 'X' } else { '—' }, ui.rect(left_w - 64, 9, 36, 22), box_bordered(p.bg_panel_alt, p.border, 3, 1), ui.TextStyle{
					color:       if j.status == .pending { p.red } else { p.ink_dim }
					size:        9
					font_family: mono_font
					bold:        true
					align:       .center
				}),
			])
			qy += 48.0
		}
	}
	kids << ui.view('op_queue_box', ui.rect(14, body_y, left_w, body_h), box_bordered(p.bg_panel, p.border_soft, 5, 1), qkids)

	// Right: Visual Glowing Undo / Redo Timeline!
	spine_x := 22.0
	mut tkids := [
		ui.label('op_tl_hdr', 'UNDO / REDO TIMELINE', ui.rect(10, 8, right_w - 20, 14), ui.TextStyle{
			color:       p.magenta
			size:        9
			font_family: mono_font
			bold:        true
		}),
		// Vertical glowing timeline spine
		ui.shape('op_tl_spine', ui.rect(0, 0, right_w, body_h), [
			ui.path_move_to(spine_x, 30),
			ui.path_line_to(spine_x, body_h - 16),
		], ui.ShapeStyle{
			stroke:         p.cyan
			stroke_width:   1.5
			stroke_opacity: 0.45
		}),
	]

	mut ty := 30.0
	// Future (Redo) nodes — newest at top
	redo_show := math.min(state.engine.redo_stack.len, 2)
	for ri := 0; ri < redo_show; ri++ {
		rec := state.engine.redo_stack[state.engine.redo_stack.len - 1 - ri]
		tkids << ui.button_view('tl_redo_${ri}', ui.rect(36, ty, right_w - 46, 32), box_bordered(p.magenta_dim, p.magenta, 4, 1), [
			ui.label('tl_rdl_${ri}', 'REDO · ${text_trunc(rec.label, 30)}', ui.rect(8, 3, right_w - 64, 14), ui.TextStyle{
				color:       p.magenta
				size:        9
				font_family: mono_font
				bold:        true
			}),
			ui.label('tl_rdt_${ri}', '${rec.timestamp} · Ctrl+Y', ui.rect(8, 17, right_w - 64, 12), ui.TextStyle{
				color:       p.ink_muted
				size:        8
				font_family: mono_font
			}),
		])
		tkids << ui.shape('tl_rdd_${ri}', ui.rect(spine_x - 5, ty + 11, 10, 10), ui.path_circle(5, 5, 4), ui.ShapeStyle{
			fill:   p.magenta
			stroke: p.ink
			stroke_width: 0.8
		})
		ty += 38.0
	}

	// Bright yellow CURRENT STATE cursor pill
	tkids << ui.shape('tl_now_dot', ui.rect(spine_x - 7, ty + 4, 14, 14), ui.path_circle(7, 7, 5.5), ui.ShapeStyle{
		fill:         p.yellow
		stroke:       p.cyan
		stroke_width: 1.0
	})
	tkids << ui.view('tl_now_pill', ui.rect(36, ty, right_w - 46, 22), box_glow(p.yellow_dim, p.yellow, 4, 1, p.yellow, 0.25, p.effects), [
		ui.label('tl_now_txt', if right_w < 230.0 { 'NOW · DISK STATE' } else { 'NOW · CURRENT DISK STATE' }, ui.rect(8, 4, right_w - 64, 14), ui.TextStyle{
			color:       p.yellow
			size:        8
			font_family: mono_font
			bold:        true
		}),
	])
	ty += 30.0

	// Past (Undo) nodes — most recent first
	if state.engine.undo_stack.len == 0 {
		tkids << ui.label('op_tl_empty', 'History empty — execute a copy, move, rename, or mkdir.', ui.rect(38, ty + 4, right_w - 50, 60), ui.TextStyle{
			color:  p.ink_dim
			size:   9
			lines:  0
			valign: .top
		})
	} else {
		for ui_i := 0; ui_i < state.engine.undo_stack.len; ui_i++ {
			if ty + 38 > body_h - 8 {
				break
			}
			rec := state.engine.undo_stack[state.engine.undo_stack.len - 1 - ui_i]
			rcol := if rec.reversible {
				match rec.kind {
					.mkdir { p.green }
					.rename { p.yellow }
					.move { p.cyan }
					.copy { p.cyan }
					.delete { p.red }
				}
			} else {
				p.red
			}
			sub := if rec.reversible { '${rec.timestamp} · ${if ui_i == 0 { 'Ctrl+Z to undo' } else { 'reversible' }}' } else { '${rec.timestamp} · ${rec.note}' }
			tkids << ui.button_view('tl_undo_${ui_i}', ui.rect(36, ty, right_w - 46, 34), box_bordered(p.bg_surface, if ui_i == 0 && rec.reversible { p.cyan } else { p.border_soft }, 4, 1), [
				ui.label('tl_unl_${ui_i}', text_trunc(rec.label, 34), ui.rect(8, 4, right_w - 64, 14), ui.TextStyle{
					color:       if ui_i == 0 { p.ink } else { p.ink_muted }
					size:        9
					font_family: mono_font
					bold:        ui_i == 0
				}),
				ui.label('tl_unt_${ui_i}', sub, ui.rect(8, 18, right_w - 64, 12), ui.TextStyle{
					color:       if rec.reversible { p.ink_dim } else { p.red }
					size:        8
					font_family: mono_font
				}),
			])
			tkids << ui.shape('tl_und_${ui_i}', ui.rect(spine_x - 5, ty + 12, 10, 10), ui.path_circle(5, 5, 4), ui.ShapeStyle{
				fill: rcol
			})
			ty += 40.0
		}
	}
	kids << ui.view('op_tl_box', ui.rect(right_x, body_y, right_w, body_h), box_bordered(p.bg_panel, p.border_soft, 5, 1), tkids)

	// Bottom recessed terminal audit log
	audit_y := body_y + body_h + 10.0
	mut akids := [
		ui.label('op_audit_title', 'AUDIT LOG', ui.rect(10, 6, 200, 14), ui.TextStyle{
			color:       p.cyan
			size:        9
			font_family: mono_font
			bold:        true
		}),
	]
	mut ay := 24.0
	start_audit := if state.engine.audit.len > 4 { state.engine.audit.len - 4 } else { 0 }
	for i := start_audit; i < state.engine.audit.len; i++ {
		akids << ui.label('op_aud_${i}', state.engine.audit[i], ui.rect(10, ay, bounds.width - 48, 16), ui.TextStyle{
			color:       p.ink_muted
			size:        9
			font_family: mono_font
		})
		ay += 19.0
	}
	kids << ui.view('op_audit_box', ui.rect(14, audit_y, bounds.width - 28, audit_h - 4), box_bordered(p.bg_root, p.border_soft, 4, 1), akids)

	return cyber_panel('operations_mode', bounds, p.border, p.yellow, 0.84, p, kids)
}

// build_plugins_mode renders sandboxed extension manifests & permission toggles (§1.1, §7.1).
pub fn build_plugins_mode(state &app.AppState, bounds ui.Rect, p Palette) ui.Element {
	mut kids := [
		ui.label('pl_title', 'PLUGINS, ARCHIVES & REMOTES', ui.rect(14, 14, bounds.width - 28, 22), ui.TextStyle{
			color:       p.cyan
			size:        13
			font_family: mono_font
			bold:        true
		}),
		ui.label('pl_sub', 'Archives: ${state.archive_summary}  ·  Cloud: ${state.rclone_status.message}', ui.rect(14, 38, bounds.width - 28, 18), ui.TextStyle{
			color:       p.yellow
			size:        9
			font_family: mono_font
		}),
	]

	mut y := 68.0
	for i, pl in state.plugins {
		accent := if pl.builtin {
			if pl.enabled { p.green } else { p.border }
		} else if !pl.available {
			p.amber
		} else if pl.enabled {
			p.green
		} else {
			p.border
		}
		ver_tag := if pl.version.len > 0 && pl.version[0] >= 48 && pl.version[0] <= 57 {
			'v${pl.version}'
		} else {
			pl.version
		}
		text_w := if pl.builtin { math.max(160.0, bounds.width - 190) } else { math.max(140.0, bounds.width - 250) }
		desc := if !pl.builtin && !pl.available {
			'${pl.description}  ·  Entrypoint missing: ${pl.entrypoint}'
		} else {
			pl.description
		}
		meta := if pl.builtin {
			'Runtime: ${pl.runtime}  ·  Perms: ${pl.permissions.join(', ')}'
		} else {
			'Runtime: ${pl.runtime}  ·  Entry: ${text_trunc(pl.entrypoint, 24)}  ·  Perms: ${pl.permissions.join(', ')}'
		}
		mut card_kids := [
			ui.view('pl_bar_${i}', ui.rect(0, 0, 4, 74), box_flat(accent, 2), []ui.Element{}),
			ui.label('pl_name_${i}', '${pl.name}  ${ver_tag}', ui.rect(14, 8, text_w, 20), ui.TextStyle{
				color: if pl.enabled { p.ink } else { p.ink_muted }
				size:  13
				bold:  true
			}),
			ui.label('pl_desc_${i}', desc, ui.rect(14, 30, text_w, 16), ui.TextStyle{
				color: if !pl.builtin && !pl.available { p.amber } else { p.ink_muted }
				size:  10
			}),
			ui.label('pl_meta_${i}', meta, ui.rect(14, 50, text_w, 16), ui.TextStyle{
				color:       p.cyan
				size:        9
				font_family: mono_font
			}),
		]
		if pl.builtin {
			card_kids << ui.button('plugin_toggle_${pl.id}', if pl.enabled { 'ACTIVE' } else { 'NOT DETECTED' }, ui.rect(bounds.width - 158, 23, 120, 28), box_bordered(if pl.enabled { 0x0c2c22 } else { p.bg_panel_alt }, if pl.enabled { p.green } else { p.border }, 4, 1), ui.TextStyle{
				color:       if pl.enabled { p.green } else { p.ink_dim }
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			})
		} else {
			if pl.available && pl.enabled && 'report_export' in pl.capabilities {
				card_kids << ui.button('plugin_run_${pl.id}', 'RUN', ui.rect(bounds.width - 204, 23, 62, 28), box_glow(p.cyan, p.cyan, 4, 1, p.cyan, 0.25, p.effects), ui.TextStyle{
					color:       p.on_accent
					size:        9
					font_family: mono_font
					bold:        true
					align:       .center
				})
			}
			toggle_lbl := if !pl.available { 'UNAVAILABLE' } else if pl.enabled { 'ENABLED' } else { 'DISABLED' }
			toggle_col := if !pl.available { p.amber } else if pl.enabled { p.green } else { p.border }
			toggle_txt := if !pl.available { p.amber } else if pl.enabled { p.green } else { p.ink_muted }
			card_kids << ui.button('plugin_toggle_${pl.id}', toggle_lbl, ui.rect(bounds.width - 134, 23, 96, 28), box_bordered(if pl.enabled && pl.available { 0x0c2c22 } else { p.bg_panel_alt }, toggle_col, 4, 1), ui.TextStyle{
				color:       toggle_txt
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			})
		}
		kids << ui.view('pl_card_${i}', ui.rect(14, y, bounds.width - 28, 74), box_glow(p.bg_surface, accent, 5, 1, accent, 0.14, p.effects && pl.enabled), card_kids)
		y += 82.0
	}

	return cyber_panel('plugins_mode', bounds, p.border, p.cyan, 0.84, p, kids)
}

// compare_page_rows returns how many 26px diff rows fit in the Compare matrix.
pub fn compare_page_rows(bounds_h f64) int {
	return math.max(1, int((bounds_h - 128.0 - 34.0) / 26.0))
}

// build_compare_mode renders the dual-pane Compare / Sync Matrix: a neon diff
// ledger of LEFT vs RIGHT with status filters, balance bar and one-click pushes.
pub fn build_compare_mode(state &app.AppState, bounds ui.Rect, p Palette) ui.Element {
	rows := state.compare_rows
	total := state.compare_same + state.compare_diff + state.compare_left_only + state.compare_right_only
	rows_cap := compare_page_rows(bounds.height)
	total_pages := math.max(1, (rows.len + rows_cap - 1) / rows_cap)
	page := math.max(0, math.min(state.compare_page, total_pages - 1))
	offset := page * rows_cap
	end := math.min(rows.len, offset + rows_cap)

	row_w := bounds.width - 92.0
	mid_w := 96.0
	usable := row_w - 16.0
	cell_w := math.max(60.0, (usable - mid_w) * 0.5)

	mut kids := [
		cyber_grid_floor('cmp_grid_floor', ui.rect(0, 50, bounds.width, bounds.height - 50), p.cyan),
		ui.view('cmp_hdr', ui.rect(1, 1, bounds.width - 2, 49), box_gradient(p.bg_surface_hi, p.bg_panel, 90, 5, p.border_soft, 0, p.effects), [
			mode_icon('cmp_hdr_ico', .compare, ui.rect(12, 16, 18, 18), p.yellow),
			ui.label('cmp_title', 'SYNC MATRIX · LEFT <-> RIGHT', ui.rect(36, 14, math.max(160.0, bounds.width - 290), 22), ui.TextStyle{
				color:       p.yellow
				size:        12
				font_family: mono_font
				bold:        true
			}),
			ui.button('cmp_rescan', 'RESCAN', ui.rect(bounds.width - 172, 11, 76, 28), box_bordered(p.bg_panel_alt, p.cyan, 4, 1), ui.TextStyle{
				color:       p.cyan
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('cmp_swap', 'SWAP', ui.rect(bounds.width - 90, 11, 78, 28), box_glow(p.bg_panel_alt, p.magenta, 4, 1, p.magenta, 0.2, p.effects), ui.TextStyle{
				color:       p.magenta
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		]),
		ui.label('cmp_lpath', 'LEFT  ${text_trunc(state.left.path, 46)}', ui.rect(14, 55, math.max(120.0, (bounds.width - 40.0) * 0.5), 15), ui.TextStyle{
			color:       p.cyan
			size:        9
			font_family: mono_font
			bold:        true
		}),
		ui.label('cmp_rpath', '${text_trunc(state.right.path, 46)}  RIGHT', ui.rect(bounds.width * 0.5, 55, math.max(120.0, (bounds.width - 40.0) * 0.5), 15), ui.TextStyle{
			color:       p.magenta
			size:        9
			font_family: mono_font
			bold:        true
			align:       .right
		}),
	]

	// Interactive status-filter chips
	chip_keys := ['all', 'sync', 'diff', 'left', 'right']
	chip_vals := ['', 'sync', 'diff', 'left', 'right']
	chip_lbls := ['ALL', 'SYNC', 'DIFF', 'L ONLY', 'R ONLY']
	chip_nums := [total, state.compare_same, state.compare_diff, state.compare_left_only, state.compare_right_only]
	chip_cols := [p.ink_muted, p.cyan, p.yellow, p.green, p.magenta]
	mut cx := 14.0
	for ci, cval in chip_vals {
		clbl := '${chip_lbls[ci]} ${chip_nums[ci]}'
		ccol := chip_cols[ci]
		cw := math.max(72.0, f64(clbl.len) * 6.8 + 18.0)
		active := state.compare_filter == cval
		kids << ui.button('cmp_f_${chip_keys[ci]}', clbl, ui.rect(cx, 72, cw, 22), box_bordered(if active { ccol } else { p.bg_panel_alt }, if active { ccol } else { p.border_soft }, 11, 1), ui.TextStyle{
			color:       if active { p.on_accent } else { ccol }
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
		cx += cw + 6.0
	}

	// Directional bulk push buttons
	kids << ui.button('cmp_push_l', 'PUSH L -> R', ui.rect(bounds.width - 208, 72, 100, 22), box_bordered(p.bg_panel_alt, p.cyan, 4, 1), ui.TextStyle{
		color:       p.cyan
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('cmp_push_r', 'PUSH R -> L', ui.rect(bounds.width - 102, 72, 88, 22), box_bordered(p.bg_panel_alt, p.magenta, 4, 1), ui.TextStyle{
		color:       p.magenta
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})

	// Neon balance bar showing composition of the diff
	bar_x := 14.0
	bar_w := math.max(40.0, bounds.width - 28.0)
	kids << ui.view('cmp_bal_track', ui.rect(bar_x, 98, bar_w, 5), box_flat(p.bg_root, 2), []ui.Element{})
	if total > 0 {
		seg_n := [state.compare_same, state.compare_diff, state.compare_left_only, state.compare_right_only]
		seg_c := [p.cyan, p.yellow, p.green, p.magenta]
		mut sx := bar_x
		for si in 0..seg_n.len {
			if seg_n[si] <= 0 {
				continue
			}
			sw := bar_w * f64(seg_n[si]) / f64(total)
			if sw > 0.5 {
				kids << ui.view('cmp_bal_${si}', ui.rect(sx, 98, sw, 5), box_flat(seg_c[si], 1), []ui.Element{})
				sx += sw
			}
		}
	}

	// Column header bar
	kids << ui.view('cmp_colbar', ui.rect(1, 104, bounds.width - 2, 20), ui.BoxStyle{
		bg:            p.bg_surface
		border_color:  p.border_soft
		border_top:    1
		border_bottom: 1
	}, []ui.Element{})
	kids << ui.label('cmp_col_l', 'LEFT  ${text_trunc(state.left.path, 28)}', ui.rect(20, 107, cell_w, 14), ui.TextStyle{
		color:       p.cyan
		size:        8
		font_family: mono_font
		bold:        true
	})
	kids << ui.label('cmp_col_s', 'STATUS', ui.rect(12 + 8 + cell_w, 107, mid_w - 12, 14), ui.TextStyle{
		color:       p.ink_dim
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.label('cmp_col_r', 'RIGHT  ${text_trunc(state.right.path, 28)}', ui.rect(12 + 8 + cell_w + mid_w, 107, cell_w - 40, 14), ui.TextStyle{
		color:       p.magenta
		size:        8
		font_family: mono_font
		bold:        true
	})

	if rows.len == 0 {
		empty_msg := if state.compare_filter.len > 0 {
			'No ${state.compare_filter.to_upper()} entries in this comparison — clear the filter or RESCAN.'
		} else if state.left.filtered.len == 0 && state.right.filtered.len == 0 {
			'Both panes are empty — browse to folders in Browser mode, then return to COMPARE.'
		} else {
			'Everything matches — the two panes are in sync.'
		}
		kids << ui.label('cmp_empty', empty_msg, ui.rect(14, 148, bounds.width - 28, 22), ui.TextStyle{
			color: p.ink_dim
			size:  10
			align: .center
		})
	}

	for gi := offset; gi < end; gi++ {
		r := rows[gi]
		ry := 128.0 + f64(gi - offset) * 26.0
		scol := match r.status {
			'sync' { p.cyan }
			'diff' { p.yellow }
			'left' { p.green }
			else { p.magenta }
		}
		slbl := match r.status {
			'sync' { 'SYNC' }
			'diff' {
				if r.detail == 'L NEWER' { 'L NEWER' } else if r.detail == 'R NEWER' { 'R NEWER' } else { 'DIFF' }
			}
			'left' { 'L ONLY' }
			else { 'R ONLY' }
		}
		lcol := if r.has_left { if r.status == 'sync' { p.ink_muted } else { scol } } else { p.ink_dim }
		rcol := if r.has_right { if r.status == 'sync' { p.ink_muted } else { scol } } else { p.ink_dim }
		lname := if r.has_left { text_trunc(r.name, 28) } else { '—' }
		rname := if r.has_right { text_trunc(r.name, 28) } else { '—' }
		lmeta := if r.has_left {
			if r.is_dir { 'DIR' } else { domain.format_bytes(r.left_size) }
		} else {
			''
		}
		rmeta := if r.has_right {
			if r.is_dir { 'DIR' } else { domain.format_bytes(r.right_size) }
		} else {
			''
		}
		cmp_sel := gi == state.compare_selected
		bg := if cmp_sel { p.bg_row_active } else if gi % 2 == 0 { p.bg_surface } else { p.bg_panel_alt }
		cmp_border := if cmp_sel { p.yellow } else if r.status == 'sync' { p.border_soft } else { scol }
		kids << ui.button_view('cmp_row_${gi}', ui.rect(12, ry, row_w, 24), box_glow(bg, cmp_border, 4, if cmp_sel { 1.6 } else { 1.0 }, p.yellow, if cmp_sel { 0.25 } else { 0.0 }, p.effects), [
			ui.label('cmp_ln_${gi}', lname, ui.rect(8, 4, cell_w - 56, 16), ui.TextStyle{
				color: lcol
				size:  10
				font_family: mono_font
				bold: r.status != 'sync' && r.has_left
			}),
			ui.label('cmp_lm_${gi}', lmeta, ui.rect(8 + cell_w - 54, 5, 48, 14), ui.TextStyle{
				color:       p.ink_dim
				size:        8
				font_family: mono_font
				align:       .right
			}),
			ui.view('cmp_pill_${gi}', ui.rect(8 + cell_w + 2, 3, mid_w - 4, 18), box_bordered(p.bg_root, scol, 9, 1), [
				ui.label('cmp_st_${gi}', slbl, ui.rect(0, 3, mid_w - 4, 12), ui.TextStyle{
					color:       scol
					size:        8
					font_family: mono_font
					bold:        true
					align:       .center
				}),
			]),
			ui.label('cmp_rn_${gi}', rname, ui.rect(8 + cell_w + mid_w, 4, cell_w - 56, 16), ui.TextStyle{
				color: rcol
				size:  10
				font_family: mono_font
				bold: r.status != 'sync' && r.has_right
			}),
			ui.label('cmp_rm_${gi}', rmeta, ui.rect(8 + cell_w + mid_w + cell_w - 54, 5, 48, 14), ui.TextStyle{
				color:       p.ink_dim
				size:        8
				font_family: mono_font
				align:       .right
			}),
		])
		if r.status != 'sync' {
			if r.has_left {
				kids << ui.button('cmp_send_l_${gi}', 'L>', ui.rect(bounds.width - 72, ry + 3, 26, 18), box_bordered(p.bg_panel_alt, p.cyan, 3, 1), ui.TextStyle{
					color:       p.cyan
					size:        8
					font_family: mono_font
					bold:        true
					align:       .center
				})
			}
			if r.has_right {
				kids << ui.button('cmp_send_r_${gi}', '<R', ui.rect(bounds.width - 42, ry + 3, 26, 18), box_bordered(p.bg_panel_alt, p.magenta, 3, 1), ui.TextStyle{
					color:       p.magenta
					size:        8
					font_family: mono_font
					bold:        true
					align:       .center
				})
			}
		}
	}

	// Pager footer
	pager_y := bounds.height - 30.0
	can_prev := page > 0
	can_next := page + 1 < total_pages
	kids << ui.button('cmp_prev', '< PREV', ui.rect(14, pager_y, 74, 22), box_bordered(if can_prev { p.bg_panel_alt } else { p.bg_surface }, if can_prev { p.yellow } else { p.border_soft }, 4, 1), ui.TextStyle{
		color:       if can_prev { p.yellow } else { p.ink_dim }
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})
	if rows.len > 0 {
		kids << ui.label('cmp_page', 'PAGE ${page + 1} / ${total_pages}  ·  ${offset + 1}-${end} OF ${rows.len}  ·  PGUP/PGDN', ui.rect(94, pager_y + 3, math.max(80.0, bounds.width - 200), 16), ui.TextStyle{
			color:       p.ink_muted
			size:        8
			font_family: mono_font
			align:       .center
		})
	}
	kids << ui.button('cmp_next', 'NEXT >', ui.rect(bounds.width - 88, pager_y, 74, 22), box_bordered(if can_next { p.bg_panel_alt } else { p.bg_surface }, if can_next { p.yellow } else { p.border_soft }, 4, 1), ui.TextStyle{
		color:       if can_next { p.yellow } else { p.ink_dim }
		size:        8
		font_family: mono_font
		bold:        true
		align:       .center
	})

	return cyber_panel('compare_mode', bounds, p.border, p.yellow, 0.84, p, kids)
}

// ── Git Matrix (flashy repo timeline inside the GRAPH tab) ────────────────

pub fn git_commit_rows(bounds_h f64) int {
	content_h := bounds_h - 104.0
	return math.max(1, int((content_h - 28.0 - 38.0) / 48.0))
}

pub fn git_status_rows(bounds_h f64) int {
	content_h := bounds_h - 104.0
	top_h := math.max(140.0, content_h * 0.40)
	return math.max(1, int((top_h - 28.0 - 26.0) / 22.0))
}

fn git_lane_color(l int, p Palette) u32 {
	return match l {
		0 { p.cyan }
		1 { p.magenta }
		2 { p.yellow }
		3 { p.green }
		4 { p.amber }
		else { p.red }
	}
}

fn git_status_color(label string, p Palette) u32 {
	return match label {
		'UNTRACKED' { p.cyan }
		'CONFLICT' { p.red }
		'ADDED' { p.green }
		'DELETED' { p.red }
		'RENAMED' { p.magenta }
		'COPIED' { p.magenta }
		else { p.yellow }
	}
}

// graph_view_toggle renders the RELATIONS / GIT segmented switch in the graph tab header.
pub fn graph_view_toggle(w f64, y f64, active string, p Palette) []ui.Element {
	rel_sel := active != 'git'
	git_sel := active == 'git'
	rx := w - 200.0
	mut out := []ui.Element{}
	out << ui.button_view('graph_view_rel', ui.rect(rx, y, 92, 22), box_glow(if rel_sel { p.magenta_dim } else { p.bg_surface }, if rel_sel { p.magenta } else { p.border }, 4, if rel_sel { 1.6 } else { 1.0 }, p.magenta, if rel_sel { 0.30 } else { 0.0 }, p.effects), [
		ui.label('graph_view_rel_lbl', 'RELATIONS', ui.rect(0, 4, 92, 14), ui.TextStyle{
			color:       if rel_sel { p.magenta } else { p.ink_muted }
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		}),
	])
	out << ui.button_view('graph_view_git', ui.rect(rx + 100.0, y, 92, 22), box_glow(if git_sel { p.yellow_dim } else { p.bg_surface }, if git_sel { p.yellow } else { p.border }, 4, if git_sel { 1.6 } else { 1.0 }, p.yellow, if git_sel { 0.30 } else { 0.0 }, p.effects), [
		ui.label('graph_view_git_lbl', 'GIT', ui.rect(0, 4, 92, 14), ui.TextStyle{
			color:       if git_sel { p.yellow } else { p.ink_muted }
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		}),
	])
	return out
}

// build_git_view renders the Git Matrix: neon lane timeline, working-tree panel, commit inspector.
pub fn build_git_view(state &app.AppState, bounds ui.Rect, p Palette) ui.Element {
	snap := state.git_snapshot
	w := bounds.width
	h := bounds.height
	git_narrow := w < 640.0
	header_h := 86.0
	content_y := 94.0
	content_h := math.max(120.0, h - content_y - 10.0)

	// ── Header ──
	mut ico_path := ui.path_circle(4.5, 4.0, 2.4)
	ico_path << ui.path_circle(13.5, 4.0, 2.4)
	ico_path << ui.path_circle(9.0, 14.0, 2.4)
	ico_path << ui.path_move_to(4.5, 6.4)
	ico_path << ui.path_line_to(4.5, 10.0)
	ico_path << ui.path_line_to(9.0, 12.0)
	ico_path << ui.path_move_to(13.5, 6.4)
	ico_path << ui.path_line_to(13.5, 10.0)
	ico_path << ui.path_line_to(9.0, 12.0)
	mut hdr_kids := [
		ui.shape('git_hdr_ico', ui.rect(12, 11, 18, 18), ico_path, ui.ShapeStyle{
			stroke:       p.yellow
			stroke_width: 1.5
		}),
	]
	title_txt := if snap.available {
		'GIT MATRIX · ${text_trunc(snap.repo_name.to_upper(), 24)}'
	} else {
		'GIT MATRIX · NO REPOSITORY'
	}
	title_avail := math.max(90.0, w - 36.0 - 208.0)
	hdr_kids << ui.label('git_title', text_trunc(title_txt, int(title_avail / 8.2)), ui.rect(36, 9, title_avail, 20), ui.TextStyle{
		color:       p.yellow
		size:        13
		font_family: mono_font
		bold:        true
	})
	hdr_kids << graph_view_toggle(w, 8.0, 'git', p)

	if snap.available {
		// Row 2: stat pills (adaptive width)
		pill_labels := ['STAGED', 'MODIFIED', 'UNTRACKED', 'CONFLICT']
		pill_vals := [snap.staged.str(), snap.modified.str(), snap.untracked.str(), snap.conflicted.str()]
		pill_cols := [p.green, p.yellow, p.cyan, p.red]
		pill_step := math.min(118.0, math.max(70.0, (w - 132.0) / 4.0))
		pill_w := pill_step - 6.0
		pill_lbls := if pill_w < 82.0 { ['STAGED', 'MOD', 'UNTRK', 'CONF'] } else { pill_labels }
		mut px := 14.0
		for i in 0 .. 4 {
			zero := pill_vals[i] == '0'
			pcol := if zero { p.ink_dim } else { pill_cols[i] }
			hdr_kids << ui.view('git_pill_${i}', ui.rect(px, 38, pill_w, 22), box_glow(p.bg_surface_hi, pcol, 4, if zero { 1.0 } else { 1.4 }, pill_cols[i], if zero { 0.0 } else { 0.20 }, p.effects), [
				ui.label('git_pill_l_${i}', '${pill_lbls[i]}  ${pill_vals[i]}', ui.rect(2, 4, pill_w - 4, 14), ui.TextStyle{
					color:       pcol
					size:        9
					font_family: mono_font
					bold:        true
					align:       .center
				}),
			])
			px += pill_step
		}
		// Repo switcher chips
		if snap.repos.len > 1 {
			mut rx := px + 2.0
			for i, repo in snap.repos {
				if rx + 112.0 > w - 114.0 || i >= 5 {
					break
				}
				rn := repo.all_after_last('/')
				sel_repo := repo == snap.repo_root
				hdr_kids << ui.button_view('git_repo_${i}', ui.rect(rx, 38, 112, 22), box_glow(if sel_repo { p.cyan_dim } else { p.bg_surface }, if sel_repo { p.cyan } else { p.border_soft }, 4, if sel_repo { 1.4 } else { 1.0 }, p.cyan, if sel_repo { 0.25 } else { 0.0 }, p.effects), [
					ui.label('git_repo_l_${i}', text_trunc('* ' + rn, 14), ui.rect(3, 4, 106, 14), ui.TextStyle{
						color:       if sel_repo { p.cyan } else { p.ink_muted }
						size:        8
						font_family: mono_font
						bold:        sel_repo
						align:       .center
					}),
				])
				rx += 118.0
			}
		}
		hdr_kids << ui.button_view('git_refresh', ui.rect(w - 102, 38, 88, 22), box_glow(p.bg_surface_hi, p.cyan, 4, 1.2, p.cyan, 0.18, p.effects), [
			ui.label('git_refresh_lbl', 'REFRESH', ui.rect(0, 4, 88, 14), ui.TextStyle{
				color:       p.cyan
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		])
		// Row 3: branch hero chip + sync chip + repo/tracking/remote info
		branch_col := if snap.detached { p.amber } else { p.green }
		branch_txt := 'BRANCH ${text_trunc(snap.branch, 26)}'
		bw := math.min(220.0, f64(branch_txt.len) * 7.4 + 22.0)
		hdr_kids << ui.view('git_branch_chip', ui.rect(14, 62, bw, 18), box_glow(p.bg_surface_hi, branch_col, 4, 1.2, branch_col, 0.22, p.effects), [
			ui.label('git_branch_lbl', branch_txt, ui.rect(6, 3, bw - 12, 13), ui.TextStyle{
				color:       branch_col
				size:        9
				font_family: mono_font
				bold:        true
			}),
		])
		sync_x := 14.0 + bw + 6.0
		sync_txt := if snap.upstream.len == 0 {
			'NO UPSTREAM'
		} else if snap.ahead == 0 && snap.behind == 0 {
			'◆ IN SYNC'
		} else {
			'▲ ${snap.ahead}  ▼ ${snap.behind}'
		}
		sync_col := if snap.upstream.len == 0 {
			p.ink_dim
		} else if snap.ahead == 0 && snap.behind == 0 {
			p.green
		} else if snap.ahead > 0 && snap.behind > 0 {
			p.amber
		} else if snap.ahead > 0 {
			p.cyan
		} else {
			p.magenta
		}
		sync_w := 104.0
		hdr_kids << ui.view('git_sync_chip', ui.rect(sync_x, 62, sync_w, 18), box_bordered(p.bg_surface_hi, sync_col, 4, 1), [
			ui.label('git_sync_lbl', sync_txt, ui.rect(4, 3, sync_w - 8, 13), ui.TextStyle{
				color:       sync_col
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		])
		head_short := if snap.head_hash.len > 9 { snap.head_hash[..9] } else { snap.head_hash }
		info_x := sync_x + sync_w + 8.0
		info_w := math.max(40.0, w - info_x - 14.0)
		mut info_parts := ['REPO ${snap.repo_root}']
		if snap.upstream.len > 0 {
			info_parts << 'TRACKING ${snap.upstream}'
		}
		info_parts << 'HEAD ${head_short}'
		if snap.remote_url.len > 0 {
			info_parts << snap.remote_url
		} else {
			info_parts << 'no remote'
		}
		hdr_kids << ui.label('git_info', text_trunc(info_parts.join(' · '), int(info_w / 5.6)), ui.rect(info_x, 64, info_w, 13), ui.TextStyle{
			color:       p.ink_muted
			size:        9
			font_family: mono_font
		})
	} else {
		hdr_kids << ui.button_view('git_refresh', ui.rect(w - 102, 38, 88, 22), box_bordered(p.bg_surface_hi, p.border, 4, 1), [
			ui.label('git_refresh_lbl', 'REFRESH', ui.rect(0, 4, 88, 14), ui.TextStyle{
				color:       p.ink_muted
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		])
	}

	mut kids := [
		cyber_grid_floor('git_grid_floor', ui.rect(0, content_y, w, math.max(40.0, h - content_y)), p.yellow),
		ui.view('git_hdr', ui.rect(1, 1, w - 2, header_h), box_gradient(p.bg_surface_hi, p.bg_panel, 90, 5, p.border_soft, 0, p.effects), hdr_kids),
	]

	if !snap.available {
		msg := if snap.message.len > 0 {
			snap.message
		} else {
			'No git repository detected here.'
		}
		kids << ui.label('git_empty', '${msg}\n\nBrowse into any git repository — or a parent folder containing repositories — and the Git Matrix lights up automatically.', ui.rect(36, content_y + 60, math.max(120.0, w - 72), 90), ui.TextStyle{
			color:  p.ink_dim
			size:   12
			align:  .center
			lines:  0
			valign: .top
		})
		return cyber_panel('graph_mode', bounds, p.border, p.yellow, 0.82, p, kids)
	}

	// ── Left: commit timeline ──
	mut left_w := math.max(300.0, w * 0.56)
	mut tl_h := content_h
	mut right_x := 10.0 + left_w + 8.0
	mut right_w := math.max(220.0, w - right_x - 10.0)
	mut status_y := content_y
	mut status_h := math.max(140.0, content_h * 0.40)
	mut insp_x := right_x
	mut insp_y := content_y + status_h + 8.0
	mut insp_w := right_w
	mut insp_h := math.max(100.0, content_h - status_h - 8.0)
	if git_narrow {
		// Stacked tier: timeline spans full width, working tree + branches sit side by side below.
		left_w = w - 20.0
		rows_n := math.max(1, int((content_h * 0.46 - 62.0) / 48.0))
		tl_h = 62.0 + f64(rows_n) * 48.0
		if tl_h > content_h - 110.0 {
			tl_h = math.max(96.0, content_h - 110.0)
		}
		by := content_y + tl_h + 8.0
		bh := math.max(90.0, content_h - tl_h - 8.0)
		right_x = 10.0
		right_w = (w - 28.0) * 0.52
		status_y = by
		status_h = bh
		insp_x = right_x + right_w + 8.0
		insp_w = math.max(120.0, w - 10.0 - insp_x)
		insp_y = by
		insp_h = bh
	}
	left_panel := ui.rect(10, content_y, left_w, tl_h)
	status_panel := ui.rect(right_x, status_y, right_w, status_h)
	insp_panel := ui.rect(insp_x, insp_y, insp_w, insp_h)

	// Timeline panel
	rows := if git_narrow { math.max(1, int((tl_h - 62.0) / 48.0)) } else { git_commit_rows(h) }
	max_page := if snap.commits.len == 0 { 0 } else { (snap.commits.len - 1) / rows }
	page := math.min(math.max(0, state.git_commit_page), max_page)
	start_i := page * rows
	mut tl_kids := [
		ui.label('git_tl_title', 'COMMIT TIMELINE', ui.rect(10, 7, 160, 16), ui.TextStyle{
			color:       p.cyan
			size:        10
			font_family: mono_font
			bold:        true
		}),
		ui.label('git_tl_count', '${snap.commits.len} commit(s) · ALL BRANCHES', ui.rect(left_w - 230, 7, 220, 16), ui.TextStyle{
			color:       p.ink_dim
			size:        8
			font_family: mono_font
			align:       .right
		}),
	]
	if snap.commits.len == 0 {
		tl_kids << ui.label('git_tl_empty', 'No commits on any branch yet.\nStage files and create the first commit to start the timeline.', ui.rect(16, tl_h * 0.35, left_w - 32, 60), ui.TextStyle{
			color:  p.ink_dim
			size:   11
			align:  .center
			lines:  0
		})
	} else {
		for ri in 0 .. rows {
			gi := start_i + ri
			if gi >= snap.commits.len {
				break
			}
			c := snap.commits[gi]
			ry := 28.0 + f64(ri) * 48.0
			sel := c.hash == state.git_selected_commit
			head_row := gi == 0
			row_border := if sel { p.yellow } else if head_row { p.cyan } else { p.border_soft }
			row_bg := if sel { p.bg_row_active } else { p.bg_surface_hi }
			mut row_kids := []ui.Element{}
			// Lane rails & node
			mut rail_cmds := []ui.PathCommand{}
			max_l := math.min(6, math.max(c.active_lanes, c.lane + 1))
			for l in 0 .. max_l {
				if l != c.lane {
					lx := 9.0 + f64(l) * 9.0
					rail_cmds << ui.path_move_to(lx, 0.0)
					rail_cmds << ui.path_line_to(lx, 48.0)
				}
			}
			row_kids << ui.shape('git_rails_${gi}', ui.rect(0, 0, 74, 48), rail_cmds, ui.ShapeStyle{
				stroke:         p.border
				stroke_width:   1.0
				stroke_opacity: 0.72
			})
			nx := 9.0 + f64(c.lane) * 9.0
			ncol := git_lane_color(c.lane, p)
			mut node_cmds := ui.path_circle(nx, 22.0, 3.6)
			row_kids << ui.shape('git_node_${gi}', ui.rect(0, 0, 74, 44), node_cmds, ui.ShapeStyle{
				fill:         if sel { p.yellow } else { ncol }
				fill_opacity: 1.0
				stroke:       ncol
				stroke_width: 1.2
				stroke_opacity: 0.65
			})
			_ = node_cmds
			row_kids << ui.shape('git_ring_${gi}', ui.rect(0, 0, 74, 44), ui.path_circle(nx, 22.0, 6.4), ui.ShapeStyle{
				stroke:         ncol
				stroke_width:   1.0
				stroke_opacity: if sel { 0.95 } else { 0.45 }
			})
			// Short hash
			row_kids << ui.label('git_hash_${gi}', c.short_hash, ui.rect(70, 4, 62, 13), ui.TextStyle{
				color:       p.yellow
				size:        10
				font_family: mono_font
				bold:        true
			})
			// Ref badges
			mut bx := 136.0
			for rj in 0 .. math.min(2, c.refs.len) {
				ref := c.refs[rj]
				rcol := if ref == 'HEAD' {
					p.yellow
				} else if ref.starts_with('TAG ') {
					p.amber
				} else if ref.contains('/') {
					p.magenta
				} else {
					p.green
				}
				max_bw := math.max(60.0, left_w - bx - 120.0)
				bw := math.min(max_bw, f64(ref.len) * 6.4 + 14.0)
				if bw < 30.0 {
					break
				}
				row_kids << ui.view('git_ref_${gi}_${rj}', ui.rect(bx, 4, bw, 14), box_bordered(p.bg_root, rcol, 3, 1), [
					ui.label('git_refl_${gi}_${rj}', text_trunc(ref, int(bw / 6.4)), ui.rect(0, 1, bw, 12), ui.TextStyle{
						color:       rcol
						size:        8
						font_family: mono_font
						bold:        true
						align:       .center
					}),
				])
				bx += bw + 4.0
			}
			// Relative time
			row_kids << ui.label('git_time_${gi}', text_trunc(c.rel_time, 18), ui.rect(left_w - 124, 4, 108, 13), ui.TextStyle{
				color:       p.ink_dim
				size:        8
				font_family: mono_font
				align:       .right
			})
			// Subject
			subj_w := math.max(80.0, left_w - 198.0)
			row_kids << ui.label('git_subj_${gi}', text_trunc(c.subject, int(subj_w / 6.6)), ui.rect(70, 17, subj_w, 15), ui.TextStyle{
				color: if sel { p.yellow } else { p.ink }
				size:  11
				bold:  sel
			})
			// Author + shortstat
			row_kids << ui.label('git_author_${gi}', text_trunc(c.author, 18), ui.rect(70, 31, 150, 11), ui.TextStyle{
				color:       p.ink_muted
				size:        8
				font_family: mono_font
			})
			if c.files > 0 {
				stat_txt := '${c.files}f  +${c.insertions}  -${c.deletions}'
				row_kids << ui.label('git_stat_${gi}', stat_txt, ui.rect(left_w - 222, 31, 206, 11), ui.TextStyle{
					color:       p.green
					size:        8
					font_family: mono_font
					align:       .right
				})
			}
			tl_kids << ui.button_view('git_commit_${gi}', ui.rect(8, ry, left_w - 16, 44), box_glow(row_bg, row_border, 4, if sel { 1.6 } else { 1.0 }, if sel { p.yellow } else { ncol }, if sel { 0.30 } else { 0.10 }, p.effects), row_kids)
		}
		// Timeline pager
		py := tl_h - 32.0
		tl_kids << ui.button_view('git_c_prev', ui.rect(10, py, 80, 22), box_bordered(p.bg_surface_hi, if page > 0 { p.cyan } else { p.border }, 4, 1), [
			ui.label('git_c_prev_l', '< PREV', ui.rect(0, 4, 80, 14), ui.TextStyle{
				color:       if page > 0 { p.cyan } else { p.ink_dim }
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		])
		tl_kids << ui.label('git_c_page', 'PAGE ${page + 1} / ${max_page + 1}', ui.rect(left_w * 0.5 - 70, py + 4, 140, 14), ui.TextStyle{
			color:       p.ink_muted
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		})
		tl_kids << ui.button_view('git_c_next', ui.rect(left_w - 90, py, 80, 22), box_bordered(p.bg_surface_hi, if page < max_page { p.cyan } else { p.border }, 4, 1), [
			ui.label('git_c_next_l', 'NEXT >', ui.rect(0, 4, 80, 14), ui.TextStyle{
				color:       if page < max_page { p.cyan } else { p.ink_dim }
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		])
	}
	kids << cyber_panel('git_tl_panel', left_panel, p.border_soft, p.cyan, 0.82, p, tl_kids)

	// ── Right top: working tree ──
	mut wt_kids := [
		ui.label('git_wt_title', 'WORKING TREE', ui.rect(10, 7, 140, 16), ui.TextStyle{
			color:       p.cyan
			size:        10
			font_family: mono_font
			bold:        true
		}),
		ui.label('git_wt_count', '${snap.status_entries.len} change(s)', ui.rect(right_w - 140, 7, 130, 14), ui.TextStyle{
			color:       p.ink_dim
			size:        8
			font_family: mono_font
			align:       .right
		}),
	]
	if snap.status_entries.len == 0 {
		wt_kids << ui.label('git_wt_clean', '◆ WORKING TREE CLEAN', ui.rect(12, status_h * 0.42, right_w - 24, 18), ui.TextStyle{
			color:       p.green
			size:        11
			font_family: mono_font
			bold:        true
			align:       .center
		})
		wt_kids << ui.label('git_wt_clean_sub', 'No staged, modified, or untracked files.', ui.rect(12, status_h * 0.42 + 22, right_w - 24, 14), ui.TextStyle{
			color:  p.ink_dim
			size:   9
			align:  .center
		})
	} else {
		st_rows := if git_narrow { math.max(1, int((status_h - 54.0) / 22.0)) } else { git_status_rows(h) }
		st_max_page := (snap.status_entries.len - 1) / st_rows
		st_page := math.min(math.max(0, state.git_status_page), st_max_page)
		st_start := st_page * st_rows
		for ri in 0 .. st_rows {
			si := st_start + ri
			if si >= snap.status_entries.len {
				break
			}
			se := snap.status_entries[si]
			sy := 28.0 + f64(ri) * 22.0
			sel := si == state.git_selected_status
			scol := git_status_color(se.label, p)
			short_lbl := match se.label {
				'UNTRACKED' { '??' }
				'CONFLICT' { 'UU' }
				'ADDED' { 'A' }
				'DELETED' { 'D' }
				'RENAMED' { 'R' }
				'COPIED' { 'C' }
				else { 'M' }
			}
			mut wk := [
				ui.view('git_st_badge_${si}', ui.rect(6, 2, 28, 16), box_bordered(p.bg_root, scol, 3, 1), [
					ui.label('git_st_badge_l_${si}', short_lbl, ui.rect(0, 1, 28, 12), ui.TextStyle{
						color:       scol
						size:        8
						font_family: mono_font
						bold:        true
						align:       .center
					}),
				]),
				ui.label('git_st_path_${si}', text_trunc(se.path, int((right_w - 108.0) / 6.4)), ui.rect(40, 3, math.max(60.0, right_w - 108.0), 14), ui.TextStyle{
					color: if sel { p.yellow } else { p.ink }
					size:  9
					bold:  sel
				}),
				ui.label('git_st_lbl_${si}', se.label, ui.rect(right_w - 72, 3, 58, 12), ui.TextStyle{
					color:       scol
					size:        7
					font_family: mono_font
					align:       .right
				}),
			]
			wt_kids << ui.button_view('git_status_${si}', ui.rect(6, sy, right_w - 12, 20), box_glow(if sel { p.bg_row_active } else { p.bg_surface_hi }, if sel { p.yellow } else { p.border_soft }, 3, if sel { 1.4 } else { 1.0 }, scol, if sel { 0.25 } else { 0.0 }, p.effects), wk)
		}
		if st_max_page > 0 {
			py := status_h - 26.0
			wt_kids << ui.button_view('git_st_prev', ui.rect(8, py, 58, 18), box_bordered(p.bg_surface_hi, if st_page > 0 { p.cyan } else { p.border }, 3, 1), [
				ui.label('git_st_prev_l', '<', ui.rect(0, 2, 58, 13), ui.TextStyle{
					color:       if st_page > 0 { p.cyan } else { p.ink_dim }
					size:        9
					font_family: mono_font
					align:       .center
				}),
			])
			wt_kids << ui.label('git_st_page', '${st_page + 1}/${st_max_page + 1}', ui.rect(right_w * 0.5 - 30, py + 2, 60, 13), ui.TextStyle{
				color:       p.ink_muted
				size:        8
				font_family: mono_font
				align:       .center
			})
			wt_kids << ui.button_view('git_st_next', ui.rect(right_w - 66, py, 58, 18), box_bordered(p.bg_surface_hi, if st_page < st_max_page { p.cyan } else { p.border }, 3, 1), [
				ui.label('git_st_next_l', '>', ui.rect(0, 2, 58, 13), ui.TextStyle{
					color:       if st_page < st_max_page { p.cyan } else { p.ink_dim }
					size:        9
					font_family: mono_font
					align:       .center
				}),
			])
		}
	}
	kids << cyber_panel('git_wt_panel', status_panel, p.border_soft, p.cyan, 0.82, p, wt_kids)

	// ── Right bottom: commit inspector or branches ──
	mut in_kids := []ui.Element{}
	if state.git_selected_commit.len > 0 {
		in_kids << ui.button_view('git_clear_sel', ui.rect(insp_w - 76, 6, 68, 18), box_bordered(p.bg_surface_hi, p.yellow, 3, 1), [
			ui.label('git_clear_sel_l', 'CLOSE', ui.rect(0, 2, 68, 12), ui.TextStyle{
				color:       p.yellow
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		])
	}
	if state.git_selected_commit.len > 0 {
		commit := snap.commits.filter(it.hash == state.git_selected_commit)
		in_kids << ui.label('git_insp_title', 'COMMIT INSPECTOR', ui.rect(10, 7, 150, 16), ui.TextStyle{
			color:       p.yellow
			size:        10
			font_family: mono_font
			bold:        true
		})
		if commit.len > 0 {
			c := commit[0]
			in_kids << ui.label('git_insp_hash', '${c.short_hash}  ${text_trunc(c.hash, 40)}', ui.rect(10, 25, insp_w - 20, 13), ui.TextStyle{
				color:       p.yellow
				size:        8
				font_family: mono_font
				bold:        true
			})
			in_kids << ui.label('git_insp_subj', text_trunc(c.subject, int((insp_w - 20.0) / 6.6)), ui.rect(10, 39, insp_w - 20, 15), ui.TextStyle{
				color: p.ink
				size:  11
				bold:  true
			})
			meta_txt := '${text_trunc(c.author, 20)} · ${c.rel_time} · ${c.parents.len} parent(s) · ${c.files}f +${c.insertions} -${c.deletions}'
			in_kids << ui.label('git_insp_meta', text_trunc(meta_txt, int((insp_w - 20.0) / 5.6)), ui.rect(10, 55, insp_w - 20, 12), ui.TextStyle{
				color:       p.ink_muted
				size:        8
				font_family: mono_font
			})
		} else {
			in_kids << ui.label('git_insp_hash', state.git_selected_commit, ui.rect(10, 25, insp_w - 20, 13), ui.TextStyle{
				color:       p.yellow
				size:        8
				font_family: mono_font
			})
		}
		files := state.git_commit_files
		files_y := 74.0
		avail_rows := math.max(0, int((insp_h - files_y - 8.0) / 18.0))
		if files.len == 0 {
			in_kids << ui.label('git_insp_nofiles', 'No file diff data for this commit.', ui.rect(10, files_y + 8, insp_w - 20, 14), ui.TextStyle{
				color:  p.ink_dim
				size:   9
				align:  .center
			})
		} else {
			for fi in 0 .. math.min(avail_rows, files.len) {
				f := files[fi]
				fy := files_y + f64(fi) * 18.0
				stcol := match f.status {
					'A' { p.green }
					'D' { p.red }
					'R' { p.magenta }
					'M' { p.yellow }
					else { p.cyan }
				}
				add_txt := if f.additions < 0 { 'bin' } else { '+${f.additions} -${f.deletions}' }
				in_kids << ui.view('git_cf_${fi}', ui.rect(8, fy, insp_w - 16, 17), box_flat(p.bg_surface_hi, 3), [
					ui.label('git_cf_st_${fi}', f.status, ui.rect(5, 2, 14, 13), ui.TextStyle{
						color:       stcol
						size:        9
						font_family: mono_font
						bold:        true
					}),
					ui.label('git_cf_p_${fi}', text_trunc(f.path, int((insp_w - 140.0) / 6.2)), ui.rect(22, 3, math.max(60.0, insp_w - 140.0), 12), ui.TextStyle{
						color:       p.ink
						size:        8
						font_family: mono_font
					}),
					ui.label('git_cf_s_${fi}', add_txt, ui.rect(insp_w - 110, 3, 94, 12), ui.TextStyle{
						color:       p.green
						size:        8
						font_family: mono_font
						align:       .right
					}),
				])
			}
			if files.len > avail_rows && avail_rows > 0 {
				in_kids << ui.label('git_insp_more', '+${files.len - avail_rows} more file(s) in this commit', ui.rect(10, insp_h - 16, insp_w - 20, 12), ui.TextStyle{
					color:       p.ink_dim
					size:        8
					font_family: mono_font
					align:       .right
				})
			}
		}
	} else {
		in_kids << ui.label('git_insp_title', 'BRANCHES & REMOTE', ui.rect(10, 7, 170, 16), ui.TextStyle{
			color:       p.cyan
			size:        10
			font_family: mono_font
			bold:        true
		})
		in_kids << ui.label('git_insp_hint', 'Select a commit to inspect its files.', ui.rect(10, 24, insp_w - 20, 12), ui.TextStyle{
			color:       p.ink_dim
			size:        8
			font_family: mono_font
		})
		by := 40.0
		max_b := math.max(0, int((insp_h - by - 8.0) / 19.0))
		if snap.branches.len == 0 {
			in_kids << ui.label('git_br_empty', 'No branches found.', ui.rect(10, by + 6, insp_w - 20, 14), ui.TextStyle{
				color:  p.ink_dim
				size:   9
				align:  .center
			})
		} else {
			for bi in 0 .. math.min(max_b, snap.branches.len) {
				br := snap.branches[bi]
				bcol := if br.current {
					p.yellow
				} else if br.remote {
					p.magenta
				} else {
					p.green
				}
				bglyph := if br.current {
					'●'
				} else if br.remote {
					'@'
				} else {
					'○'
				}
				in_kids << ui.view('git_br_${bi}', ui.rect(8, by + f64(bi) * 19.0, insp_w - 16, 18), box_flat(if br.current { p.bg_row_active } else { p.bg_surface_hi }, 3), [
					ui.label('git_br_l_${bi}', '${bglyph} ${text_trunc(br.name, int((insp_w - 96.0) / 6.2))}', ui.rect(6, 3, math.max(60.0, insp_w - 96.0), 13), ui.TextStyle{
						color:       bcol
						size:        9
						font_family: mono_font
						bold:        br.current
					}),
					ui.label('git_br_r_${bi}', if br.current { 'HEAD' } else if br.remote { 'REMOTE' } else { 'LOCAL' }, ui.rect(insp_w - 80, 3, 64, 12), ui.TextStyle{
						color:       if br.current { p.yellow } else { p.ink_dim }
						size:        7
						font_family: mono_font
						align:       .right
					}),
				])
			}
			if snap.branches.len > max_b && max_b > 0 {
				in_kids << ui.label('git_br_more', '+${snap.branches.len - max_b} more branch(es)', ui.rect(10, insp_h - 16, insp_w - 20, 12), ui.TextStyle{
					color:       p.ink_dim
					size:        8
					font_family: mono_font
					align:       .right
				})
			}
		}
	}
	kids << cyber_panel('git_insp_panel', insp_panel, p.border_soft, p.yellow, 0.82, p, in_kids)

	return cyber_panel('graph_mode', bounds, p.border, p.yellow, 0.82, p, kids)
}
