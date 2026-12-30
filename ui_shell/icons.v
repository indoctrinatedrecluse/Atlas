module ui_shell

import math
import ui
import domain

// atlas_logo_mark renders the crisp angular ATLAS triangle emblem via vector paths.
pub fn atlas_logo_mark(id string, frame ui.Rect, p Palette) ui.Element {
	w := frame.width
	h := frame.height
	outer := [
		ui.path_move_to(w * 0.5, 2),
		ui.path_line_to(w - 2, h - 2),
		ui.path_line_to(w * 0.72, h - 2),
		ui.path_line_to(w * 0.5, h * 0.44),
		ui.path_line_to(w * 0.28, h - 2),
		ui.path_line_to(2, h - 2),
		ui.path_close(),
	]
	inner := [
		ui.path_move_to(w * 0.5, h * 0.62),
		ui.path_line_to(w * 0.64, h - 3),
		ui.path_line_to(w * 0.36, h - 3),
		ui.path_close(),
	]
	return ui.view(id, frame, box_flat_transparent(), [
		ui.shape('${id}_o', ui.rect(0, 0, w, h), outer, ui.ShapeStyle{
			fill:         p.yellow
			stroke:       p.cyan
			stroke_width: 0.7
		}),
		ui.shape('${id}_i', ui.rect(0, 0, w, h), inner, ui.ShapeStyle{
			fill: p.cyan
		}),
	])
}

// folder_card_glyph renders Mockup 4's signature glowing wireframe folder icon for Grid cards.
pub fn folder_card_glyph(id string, frame ui.Rect, accent u32, fill_bg u32) ui.Element {
	w := frame.width
	h := frame.height
	back := [
		ui.path_move_to(2, h * 0.2),
		ui.path_line_to(w * 0.38, h * 0.2),
		ui.path_line_to(w * 0.48, h * 0.34),
		ui.path_line_to(w - 2, h * 0.34),
		ui.path_line_to(w - 2, h - 3),
		ui.path_line_to(2, h - 3),
		ui.path_close(),
	]
	front := [
		ui.path_move_to(4, h * 0.42),
		ui.path_line_to(w - 4, h * 0.42),
		ui.path_line_to(w - 2, h - 3),
		ui.path_line_to(2, h - 3),
		ui.path_close(),
	]
	return ui.view(id, frame, box_flat_transparent(), [
		ui.shape('${id}_b', ui.rect(0, 0, w, h), back, ui.ShapeStyle{
			fill:         fill_bg
			fill_opacity: 0.55
			stroke:       accent
			stroke_width: 1.5
		}),
		ui.shape('${id}_f', ui.rect(0, 0, w, h), front, ui.ShapeStyle{
			fill:         accent
			fill_opacity: 0.14
			stroke:       accent
			stroke_width: 1.1
		}),
	])
}

// sparkline_bars renders the mini telemetry bar meter seen in Mockup 4's footer strip.
pub fn sparkline_bars(id string, frame ui.Rect, values []int, active_color u32, track_color u32) ui.Element {
	if values.len == 0 {
		return ui.view(id, frame, box_flat_transparent(), []ui.Element{})
	}
	n := values.len
	gap := 2.0
	bw := math.max(2.0, (frame.width - gap * f64(n - 1)) / f64(n))
	mut kids := []ui.Element{cap: n * 2}
	for i, v in values {
		clamped := if v < 0 { 0 } else if v > 100 { 100 } else { v }
		x := f64(i) * (bw + gap)
		h := math.max(2.0, frame.height * (f64(clamped) / 100.0))
		kids << ui.view('${id}_t_${i}', ui.rect(x, 0, bw, frame.height), box_flat(track_color, 1), []ui.Element{})
		kids << ui.view('${id}_b_${i}', ui.rect(x, frame.height - h, bw, h), box_flat(active_color, 1), []ui.Element{})
	}
	return ui.view(id, frame, box_flat_transparent(), kids)
}

// entry_icon draws crisp vector glyphs matching every file category (DPI-independent).
pub fn entry_icon(id string, entry domain.Entry, frame ui.Rect, color u32) ui.Element {
	w := frame.width
	h := frame.height
	cat := domain.asset_category(entry)
	path := match cat {
		'dir' {
			[
				ui.path_move_to(1, h * 0.22),
				ui.path_line_to(w * 0.42, h * 0.22),
				ui.path_line_to(w * 0.54, h * 0.34),
				ui.path_line_to(w - 1, h * 0.34),
				ui.path_line_to(w - 1, h * 0.88),
				ui.path_line_to(1, h * 0.88),
				ui.path_close(),
			]
		}
		'media' {
			[
				ui.path_move_to(1.5, h * 0.2),
				ui.path_line_to(w - 1.5, h * 0.2),
				ui.path_line_to(w - 1.5, h * 0.85),
				ui.path_line_to(1.5, h * 0.85),
				ui.path_close(),
				ui.path_move_to(3, h * 0.76),
				ui.path_line_to(w * 0.38, h * 0.48),
				ui.path_line_to(w * 0.62, h * 0.68),
				ui.path_line_to(w * 0.76, h * 0.55),
				ui.path_line_to(w - 3, h * 0.76),
			]
		}
		'link' {
			[
				ui.path_move_to(w * 0.25, h * 0.75),
				ui.path_line_to(w * 0.78, h * 0.22),
				ui.path_move_to(w * 0.44, h * 0.22),
				ui.path_line_to(w * 0.78, h * 0.22),
				ui.path_line_to(w * 0.78, h * 0.56),
			]
		}
		'archive' {
			[
				ui.path_move_to(2, h * 0.2),
				ui.path_line_to(w - 2, h * 0.2),
				ui.path_line_to(w - 2, h * 0.86),
				ui.path_line_to(2, h * 0.86),
				ui.path_close(),
				ui.path_move_to(2, h * 0.46),
				ui.path_line_to(w - 2, h * 0.46),
			]
		}
		'code' {
			[
				ui.path_move_to(w * 0.38, h * 0.26),
				ui.path_line_to(w * 0.12, h * 0.52),
				ui.path_line_to(w * 0.38, h * 0.78),
				ui.path_move_to(w * 0.62, h * 0.26),
				ui.path_line_to(w * 0.88, h * 0.52),
				ui.path_line_to(w * 0.62, h * 0.78),
			]
		}
		'binary' {
			// Crisp microchip / executable glyph
			[
				ui.path_move_to(w * 0.24, h * 0.24),
				ui.path_line_to(w * 0.76, h * 0.24),
				ui.path_line_to(w * 0.76, h * 0.76),
				ui.path_line_to(w * 0.24, h * 0.76),
				ui.path_close(),
				ui.path_move_to(w * 0.40, h * 0.10),
				ui.path_line_to(w * 0.40, h * 0.24),
				ui.path_move_to(w * 0.60, h * 0.10),
				ui.path_line_to(w * 0.60, h * 0.24),
				ui.path_move_to(w * 0.40, h * 0.76),
				ui.path_line_to(w * 0.40, h * 0.90),
				ui.path_move_to(w * 0.60, h * 0.76),
				ui.path_line_to(w * 0.60, h * 0.90),
				ui.path_move_to(w * 0.10, h * 0.42),
				ui.path_line_to(w * 0.24, h * 0.42),
				ui.path_move_to(w * 0.76, h * 0.42),
				ui.path_line_to(w * 0.90, h * 0.42),
				ui.path_move_to(w * 0.10, h * 0.60),
				ui.path_line_to(w * 0.24, h * 0.60),
				ui.path_move_to(w * 0.76, h * 0.60),
				ui.path_line_to(w * 0.90, h * 0.60),
			]
		}
		else {
			[
				ui.path_move_to(w * 0.22, h * 0.14),
				ui.path_line_to(w * 0.66, h * 0.14),
				ui.path_line_to(w * 0.82, h * 0.32),
				ui.path_line_to(w * 0.82, h * 0.88),
				ui.path_line_to(w * 0.22, h * 0.88),
				ui.path_close(),
			]
		}
	}
	is_filled := cat == 'dir'
	style := if is_filled {
		ui.ShapeStyle{
			fill:         color
			fill_opacity: 0.92
		}
	} else {
		ui.ShapeStyle{
			stroke:       color
			stroke_width: 1.4
		}
	}
	return ui.shape(id, frame, path, style)
}

pub struct DonutSlice {
pub:
	value f64
	color u32
}

// donut_chart renders a crisp vector ring chart using ui.path_annular_sector.
pub fn donut_chart(id string, frame ui.Rect, slices []DonutSlice, center_title string, center_sub string, p Palette) ui.Element {
	size := math.min(frame.width, frame.height)
	cx := frame.width / 2.0
	cy := frame.height / 2.0
	outer := math.max(12.0, size * 0.46)
	inner := outer * 0.66

	mut total := 0.0
	for s in slices {
		if s.value > 0 {
			total += s.value
		}
	}

	mut kids := [
		ui.shape('${id}_trk', ui.rect(0, 0, frame.width, frame.height), ui.path_annular_sector(cx, cy, inner, outer, 0.0, math.pi * 2.0 - 0.001), ui.ShapeStyle{
			fill: p.bg_root
		}),
	]

	if total > 0.0 {
		mut angle := -math.pi / 2.0
		gap := if slices.len > 1 { 0.055 } else { 0.0 }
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

	kids << ui.label('${id}_ct', center_title, ui.rect(0, cy - 12, frame.width, 16), ui.TextStyle{
		color:       p.ink
		size:        12
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.label('${id}_cs', center_sub, ui.rect(0, cy + 4, frame.width, 12), ui.TextStyle{
		color: p.ink_dim
		size:  8
		align: .center
	})

	return ui.view(id, frame, box_flat_transparent(), kids)
}

// mini_hub_graph renders Mockup 4 bottom's signature hub-and-spoke mini graph card.
pub fn mini_hub_graph(id string, frame ui.Rect, center_name string, edges []domain.GraphEdge, p Palette) ui.Element {
	w := frame.width
	h := frame.height
	cx := w * 0.44
	cy := h * 0.50
	hub_w := math.min(92.0, w * 0.34)
	hub_h := 24.0

	mut peers := []string{}
	mut colors := []u32{}
	mut seen := map[string]bool{}
	for ed in edges {
		for candidate in [ed.from_path, ed.to_path] {
			n := candidate.all_after_last('/')
			if n == center_name || n in seen || peers.len >= 4 {
				continue
			}
			seen[n] = true
			peers << n
			colors << match ed.kind {
				.stem_pair { p.magenta }
				.symlink_target { p.yellow }
				.duplicate_size { p.amber }
				.same_extension { p.cyan }
			}
		}
	}
	if peers.len == 0 {
		return ui.view(id, frame, box_flat_transparent(), [
			ui.label('${id}_empty', 'No linked files\nin this folder.', ui.rect(8, 22, w - 16, 48), ui.TextStyle{
				color:  p.ink_dim
				size:   9
				align:  .center
				lines:  0
				valign: .top
			}),
		])
	}

	nw := math.min(82.0, w * 0.30)
	nh := 19.0
	slots := [
		[4.0, 12.0],
		[4.0, h - 32.0],
		[w - nw - 6.0, 12.0],
		[w - nw - 6.0, h - 32.0],
	]

	mut wires := []ui.Element{}
	mut nodes := []ui.Element{}
	for i, name in peers {
		sx := slots[i][0]
		sy := slots[i][1]
		col := colors[i]
		x1 := if sx < cx { sx + nw } else { sx }
		y1 := sy + nh / 2.0
		x2 := if sx < cx { cx - hub_w / 2.0 } else { cx + hub_w / 2.0 }
		y2 := cy
		mx := (x1 + x2) / 2.0
		curve := [
			ui.path_move_to(x1, y1),
			ui.path_cubic_to(mx, y1, mx, y2, x2, y2),
		]
		wires << ui.shape('${id}_w_${i}', ui.rect(0, 0, w, h), curve, ui.ShapeStyle{
			stroke:         col
			stroke_width:   1.5
			stroke_opacity: 0.9
		})
		nodes << ui.view('${id}_n_${i}', ui.rect(sx, sy, nw, nh), box_bordered(p.bg_surface_hi, col, 3, 1), [
			ui.label('${id}_nl_${i}', text_trunc(name, 11), ui.rect(4, 2, nw - 8, 15), ui.TextStyle{
				color:       p.ink
				size:        8
				font_family: mono_font
				align:       .center
			}),
		])
	}

	mut kids := [ui.view('${id}_wires', ui.rect(0, 0, w, h), box_flat_transparent(), wires)]
	kids << nodes
	kids << ui.view('${id}_hub', ui.rect(cx - hub_w / 2.0, cy - hub_h / 2.0, hub_w, hub_h), box_glow(p.yellow_dim, p.yellow, 4, 1.5, p.yellow, 0.35, p.effects), [
		ui.label('${id}_hub_t', text_trunc(center_name, 12), ui.rect(4, 4, hub_w - 8, 16), ui.TextStyle{
			color:       p.yellow
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		}),
	])
	return ui.view(id, frame, box_flat_transparent(), kids)
}
