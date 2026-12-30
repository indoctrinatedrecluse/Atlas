module ui_shell

import ui
import domain

pub struct TreemapTile {
pub:
	entry domain.Entry
	rect  ui.Rect
	color u32
}

// compute_treemap lays out proportional tiles using slice-and-dice subdivision.
// Every tile stays deterministically mapped to a real Entry (§3.4).
pub fn compute_treemap(entries []domain.Entry, bounds ui.Rect, p Palette) []TreemapTile {
	if entries.len == 0 || bounds.width <= 4 || bounds.height <= 4 {
		return []TreemapTile{}
	}
	mut weighted := entries.clone()
	weighted.sort_with_compare(fn (a &domain.Entry, b &domain.Entry) int {
		av := entry_weight(*a)
		bv := entry_weight(*b)
		if av > bv {
			return -1
		}
		if av < bv {
			return 1
		}
		return 0
	})
	max_tiles := if weighted.len < 18 { weighted.len } else { 18 }
	weighted = weighted[..max_tiles].clone()

	mut total := 0.0
	for e in weighted {
		total += entry_weight(e)
	}
	if total <= 0.0 {
		total = f64(weighted.len)
	}

	mut tiles := []TreemapTile{cap: weighted.len}
	subdivide(weighted, bounds, total, 0, p, mut tiles)
	return tiles
}

pub fn entry_weight(e domain.Entry) f64 {
	if e.size > 0 {
		return f64(e.size)
	}
	if e.item_count > 0 {
		return f64(e.item_count) * 4096.0
	}
	return 1024.0
}

fn subdivide(items []domain.Entry, box ui.Rect, total f64, depth int, p Palette, mut out []TreemapTile) {
	if items.len == 0 || box.width <= 2 || box.height <= 2 {
		return
	}
	gap := 4.0
	if items.len == 1 {
		e := items[0]
		out << TreemapTile{
			entry: e
			rect:  box
			color: tile_color(e, p)
		}
		return
	}
	mut acc := 0.0
	mut split := 1
	half := total * 0.5
	for i, e in items {
		acc += entry_weight(e)
		if acc >= half && i + 1 < items.len {
			split = i + 1
			break
		}
	}
	ratio := if total > 0.0 { acc / total } else { 0.5 }
	left_items := items[..split]
	right_items := items[split..]
	rest_total := if total - acc > 0.0 { total - acc } else { 1.0 }

	if box.width >= box.height {
		lw := (box.width - gap) * ratio
		if lw < 8 || box.width - lw - gap < 8 {
			out << TreemapTile{
				entry: items[0]
				rect:  box
				color: tile_color(items[0], p)
			}
			return
		}
		subdivide(left_items, ui.rect(box.x, box.y, lw, box.height), acc, depth + 1, p, mut out)
		subdivide(right_items, ui.rect(box.x + lw + gap, box.y, box.width - lw - gap, box.height), rest_total, depth + 1, p, mut out)
	} else {
		lh := (box.height - gap) * ratio
		if lh < 8 || box.height - lh - gap < 8 {
			out << TreemapTile{
				entry: items[0]
				rect:  box
				color: tile_color(items[0], p)
			}
			return
		}
		subdivide(left_items, ui.rect(box.x, box.y, box.width, lh), acc, depth + 1, p, mut out)
		subdivide(right_items, ui.rect(box.x, box.y + lh + gap, box.width, box.height - lh - gap), rest_total, depth + 1, p, mut out)
	}
}

fn tile_color(e domain.Entry, p Palette) u32 {
	_ = p
	return match domain.asset_category(e) {
		'dir' { 0x0e445c }
		'media' { 0x5c1d4f }
		'archive' { 0x543a0c }
		'code' { 0x104a3a }
		'link' { 0x57480f }
		'binary' { 0x123e63 }
		'system' { 0x1f2836 }
		else { 0x2d2650 }
	}
}

pub fn box_bordered(bg u32, border u32, radius f64, width f64) ui.BoxStyle {
	return ui.BoxStyle{
		bg:            bg
		radius:        radius
		border_color:  border
		border_left:   width
		border_top:    width
		border_right:  width
		border_bottom: width
	}
}

pub fn box_glow(bg u32, border u32, radius f64, width f64, glow_color u32, glow_opacity f64, effects bool) ui.BoxStyle {
	shadow := if effects {
		ui.BoxShadow{
			color:   glow_color
			opacity: glow_opacity
			blur:    10.0
			x:       0.0
			y:       0.0
			spread:  0.0
		}
	} else {
		ui.BoxShadow{}
	}
	return ui.BoxStyle{
		bg:            bg
		radius:        radius
		border_color:  border
		border_left:   width
		border_top:    width
		border_right:  width
		border_bottom: width
		shadow:        shadow
	}
}

pub fn box_gradient(c1 u32, c2 u32, angle f64, radius f64, border u32, width f64, effects bool) ui.BoxStyle {
	if !effects {
		return box_bordered(c1, border, radius, width)
	}
	return ui.BoxStyle{
		bg:            c1
		radius:        radius
		border_color:  border
		border_left:   width
		border_top:    width
		border_right:  width
		border_bottom: width
		gradient:      ui.linear_gradient(angle, ui.gradient_stop(c1, 0.0), ui.gradient_stop(c2, 1.0))
	}
}

pub fn box_flat(bg u32, radius f64) ui.BoxStyle {
	return ui.BoxStyle{
		bg:     bg
		radius: radius
	}
}

pub fn box_flat_transparent() ui.BoxStyle {
	return ui.BoxStyle{
		transparent: true
	}
}

pub fn text_trunc(s string, max_chars int) string {
	if s.len <= max_chars || max_chars <= 3 {
		return s
	}
	return s[..max_chars - 1] + '…'
}
