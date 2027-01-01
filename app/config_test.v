module app

import os

fn test_toml_config_roundtrip_and_corruption_fallback() {
	tmp := os.join_path(os.temp_dir(), 'atlas_cfg_test_${os.getpid()}.toml')
	defer { os.rm(tmp) or {} }

	orig := PersistedConfig{
		high_contrast:   true
		folders_first:   false
		sync_panes:      true
		theme_accent:    'cyan'
		last_mode:       'spatial'
		saved_tabs:      ['C:/My Docs/a=b|D:/Art "Hero"|Work=1']
		recent_dirs:     ['C:/Users/Test User/Dir=2']
		named_layouts:   ['Dev "Main"|C:/a|D:/b|browser']
		folder_views:    ['c:/my docs|1|ext|d']
	}
	save_config(tmp, orig)!
	loaded := load_config(tmp)
	assert loaded.high_contrast == true
	assert loaded.folders_first == false
	assert loaded.sync_panes == true
	assert loaded.theme_accent == 'cyan'
	assert loaded.last_mode == 'spatial'
	assert loaded.saved_tabs.len == 1
	assert loaded.saved_tabs[0] == orig.saved_tabs[0]
	assert loaded.recent_dirs[0] == orig.recent_dirs[0]
	assert loaded.named_layouts[0] == orig.named_layouts[0]
	assert loaded.folder_views[0] == orig.folder_views[0]

	// Corrupted TOML falls back safely to defaults without crashing.
	bad_text := '[[[NOT VALID TOML === @@@'
	os.write_file(tmp, bad_text)!
	bad := load_config(tmp)
	assert bad.last_mode == 'spatial'
	assert bad.use_trash == true
	// Strict loader reports the parse error and leaves the corrupt file untouched.
	mut checked_err := ''
	_ := load_config_checked(tmp) or {
		checked_err = err.msg()
		PersistedConfig{}
	}
	assert checked_err.len > 0
	assert checked_err.contains('invalid TOML')
	assert os.read_file(tmp)! == bad_text

	// Malformed config starting with a legacy-looking key is still rejected, not guessed.
	bad_modern := 'high_contrast = true\n[ui\nfolders_first = "oops"'
	os.write_file(tmp, bad_modern)!
	mut modern_err := ''
	_ := load_config_checked(tmp) or {
		modern_err = err.msg()
		PersistedConfig{}
	}
	assert modern_err.len > 0
	assert os.read_file(tmp)! == bad_modern
}

fn test_legacy_single_occurrence_keys_are_migrated() {
	tmp := os.join_path(os.temp_dir(), 'atlas_legacy_cfg_${os.getpid()}.toml')
	defer { os.rm(tmp) or {} }
	os.write_file(tmp, 'high_contrast = true
theme_accent = cyan
last_mode = browser
tab = "C:/left|D:/right|Work"
recent = "C:/recent_dir"
layout = "Dev|C:/a|D:/b|browser"
fview = "c:/my docs|0|name|asc"
')!
	cfg := load_config(tmp)
	assert cfg.high_contrast == true
	assert cfg.theme_accent == 'cyan'
	assert cfg.last_mode == 'browser'
	assert cfg.saved_tabs.len == 1
	assert cfg.saved_tabs[0] == 'C:/left|D:/right|Work'
	assert cfg.recent_dirs.len == 1
	assert cfg.recent_dirs[0] == 'C:/recent_dir'
	assert cfg.named_layouts.len == 1
	assert cfg.named_layouts[0] == 'Dev|C:/a|D:/b|browser'
	assert cfg.folder_views.len == 1
	assert cfg.folder_views[0] == 'c:/my docs|0|name|asc'
}
