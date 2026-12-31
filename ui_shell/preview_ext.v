module ui_shell

import math
import ui

// build_markdown_preview renders .md files cleanly inside the Inspector PREVIEW tab
// reusing ATLAS's lightweight parse_markdown_lines() parser from updater_modal.v.
pub fn build_markdown_preview(id string, md string, frame ui.Rect, p Palette) ui.Element {
	max_chars := math.max(22, int((frame.width - 28.0) / 5.9))
	md_lines := parse_markdown_lines(md, max_chars)
	mut els := []ui.Element{}
	mut ry := 6.0
	for i, ml in md_lines {
		if ry > 2600.0 {
			break
		}
		match ml.kind {
			.blank {
				ry += 5.0
			}
			.h1, .h2 {
				ry += 3.0
				els << ui.label('${id}_m_${i}', ml.text.to_upper(), ui.rect(8, ry, frame.width - 18, 16), ui.TextStyle{
					color:       p.yellow
					size:        9
					font_family: mono_font
					bold:        true
				})
				ry += 17.0
			}
			.h3 {
				els << ui.label('${id}_m_${i}', ml.text.to_upper(), ui.rect(8, ry, frame.width - 18, 14), ui.TextStyle{
					color:       p.cyan
					size:        8
					font_family: mono_font
					bold:        true
				})
				ry += 15.0
			}
			.bullet {
				els << ui.view('${id}_b_${i}', ui.rect(8, ry + 5, 4, 4), box_flat(p.magenta, 2), []ui.Element{})
				els << ui.label('${id}_m_${i}', ml.text, ui.rect(17, ry, frame.width - 26, 14), ui.TextStyle{
					color: p.ink
					size:  9
				})
				ry += 15.0
			}
			.quote {
				els << ui.view('${id}_q_${i}', ui.rect(8, ry + 1, 2, 12), box_flat(p.cyan, 1), []ui.Element{})
				els << ui.label('${id}_m_${i}', ml.text, ui.rect(15, ry, frame.width - 24, 14), ui.TextStyle{
					color: p.ink_muted
					size:  8
				})
				ry += 15.0
			}
			.paragraph {
				els << ui.label('${id}_m_${i}', ml.text, ui.rect(8, ry, frame.width - 18, 14), ui.TextStyle{
					color: p.ink_muted
					size:  8
				})
				ry += 14.0
			}
		}
	}
	return ui.view(id, frame, box_bordered(p.bg_root, p.border_soft, 4, 1), [
		ui.scroll('${id}_scroll', ui.rect(2, 2, frame.width - 4, frame.height - 4), p.bg_root, els),
	])
}

// build_hex_preview renders a classic offset | hex | ASCII dump for binary files.
pub fn build_hex_preview(id string, data []u8, frame ui.Rect, p Palette) ui.Element {
	bytes_per_row := 8
	max_bytes := if data.len < 1024 { data.len } else { 1024 }
	line_h := 13.0
	mut els := []ui.Element{}
	mut y := 6.0
	mut off := 0
	mut row := 0
	for off < max_bytes {
		end := if off + bytes_per_row < max_bytes { off + bytes_per_row } else { max_bytes }
		mut hex_parts := []string{cap: bytes_per_row}
		mut asc := []u8{cap: bytes_per_row}
		for i := off; i < end; i++ {
			b := data[i]
			hex_parts << '${b:02x}'
			asc << if b >= 32 && b < 127 { b } else { `.` }
		}
		line := '${off:04x}  ${hex_parts.join(' ')}'
		els << ui.label('${id}_hx_${row}', line, ui.rect(6, y, math.max(120.0, frame.width - 78), line_h), ui.TextStyle{
			color:       if row % 2 == 0 { p.cyan } else { p.ink_muted }
			size:        8
			font_family: mono_font
		})
		els << ui.label('${id}_as_${row}', asc.bytestr(), ui.rect(frame.width - 68, y, 60, line_h), ui.TextStyle{
			color:       p.yellow
			size:        8
			font_family: mono_font
			align:       .right
		})
		off = end
		y += line_h
		row++
	}
	if els.len == 0 {
		els << ui.label('${id}_empty', 'Empty binary file (0 bytes).', ui.rect(8, 10, frame.width - 16, 18), ui.TextStyle{
			color: p.ink_dim
			size:  9
		})
	}
	return ui.view(id, frame, box_bordered(p.bg_root, p.border_soft, 4, 1), [
		ui.scroll('${id}_scroll', ui.rect(2, 2, frame.width - 4, frame.height - 4), p.bg_root, els),
	])
}

// build_diff_preview renders color-coded git diff lines (+green / -red / @@cyan@@).
pub fn build_diff_preview(id string, diff_text string, frame ui.Rect, p Palette) ui.Element {
	lines := diff_text.split_into_lines()
	line_h := 13.0
	max_lines := if lines.len < 220 { lines.len } else { 220 }
	mut els := []ui.Element{}
	mut y := 6.0
	for i := 0; i < max_lines; i++ {
		raw := lines[i].replace('\t', '  ')
		col := if raw.starts_with('+++') || raw.starts_with('---') || raw.starts_with('diff ') || raw.starts_with('index ') {
			p.yellow
		} else if raw.starts_with('@@') {
			p.cyan
		} else if raw.starts_with('+') {
			p.green
		} else if raw.starts_with('-') {
			p.red
		} else {
			p.ink_muted
		}
		bg := if raw.starts_with('+') && !raw.starts_with('+++') {
			u32(0x0c2c22)
		} else if raw.starts_with('-') && !raw.starts_with('---') {
			u32(0x2e1318)
		} else {
			p.bg_root
		}
		els << ui.view('${id}_row_${i}', ui.rect(2, y, frame.width - 10, line_h), box_flat(bg, 1), [
			ui.label('${id}_l_${i}', text_trunc(raw, 42), ui.rect(4, 0, frame.width - 18, line_h), ui.TextStyle{
				color:       col
				size:        8
				font_family: mono_font
			}),
		])
		y += line_h
	}
	if els.len == 0 {
		els << ui.label('${id}_empty', 'No unstaged diff output.', ui.rect(8, 10, frame.width - 16, 18), ui.TextStyle{
			color: p.ink_dim
			size:  9
		})
	}
	return ui.view(id, frame, box_bordered(p.bg_root, p.border_soft, 4, 1), [
		ui.scroll('${id}_scroll', ui.rect(2, 2, frame.width - 4, frame.height - 4), p.bg_root, els),
	])
}

// build_csv_preview renders CSV/TSV rows as a compact neon grid table.
pub fn build_csv_preview(id string, raw string, is_tsv bool, frame ui.Rect, p Palette) ui.Element {
	sep := if is_tsv { '\t' } else { ',' }
	lines := raw.split_into_lines().filter(it.trim_space().len > 0)
	max_rows := if lines.len < 60 { lines.len } else { 60 }
	mut els := []ui.Element{}
	mut y := 6.0
	for r := 0; r < max_rows; r++ {
		cols := lines[r].split(sep)
		show_cols := if cols.len < 4 { cols.len } else { 4 }
		col_w := if show_cols > 0 { math.max(48.0, (frame.width - 18.0) / f64(show_cols)) } else { frame.width - 18.0 }
		bg := if r == 0 { p.bg_surface_hi } else if r % 2 == 0 { p.bg_root } else { p.bg_surface }
		mut row_kids := []ui.Element{}
		for c := 0; c < show_cols; c++ {
			cell := text_trunc(cols[c].trim_space().trim('"'), math.max(6, int(col_w / 6.0)))
			row_kids << ui.label('${id}_c_${r}_${c}', cell, ui.rect(f64(c) * col_w + 4, 1, col_w - 6, 14), ui.TextStyle{
				color:       if r == 0 { p.yellow } else if c == 0 { p.cyan } else { p.ink }
				size:        8
				font_family: mono_font
				bold:        r == 0
			})
		}
		els << ui.view('${id}_r_${r}', ui.rect(2, y, frame.width - 10, 16), box_flat(bg, 1), row_kids)
		y += 17.0
	}
	return ui.view(id, frame, box_bordered(p.bg_root, p.border_soft, 4, 1), [
		ui.scroll('${id}_scroll', ui.rect(2, 2, frame.width - 4, frame.height - 4), p.bg_root, els),
	])
}

// build_json_preview pretty-prints raw JSON with semantic key/string/number colors.
pub fn build_json_preview(id string, raw string, frame ui.Rect, p Palette) ui.Element {
	mut formatted := []string{}
	mut indent := 0
	mut cur := ''
	mut in_str := false
	mut esc := false
	for ch in raw.bytes() {
		if formatted.len >= 180 {
			break
		}
		if in_str {
			cur += ch.ascii_str()
			if esc {
				esc = false
			} else if ch == `\\` {
				esc = true
			} else if ch == `"` {
				in_str = false
			}
			continue
		}
		match ch {
			`"` {
				in_str = true
				cur += '"'
			}
			`{`, `[` {
				cur += ch.ascii_str()
				formatted << '  '.repeat(indent) + cur.trim_space()
				cur = ''
				if indent < 6 { indent++ }
			}
			`}`, `]` {
				if cur.trim_space().len > 0 {
					formatted << '  '.repeat(indent) + cur.trim_space()
					cur = ''
				}
				if indent > 0 { indent-- }
				cur = ch.ascii_str()
			}
			`,` {
				cur += ','
				formatted << '  '.repeat(indent) + cur.trim_space()
				cur = ''
			}
			`\n`, `\r`, `\t`, ` ` {
				if cur.len > 0 && cur[cur.len - 1] != ` ` {
					cur += ' '
				}
			}
			else {
				cur += ch.ascii_str()
			}
		}
	}
	if cur.trim_space().len > 0 {
		formatted << '  '.repeat(indent) + cur.trim_space()
	}
	mut els := []ui.Element{}
	mut y := 6.0
	for i, line in formatted {
		col := if line.contains('":') {
			p.cyan
		} else if line.trim_space() in ['{', '}', '[', '],', '},', ']'] {
			p.yellow
		} else {
			p.green
		}
		els << ui.label('${id}_j_${i}', text_trunc(line, 44), ui.rect(6, y, frame.width - 16, 13), ui.TextStyle{
			color:       col
			size:        8
			font_family: mono_font
		})
		y += 13.0
	}
	return ui.view(id, frame, box_bordered(p.bg_root, p.border_soft, 4, 1), [
		ui.scroll('${id}_scroll', ui.rect(2, 2, frame.width - 4, frame.height - 4), p.bg_root, els),
	])
}
