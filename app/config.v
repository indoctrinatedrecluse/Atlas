module app

import os
import domain
import fs

pub struct PersistedConfig {
pub mut:
	high_contrast    bool
	reduced_effects  bool
	show_bottom_dock bool = true
	show_hidden      bool
	use_trash        bool = true
	compact_density  bool = true
	folders_first    bool = true
	sync_panes       bool
	single_instance  bool = true
	side_w           f64  = 204.0
	insp_w           f64  = 288.0
	dock_h           f64  = 174.0
	pane_split       f64  = 0.50
	theme_accent     string = 'yellow'
	left_view_grid   bool   = true
	right_view_grid  bool   = true
	last_mode        string = 'browser'
	saved_tabs       []string // "left|right|title"
	recent_dirs      []string
	named_layouts    []string // "name|left|right|mode"
	folder_views     []string // "path|grid|sort_field|sort_dir"
}

pub fn config_path() string {
	return os.join_path(os.getwd(), '.atlas', 'config.toml')
}

pub fn load_config(path string) PersistedConfig {
	mut cfg := PersistedConfig{}
	if !os.exists(path) {
		return cfg
	}
	text := os.read_file(path) or { return cfg }
	for line in text.split_into_lines() {
		t := line.trim_space()
		if t.len == 0 || t.starts_with('#') || t.starts_with('[') {
			continue
		}
		parts := t.split_nth('=', 2)
		if parts.len != 2 {
			continue
		}
		key := parts[0].trim_space()
		raw_val := parts[1].trim_space()
		val := raw_val.to_lower() == 'true'
		match key {
			'high_contrast' { cfg.high_contrast = val }
			'reduced_effects' { cfg.reduced_effects = val }
			'show_bottom_dock' { cfg.show_bottom_dock = val }
			'show_hidden' { cfg.show_hidden = val }
			'use_trash' { cfg.use_trash = val }
			'compact_density' { cfg.compact_density = val }
			'folders_first' { cfg.folders_first = val }
			'sync_panes' { cfg.sync_panes = val }
			'single_instance' { cfg.single_instance = val }
			'left_view_grid' { cfg.left_view_grid = val }
			'right_view_grid' { cfg.right_view_grid = val }
			'theme_accent' {
				a := raw_val.trim('"').trim_space().to_lower()
				if a in ['yellow', 'cyan', 'red', 'green'] {
					cfg.theme_accent = a
				}
			}
			'last_mode' {
				cfg.last_mode = raw_val.trim('"').trim_space().to_lower()
			}
			'tab' {
				s := raw_val.trim('"').trim_space()
				if s.contains('|') {
					cfg.saved_tabs << s
				}
			}
			'recent' {
				s := raw_val.trim('"').trim_space()
				if s.len > 0 && s !in cfg.recent_dirs && cfg.recent_dirs.len < 15 {
					cfg.recent_dirs << s
				}
			}
			'layout' {
				s := raw_val.trim('"').trim_space()
				if s.count('|') >= 3 && cfg.named_layouts.len < 16 {
					cfg.named_layouts << s
				}
			}
			'fview' {
				s := raw_val.trim('"').trim_space()
				if s.count('|') >= 3 && cfg.folder_views.len < 100 {
					cfg.folder_views << s
				}
			}
			'side_w' {
				v := raw_val.f64()
				if v >= 150 && v <= 360 { cfg.side_w = v }
			}
			'insp_w' {
				v := raw_val.f64()
				if v >= 220 && v <= 460 { cfg.insp_w = v }
			}
			'dock_h' {
				v := raw_val.f64()
				if v >= 116 && v <= 320 { cfg.dock_h = v }
			}
			'pane_split' {
				v := raw_val.f64()
				if v >= 0.25 && v <= 0.75 { cfg.pane_split = v }
			}
			else {}
		}
	}
	return cfg
}

fn cfg_sanitize(v string) string {
	return v.replace('"', "'").replace('\r', ' ').replace('\n', ' ')
}

pub fn save_config(path string, cfg PersistedConfig) ! {
	dir := domain.parent_path(path)
	if !os.is_dir(dir) {
		os.mkdir_all(dir)!
	}
	mut tab_lines := []string{}
	for i, t in cfg.saved_tabs {
		if i >= 8 { break }
		tab_lines << 'tab = "${cfg_sanitize(t)}"'
	}
	mut rec_lines := []string{}
	for i, r in cfg.recent_dirs {
		if i >= 15 { break }
		rec_lines << 'recent = "${cfg_sanitize(r)}"'
	}
	mut lay_lines := []string{}
	for i, l in cfg.named_layouts {
		if i >= 16 { break }
		lay_lines << 'layout = "${cfg_sanitize(l)}"'
	}
	mut fv_lines := []string{}
	for i, fv in cfg.folder_views {
		if i >= 100 { break }
		fv_lines << 'fview = "${cfg_sanitize(fv)}"'
	}
	content := '# ATLAS local preferences
[ui]
high_contrast = ${cfg.high_contrast}
reduced_effects = ${cfg.reduced_effects}
show_bottom_dock = ${cfg.show_bottom_dock}
show_hidden = ${cfg.show_hidden}
compact_density = ${cfg.compact_density}
folders_first = ${cfg.folders_first}
sync_panes = ${cfg.sync_panes}
single_instance = ${cfg.single_instance}
theme_accent = "${cfg_sanitize(cfg.theme_accent)}"

[layout]
side_w = ${cfg.side_w:.0f}
insp_w = ${cfg.insp_w:.0f}
dock_h = ${cfg.dock_h:.0f}
pane_split = ${cfg.pane_split:.3f}

[safety]
use_trash = ${cfg.use_trash}

[session]
left_view_grid = ${cfg.left_view_grid}
right_view_grid = ${cfg.right_view_grid}
last_mode = "${cfg_sanitize(cfg.last_mode)}"
${tab_lines.join('\n')}
${rec_lines.join('\n')}
${lay_lines.join('\n')}
${fv_lines.join('\n')}
'
	tmp_path := '${path}.tmp'
	os.write_file(tmp_path, content)!
	if !fs.replace_file_atomic(tmp_path, path) {
		os.rm(tmp_path) or {}
		return error('failed to write ${path}')
	}
}
