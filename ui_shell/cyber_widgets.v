module ui_shell

import math
import ui
import domain

// chamfer_path builds a sharp 45-degree clipped cyberpunk octagon frame.
pub fn chamfer_path(w f64, h f64, cut f64) []ui.PathCommand {
	c := math.min(cut, math.min(w, h) * 0.35)
	return [
		ui.path_move_to(c, 0.5),
		ui.path_line_to(w - c, 0.5),
		ui.path_line_to(w - 0.5, c),
		ui.path_line_to(w - 0.5, h - c),
		ui.path_line_to(w - c, h - 0.5),
		ui.path_line_to(c, h - 0.5),
		ui.path_line_to(0.5, h - c),
		ui.path_line_to(0.5, c),
		ui.path_close(),
	]
}

// corner_brackets draws glowing L-shaped tech reticles at the four corners of a panel.
pub fn corner_brackets(id string, w f64, h f64, len f64, color u32, stroke_w f64) ui.Element {
	l := math.min(len, math.min(w, h) * 0.3)
	o := 1.0
	cmds := [
		// Top-left
		ui.path_move_to(o, o + l),
		ui.path_line_to(o, o),
		ui.path_line_to(o + l, o),
		// Top-right
		ui.path_move_to(w - o - l, o),
		ui.path_line_to(w - o, o),
		ui.path_line_to(w - o, o + l),
		// Bottom-right
		ui.path_move_to(w - o, h - o - l),
		ui.path_line_to(w - o, h - o),
		ui.path_line_to(w - o - l, h - o),
		// Bottom-left
		ui.path_move_to(o + l, h - o),
		ui.path_line_to(o, h - o),
		ui.path_line_to(o, h - o - l),
	]
	return ui.shape(id, ui.rect(0, 0, w, h), cmds, ui.ShapeStyle{
		stroke:         color
		stroke_width:   stroke_w
		stroke_opacity: 0.92
	})
}

// cyber_panel builds a translucent glass panel with subtle neon rim + corner L-brackets.
pub fn cyber_panel(id string, frame ui.Rect, border_col u32, bracket_col u32, opacity f64, p Palette, children []ui.Element) ui.Element {
	fill_op := if p.effects { opacity } else { 1.0 }
	shadow := if p.effects {
		ui.BoxShadow{
			color:   border_col
			opacity: 0.14
			blur:    12.0
		}
	} else {
		ui.BoxShadow{}
	}
	mut kids := []ui.Element{cap: children.len + 2}
	if p.effects {
		kids << corner_brackets('${id}_brk', frame.width, frame.height, 10.0, bracket_col, 1.6)
	}
	kids << children
	return ui.view(id, frame, ui.BoxStyle{
		bg:            p.bg_panel
		radius:        4
		opacity:       fill_op
		border_color:  border_col
		border_left:   1
		border_top:    1
		border_right:  1
		border_bottom: 1
		shadow:        shadow
	}, kids)
}

// tech_divider renders a thin glowing technical rule with diamond end accents.
pub fn tech_divider(id string, frame ui.Rect, color u32) ui.Element {
	y := frame.height / 2.0
	cmds := [
		ui.path_move_to(4, y),
		ui.path_line_to(frame.width - 4, y),
		ui.path_move_to(0, y),
		ui.path_line_to(3, y - 2.5),
		ui.path_line_to(6, y),
		ui.path_line_to(3, y + 2.5),
		ui.path_close(),
		ui.path_move_to(frame.width - 6, y),
		ui.path_line_to(frame.width - 3, y - 2.5),
		ui.path_line_to(frame.width, y),
		ui.path_line_to(frame.width - 3, y + 2.5),
		ui.path_close(),
	]
	return ui.shape(id, frame, cmds, ui.ShapeStyle{
		fill:           color
		stroke:         color
		stroke_width:   0.8
		stroke_opacity: 0.55
		fill_opacity:   0.75
	})
}

// mode_icon draws crisp custom icons matching Mockup 4's topbar mode tabs.
pub fn mode_icon(id string, mode domain.AppMode, frame ui.Rect, color u32) ui.Element {
	w := frame.width
	h := frame.height
	path := match mode {
		.browser {
			[
				ui.path_move_to(1, h * 0.22),
				ui.path_line_to(w * 0.42, h * 0.22),
				ui.path_line_to(w * 0.54, h * 0.36),
				ui.path_line_to(w - 1, h * 0.36),
				ui.path_line_to(w - 1, h * 0.86),
				ui.path_line_to(1, h * 0.86),
				ui.path_close(),
			]
		}
		.spatial {
			// Isometric 3D cube
			[
				ui.path_move_to(w * 0.5, 1),
				ui.path_line_to(w - 1.5, h * 0.30),
				ui.path_line_to(w - 1.5, h * 0.72),
				ui.path_line_to(w * 0.5, h - 1),
				ui.path_line_to(1.5, h * 0.72),
				ui.path_line_to(1.5, h * 0.30),
				ui.path_close(),
				ui.path_move_to(1.5, h * 0.30),
				ui.path_line_to(w * 0.5, h * 0.52),
				ui.path_line_to(w - 1.5, h * 0.30),
				ui.path_move_to(w * 0.5, h * 0.52),
				ui.path_line_to(w * 0.5, h - 1),
			]
		}
		.graph {
			// Three connected nodes
			mut p := ui.path_circle(w * 0.22, h * 0.75, 2.0)
			p << ui.path_circle(w * 0.78, h * 0.75, 2.0)
			p << ui.path_circle(w * 0.5, h * 0.22, 2.2)
			p << ui.path_move_to(w * 0.5, h * 0.28)
			p << ui.path_line_to(w * 0.25, h * 0.68)
			p << ui.path_move_to(w * 0.5, h * 0.28)
			p << ui.path_line_to(w * 0.75, h * 0.68)
			p
		}
		.search {
			mut p := ui.path_circle(w * 0.42, h * 0.42, w * 0.28)
			p << ui.path_move_to(w * 0.64, h * 0.64)
			p << ui.path_line_to(w - 1.5, h - 1.5)
			p
		}
		.operations {
			// Stacked chevron layers
			[
				ui.path_move_to(w * 0.5, 1.5),
				ui.path_line_to(w - 1.5, h * 0.34),
				ui.path_line_to(w * 0.5, h * 0.52),
				ui.path_line_to(1.5, h * 0.34),
				ui.path_close(),
				ui.path_move_to(1.5, h * 0.56),
				ui.path_line_to(w * 0.5, h * 0.74),
				ui.path_line_to(w - 1.5, h * 0.56),
				ui.path_move_to(1.5, h * 0.76),
				ui.path_line_to(w * 0.5, h * 0.94),
				ui.path_line_to(w - 1.5, h * 0.76),
			]
		}
		.plugins {
			// Hexagon bolt
			[
				ui.path_move_to(w * 0.3, 1.5),
				ui.path_line_to(w * 0.7, 1.5),
				ui.path_line_to(w - 1.2, h * 0.5),
				ui.path_line_to(w * 0.7, h - 1.5),
				ui.path_line_to(w * 0.3, h - 1.5),
				ui.path_line_to(1.2, h * 0.5),
				ui.path_close(),
			]
		}
		.compare {
			// Two opposing sync arrows
			[
				ui.path_move_to(1.5, h * 0.32),
				ui.path_line_to(w - 4.0, h * 0.32),
				ui.path_move_to(w - 7.0, h * 0.14),
				ui.path_line_to(w - 1.5, h * 0.32),
				ui.path_line_to(w - 7.0, h * 0.50),
				ui.path_move_to(w - 1.5, h * 0.68),
				ui.path_line_to(4.0, h * 0.68),
				ui.path_move_to(7.0, h * 0.50),
				ui.path_line_to(1.5, h * 0.68),
				ui.path_line_to(7.0, h * 0.86),
			]
		}
	}
	return ui.shape(id, frame, path, ui.ShapeStyle{
		stroke:       color
		stroke_width: 1.4
	})
}

// section_icon draws crisp mini header icons for sidebar & inspector sections.
pub fn section_icon(id string, kind string, frame ui.Rect, color u32) ui.Element {
	w := frame.width
	h := frame.height
	path := match kind {
		'workspaces' {
			[
				ui.path_move_to(1, 1),
				ui.path_line_to(w * 0.44, 1),
				ui.path_line_to(w * 0.44, h * 0.44),
				ui.path_line_to(1, h * 0.44),
				ui.path_close(),
				ui.path_move_to(w * 0.56, 1),
				ui.path_line_to(w - 1, 1),
				ui.path_line_to(w - 1, h * 0.44),
				ui.path_line_to(w * 0.56, h * 0.44),
				ui.path_close(),
				ui.path_move_to(1, h * 0.56),
				ui.path_line_to(w * 0.44, h * 0.56),
				ui.path_line_to(w * 0.44, h - 1),
				ui.path_line_to(1, h - 1),
				ui.path_close(),
				ui.path_move_to(w * 0.56, h * 0.56),
				ui.path_line_to(w - 1, h * 0.56),
				ui.path_line_to(w - 1, h - 1),
				ui.path_line_to(w * 0.56, h - 1),
				ui.path_close(),
			]
		}
		'drives' {
			[
				ui.path_move_to(1.5, h * 0.25),
				ui.path_line_to(w - 1.5, h * 0.25),
				ui.path_line_to(w - 1.5, h * 0.8),
				ui.path_line_to(1.5, h * 0.8),
				ui.path_close(),
				ui.path_move_to(4, h * 0.55),
				ui.path_line_to(w - 4, h * 0.55),
			]
		}
		'tags' {
			[
				ui.path_move_to(1.5, h * 0.5),
				ui.path_line_to(w * 0.5, 1.5),
				ui.path_line_to(w - 1.5, 1.5),
				ui.path_line_to(w - 1.5, h * 0.5),
				ui.path_line_to(w * 0.5, h - 1.5),
				ui.path_close(),
			]
		}
		'quick' {
			[
				ui.path_move_to(w * 0.5, 1),
				ui.path_line_to(w * 0.5, h * 0.62),
				ui.path_move_to(w * 0.22, h * 0.38),
				ui.path_line_to(w * 0.5, h * 0.68),
				ui.path_line_to(w * 0.78, h * 0.38),
				ui.path_move_to(1, h - 1.5),
				ui.path_line_to(w - 1, h - 1.5),
			]
		}
		'activity' {
			[
				ui.path_move_to(1, h * 0.6),
				ui.path_line_to(w * 0.3, h * 0.6),
				ui.path_line_to(w * 0.46, h * 0.16),
				ui.path_line_to(w * 0.62, h * 0.86),
				ui.path_line_to(w * 0.76, h * 0.52),
				ui.path_line_to(w - 1, h * 0.52),
			]
		}
		else {
			ui.path_circle(w * 0.5, h * 0.5, w * 0.38)
		}
	}
	return ui.shape(id, frame, path, ui.ShapeStyle{
		stroke:       color
		stroke_width: 1.3
	})
}

// glow_folder_card draws Mockup 4 bottom's signature glowing double-walled neon folder silhouette!
pub fn glow_folder_card(id string, frame ui.Rect, accent u32, inner_tint u32, selected bool, effects bool) ui.Element {
	w := frame.width
	h := frame.height
	outer_back := [
		ui.path_move_to(3, h * 0.16),
		ui.path_line_to(w * 0.38, h * 0.16),
		ui.path_line_to(w * 0.48, h * 0.30),
		ui.path_line_to(w - 3, h * 0.30),
		ui.path_line_to(w - 3, h - 3),
		ui.path_line_to(3, h - 3),
		ui.path_close(),
	]
	front_flap := [
		ui.path_move_to(6, h * 0.40),
		ui.path_line_to(w - 6, h * 0.40),
		ui.path_line_to(w - 3, h - 3),
		ui.path_line_to(3, h - 3),
		ui.path_close(),
	]
	inner_lines := [
		ui.path_move_to(10, h * 0.56),
		ui.path_line_to(w - 10, h * 0.56),
		ui.path_move_to(10, h * 0.70),
		ui.path_line_to(w - 16, h * 0.70),
	]
	mut kids := []ui.Element{}
	if effects {
		// Soft outer neon halo layer
		kids << ui.shape('${id}_halo', ui.rect(0, 0, w, h), outer_back, ui.ShapeStyle{
			stroke:         accent
			stroke_width:   4.2
			stroke_opacity: if selected { 0.34 } else { 0.18 }
		})
	}
	kids << ui.shape('${id}_back', ui.rect(0, 0, w, h), outer_back, ui.ShapeStyle{
		fill:           inner_tint
		fill_opacity:   0.78
		stroke:         accent
		stroke_width:   1.6
		stroke_opacity: 0.96
	})
	kids << ui.shape('${id}_flap', ui.rect(0, 0, w, h), front_flap, ui.ShapeStyle{
		fill:           accent
		fill_opacity:   if selected { 0.24 } else { 0.12 }
		stroke:         accent
		stroke_width:   1.1
		stroke_opacity: 0.85
	})
	kids << ui.shape('${id}_lines', ui.rect(0, 0, w, h), inner_lines, ui.ShapeStyle{
		stroke:         accent
		stroke_width:   0.9
		stroke_opacity: 0.45
	})
	return ui.view(id, frame, box_flat_transparent(), kids)
}

// cyber_donut_chart upgrades the ring chart with concentric tech reticle rings & radial ticks!
pub fn cyber_donut_chart(id string, frame ui.Rect, slices []DonutSlice, center_title string, center_sub string, p Palette) ui.Element {
	size := math.min(frame.width, frame.height)
	cx := frame.width / 2.0
	cy := frame.height / 2.0
	outer := math.max(14.0, size * 0.43)
	inner := outer * 0.68
	reticle_r := outer + 4.5

	mut total := 0.0
	for s in slices {
		if s.value > 0 {
			total += s.value
		}
	}

	// Build 12 crisp outer reticle ticks
	mut ticks := ui.path_circle(cx, cy, reticle_r)
	for ti := 0; ti < 12; ti++ {
		ang := f64(ti) * (math.pi * 2.0 / 12.0)
		r1 := reticle_r - 1.5
		r2 := reticle_r + 2.0
		ticks << ui.path_move_to(cx + math.cos(ang) * r1, cy + math.sin(ang) * r1)
		ticks << ui.path_line_to(cx + math.cos(ang) * r2, cy + math.sin(ang) * r2)
	}

	mut kids := [
		ui.shape('${id}_ret', ui.rect(0, 0, frame.width, frame.height), ticks, ui.ShapeStyle{
			stroke:         p.cyan
			stroke_width:   0.8
			stroke_opacity: 0.42
		}),
		ui.shape('${id}_trk', ui.rect(0, 0, frame.width, frame.height), ui.path_annular_sector(cx, cy, inner, outer, 0.0, math.pi * 2.0 - 0.001), ui.ShapeStyle{
			fill:         p.bg_root
			fill_opacity: 0.85
		}),
	]

	if total > 0.0 {
		mut angle := -math.pi / 2.0
		gap := if slices.len > 1 { 0.065 } else { 0.0 }
		for i, s in slices {
			if s.value <= 0 {
				continue
			}
			sweep := (s.value / total) * (math.pi * 2.0)
			if sweep <= gap + 0.02 {
				angle += sweep
				continue
			}
			end := angle + sweep - gap
			kids << ui.shape('${id}_s_${i}', ui.rect(0, 0, frame.width, frame.height), ui.path_annular_sector(cx, cy, inner, outer, angle, end), ui.ShapeStyle{
				fill: s.color
			})
			angle += sweep
		}
	}

	// Inner dark glow ring
	kids << ui.shape('${id}_in', ui.rect(0, 0, frame.width, frame.height), ui.path_circle(cx, cy, inner - 3.0), ui.ShapeStyle{
		stroke:         p.yellow
		stroke_width:   0.7
		stroke_opacity: 0.3
	})

	kids << ui.label('${id}_ct', center_title, ui.rect(0, cy - 11, frame.width, 15), ui.TextStyle{
		color:       p.yellow
		size:        if center_title.len > 4 { 10 } else { 13 }
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.label('${id}_cs', center_sub, ui.rect(0, cy + 5, frame.width, 10), ui.TextStyle{
		color:       p.cyan
		size:        7
		font_family: mono_font
		bold:        true
		align:       .center
	})

	return ui.view(id, frame, box_flat_transparent(), kids)
}

// cyber_grid_floor paints a subtle perspective cyberpunk wireframe grid for Spatial & Graph modes.
pub fn cyber_grid_floor(id string, frame ui.Rect, line_color u32) ui.Element {
	w := frame.width
	h := frame.height
	horizon := h * 0.28
	mut cmds := []ui.PathCommand{}
	// Perspective rays fanning from center horizon
	for i := -6; i <= 6; i++ {
		tx := w * 0.5 + f64(i) * (w * 0.06)
		bx := w * 0.5 + f64(i) * (w * 0.16)
		cmds << ui.path_move_to(tx, horizon)
		cmds << ui.path_line_to(bx, h)
	}
	// Horizontal depth lines getting sparser toward the bottom
	for j := 0; j < 7; j++ {
		t := f64(j) / 6.0
		y := horizon + (h - horizon) * (t * t)
		cmds << ui.path_move_to(0, y)
		cmds << ui.path_line_to(w, y)
	}
	return ui.shape(id, ui.rect(0, 0, w, h), cmds, ui.ShapeStyle{
		stroke:         line_color
		stroke_width:   0.8
		stroke_opacity: 0.22
	})
}

// iso_cluster_card draws Mockup 4 top's floating neon-rimmed cluster card with chamfered top accent.
pub fn iso_cluster_card(id string, frame ui.Rect, entry domain.Entry, accent u32, fill_col u32, selected bool, pct int, p Palette) ui.Element {
	w := frame.width
	h := frame.height
	// 3D depth lip beneath the card
	depth_lip := [
		ui.path_move_to(6, h - 6),
		ui.path_line_to(w - 2, h - 6),
		ui.path_line_to(w - 2, h - 1),
		ui.path_line_to(10, h - 1),
		ui.path_close(),
	]
	top_bevel := chamfer_path(w - 4, h - 6, math.min(10.0, w * 0.12))
	meta := if entry.kind == .dir {
		if entry.item_count > 0 && entry.size > 0 {
			'${entry.item_count} it · ${domain.format_bytes(entry.size)}'
		} else if entry.item_count > 0 {
			'${entry.item_count} items'
		} else {
			'folder'
		}
	} else {
		domain.format_bytes(entry.size)
	}
	mut kids := [
		ui.shape('${id}_lip', ui.rect(0, 0, w, h), depth_lip, ui.ShapeStyle{
			fill:         accent
			fill_opacity: if selected { 0.50 } else { 0.24 }
		}),
		ui.shape('${id}_face', ui.rect(0, 0, w, h), top_bevel, ui.ShapeStyle{
			fill:           fill_col
			fill_opacity:   if p.effects { 0.82 } else { 0.97 }
			stroke:         accent
			stroke_width:   if selected { 2.4 } else { 1.4 }
			stroke_opacity: 0.95
		}),
	]
	if w >= 116 && h > 48 {
		// Roomier card (Spatial grid): icon + percent row, name, meta
		kids << entry_icon('${id}_ic', entry, ui.rect(12, 11, 18, 18), accent)
		if pct > 0 {
			kids << ui.label('${id}_pct', '${pct}%', ui.rect(w - 46, 12, 34, 15), ui.TextStyle{
				color:       accent
				size:        9
				font_family: mono_font
				bold:        true
				align:       .right
			})
		}
		kids << ui.label('${id}_nm', text_trunc(entry.name, 18), ui.rect(12, 34, w - 24, 20), ui.TextStyle{
			color: if selected { p.yellow } else { p.ink }
			size:  13
			bold:  true
		})
		if h > 66 {
			kids << ui.label('${id}_mt', meta, ui.rect(12, 55, w - 24, 14), ui.TextStyle{
				color:       p.ink_muted
				size:        9
				font_family: mono_font
			})
		}
	} else if w > 58 && h > 36 {
		// Compact card (dock tile): icon + percent, truncated name, tight meta
		kids << entry_icon('${id}_ic', entry, ui.rect(8, 7, 13, 13), accent)
		if pct > 0 && w > 70 {
			kids << ui.label('${id}_pct', '${pct}%', ui.rect(w - 34, 7, 26, 13), ui.TextStyle{
				color:       accent
				size:        8
				font_family: mono_font
				bold:        true
				align:       .right
			})
		}
		kids << ui.label('${id}_nm', text_trunc(entry.name, 12), ui.rect(8, 22, w - 16, 15), ui.TextStyle{
			color: if selected { p.yellow } else { p.ink }
			size:  9
			bold:  true
		})
		if h > 46 {
			kids << ui.label('${id}_mt', meta, ui.rect(8, h - 20, w - 16, 12), ui.TextStyle{
				color:       accent
				size:        7
				font_family: mono_font
				bold:        true
			})
		}
	} else if w > 36 && h > 22 {
		kids << ui.label('${id}_nm', text_trunc(entry.name, 10), ui.rect(6, 5, w - 12, 14), ui.TextStyle{
			color: if selected { p.yellow } else { p.ink }
			size:  8
			bold:  true
		})
	}
	return ui.button_view(id, frame, box_flat_transparent(), kids)
}
