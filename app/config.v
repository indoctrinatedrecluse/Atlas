module app

import os
import domain

pub struct PersistedConfig {
pub mut:
	high_contrast    bool
	reduced_effects  bool
	show_bottom_dock bool = true
	show_hidden      bool
	use_trash        bool = true
	compact_density  bool = true
	side_w           f64  = 204.0
	insp_w           f64  = 288.0
	dock_h           f64  = 174.0
	pane_split       f64  = 0.50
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

pub fn save_config(path string, cfg PersistedConfig) ! {
	dir := domain.parent_path(path)
	if !os.is_dir(dir) {
		os.mkdir_all(dir)!
	}
	content := '# ATLAS local preferences
[ui]
high_contrast = ${cfg.high_contrast}
reduced_effects = ${cfg.reduced_effects}
show_bottom_dock = ${cfg.show_bottom_dock}
show_hidden = ${cfg.show_hidden}
compact_density = ${cfg.compact_density}

[layout]
side_w = ${cfg.side_w:.0f}
insp_w = ${cfg.insp_w:.0f}
dock_h = ${cfg.dock_h:.0f}
pane_split = ${cfg.pane_split:.3f}

[safety]
use_trash = ${cfg.use_trash}
'
	tmp_path := '${path}.tmp'
	os.write_file(tmp_path, content)!
	os.mv(tmp_path, path) or {
		os.rm(tmp_path) or {}
		return err
	}
}
