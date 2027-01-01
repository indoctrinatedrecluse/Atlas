module app

import os
import toml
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
	last_mode        string = 'spatial'
	saved_tabs       []string // "left|right|title"
	recent_dirs      []string
	named_layouts    []string // "name|left|right|mode"
	folder_views     []string // "path|grid|sort_field|sort_dir"
}

pub fn config_path() string {
	return os.join_path(os.getwd(), '.atlas', 'config.toml')
}

fn clamp_f64(v f64, lo f64, hi f64, fallback f64) f64 {
	if v >= lo && v <= hi {
		return v
	}
	return fallback
}

fn toml_string_array(doc toml.Doc, key string, limit int) []string {
	mut out := []string{}
	arr := doc.value_opt(key) or { return out }
	for item in arr.array() {
		if out.len >= limit {
			break
		}
		s := item.string().trim_space()
		if s.len > 0 {
			out << s
		}
	}
	return out
}

fn legacy_config_keys() []string {
	return ['tab', 'recent', 'layout', 'fview', 'high_contrast', 'reduced_effects',
		'show_bottom_dock', 'show_hidden', 'use_trash', 'compact_density', 'folders_first',
		'sync_panes', 'single_instance', 'left_view_grid', 'right_view_grid', 'theme_accent',
		'last_mode', 'side_w', 'insp_w', 'dock_h', 'pane_split']
}

// is_legacy_config detects pre-v1.3 flat key=value configs (no [sections]) before
// TOML parsing, so single-occurrence legacy keys aren't silently ignored as valid TOML.
fn is_legacy_config(text string) bool {
	legacy_keys := legacy_config_keys()
	for line in text.split_into_lines() {
		t := line.trim_space()
		if t.len == 0 || t.starts_with('#') {
			continue
		}
		if t.starts_with('[') {
			return false
		}
		if !t.contains('=') {
			return false
		}
		key := t.all_before('=').trim_space()
		if key !in legacy_keys {
			return false
		}
	}
	return true
}

// is_legacy_hybrid_config detects configs written by pre-v1.3 builds: they used modern
// [section] headers but serialized saved tabs/recents/layouts/folder views as repeated
// scalar keys (`tab =`, `recent =`, `layout =`, `fview =`) that modern TOML rejects.
fn is_legacy_hybrid_config(text string) bool {
	legacy_keys := legacy_config_keys()
	known_sections := ['[ui]', '[layout]', '[safety]', '[session]']
	mut saw_section := false
	mut saw_repeated_key := false
	for line in text.split_into_lines() {
		t := line.trim_space()
		if t.len == 0 || t.starts_with('#') {
			continue
		}
		if t.starts_with('[') {
			if t !in known_sections {
				return false
			}
			saw_section = true
			continue
		}
		if !t.contains('=') {
			return false
		}
		key := t.all_before('=').trim_space()
		if key !in legacy_keys {
			return false
		}
		if key in ['tab', 'recent', 'layout', 'fview'] {
			saw_repeated_key = true
		}
	}
	return saw_section && saw_repeated_key
}

fn parse_toml_config(doc toml.Doc) PersistedConfig {
	mut cfg := PersistedConfig{}
	if v := doc.value_opt('ui.high_contrast') { cfg.high_contrast = v.bool() }
	if v := doc.value_opt('ui.reduced_effects') { cfg.reduced_effects = v.bool() }
	if v := doc.value_opt('ui.show_bottom_dock') { cfg.show_bottom_dock = v.bool() }
	if v := doc.value_opt('ui.show_hidden') { cfg.show_hidden = v.bool() }
	if v := doc.value_opt('ui.compact_density') { cfg.compact_density = v.bool() }
	if v := doc.value_opt('ui.folders_first') { cfg.folders_first = v.bool() }
	if v := doc.value_opt('ui.sync_panes') { cfg.sync_panes = v.bool() }
	if v := doc.value_opt('ui.single_instance') { cfg.single_instance = v.bool() }
	if v := doc.value_opt('ui.theme_accent') {
		a := v.string().trim_space().to_lower()
		if a in ['yellow', 'cyan', 'red', 'green'] {
			cfg.theme_accent = a
		}
	}
	if v := doc.value_opt('layout.side_w') { cfg.side_w = clamp_f64(v.f64(), 150, 360, cfg.side_w) }
	if v := doc.value_opt('layout.insp_w') { cfg.insp_w = clamp_f64(v.f64(), 220, 460, cfg.insp_w) }
	if v := doc.value_opt('layout.dock_h') { cfg.dock_h = clamp_f64(v.f64(), 116, 320, cfg.dock_h) }
	if v := doc.value_opt('layout.pane_split') { cfg.pane_split = clamp_f64(v.f64(), 0.25, 0.75, cfg.pane_split) }
	if v := doc.value_opt('safety.use_trash') { cfg.use_trash = v.bool() }
	if v := doc.value_opt('session.left_view_grid') { cfg.left_view_grid = v.bool() }
	if v := doc.value_opt('session.right_view_grid') { cfg.right_view_grid = v.bool() }
	if v := doc.value_opt('session.last_mode') {
		m := v.string().trim_space().to_lower()
		if m.len > 0 { cfg.last_mode = m }
	}
	cfg.saved_tabs = toml_string_array(doc, 'session.saved_tabs', 8).filter(it.contains('|'))
	mut recs := []string{}
	for r in toml_string_array(doc, 'session.recent_dirs', 15) {
		if r !in recs { recs << r }
	}
	cfg.recent_dirs = recs
	cfg.named_layouts = toml_string_array(doc, 'session.named_layouts', 16).filter(it.count('|') >= 3)
	cfg.folder_views = toml_string_array(doc, 'session.folder_views', 100).filter(it.count('|') >= 3)
	return cfg
}

// load_config_checked distinguishes three cases:
// 1. Recognized pre-v1.3 legacy flat format -> legacy migration parser.
// 2. Valid modern TOML -> parsed strictly.
// 3. Invalid/corrupt modern config -> error (file preserved, never guessed as legacy).
pub fn load_config_checked(path string) !PersistedConfig {
	if !os.exists(path) {
		return PersistedConfig{}
	}
	text := os.read_file(path) or { return error('failed to read config ${path}: ${err.msg()}') }
	if is_legacy_config(text) || is_legacy_hybrid_config(text) {
		return load_legacy_config_lines(text)
	}
	if text.trim_space().len == 0 {
		return PersistedConfig{}
	}
	doc := toml.parse_text(text) or {
		return error('invalid TOML in ${path}: ${err.msg()}')
	}
	return parse_toml_config(doc)
}

// load_config parses TOML using V's built-in `toml` parser so quoted paths,
// escaped quotes, arrays, and `=` inside values are handled strictly.
// Corrupt modern configs return defaults here; callers that persist config must use
// load_config_checked so corrupt files are reported and never overwritten silently.
pub fn load_config(path string) PersistedConfig {
	return load_config_checked(path) or { PersistedConfig{} }
}

fn load_legacy_config_lines(text string) PersistedConfig {
	mut cfg := PersistedConfig{}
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
				if a in ['yellow', 'cyan', 'red', 'green'] { cfg.theme_accent = a }
			}
			'last_mode' {
				m := raw_val.trim('"').trim_space().to_lower()
				if m.len > 0 { cfg.last_mode = m }
			}
			'tab' {
				s := raw_val.trim('"').trim_space()
				if s.contains('|') && cfg.saved_tabs.len < 8 { cfg.saved_tabs << s }
			}
			'recent' {
				s := raw_val.trim('"').trim_space()
				if s.len > 0 && s !in cfg.recent_dirs && cfg.recent_dirs.len < 15 { cfg.recent_dirs << s }
			}
			'layout' {
				s := raw_val.trim('"').trim_space()
				if s.count('|') >= 3 && cfg.named_layouts.len < 16 { cfg.named_layouts << s }
			}
			'fview' {
				s := raw_val.trim('"').trim_space()
				if s.count('|') >= 3 && cfg.folder_views.len < 100 { cfg.folder_views << s }
			}
			'side_w' { cfg.side_w = clamp_f64(raw_val.f64(), 150, 360, cfg.side_w) }
			'insp_w' { cfg.insp_w = clamp_f64(raw_val.f64(), 220, 460, cfg.insp_w) }
			'dock_h' { cfg.dock_h = clamp_f64(raw_val.f64(), 116, 320, cfg.dock_h) }
			'pane_split' { cfg.pane_split = clamp_f64(raw_val.f64(), 0.25, 0.75, cfg.pane_split) }
			else {}
		}
	}
	return cfg
}

fn toml_quote(v string) string {
	return '"' + v.replace('\\', '\\\\').replace('"', '\\"').replace('\r', ' ').replace('\n', ' ') + '"'
}

fn toml_encode_array(items []string, limit int) string {
	if items.len == 0 {
		return '[]'
	}
	mut parts := []string{}
	for i, s in items {
		if i >= limit {
			break
		}
		parts << '  ${toml_quote(s)},'
	}
	return '[\n${parts.join('\n')}\n]'
}

pub fn save_config(path string, cfg PersistedConfig) ! {
	content := '# ATLAS local preferences (TOML)
[ui]
high_contrast = ${cfg.high_contrast}
reduced_effects = ${cfg.reduced_effects}
show_bottom_dock = ${cfg.show_bottom_dock}
show_hidden = ${cfg.show_hidden}
compact_density = ${cfg.compact_density}
folders_first = ${cfg.folders_first}
sync_panes = ${cfg.sync_panes}
single_instance = ${cfg.single_instance}
theme_accent = ${toml_quote(cfg.theme_accent)}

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
last_mode = ${toml_quote(cfg.last_mode)}
saved_tabs = ${toml_encode_array(cfg.saved_tabs, 8)}
recent_dirs = ${toml_encode_array(cfg.recent_dirs, 15)}
named_layouts = ${toml_encode_array(cfg.named_layouts, 16)}
folder_views = ${toml_encode_array(cfg.folder_views, 100)}
'
	fs.write_file_atomic(path, content.bytes())!
}
