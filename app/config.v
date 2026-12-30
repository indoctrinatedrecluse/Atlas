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
		val := parts[1].trim_space().to_lower() == 'true'
		match key {
			'high_contrast' { cfg.high_contrast = val }
			'reduced_effects' { cfg.reduced_effects = val }
			'show_bottom_dock' { cfg.show_bottom_dock = val }
			'show_hidden' { cfg.show_hidden = val }
			'use_trash' { cfg.use_trash = val }
			'compact_density' { cfg.compact_density = val }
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
	content := '# ATLAS local preferences\n[ui]\nhigh_contrast = ${cfg.high_contrast}\nreduced_effects = ${cfg.reduced_effects}\nshow_bottom_dock = ${cfg.show_bottom_dock}\nshow_hidden = ${cfg.show_hidden}\ncompact_density = ${cfg.compact_density}\n\n[safety]\nuse_trash = ${cfg.use_trash}\n'
	os.write_file(path, content)!
}
