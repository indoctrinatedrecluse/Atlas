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

	// Use precomputed cached_top_ranked (zero per-frame clone/sort!).
	ranked := pane.cached_top_ranked
	mut total_bytes := i64(0)
	mut max_bytes := i64(0)
	for e in ranked {
		total_bytes += e.size
		if e.size > max_bytes {
			max_bytes = e.size
		}
	}

	status_lbl := if state.scanning_active {
		'SCANNING...'
	} else {
		'${ranked.len} ITEMS · ${domain.format_bytes(total_bytes)}'
	}

	mut kids := [
		cyber_grid_floor('sp_grid_floor', ui.rect(0, header_h, bounds.width, bounds.height - header_h), p.cyan),
		ui.view('sp_hdr', ui.rect(1, 1, bounds.width - 2, header_h - 1), box_gradient(p.bg_surface_hi, p.bg_panel, 90, 5, p.border_soft, 0, p.effects), [
			mode_icon('sp_hdr_ico', .spatial, ui.rect(12, 16, 18, 18), p.yellow),
			ui.label('sp_title', 'SPATIAL WORKSPACE · ${text_trunc(pane.path, 34)}', ui.rect(36, 14, math.max(140.0, bounds.width - 420), 22), ui.TextStyle{
				color:       p.yellow
				size:        12
				font_family: mono_font
				bold:        true
			}),
			ui.label('sp_stat', status_lbl, ui.rect(bounds.width - 376, 17, 134, 16), ui.TextStyle{
				color:       if state.scanning_active { p.magenta } else { p.cyan }
				size:        8
				font_family: mono_font
				bold:        true
				align:       .right
			}),
			ui.button('sp_rescan', 'RESCAN', ui.rect(bounds.width - 236, 11, 66, 28), box_bordered(p.bg_panel_alt, p.magenta, 4, 1), ui.TextStyle{
				color:       p.magenta
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('sp_up', 'UP', ui.rect(bounds.width - 164, 11, 68, 28), box_bordered(p.bg_panel_alt, p.cyan, 4, 1), ui.TextStyle{
				color:       p.cyan
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('sp_open', 'DRILL IN', ui.rect(bounds.width - 90, 11, 78, 28), box_glow(p.yellow, p.yellow, 4, 1, p.yellow, 0.25, p.effects), ui.TextStyle{
				color:       p.on_accent
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		]),
	]

	// Balanced 4-column glowing cluster cards with clean pagination across ALL items!
	pager_h := 28.0
	stage_y := header_h + 12.0
	stage_h := math.max(140.0, bounds.height - stage_y - pager_h - map_bar_h - 12.0)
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
		accent := if sel { p.yellow } else { p.entry_color(e) }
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

		kids << ui.button_view('spatial_tile_${gi}', ui.rect(cx, cy, card_w, card_h), ui.BoxStyle{
			bg:            if sel { p.yellow_dim } else { tile_color(e, p) }
			radius:        6
			opacity:       if p.effects { 0.80 } else { 1.0 }
			border_color:  accent
			border_left:   if sel { 2.0 } else { 1.2 }
			border_top:    if sel { 2.0 } else { 1.2 }
			border_right:  if sel { 2.0 } else { 1.2 }
			border_bottom: if sel { 2.0 } else { 1.2 }
			shadow:        if p.effects && sel { ui.BoxShadow{ color: p.yellow, opacity: 0.30, blur: 12.0 } } else { ui.BoxShadow{} }
		}, [
			ui.view('sp_c_top_${gi}', ui.rect(0, 0, card_w, 2), box_flat(accent, 1), []ui.Element{}),
			entry_icon('sp_c_ic_${gi}', e, ui.rect(10, 10, 16, 16), accent),
			ui.label('sp_c_pct_${gi}', if total_bytes > 0 && e.size > 0 { '${pct}%' } else { '' }, ui.rect(card_w - 46, 10, 36, 15), ui.TextStyle{
				color:       accent
				size:        9
				font_family: mono_font
				bold:        true
				align:       .right
			}),
			ui.label('sp_c_nm_${gi}', text_trunc(e.name, 18), ui.rect(10, 31, card_w - 20, 18), ui.TextStyle{
				color: if sel { p.yellow } else { p.ink }
				size:  11
				bold:  true
			}),
			ui.label('sp_c_sz_${gi}', '${sz_txt} · ${sub_txt}', ui.rect(10, 50, card_w - 20, 14), ui.TextStyle{
				color:       p.ink_muted
				size:        8
				font_family: mono_font
			}),
			ui.view('sp_c_tr_${gi}', ui.rect(10, card_h - 14, card_w - 20, 5), box_flat(p.bg_root, 2), [
				ui.view('sp_c_fl_${gi}', ui.rect(0, 0, math.max(3.0, (card_w - 20.0) * bar_ratio), 5), box_flat(accent, 2), []ui.Element{}),
			]),
		])
	}

	if ranked.len == 0 {
		kids << ui.label('sp_empty', 'No entries in this folder to visualize.', ui.rect(20, 110, bounds.width - 40, 28), ui.TextStyle{
			color: p.ink_dim
			size:  13
			align: .center
		})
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
		ui.label('sp_page_lbl', 'PAGE ${cur_page + 1} / ${total_pages}  ·  ${shown_range}  (PgUp / PgDn)', ui.rect(84, 3, math.max(120.0, bounds.width - 196), 16), ui.TextStyle{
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
	// Compact legend row showing exact top-5 sizes & percentages
	leg_n := math.min(5, ranked.len)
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
	pane := state.active_pane_ref()
	edges := state.graph_edges
	header_h := 56.0

	mut kids := [
		cyber_grid_floor('gr_grid_floor', ui.rect(0, header_h, bounds.width, bounds.height - header_h), p.magenta),
		ui.view('gr_hdr', ui.rect(1, 1, bounds.width - 2, header_h - 1), box_gradient(p.bg_surface_hi, p.bg_panel, 90, 5, p.border_soft, 0, p.effects), [
			mode_icon('gr_hdr_ico', .graph, ui.rect(12, 10, 18, 18), p.magenta),
			ui.label('gr_title', 'RELATIONSHIP GRAPH · ${text_trunc(pane.path, 36)}', ui.rect(36, 10, bounds.width - 52, 20), ui.TextStyle{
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
	mut kids := [
		ui.label('sr_title', 'SEARCH & DISCOVERY', ui.rect(14, 14, bounds.width - 28, 22), ui.TextStyle{
			color:       p.cyan
			size:        13
			font_family: mono_font
			bold:        true
		}),
		ui.text_field_with_change_and_submit('global_search_input', 'global_search_submit', 'Search filename, extension or tag (e.g. wall, png, atlas)...', state.search_query, ui.rect(14, 44, math.max(150.0, bounds.width - 470), 32), box_bordered(p.bg_root, p.cyan, 4, 1), ui.TextStyle{
			color:       p.ink
			size:        12
			font_family: mono_font
		}, 0),
		ui.button('global_search_go', 'SEARCH', ui.rect(bounds.width - 448, 44, 72, 32), box_glow(p.cyan, p.cyan, 4, 1, p.cyan, 0.28, p.effects), ui.TextStyle{
			color:       p.on_accent
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('search_everything', if state.everything.available { 'EVR' } else { 'EVR-' }, ui.rect(bounds.width - 370, 44, 52, 32), box_bordered(p.bg_panel_alt, if state.everything.available { p.green } else { p.border_soft }, 4, 1), ui.TextStyle{
			color:       if state.everything.available { p.green } else { p.ink_dim }
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('search_save', 'SAVE', ui.rect(bounds.width - 312, 44, 58, 32), box_bordered(p.bg_panel_alt, p.magenta, 4, 1), ui.TextStyle{
			color:       p.magenta
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('search_find_dups', 'FIND DUPS', ui.rect(bounds.width - 248, 44, 96, 32), box_bordered(p.bg_panel_alt, p.amber, 4, 1), ui.TextStyle{
			color:       p.amber
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('search_index_now', 'INDEX NOW', ui.rect(bounds.width - 146, 44, 132, 32), box_bordered(p.bg_panel_alt, p.yellow, 4, 1), ui.TextStyle{
			color:       p.yellow
			size:        9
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
		kids << ui.button_view('search_hit_${gi}', ui.rect(14, y, bounds.width - 28, 28), box_bordered(p.bg_surface, p.border_soft, 4, 1), [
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
		kids << ui.label('sr_page', 'PAGE ${page + 1} / ${total_pages}  ·  ${offset + 1}-${end} OF ${state.search_results.len}  ·  PGUP/PGDN', ui.rect(94, pager_y + 3, math.max(80.0, bounds.width - 200), 16), ui.TextStyle{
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
		} else if j.status in [.failed, .skipped, .cancelled] {
			fail_n++
		}
	}

	mut kids := [
		ui.view('op_hdr', ui.rect(1, 1, bounds.width - 2, 48), box_gradient(p.bg_surface_hi, p.bg_panel, 90, 5, p.border_soft, 0, p.effects), [
			mode_icon('op_hdr_ico', .operations, ui.rect(12, 15, 17, 17), p.yellow),
			ui.label('op_title', 'OPERATIONS & HISTORY', ui.rect(34, 14, math.max(120.0, bounds.width - 540), 20), ui.TextStyle{
				color:       p.yellow
				size:        12
				font_family: mono_font
				bold:        true
			}),
			ui.button('ops_undo', '< UNDO (${undo_n})', ui.rect(bounds.width - 500, 10, 88, 28), box_glow(if undo_n > 0 { p.cyan_dim } else { p.bg_panel_alt }, if undo_n > 0 { p.cyan } else { p.border }, 4, 1, p.cyan, 0.22, p.effects && undo_n > 0), ui.TextStyle{
				color:       if undo_n > 0 { p.cyan } else { p.ink_dim }
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('ops_redo', 'REDO (${redo_n}) >', ui.rect(bounds.width - 406, 10, 88, 28), box_glow(if redo_n > 0 { p.magenta_dim } else { p.bg_panel_alt }, if redo_n > 0 { p.magenta } else { p.border }, 4, 1, p.magenta, 0.22, p.effects && redo_n > 0), ui.TextStyle{
				color:       if redo_n > 0 { p.magenta } else { p.ink_dim }
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('ops_toggle_trash', if state.use_trash { 'TRASH: ON' } else { 'TRASH: PERM' }, ui.rect(bounds.width - 312, 10, 92, 28), box_bordered(p.bg_panel_alt, if state.use_trash { p.green } else { p.red }, 4, 1), ui.TextStyle{
				color:       if state.use_trash { p.green } else { p.red }
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('ops_bench_10k', 'BENCH 10K', ui.rect(bounds.width - 214, 10, 88, 28), box_bordered(p.bg_panel_alt, p.cyan, 4, 1), ui.TextStyle{
				color:       p.cyan
				size:        8
				font_family: mono_font
				bold:        true
				align:       .center
			}),
			ui.button('ops_run_all', 'RUN QUEUE', ui.rect(bounds.width - 120, 10, 108, 28), box_glow(p.yellow, p.yellow, 4, 1, p.yellow, 0.25, p.effects), ui.TextStyle{
				color:       p.on_accent
				size:        9
				font_family: mono_font
				bold:        true
				align:       .center
			}),
		]),
	]

	// 4 glowing KPI stat cards
	kpi_y := 56.0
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

	// Split main body: Left = Job Queue, Right = Visual Undo/Redo Timeline
	body_y := kpi_y + kpi_h + 10.0
	audit_h := 112.0
	body_h := math.max(180.0, bounds.height - body_y - audit_h - 16.0)
	left_w := math.max(240.0, (bounds.width - 36.0) * 0.52)
	right_x := 14.0 + left_w + 8.0
	right_w := math.max(220.0, bounds.width - right_x - 14.0)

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
		ui.label('tl_now_txt', 'NOW · CURRENT DISK STATE', ui.rect(8, 4, right_w - 64, 14), ui.TextStyle{
			color:       p.yellow
			size:        8
			font_family: mono_font
			bold:        true
		}),
	])
	ty += 30.0

	// Past (Undo) nodes — most recent first
	if state.engine.undo_stack.len == 0 {
		tkids << ui.label('op_tl_empty', 'History empty — execute a copy, move, rename, or mkdir.', ui.rect(38, ty + 4, right_w - 50, 32), ui.TextStyle{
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
