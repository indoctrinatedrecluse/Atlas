module ui_shell

import math
import ui

// build_syntax_preview renders crisp, color-coded code lines with line numbers
// inside the Inspector PREVIEW tab for source/config/markdown files.
pub fn build_syntax_preview(id string, code string, ext string, frame ui.Rect, p Palette) ui.Element {
	lines := code.split_into_lines()
	line_h := 13.0
	max_lines := math.min(lines.len, math.max(1, int((frame.height - 14.0) / line_h)))
	mut kids := []ui.Element{}

	mut y := 7.0
	for i := 0; i < max_lines; i++ {
		raw := lines[i].replace('\t', '  ')
		col := classify_line_color(raw, ext, p)
		kids << ui.label('${id}_ln_${i}', '${i + 1:2d}', ui.rect(5, y, 18, line_h), ui.TextStyle{
			color:       p.ink_dim
			size:        8
			font_family: mono_font
			align:       .right
		})
		max_chars := int(math.max(8.0, (frame.width - 34.0) / 4.4))
		kids << ui.label('${id}_cd_${i}', text_trunc(raw, max_chars), ui.rect(28, y, math.max(40.0, frame.width - 34), line_h), ui.TextStyle{
			color:       col
			size:        8
			font_family: mono_font
		})
		y += line_h
	}
	return ui.view(id, frame, box_bordered(p.bg_root, p.border_soft, 4, 1), kids)
}

fn classify_line_color(line string, ext string, p Palette) u32 {
	t := line.trim_space()
	if t.len == 0 {
		return p.ink_dim
	}
	// Comments
	if t.starts_with('//') || t.starts_with('#') || t.starts_with('--') || t.starts_with(';') || t.starts_with('/*') {
		return if ext == 'md' && t.starts_with('#') { p.yellow } else { p.ink_dim }
	}
	// Markdown accents
	if ext == 'md' {
		if t.starts_with('- ') || t.starts_with('* ') || t.starts_with('>') {
			return p.cyan
		}
		if t.contains('```') {
			return p.magenta
		}
		return p.ink_muted
	}
	// TOML / INI / JSON / YAML structural highlights
	if ext in ['toml', 'ini'] && t.starts_with('[') && t.ends_with(']') {
		return p.yellow
	}
	if ext in ['json', 'yaml', 'yml', 'toml', 'ini'] {
		if t.contains(':') || t.contains('=') {
			if t.contains('"') || t.contains("'") {
				return p.green
			}
			return p.cyan
		}
	}
	// Source language keywords
	keywords := ['pub ', 'fn ', 'struct ', 'enum ', 'interface ', 'module ', 'import ', 'return ',
		'const ', 'def ', 'class ', 'function ', 'export ', 'async ', 'await ', 'if ', 'for ',
		'match ', 'SELECT ', 'CREATE ', 'FROM ', 'WHERE ', 'INSERT ']
	for kw in keywords {
		if t.starts_with(kw) {
			return p.cyan
		}
	}
	// Strings / literals
	if t.contains("'") || t.contains('"') || t.contains('`') {
		return p.green
	}
	// Declarations / types
	if t.contains('mut ') || t.contains('struct') || t.contains('type ') {
		return p.magenta
	}
	return p.ink
}
