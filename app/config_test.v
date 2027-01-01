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
	os.write_file(tmp, '[[[NOT VALID TOML === @@@')!
	bad := load_config(tmp)
	assert bad.last_mode == 'spatial'
	assert bad.use_trash == true
}
