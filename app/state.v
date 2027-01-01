module app

import math
import os
import sync
import time
import domain
import fs
import index
import ops
import plugins

pub enum ModalKind {
	none
	new_folder
	new_file
	rename
	batch_rename
	add_tag
	goto_path
	confirm_delete
	confirm_empty_trash
	pattern_select
	recent_dirs
	workspaces
	save_layout
	shortcuts
	checksum_suite
	conflict
	updater
	command_palette
}

pub enum CtxKind {
	none
	item
	folder_blank
	tabbar_blank
	tab
	dock_tile
	dock_blank
	sidebar_bm
	sidebar_vol
	sidebar_qa
	sidebar_tag
	sidebar_blank
	topbar
	inspector
	spatial_tile
	spatial_blank
	graph_node
	graph_blank
	git_commit
	git_status
	git_blank
	compare_row
	compare_blank
	search_hit
	search_blank
	saved_query
	ops_job
	ops_blank
	plugins_card
	plugins_blank
}

pub struct PaletteCommand {
pub:
	id       string
	title    string
	shortcut string
	group    string
}

pub struct CompareRow {
pub:
	name       string
	left_path  string
	right_path string
	has_left   bool
	has_right  bool
	is_dir     bool
	left_size  i64
	right_size i64
	left_mod   i64
	right_mod  i64
	status     string // 'sync' | 'left' | 'right' | 'diff'
	detail     string
}

pub struct WorkspaceTab {
pub mut:
	title      string
	left_path  string
	right_path string
}

pub struct PaneState {
pub mut:
	path                 string
	entries              []domain.Entry
	filtered             []domain.Entry
	selected_idx         int
	selected_path        string
	scroll_offset        int // first visible row / card index (virtualized window)
	sort_field           domain.SortField = .name
	sort_dir             domain.SortDir   = .asc
	view_mode            domain.ViewMode  = .list
	filter_text          string
	history              []string
	history_pos          int = -1
	error_msg            string
	// Cached summaries updated once on filter/stats refresh so UI frames stay O(visible_rows)!
	cached_total_bytes   i64
	cached_dir_count     int
	cached_file_count    int
	cached_top_ranked    []domain.Entry
	cached_cat_counts    map[string]int
	cached_cat_weights   map[string]f64
	cached_cat_wsum      f64
}

pub fn (p &PaneState) selected_entry() ?domain.Entry {
	if p.selected_idx >= 0 && p.selected_idx < p.filtered.len {
		return p.filtered[p.selected_idx]
	}
	return none
}

pub fn (p &PaneState) total_size() i64 {
	mut total := i64(0)
	for e in p.entries {
		total += e.size
	}
	return total
}

@[heap]
pub struct AppState {
pub mut:
	provider         domain.FileSystemProvider
	using_demo       bool = true
	mode             domain.AppMode = .spatial
	active_pane      domain.PaneSide = .left
	left             PaneState
	right            PaneState
	tabs             []WorkspaceTab
	active_tab_idx   int
	inspector_tab    domain.InspectorTab = .inspector
	density          domain.ViewDensity  = .compact
	show_bottom_dock bool = true
	show_hidden      bool
	reduced_effects  bool
	high_contrast    bool
	theme_accent     string = 'yellow' // 'yellow' | 'cyan' | 'red' | 'green'
	recent_dirs      []string
	toast_msg        string
	toast_color      string = 'cyan'
	toast_undo       bool
	toast_expires    i64
	active_tag       string // '' = all categories; 'dir'/'media'/'code'/'archive'/'link' filters pane
	custom_tags      map[string][]string
	selected_paths   map[string]bool
	search_query     string
	search_facet     string // '' | 'code' | 'media' | 'archive' | 'docs' | 'big1m' | 'big100m'
	search_results   []domain.Entry
	search_page      int
	search_scope_root string
	search_loading   bool
	search_req_id    int
	search_pending_ready bool
	search_pending_req   int
	search_pending_hits  []domain.Entry
	saved_searches   []string
	dup_summary      string
	dup_groups       []ops.DuplicateGroup
	graph_edges      []domain.GraphEdge
	graph_cache_path string
	graph_view       string = 'graph'
	git_snapshot     domain.GitSnapshot
	git_cache_key    string
	git_repo_pick    string
	git_selected_commit string
	git_commit_files []domain.GitCommitFile
	git_commit_page  int
	git_status_page  int
	git_selected_status int = -1
	git_loading      bool
	git_req_id       int
	git_pending_ready bool
	git_pending_req  int
	git_pending_snap domain.GitSnapshot
	git_pending_files []domain.GitCommitFile
	git_pending_sel_commit string
	git_stats_inflight string
	git_stats_attempted map[string]bool
	git_stats_pending_ready bool
	git_stats_pending_req int
	git_stats_pending map[string]fs.GitStat
	pending_delete_paths []string
	conflict_kind        string // 'copy' | 'move'
	conflict_src         string
	conflict_dst         string
	conflict_dst_dir     string
	conflict_remaining   []string
	conflict_apply_all   bool
	search_sel       int = -1
	compare_selected int = -1
	double_click     bool
	last_click_ms    i64
	last_click_x     f64
	last_click_y     f64
	spatial_page     int
	spatial_filter   string
	compare_rows     []CompareRow
	compare_page     int
	compare_filter   string
	compare_same     int
	compare_diff     int
	compare_left_only  int
	compare_right_only int
	archive_summary  string
	terminal_label   string = 'Terminal'
	everything       fs.EverythingStatus
	rclone_status    fs.RcloneStatus
	scan_mu          sync.Mutex
	dir_stats_cache  map[string]fs.DirStats
	stats_dirty      bool
	scanning_active  bool
	update_check_done   bool
	update_check_result UpdateCheckResult
	update_available    bool
	update_info         UpdateCheckResult
	update_installing   bool
	update_progress_msg string
	update_error_msg    string
	update_done_ready   bool
	update_done_msg     string
	update_done_err     string
	update_ready_quit   bool
	update_open_on_done bool
	index_pending    []domain.Entry
	index_dirty      bool
	stream_ready     bool
	stream_side      domain.PaneSide = .left
	stream_path      string
	stream_entries   []domain.Entry
	engine           ops.OperationEngine
	telemetry        fs.SystemTelemetry
	last_cpu_pct     int = -1
	last_ram_pct     int = -1
	tick_count       int
	watcher          fs.DirWatcher
	idx              index.SQLiteIndex
	idx_ready        bool
	indexed_count    int
	use_trash        bool = true
	volumes          []domain.Volume
	bookmarks        []domain.Bookmark
	quick_dirs       []domain.Bookmark
	plugins          []domain.PluginManifest
	preview_text      string
	preview_hash      string
	hash_match_status string // '' | 'match' | 'mismatch'
	preview_img_path  string
	preview_img_meta  string
	preview_ext       string
	preview_hex_bytes []u8
	preview_diff_text string
	preview_cache_key string
	backdrop_path    string
	icon_path        string
	status           string = 'ATLAS online — Demo MemoryFS active · Ctrl+K for Command Palette.'
	modal            ModalKind
	modal_input      string
	palette_query    string
	ctx_open         bool
	ctx_x            f64
	ctx_y            f64
	ctx_kind         CtxKind
	ctx_target       string
	ctx_index        int = -1
	ctx_label        string
	ctx_id           string
	ctx_side         domain.PaneSide
	clip_paths       []string
	clip_op          string
	side_w           f64 = 204.0
	insp_w           f64 = 288.0
	dock_h           f64 = 174.0
	pane_split       f64 = 0.50
	config_dirty     bool
	drag_split       string // '' | 'side' | 'insp' | 'pane' | 'dock'
	folders_first    bool = true
	sync_panes       bool
	single_instance  bool = true
	sync_guard       bool
	flat_view_left   bool
	flat_view_right  bool
	flat_loading     bool
	flat_req_id      int
	flat_pending_ready   bool
	flat_pending_req     int
	flat_pending_side    domain.PaneSide
	flat_pending_path    string
	flat_pending_entries []domain.Entry
	named_layouts    []string
	folder_views     map[string]string
	checksum_suite   ops.ChecksumSuite
	checksum_ready   bool
	checksum_loading bool
	checksum_req_id  int
	checksum_pending_ready bool
	checksum_pending_req   int
	checksum_pending_suite ops.ChecksumSuite
	checksum_pending_err   string
	batch_rule       ops.BatchRenameRule
	batch_preview    []ops.BatchRenamePreview
	batch_rule_error string
	wsl_distros      []string
	wsl_probe_ready  bool
	wsl_pending_distros []string
	onedrive_dir     string
	av_req_id        int
	av_pending_ready bool
	av_pending_req   int
	av_pending_path  string
	av_pending_meta  string
	bg_toast_ready   bool
	bg_toast_msg     string
	bg_toast_color   string
	bg_toast_undo    bool
	drag_entry_path  string
	drag_entry_name  string
	drag_entry_side  domain.PaneSide
	drag_start_x     f64
	drag_start_y     f64
	drag_cur_x       f64
	drag_cur_y       f64
	drag_active      bool
	journal_pending  int
	journal_corrupt  bool
	journal_resuming bool
	journal_resume_ready     bool
	journal_resume_completed int
	journal_resume_skipped   int
	journal_resume_failed    int
	journal_resume_error     string
	config_error     string
	recovery_issues  []ops.RecoveryIssue
}

fn build_quick_dirs(demo bool, provider domain.FileSystemProvider) []domain.Bookmark {
	home := if demo { 'C:/Users/RECLUSE' } else { os.home_dir().replace('\\', '/') }
	defs := [
		['Downloads', '${home}/Downloads', 'archive'],
		['Documents', '${home}/Documents', 'code'],
		['Pictures', '${home}/Pictures', 'media'],
		['Videos', '${home}/Videos', 'media'],
		['Desktop', '${home}/Desktop', 'dir'],
	]
	mut out := []domain.Bookmark{}
	for d in defs {
		if provider.exists(d[1]) {
			out << domain.Bookmark{ label: d[0], path: d[1], tag: d[2] }
		}
	}
	return out
}

pub fn new_demo_state() &AppState {
	mem := fs.new_demo_memory_fs()
	mut state := &AppState{
		provider:    mem
		using_demo:  true
		engine:      ops.new_engine()
		telemetry:   fs.new_telemetry()
		watcher:     fs.new_watcher()
		volumes:        mem.volumes()
		custom_tags:    map[string][]string{}
		selected_paths: map[string]bool{}
		bookmarks:   [
			domain.Bookmark{ label: 'ATLAS Project', path: 'D:/Dev/Projects/ATLAS', tag: 'code' },
			domain.Bookmark{ label: 'Textures PBR', path: 'E:/Assets/Textures', tag: 'media' },
			domain.Bookmark{ label: 'Downloads', path: 'C:/Users/RECLUSE/Downloads', tag: 'archive' },
			domain.Bookmark{ label: 'Dev Root', path: 'D:/Dev', tag: 'dir' },
		]
		tabs:        [
			WorkspaceTab{ title: 'ATLAS', left_path: 'D:/Dev/Projects/ATLAS', right_path: 'E:/Assets/Textures' },
			WorkspaceTab{ title: 'Home', left_path: 'C:/Users/RECLUSE/Downloads', right_path: 'D:/Dev' },
			WorkspaceTab{ title: 'Assets', left_path: 'E:/Assets/Textures', right_path: 'D:/Dev/Projects/ATLAS' },
		]
	}
	state.quick_dirs = build_quick_dirs(true, state.provider)
	state.seed_demo_jobs()
	state.navigate(.left, 'D:/Dev/Projects/ATLAS', true)
	state.navigate(.right, 'E:/Assets/Textures', true)
	state.left.view_mode = .grid
	state.right.view_mode = .grid
	state.backdrop_path = resolve_backdrop()
	state.icon_path = resolve_asset('atlas_icon.png')
	state.archive_summary = fs.archive_tool_summary()
	state.terminal_label = if _, lbl := fs.find_terminal() { lbl } else { 'Terminal' }
	state.everything = fs.probe_everything()
	state.rclone_status = fs.probe_rclone()
	state.init_index(':memory:')
	state.rebuild_index()
	state.plugins = fs.probe_system_capabilities(state.idx.has_fts5)
	state.plugins << plugins.load_installed_manifests()
	state.refresh_preview()
	return state
}

pub fn new_local_state() &AppState {
	local := fs.new_local_fs()
	start := os.getwd().replace('\\', '/')
	parent := domain.parent_path(start)
	home := os.home_dir().replace('\\', '/')
	mut state := &AppState{
		provider:    local
		using_demo:  false
		engine:      ops.new_engine()
		telemetry:   fs.new_telemetry()
		watcher:     fs.new_watcher()
		volumes:        local.volumes()
		custom_tags:    map[string][]string{}
		selected_paths: map[string]bool{}
		bookmarks:   [
			domain.Bookmark{ label: 'Workspace', path: start, tag: 'code' },
			domain.Bookmark{ label: 'Parent Dir', path: parent, tag: 'dir' },
			domain.Bookmark{ label: 'User Home', path: home, tag: 'media' },
		]
		tabs:        [
			WorkspaceTab{ title: os.file_name(start), left_path: start, right_path: parent },
			WorkspaceTab{ title: 'Home', left_path: home, right_path: start },
		]
		status:      'ATLAS online — LocalFS live disk active · Ctrl+K for Command Palette.'
	}
	state.navigate(.left, start, true)
	state.navigate(.right, parent, true)
	state.quick_dirs = build_quick_dirs(false, state.provider)
	state.onedrive_dir = fs.detect_onedrive_dir()
	if state.onedrive_dir.len > 0 {
		state.quick_dirs << domain.Bookmark{ label: 'OneDrive', path: state.onedrive_dir, tag: 'dir' }
	}
	state.left.view_mode = .grid
	state.right.view_mode = .grid
	state.apply_persisted_config()
	state.backdrop_path = resolve_backdrop()
	state.icon_path = resolve_asset('atlas_icon.png')
	state.archive_summary = fs.archive_tool_summary()
	state.terminal_label = if _, lbl := fs.find_terminal() { lbl } else { 'Terminal' }
	state.everything = fs.probe_everything()
	state.rclone_status = fs.probe_rclone()
	state.engine.journal_path = ops.default_journal_path()
	j_loaded := ops.load_journal(state.engine.journal_path)
	state.journal_corrupt = j_loaded.corrupt
	j_pending := j_loaded.pending_count()
	if j_pending > 0 {
		state.journal_pending = j_pending
		if j_loaded.corrupt {
			state.push_toast('TRANSFER JOURNAL CORRUPT — inspect or discard', 'amber')
		} else {
			state.push_toast('${j_pending} interrupted transfer(s) — Operations to Resume', 'amber')
		}
	}
	// Probe WSL distros off the startup path; bookmarks are appended on the UI thread in tick().
	spawn fn [mut state] () {
		distros := fs.probe_wsl_distros()
		if distros.len > 0 {
			state.scan_mu.lock()
			state.wsl_distros = distros
			state.wsl_pending_distros = distros.clone()
			state.wsl_probe_ready = true
			state.scan_mu.unlock()
		}
	}()
	db_dir := os.join_path(os.getwd(), '.atlas')
	os.mkdir_all(db_dir) or {}
	state.init_index(os.join_path(db_dir, 'atlas.db'))
	state.plugins = fs.probe_system_capabilities(state.idx.has_fts5)
	state.plugins << plugins.load_installed_manifests()
	state.start_async_index()
	state.start_async_dir_scan(.left)
	state.refresh_preview()
	return state
}

pub fn palette_commands(state &AppState) []PaletteCommand {
	all := [
		PaletteCommand{ id: 'cmd_mode_browser', title: 'Switch to Browser mode (dual-pane)', shortcut: 'Ctrl+1', group: 'NAV' },
		PaletteCommand{ id: 'cmd_mode_spatial', title: 'Switch to Spatial treemap view', shortcut: 'Ctrl+2', group: 'NAV' },
		PaletteCommand{ id: 'cmd_mode_graph', title: 'Switch to Graph relationship canvas', shortcut: 'Ctrl+3', group: 'NAV' },
		PaletteCommand{ id: 'cmd_mode_compare', title: 'Switch to Compare / Sync matrix (Left vs Right)', shortcut: 'Ctrl+7', group: 'NAV' },
		PaletteCommand{ id: 'cmd_mode_search', title: 'Switch to Search & Discovery', shortcut: 'Ctrl+4', group: 'NAV' },
		PaletteCommand{ id: 'cmd_mode_operations', title: 'Switch to Operations Centre', shortcut: 'Ctrl+5', group: 'NAV' },
		PaletteCommand{ id: 'cmd_mode_plugins', title: 'Switch to Plugins & Extensions', shortcut: 'Ctrl+6', group: 'NAV' },
		PaletteCommand{ id: 'cmd_goto_path', title: 'Go to path / folder...', shortcut: 'Ctrl+L', group: 'NAV' },
		PaletteCommand{ id: 'cmd_recent_dirs', title: 'Open Recent Folders jump list', shortcut: 'Ctrl+P', group: 'NAV' },
		PaletteCommand{ id: 'cmd_workspaces', title: 'Saved Layouts / Workspaces...', shortcut: '', group: 'NAV' },
		PaletteCommand{ id: 'cmd_save_layout', title: 'Save current dual-pane layout...', shortcut: '', group: 'NAV' },
		PaletteCommand{ id: 'cmd_mirror_pane', title: 'Mirror active pane to opposite pane', shortcut: 'Ctrl+=', group: 'NAV' },
		PaletteCommand{ id: 'cmd_sync_panes', title: 'Toggle locked Sync Panes navigation', shortcut: '', group: 'NAV' },
		PaletteCommand{ id: 'cmd_toggle_single_instance', title: 'Toggle Single-Instance mode (forward new launches)', shortcut: '', group: 'SYS' },
		PaletteCommand{ id: 'cmd_flat_view', title: 'Toggle Flat / Branch View (recursive files)', shortcut: 'Ctrl+B', group: 'VIEW' },
		PaletteCommand{ id: 'cmd_folders_first', title: 'Toggle Folders First sorting', shortcut: '', group: 'VIEW' },
		PaletteCommand{ id: 'cmd_sort_ext', title: 'Sort active pane by Extension', shortcut: '', group: 'VIEW' },
		PaletteCommand{ id: 'cmd_sort_count', title: 'Sort active pane by Item Count', shortcut: '', group: 'VIEW' },
		PaletteCommand{ id: 'cmd_invert_sel', title: 'Invert selection in active pane', shortcut: 'Ctrl+I', group: 'SEL' },
		PaletteCommand{ id: 'cmd_sel_same_ext', title: 'Select all files with same extension', shortcut: 'Shift+E', group: 'SEL' },
		PaletteCommand{ id: 'cmd_pattern_sel', title: 'Select / Deselect by glob pattern...', shortcut: '+', group: 'SEL' },
		PaletteCommand{ id: 'cmd_calc_dir_size', title: 'Calculate selected folder size', shortcut: 'Space', group: 'INFO' },
		PaletteCommand{ id: 'cmd_properties', title: 'Open Windows Properties sheet', shortcut: 'Alt+Enter', group: 'OS' },
		PaletteCommand{ id: 'cmd_run_elevated', title: 'Open elevated PowerShell here (Admin)', shortcut: '', group: 'OS' },
		PaletteCommand{ id: 'cmd_create_junction', title: 'Create NTFS Junction in opposite pane', shortcut: '', group: 'FILE' },
		PaletteCommand{ id: 'cmd_create_symlink', title: 'Create Symlink in opposite pane', shortcut: '', group: 'FILE' },
		PaletteCommand{ id: 'cmd_empty_trash', title: 'Empty Windows Recycle Bin...', shortcut: '', group: 'SAFE' },
		PaletteCommand{ id: 'cmd_checksum_suite', title: 'Checksum suite (MD5/SHA-1/256/512)', shortcut: '', group: 'INFO' },
		PaletteCommand{ id: 'cmd_shortcuts', title: 'Keyboard shortcuts cheat sheet', shortcut: 'F1', group: 'HELP' },
		PaletteCommand{ id: 'cmd_theme_yellow', title: 'Accent theme: Cyberpunk Yellow', shortcut: '', group: 'THEME' },
		PaletteCommand{ id: 'cmd_theme_cyan', title: 'Accent theme: Netrunner Cyan', shortcut: '', group: 'THEME' },
		PaletteCommand{ id: 'cmd_theme_red', title: 'Accent theme: Arasaka Red', shortcut: '', group: 'THEME' },
		PaletteCommand{ id: 'cmd_theme_green', title: 'Accent theme: Emerald Matrix', shortcut: '', group: 'THEME' },
		PaletteCommand{ id: 'cmd_swap_panes', title: 'Swap left and right panes', shortcut: 'Ctrl+Shift+S', group: 'NAV' },
		PaletteCommand{ id: 'cmd_new_tab', title: 'Open new workspace tab', shortcut: 'Ctrl+T', group: 'TAB' },
		PaletteCommand{ id: 'cmd_toggle_view', title: 'Toggle Grid / List view in active pane', shortcut: 'Ctrl+G', group: 'VIEW' },
		PaletteCommand{ id: 'cmd_pin_dir', title: 'Pin active folder to Workspaces', shortcut: '', group: 'NAV' },
		PaletteCommand{ id: 'cmd_new_folder', title: 'New folder in active pane', shortcut: 'F7', group: 'FILE' },
		PaletteCommand{ id: 'cmd_new_file', title: 'New empty file in active pane', shortcut: '', group: 'FILE' },
		PaletteCommand{ id: 'cmd_rename', title: 'Rename selected item', shortcut: 'F2', group: 'FILE' },
		PaletteCommand{ id: 'cmd_batch_rename', title: 'Batch rename pattern builder', shortcut: '', group: 'FILE' },
		PaletteCommand{ id: 'cmd_select_all', title: 'Select all items in active pane', shortcut: 'Ctrl+A', group: 'FILE' },
		PaletteCommand{ id: 'cmd_zip', title: 'Compress selected to .zip archive', shortcut: '', group: 'ARCH' },
		PaletteCommand{ id: 'cmd_extract_here', title: 'Extract selected archive here', shortcut: '', group: 'ARCH' },
		PaletteCommand{ id: 'cmd_extract_other', title: 'Extract archive to opposite pane', shortcut: '', group: 'ARCH' },
		PaletteCommand{ id: 'cmd_open_default', title: 'Open selected in default OS app', shortcut: '', group: 'OS' },
		PaletteCommand{ id: 'cmd_open_vscode', title: 'Open selected in VS Code', shortcut: '', group: 'OS' },
		PaletteCommand{ id: 'cmd_reveal_explorer', title: 'Reveal selected in Windows Explorer', shortcut: '', group: 'OS' },
		PaletteCommand{ id: 'cmd_add_tag', title: 'Add tag to selected item', shortcut: '', group: 'INFO' },
		PaletteCommand{ id: 'cmd_copy', title: 'Queue copy to opposite pane', shortcut: 'F5', group: 'FILE' },
		PaletteCommand{ id: 'cmd_move', title: 'Queue move to opposite pane', shortcut: 'F6', group: 'FILE' },
		PaletteCommand{ id: 'cmd_delete', title: 'Queue delete selected item', shortcut: 'F8', group: 'FILE' },
		PaletteCommand{ id: 'cmd_run_queue', title: 'Run all pending queued operations (async)', shortcut: '', group: 'OPS' },
		PaletteCommand{ id: 'cmd_undo', title: 'Undo last reversible operation', shortcut: 'Ctrl+Z', group: 'OPS' },
		PaletteCommand{ id: 'cmd_redo', title: 'Redo last undone operation', shortcut: 'Ctrl+Y', group: 'OPS' },
		PaletteCommand{ id: 'cmd_toggle_provider', title: 'Toggle Demo MemoryFS / Live LocalFS', shortcut: '', group: 'SYS' },
		PaletteCommand{ id: 'cmd_toggle_hidden', title: 'Toggle hidden dotfiles', shortcut: 'Ctrl+H', group: 'VIEW' },
		PaletteCommand{ id: 'cmd_toggle_dock', title: 'Toggle bottom Storage/Spatial/Graph dock', shortcut: '', group: 'VIEW' },
		PaletteCommand{ id: 'cmd_toggle_effects', title: 'Toggle reduced effects (glow/shadows)', shortcut: '', group: 'VIEW' },
		PaletteCommand{ id: 'cmd_toggle_contrast', title: 'Toggle Neon Graphite / High-Contrast', shortcut: '', group: 'VIEW' },
		PaletteCommand{ id: 'cmd_hash', title: 'Compute SHA-256 hash of selected file', shortcut: '', group: 'INFO' },
		PaletteCommand{ id: 'cmd_index_now', title: 'Index active folders into SQLite + FTS5', shortcut: '', group: 'SRCH' },
		PaletteCommand{ id: 'cmd_find_dups', title: 'Scan active pane for duplicate files (SHA-256)', shortcut: '', group: 'SRCH' },
		PaletteCommand{ id: 'cmd_open_term', title: 'Open Windows Terminal / PowerShell here', shortcut: '', group: 'SYS' },
		PaletteCommand{ id: 'cmd_bench_10k', title: 'Run 10K-row MemoryFS virtualization benchmark', shortcut: '', group: 'PERF' },
		PaletteCommand{ id: 'cmd_toggle_trash', title: 'Toggle Recycle Bin vs Permanent delete', shortcut: '', group: 'SAFE' },
		PaletteCommand{ id: 'cmd_check_update', title: 'Check for ATLAS updates (SHA-256 verified)', shortcut: '', group: 'SYS' },
		PaletteCommand{ id: 'cmd_about', title: 'About ATLAS (author & links)', shortcut: '', group: 'HELP' },
		PaletteCommand{ id: 'cmd_refresh', title: 'Refresh both panes', shortcut: 'Ctrl+R', group: 'SYS' },
	]
	q := state.palette_query.trim_space().to_lower()
	if q.len == 0 {
		return all
	}
	return all.filter(it.title.to_lower().contains(q) || it.group.to_lower().contains(q) || it.shortcut.to_lower().contains(q))
}

fn resolve_asset(filename string) string {
	candidates := [
		os.join_path(os.getwd(), 'assets', filename),
		os.join_path(os.dir(os.executable()), 'assets', filename),
	]
	for c in candidates {
		if os.exists(c) {
			return c.replace('\\', '/')
		}
	}
	return ''
}

fn resolve_backdrop() string {
	return resolve_asset('cyber_bg.jpg')
}

fn (mut s AppState) seed_demo_jobs() {
	s.engine.enqueue(.copy, 'E:/Assets/Textures/atlas_bg.exr', 'D:/Dev/Projects/ATLAS/assets/atlas_bg.exr', .skip)
	s.engine.enqueue(.copy, 'D:/Dev/Projects/ATLAS/README.md', 'D:/Dev/Projects/ATLAS/docs/README.md', .skip)
	s.engine.run_next(mut s.provider)
}

pub fn (mut s AppState) sync_active_tab() {
	if s.active_tab_idx >= 0 && s.active_tab_idx < s.tabs.len {
		s.tabs[s.active_tab_idx].left_path = s.left.path
		s.tabs[s.active_tab_idx].right_path = s.right.path
		p := s.active_pane_ref().path
		name := p.all_after_last('/')
		if name.len > 0 {
			s.tabs[s.active_tab_idx].title = name
		}
	}
}

pub fn (mut s AppState) new_tab() {
	s.sync_active_tab()
	title := s.active_pane_ref().path.all_after_last('/')
	s.tabs << WorkspaceTab{
		title:      if title.len > 0 { title } else { 'Root' }
		left_path:  s.left.path
		right_path: s.right.path
	}
	s.active_tab_idx = s.tabs.len - 1
	s.config_dirty = true
	s.status = 'Opened new workspace tab (${s.tabs.len} open).'
}

pub fn (mut s AppState) switch_tab(idx int) {
	if idx < 0 || idx >= s.tabs.len || idx == s.active_tab_idx {
		return
	}
	s.sync_active_tab()
	s.active_tab_idx = idx
	t := s.tabs[idx]
	s.navigate_pair(t.left_path, t.right_path, false)
	s.status = 'Tab: ${t.title}'
}

pub fn (mut s AppState) set_mode(mode domain.AppMode) {
	if s.mode == mode {
		return
	}
	if s.mode == .spatial && mode != .spatial {
		s.spatial_filter = ''
	}
	s.mode = mode
	s.config_dirty = true
	if mode == .graph {
		s.refresh_graph_context()
	}
	if mode == .compare {
		s.refresh_compare()
	}
}

pub fn (mut s AppState) close_tab(idx int) {
	if s.tabs.len <= 1 || idx < 0 || idx >= s.tabs.len {
		return
	}
	s.tabs.delete(idx)
	if idx < s.active_tab_idx {
		s.active_tab_idx--
	} else if s.active_tab_idx >= s.tabs.len {
		s.active_tab_idx = s.tabs.len - 1
	}
	t := s.tabs[s.active_tab_idx]
	s.navigate_pair(t.left_path, t.right_path, false)
}

pub fn (mut s AppState) pin_current_dir(side domain.PaneSide) {
	p := if side == .left { s.left.path } else { s.right.path }
	for bm in s.bookmarks {
		if bm.path == p {
			s.status = '${bm.label} is already pinned.'
			return
		}
	}
	label := p.all_after_last('/')
	s.bookmarks << domain.Bookmark{
		label: if label.len > 0 { label } else { p }
		path:  p
		tag:   'dir'
	}
	s.status = 'Pinned "${label}" to Workspaces.'
}

pub fn (mut s AppState) toggle_view_mode(side domain.PaneSide) {
	mut pane := if side == .left { &s.left } else { &s.right }
	pane.view_mode = if pane.view_mode == .list { .grid } else { .list }
	pane.scroll_offset = 0
	s.remember_folder_view(side)
	s.config_dirty = true
	s.status = 'View mode: ${if pane.view_mode == .grid { 'GRID' } else { 'LIST' }}'
}

pub fn (mut s AppState) set_tag_filter(cat string) {
	s.active_tag = if s.active_tag == cat { '' } else { cat }
	s.apply_filter(.left)
	s.apply_filter(.right)
	s.status = if s.active_tag.len == 0 {
		'Showing all categories.'
	} else {
		'Filtered by tag: ${s.active_tag.to_upper()}'
	}
}

pub fn (s &AppState) entry_tags(e domain.Entry) []string {
	mut out := e.tags.clone()
	if extra := s.custom_tags[e.path] {
		for t in extra {
			if t !in out {
				out << t
			}
		}
	}
	return out
}

pub fn (mut s AppState) switch_provider_mode(use_demo bool) {
	if s.using_demo == use_demo {
		return
	}
	s.active_tag = ''
	s.clear_selection()
	s.preview_cache_key = ''
	s.graph_cache_path = ''
	s.graph_view = 'graph'
	s.reset_git_context()
	s.spatial_page = 0
	if use_demo {
		mem := fs.new_demo_memory_fs()
		s.provider = mem
		s.using_demo = true
		s.volumes = mem.volumes()
		s.bookmarks = [
			domain.Bookmark{ label: 'ATLAS Project', path: 'D:/Dev/Projects/ATLAS', tag: 'code' },
			domain.Bookmark{ label: 'Textures PBR', path: 'E:/Assets/Textures', tag: 'media' },
			domain.Bookmark{ label: 'Downloads', path: 'C:/Users/RECLUSE/Downloads', tag: 'archive' },
			domain.Bookmark{ label: 'Dev Root', path: 'D:/Dev', tag: 'dir' },
		]
		s.tabs = [
			WorkspaceTab{ title: 'ATLAS', left_path: 'D:/Dev/Projects/ATLAS', right_path: 'E:/Assets/Textures' },
			WorkspaceTab{ title: 'Home', left_path: 'C:/Users/RECLUSE/Downloads', right_path: 'D:/Dev' },
		]
		s.active_tab_idx = 0
		s.quick_dirs = build_quick_dirs(true, s.provider)
		s.navigate(.left, 'D:/Dev/Projects/ATLAS', true)
		s.navigate(.right, 'E:/Assets/Textures', true)
		s.init_index(':memory:')
		if s.idx_ready {
			s.rebuild_index()
		}
		s.status = 'Switched to Demo MemoryFS provider.'
	} else {
		local := fs.new_local_fs()
		start := os.getwd().replace('\\', '/')
		parent := domain.parent_path(start)
		home := os.home_dir().replace('\\', '/')
		s.provider = local
		s.using_demo = false
		s.volumes = local.volumes()
		s.bookmarks = [
			domain.Bookmark{ label: 'Workspace', path: start, tag: 'code' },
			domain.Bookmark{ label: 'Parent Dir', path: parent, tag: 'dir' },
			domain.Bookmark{ label: 'User Home', path: home, tag: 'media' },
		]
		s.tabs = [
			WorkspaceTab{ title: os.file_name(start), left_path: start, right_path: parent },
			WorkspaceTab{ title: 'Home', left_path: home, right_path: start },
		]
		s.active_tab_idx = 0
		s.quick_dirs = build_quick_dirs(false, s.provider)
		s.navigate(.left, start, true)
		s.navigate(.right, parent, true)
		db_dir := os.join_path(start, '.atlas')
		os.mkdir_all(db_dir) or {}
		s.init_index(os.join_path(db_dir, 'atlas.db'))
		s.start_async_index()
		s.engine.journal_path = ops.default_journal_path()
		j_loaded := ops.load_journal(s.engine.journal_path)
		s.journal_corrupt = j_loaded.corrupt
		s.journal_pending = j_loaded.pending_count()
		s.status = 'Switched to LocalFS live disk (${start}).'
	}
	s.plugins = fs.probe_system_capabilities(s.idx.has_fts5)
	s.plugins << plugins.load_installed_manifests()
	s.search_results = []domain.Entry{}
	s.search_page = 0
	s.spatial_page = 0
	s.indexed_count = if s.idx_ready { s.idx.entry_count() } else { 0 }
	s.preview_hash = ''
	s.refresh_preview()
}

pub fn (mut s AppState) open_external_path(raw_path string) {
	clean := raw_path.replace('\\', '/')
	if clean.len == 0 || !os.exists(clean) {
		s.status = 'Path does not exist: ${clean}'
		return
	}
	if s.using_demo {
		s.switch_provider_mode(false)
	}
	if os.is_dir(clean) {
		s.navigate(s.active_pane, clean, true)
	} else {
		parent := domain.parent_path(clean)
		s.navigate(s.active_pane, parent, true)
		s.select_by_path(clean)
	}
	s.set_mode(.browser)
	s.status = 'Opened path: ${clean}'
}

pub fn (mut s AppState) active_pane_mut() &PaneState {
	return if s.active_pane == .left { &s.left } else { &s.right }
}

pub fn (s &AppState) active_pane_ref() &PaneState {
	return if s.active_pane == .left { &s.left } else { &s.right }
}

pub fn (s &AppState) other_pane_ref() &PaneState {
	return if s.active_pane == .left { &s.right } else { &s.left }
}

pub fn (mut s AppState) navigate_pair(left_path string, right_path string, push_history bool) {
	prev := s.sync_guard
	s.sync_guard = true
	s.navigate(.left, left_path, push_history)
	s.navigate(.right, right_path, push_history)
	s.sync_guard = prev
}

pub fn (mut s AppState) navigate(side domain.PaneSide, path string, push_history bool) {
	was_flat := if side == .left { s.flat_view_left } else { s.flat_view_right }
	if was_flat {
		s.scan_mu.lock()
		s.flat_req_id++
		s.flat_pending_ready = false
		s.flat_pending_entries = []domain.Entry{}
		s.flat_loading = false
		s.scan_mu.unlock()
	}
	if side == .left {
		s.flat_view_left = false
	} else {
		s.flat_view_right = false
	}
	s.restore_folder_view(side, path)
	mut pane := if side == .left { &s.left } else { &s.right }
	// Support true in-app browsing inside .zip/.7z/.tar.gz archives (path format: archive.zip::subdir)
	if !s.using_demo && path.contains('::') {
		arc_path := path.all_before('::')
		inner := path.all_after('::')
		arc_entries := fs.list_archive_dir(arc_path, inner, 300) or {
			pane.error_msg = err.msg()
			s.status = 'Archive error: ${err.msg()}'
			return
		}
		pane.error_msg = ''
		pane.path = path.replace('\\', '/')
		pane.entries = arc_entries
		pane.scroll_offset = 0
		pane.selected_idx = 0
		if push_history {
			if pane.history_pos + 1 < pane.history.len {
				pane.history = pane.history[..pane.history_pos + 1].clone()
			}
			pane.history << pane.path
			pane.history_pos = pane.history.len - 1
		}
		s.selected_paths = map[string]bool{}
		if side == s.active_pane {
			s.spatial_page = 0
			s.preview_hash = ''
			s.reset_git_context()
			if s.mode == .graph {
				s.refresh_graph_context()
			}
			s.refresh_preview()
		}
		s.apply_filter(side)
		s.sync_active_tab()
		s.status = 'Archive VFS: ${arc_entries.len} item(s) in ${inner}'
		return
	}
	mut entries := []domain.Entry{}
	mut has_more := false
	if !s.using_demo {
		if s.provider is fs.LocalFS {
			local := s.provider as fs.LocalFS
			first, more := local.list_limited(path, 500) or {
				pane.error_msg = err.msg()
				s.status = 'Cannot open ${path}: ${err.msg()}'
				return
			}
			entries = first.clone()
			has_more = more
		} else {
			entries = s.provider.list(path) or {
				pane.error_msg = err.msg()
				s.status = 'Cannot open ${path}: ${err.msg()}'
				return
			}
		}
	} else {
		entries = s.provider.list(path) or {
			pane.error_msg = err.msg()
			s.status = 'Cannot open ${path}: ${err.msg()}'
			return
		}
	}
	pane.error_msg = ''
	pane.path = path.replace('\\', '/')
	if pane.path.len == 2 && pane.path[1] == `:` {
		pane.path += '/'
	}
	pane.entries = entries
	pane.scroll_offset = 0
	pane.selected_idx = 0
	s.selected_paths = map[string]bool{}
	if side == s.active_pane {
		s.spatial_page = 0
		s.spatial_filter = ''
	}
	if push_history {
		if pane.history_pos + 1 < pane.history.len {
			pane.history = pane.history[..pane.history_pos + 1].clone()
		}
		if pane.history.len == 0 || pane.history.last() != pane.path {
			pane.history << pane.path
			pane.history_pos = pane.history.len - 1
		}
	}
	s.apply_filter(side)
	s.sync_active_tab()
	s.record_recent_dir(pane.path)
	if !s.sync_guard && s.sync_panes && !pane.path.contains('::') {
		other := if side == .left { domain.PaneSide.right } else { domain.PaneSide.left }
		other_pane := if other == .left { &s.left } else { &s.right }
		if other_pane.path != pane.path {
			s.sync_guard = true
			s.navigate(other, pane.path, push_history)
			s.sync_guard = false
		}
	}
	s.search_scope_root = ''
	s.config_dirty = true
	if has_more {
		stream_target := pane.path
		spawn fn (mut st AppState, target_side domain.PaneSide, target_path string) {
			local_bg := fs.new_local_fs()
			full := local_bg.list(target_path) or { return }
			st.scan_mu.lock()
			st.stream_side = target_side
			st.stream_path = target_path
			st.stream_entries = full
			st.stream_ready = true
			st.scan_mu.unlock()
		}(mut s, side, stream_target)
	}
	if !s.using_demo {
		s.apply_cached_dir_stats(side)
		if side == s.active_pane {
			s.start_async_dir_scan(side)
		}
	}
	if side == s.active_pane {
		s.preview_hash = ''
		s.reset_git_context()
		if s.mode == .graph {
			s.refresh_graph_context()
		}
		s.refresh_preview()
	}
	s.status = if has_more {
		'Streaming ${pane.path} (first ${pane.filtered.len} shown)...'
	} else {
		'${pane.filtered.len} items in ${pane.path}'
	}
}

// apply_cached_dir_stats merges any previously computed real folder sizes immediately.
pub fn (mut s AppState) apply_cached_dir_stats(side domain.PaneSide) {
	mut pane := if side == .left { &s.left } else { &s.right }
	s.scan_mu.lock()
	cache := s.dir_stats_cache.clone()
	s.scan_mu.unlock()
	mut changed := false
	for i := 0; i < pane.entries.len; i++ {
		if pane.entries[i].kind != .dir {
			continue
		}
		if st := cache[pane.entries[i].path] {
			if st.scanned {
				pane.entries[i] = domain.Entry{
					...pane.entries[i]
					size:       st.total_bytes
					item_count: st.item_count
				}
				changed = true
			}
		}
	}
	if changed {
		s.apply_filter(side)
	}
}

// start_async_dir_scan scans real subfolder sizes off the UI thread so navigation never stalls.
pub fn (mut s AppState) start_async_dir_scan(side domain.PaneSide) {
	if s.using_demo {
		return
	}
	pane_path := if side == .left { s.left.path } else { s.right.path }
	s.scan_mu.lock()
	if s.scanning_active {
		s.scan_mu.unlock()
		return
	}
	s.scanning_active = true
	s.scan_mu.unlock()

	spawn fn (mut st AppState, target string) {
		results := fs.scan_child_dir_sizes(target, 40)
		st.scan_mu.lock()
		for k, v in results {
			st.dir_stats_cache[k] = v
		}
		st.scanning_active = false
		st.stats_dirty = true
		st.scan_mu.unlock()
	}(mut s, pane_path)
}

pub fn (mut s AppState) rescan_active_dir() {
	if s.using_demo {
		s.status = 'Demo mode uses synthetic folder sizes.'
		return
	}
	s.start_async_dir_scan(s.active_pane)
	s.status = 'Scanning real folder sizes in ${s.active_pane_ref().path}...'
}

pub fn (s &AppState) is_dir_scanned(path string) (bool, bool) {
	if s.using_demo {
		return true, false
	}
	if st := s.dir_stats_cache[path] {
		return st.scanned, st.truncated
	}
	return false, false
}

pub fn (mut s AppState) populate_dir_stats(side domain.PaneSide) {
	if s.using_demo {
		return
	}
	mut pane := if side == .left { &s.left } else { &s.right }
	stats_map := fs.scan_child_dir_sizes(pane.path, 40)
	s.scan_mu.lock()
	for k, v in stats_map {
		s.dir_stats_cache[k] = v
	}
	s.scan_mu.unlock()
	s.apply_cached_dir_stats(side)
}

pub fn (mut s AppState) refresh_graph_edges() {
	pane := s.active_pane_ref()
	if s.graph_cache_path == pane.path && s.graph_edges.len > 0 {
		return
	}
	s.graph_cache_path = pane.path
	if s.using_demo {
		s.graph_edges = domain.build_graph_edges(pane.filtered)
	} else {
		s.graph_edges = fs.scan_project_graph_edges(pane.path, pane.filtered)
	}
}

pub fn (mut s AppState) reset_git_context() {
	s.git_cache_key = ''
	s.git_repo_pick = ''
	s.git_selected_commit = ''
	s.git_commit_files = []
	s.git_commit_page = 0
	s.git_status_page = 0
	s.git_selected_status = -1
	s.scan_mu.lock()
	s.git_stats_inflight = ''
	s.git_stats_attempted = map[string]bool{}
	s.git_stats_pending_ready = false
	s.git_stats_pending = map[string]fs.GitStat{}
	s.scan_mu.unlock()
}

// request_git_stats lazily fetches shortstat counts by commit hash for the visible slice.
// Marks attempted slices so failed/partial git responses never trigger a retry loop.
pub fn (mut s AppState) request_git_stats(start int, count int) {
	if s.using_demo || !s.git_snapshot.available || s.git_snapshot.repo_root.len == 0 || count <= 0 {
		return
	}
	commits := s.git_snapshot.commits
	if commits.len == 0 {
		return
	}
	lo := if start > 0 { start } else { 0 }
	if lo >= commits.len {
		return
	}
	hi := math.min(commits.len, lo + count)
	mut hashes := []string{cap: hi - lo}
	for i in lo .. hi {
		if !commits[i].stats_loaded && commits[i].hash.len > 0 {
			hashes << commits[i].hash
		}
	}
	if hashes.len == 0 {
		return
	}
	root := s.git_snapshot.repo_root
	key := '${root}|${lo}|${hi}'
	s.scan_mu.lock()
	if s.git_stats_inflight == key || s.git_stats_attempted[key] {
		s.scan_mu.unlock()
		return
	}
	s.git_stats_inflight = key
	req := s.git_req_id
	s.scan_mu.unlock()
	spawn fn (mut st AppState, my_req int, my_key string, my_root string, my_hashes []string) {
		stats := fs.load_git_commit_stats_for_hashes(my_root, my_hashes)
		st.scan_mu.lock()
		if my_req == st.git_req_id {
			st.git_stats_attempted[my_key] = true
			for k, v in stats {
				st.git_stats_pending[k] = v
			}
			st.git_stats_pending_req = my_req
			if st.git_stats_pending.len > 0 {
				st.git_stats_pending_ready = true
			}
		}
		if st.git_stats_inflight == my_key {
			st.git_stats_inflight = ''
		}
		st.scan_mu.unlock()
	}(mut s, req, key, root, hashes)
}

pub fn (mut s AppState) refresh_graph_context() {
	if s.graph_view == 'git' {
		s.refresh_git_view(false)
	} else {
		s.refresh_graph_edges()
	}
}

pub fn (mut s AppState) refresh_git_view(force bool) {
	pane := s.active_pane_ref()
	key := '${pane.path}|${s.git_repo_pick}'
	if !force && s.git_cache_key == key && (s.git_snapshot.git_bin.len > 0 || s.git_loading) {
		return
	}
	s.git_cache_key = key
	if s.using_demo {
		s.git_loading = false
		s.git_snapshot = domain.GitSnapshot{
			message: 'Git Matrix is available for local disk folders — Demo MemoryFS is virtual.'
		}
		s.git_selected_commit = ''
		s.git_commit_files = []
		return
	}
	s.scan_mu.lock()
	s.git_req_id++
	req_id := s.git_req_id
	s.git_loading = true
	s.scan_mu.unlock()
	target_path := pane.path
	picked := s.git_repo_pick
	sel_commit := s.git_selected_commit
	spawn fn (mut st AppState, my_req int, p_path string, pick string, prev_commit string) {
		snap := fs.scan_git_view(p_path, pick)
		mut next_sel := ''
		mut files := []domain.GitCommitFile{}
		if prev_commit.len > 0 {
			for c in snap.commits {
				if c.hash == prev_commit {
					next_sel = prev_commit
					files = fs.load_git_commit_files(snap.repo_root, prev_commit)
					break
				}
			}
		}
		st.scan_mu.lock()
		if my_req == st.git_req_id {
			st.git_pending_req = my_req
			st.git_pending_snap = snap
			st.git_pending_sel_commit = next_sel
			st.git_pending_files = files
			st.git_pending_ready = true
		}
		st.scan_mu.unlock()
	}(mut s, req_id, target_path, picked, sel_commit)
}

pub fn (mut s AppState) switch_graph_view(view string) {
	if s.graph_view == view {
		return
	}
	s.graph_view = view
	if view == 'git' {
		s.git_cache_key = ''
		s.refresh_git_view(true)
		s.status = if s.using_demo { 'Git Matrix is available for local disk folders.' } else { 'Scanning Git Matrix...' }
	} else {
		s.refresh_graph_edges()
		s.status = 'Relation Graph — ${s.graph_edges.len} edge(s) mapped.'
	}
}

pub fn (mut s AppState) select_git_commit(hash string) {
	if s.git_selected_commit == hash {
		s.git_selected_commit = ''
		s.git_commit_files = []
		s.status = 'Commit selection cleared.'
		return
	}
	s.git_selected_commit = hash
	s.git_commit_files = fs.load_git_commit_files(s.git_snapshot.repo_root, hash)
	hshort := if hash.len > 7 { hash[..7] } else { hash }
	s.status = 'Commit ${hshort} — ${s.git_commit_files.len} file(s) changed.'
}

// move_git_commit steps the commit inspector selection up/down the timeline.
pub fn (mut s AppState) move_git_commit(delta int) {
	commits := s.git_snapshot.commits
	if commits.len == 0 {
		return
	}
	mut cur := -1
	for i, c in commits {
		if c.hash == s.git_selected_commit {
			cur = i
			break
		}
	}
	mut next := cur + delta
	if cur < 0 {
		next = 0
	}
	if next < 0 {
		next = 0
	}
	if next >= commits.len {
		next = commits.len - 1
	}
	s.git_selected_commit = commits[next].hash
	s.git_commit_files = fs.load_git_commit_files(s.git_snapshot.repo_root, commits[next].hash)
	s.status = 'Commit ${commits[next].short_hash} — ${commits[next].subject}'
}

pub fn (mut s AppState) pick_git_repo(root string) {
	s.git_repo_pick = root
	s.git_cache_key = ''
	s.git_selected_commit = ''
	s.git_commit_files = []
	s.git_commit_page = 0
	s.git_status_page = 0
	s.git_selected_status = -1
	s.refresh_git_view(true)
	s.status = 'Scanning Git Matrix...'
}

pub fn (mut s AppState) reload_both() {
	s.graph_cache_path = ''
	s.git_cache_key = ''
	s.preview_cache_key = ''
	lp := s.left.path
	rp := s.right.path
	s.navigate(.left, lp, false)
	s.navigate(.right, rp, false)
}

pub fn (mut s AppState) apply_filter(side domain.PaneSide) {
	mut pane := if side == .left { &s.left } else { &s.right }
	needle := pane.filter_text.trim_space().to_lower()
	mut filtered := []domain.Entry{cap: pane.entries.len}
	for e in pane.entries {
		if !s.show_hidden && e.hidden {
			continue
		}
		if s.active_tag.len > 0 && domain.asset_category(e) != s.active_tag {
			continue
		}
		if needle.len > 0 && !(if e.display_name.len > 0 { e.display_name } else { e.name }).to_lower().contains(needle) && !e.extension.contains(needle) {
			continue
		}
		filtered << e
	}
	domain.sort_entries_with_options(mut filtered, pane.sort_field, pane.sort_dir, s.folders_first)
	pane.filtered = filtered
	if pane.filtered.len == 0 {
		pane.selected_idx = -1
		pane.selected_path = ''
	} else {
		mut found := -1
		if pane.selected_path.len > 0 {
			for i, e in pane.filtered {
				if e.path == pane.selected_path {
					found = i
					break
				}
			}
		}
		if found >= 0 {
			pane.selected_idx = found
		} else {
			if pane.selected_idx < 0 || pane.selected_idx >= pane.filtered.len {
				pane.selected_idx = 0
			}
			pane.selected_path = pane.filtered[pane.selected_idx].path
		}
	}
	recompute_pane_cache(mut pane, s.show_hidden)
	s.refresh_compare()
}

fn recompute_pane_cache(mut pane PaneState, show_hidden bool) {
	mut total_b := i64(0)
	mut dir_n := 0
	mut file_n := 0
	mut cat_counts := map[string]int{}
	mut cat_weights := map[string]f64{}
	mut wsum := 0.0
	for e in pane.entries {
		if !show_hidden && e.hidden {
			continue
		}
		c := domain.asset_category(e)
		cat_counts[c] = (cat_counts[c] or { 0 }) + 1
	}
	for e in pane.filtered {
		if e.kind == .dir {
			dir_n++
		} else {
			file_n++
		}
		total_b += e.size
	}
	use_size := total_b > 0
	for e in pane.filtered {
		c := domain.asset_category(e)
		wt := if use_size { f64(e.size) } else { 1.0 }
		if wt > 0 {
			cat_weights[c] = (cat_weights[c] or { 0.0 }) + wt
			wsum += wt
		}
	}
	// Precompute sorted list once so Spatial pagination & bottom dock never clone/sort per frame!
	mut ranked := pane.filtered.clone()
	ranked.sort_with_compare(fn (a &domain.Entry, b &domain.Entry) int {
		if a.size != b.size {
			return if a.size > b.size { -1 } else { 1 }
		}
		al := a.name.to_lower()
		bl := b.name.to_lower()
		return if al < bl { -1 } else if al > bl { 1 } else { 0 }
	})
	pane.cached_total_bytes = total_b
	pane.cached_dir_count = dir_n
	pane.cached_file_count = file_n
	pane.cached_top_ranked = ranked
	pane.cached_cat_counts = cat_counts
	pane.cached_cat_weights = cat_weights
	pane.cached_cat_wsum = wsum
}

pub fn (mut s AppState) select_row(side domain.PaneSide, idx int) {
	s.active_pane = side
	mut pane := if side == .left { &s.left } else { &s.right }
	if idx < 0 || idx >= pane.filtered.len {
		return
	}
	pane.selected_idx = idx
	pane.selected_path = pane.filtered[idx].path
	s.preview_hash = ''
	s.hash_match_status = ''
	// Graph edges are cached per folder and only scanned while Graph mode is visible.
	if s.mode == .graph && s.graph_cache_path != pane.path {
		s.refresh_graph_edges()
	}
	s.refresh_preview()
	s.status = 'Selected: ${pane.filtered[idx].name}'
}

pub fn (mut s AppState) select_by_path(path string) {
	for i, e in s.left.filtered {
		if e.path == path {
			s.select_row(.left, i)
			return
		}
	}
	for i, e in s.right.filtered {
		if e.path == path {
			s.select_row(.right, i)
			return
		}
	}
}

pub fn (mut s AppState) activate_selected(side domain.PaneSide) {
	pane := if side == .left { &s.left } else { &s.right }
	entry := pane.selected_entry() or { return }
	if entry.kind == .dir {
		s.navigate(side, entry.path, true)
	} else if !s.using_demo && entry.kind == .archive {
		s.navigate(side, '${entry.path}::', true)
	} else if entry.kind == .symlink && entry.target.len > 0 {
		s.navigate(side, entry.target, true)
	} else if !s.using_demo && os.exists(entry.path) {
		// Standard file-manager double-click / Enter behavior: open with OS default app.
		s.inspector_tab = .preview
		s.refresh_preview()
		msg := fs.open_default_app(entry.path) or {
			s.status = 'Open failed: ${err.msg()}'
			return
		}
		s.status = msg
	} else {
		s.inspector_tab = .preview
		s.refresh_preview()
		s.status = 'Inspecting ${entry.name} (${domain.format_bytes(entry.size)})'
	}
}

// activate_path selects a path in its pane (when present) and activates it.
pub fn (mut s AppState) activate_path(side domain.PaneSide, path string, fallback_dir bool) {
	mut pane := if side == .left { &s.left } else { &s.right }
	for i, e in pane.filtered {
		if e.path == path {
			s.select_row(side, i)
			s.activate_selected(side)
			return
		}
	}
	if fallback_dir {
		s.navigate(side, path, true)
	} else {
		s.open_path_default(path)
	}
}

// focus_pane switches the active pane and refreshes graph/git context when it changes.
pub fn (mut s AppState) focus_pane(side domain.PaneSide) {
	if s.active_pane != side {
		s.active_pane = side
		if s.mode == .graph {
			s.reset_git_context()
			s.refresh_graph_context()
		}
	}
	s.refresh_preview()
}

// delete_selected_now immediately deletes via Recycle Bin when use_trash is on;
// when permanent delete mode is active, it asks for confirmation first.
pub fn (mut s AppState) delete_selected_now() {
	items := s.active_selected_entries()
	if items.len == 0 {
		s.status = 'Nothing selected to delete.'
		return
	}
	if s.using_demo {
		s.status = 'Delete is disabled on Demo MemoryFS — switch to LocalFS.'
		return
	}
	paths := items.map(it.path)
	if !s.use_trash {
		s.pending_delete_paths = paths
		s.modal = .confirm_delete
		s.modal_input = ''
		s.status = 'Confirm permanent deletion of ${paths.len} item(s).'
		return
	}
	s.execute_delete_paths(paths)
}

fn (mut s AppState) execute_delete_paths(paths []string) {
	if paths.len == 0 {
		return
	}
	mut job_ids := []int{}
	for p in paths {
		job := s.engine.enqueue(.delete, p, '', .skip)
		job_ids << job.id
	}
	mut deleted := 0
	for jid in job_ids {
		res := s.engine.run_job_by_id(jid, mut s.provider) or { continue }
		if res.status == .completed {
			deleted++
		}
	}
	s.pending_delete_paths = []string{}
	s.clear_selection()
	s.reload_both()
	s.status = if s.use_trash {
		'Moved ${deleted} item(s) to Recycle Bin.'
	} else {
		'Permanently deleted ${deleted} item(s).'
	}
}

pub fn (mut s AppState) go_up(side domain.PaneSide) {
	pane := if side == .left { &s.left } else { &s.right }
	if pane.path.contains('::') {
		arc_path := pane.path.all_before('::')
		inner := pane.path.all_after('::').trim_right('/')
		if inner.len == 0 {
			s.navigate(side, domain.parent_path(arc_path), true)
		} else if inner.contains('/') {
			s.navigate(side, '${arc_path}::${inner.all_before_last('/')}', true)
		} else {
			s.navigate(side, '${arc_path}::', true)
		}
		return
	}
	parent := domain.parent_path(pane.path)
	if parent != pane.path {
		s.navigate(side, parent, true)
	}
}

pub fn (mut s AppState) push_toast(msg string, color string) {
	s.toast_msg = msg
	s.toast_color = color
	s.toast_undo = false
	s.toast_expires = time.now().unix() + 3
}

pub fn (mut s AppState) record_recent_dir(path string) {
	clean := path.replace('\\', '/')
	if clean.len == 0 || clean.contains('::') {
		return
	}
	mut next := [clean]
	for r in s.recent_dirs {
		if r != clean && next.len < 15 {
			next << r
		}
	}
	s.recent_dirs = next
	s.config_dirty = true
}

pub fn (mut s AppState) open_recent_dirs_modal() {
	s.modal = .recent_dirs
	s.status = '${s.recent_dirs.len} recent folder(s).'
}

pub fn (mut s AppState) set_theme_accent(preset string) {
	if preset !in ['yellow', 'cyan', 'red', 'green'] {
		return
	}
	s.theme_accent = preset
	s.persist_config()
	s.push_toast('Theme accent: ${preset.to_upper()}', preset)
	s.status = 'Theme accent switched to ${preset.to_upper()}.'
}

pub fn (mut s AppState) load_git_diff_preview(rel_path string) {
	if !s.git_snapshot.available || rel_path.len == 0 {
		return
	}
	diff := fs.load_git_file_diff(s.git_snapshot.repo_root, rel_path)
	s.preview_diff_text = diff
	s.preview_cache_key = ''
	if diff.len > 0 {
		s.inspector_tab = .preview
		s.status = 'Showing git diff: ${rel_path}'
	} else {
		s.status = 'No unified diff for ${rel_path} (untracked or binary).'
	}
}

pub fn (mut s AppState) go_forward(side domain.PaneSide) {
	mut pane := if side == .left { &s.left } else { &s.right }
	if pane.history_pos >= 0 && pane.history_pos + 1 < pane.history.len {
		pane.history_pos++
		target := pane.history[pane.history_pos]
		s.navigate(side, target, false)
	}
}

pub fn (mut s AppState) go_back(side domain.PaneSide) {
	mut pane := if side == .left { &s.left } else { &s.right }
	if pane.history_pos > 0 {
		pane.history_pos--
		target := pane.history[pane.history_pos]
		s.navigate(side, target, false)
	}
}

pub fn (mut s AppState) toggle_sort(side domain.PaneSide, field domain.SortField) {
	mut pane := if side == .left { &s.left } else { &s.right }
	if pane.sort_field == field {
		pane.sort_dir = if pane.sort_dir == .asc { .desc } else { .asc }
	} else {
		pane.sort_field = field
		pane.sort_dir = .asc
	}
	s.apply_filter(side)
	s.remember_folder_view(side)
}

pub fn (mut s AppState) move_selection(delta int, visible_rows int, cols int) {
	mut pane := s.active_pane_mut()
	n := pane.filtered.len
	if n == 0 {
		return
	}
	mut next := pane.selected_idx + delta
	if next < 0 {
		next = 0
	}
	if next >= n {
		next = n - 1
	}
	pane.selected_idx = next
	pane.selected_path = pane.filtered[next].path
	vis := math.max(1, visible_rows)
	c := math.max(1, cols)
	if pane.view_mode == .grid && c > 1 {
		row_next := next / c
		row_first := pane.scroll_offset / c
		if row_next < row_first {
			pane.scroll_offset = row_next * c
		} else if row_next >= row_first + vis {
			pane.scroll_offset = (row_next - vis + 1) * c
		}
	} else {
		if next < pane.scroll_offset {
			pane.scroll_offset = next
		} else if vis > 0 && next >= pane.scroll_offset + vis {
			pane.scroll_offset = next - vis + 1
		}
	}
	s.preview_hash = ''
	s.hash_match_status = ''
	if s.mode == .graph && s.graph_cache_path != pane.path {
		s.refresh_graph_edges()
	}
	s.status = 'Selected: ${pane.filtered[next].name}'
	s.refresh_preview()
}

pub fn (mut s AppState) open_new_folder_modal() {
	s.modal = .new_folder
	s.modal_input = ''
	s.status = 'Enter new folder name and press Confirm.'
}

pub fn (mut s AppState) open_rename_modal() {
	entry := s.active_pane_ref().selected_entry() or {
		s.status = 'Select an item to rename first.'
		return
	}
	s.modal = .rename
	s.modal_input = entry.name
	s.status = 'Rename "${entry.name}"'
}

pub fn (mut s AppState) open_add_tag_modal() {
	entry := s.active_pane_ref().selected_entry() or {
		s.status = 'Select an item to tag first.'
		return
	}
	s.modal = .add_tag
	s.modal_input = ''
	s.status = 'Add tag to "${entry.name}"'
}

pub fn (mut s AppState) open_goto_path_modal() {
	s.modal = .goto_path
	s.modal_input = s.active_pane_ref().path
	s.status = 'Enter a folder or file path to jump to (supports archive.zip::inner).'
}

pub fn (mut s AppState) open_palette() {
	s.modal = .command_palette
	s.palette_query = ''
}

pub fn (mut s AppState) close_modal() {
	s.modal = .none
	s.modal_input = ''
	s.palette_query = ''
	s.pending_delete_paths = []string{}
}

pub fn (mut s AppState) confirm_modal(input string) {
	trimmed := input.trim_space()
	match s.modal {
		.new_folder {
			if trimmed.len == 0 {
				s.status = 'Folder name cannot be empty.'
				return
			}
			dst := domain.normalize_join(s.active_pane_ref().path, trimmed)
			job := s.engine.enqueue(.mkdir, '', dst, .skip)
			s.engine.run_job_by_id(job.id, mut s.provider)
			s.reload_both()
			s.status = 'Created folder "${trimmed}" (#${job.id})'
		}
		.new_file {
			if trimmed.len == 0 {
				s.status = 'Filename cannot be empty.'
				return
			}
			s.create_empty_file(trimmed)
		}
		.batch_rename {
			if trimmed.len == 0 {
				s.status = 'Rename pattern cannot be empty.'
				return
			}
			s.apply_batch_rename(trimmed)
		}
		.pattern_select {
			s.apply_pattern_select(trimmed)
		}
		.save_layout {
			s.save_named_layout(trimmed)
		}
		.rename {
			entry := s.active_pane_ref().selected_entry() or {
				s.close_modal()
				return
			}
			if trimmed.len == 0 || trimmed == entry.name {
				s.close_modal()
				return
			}
			dst := domain.normalize_join(domain.parent_path(entry.path), trimmed)
			job := s.engine.enqueue(.rename, entry.path, dst, .skip)
			s.engine.run_job_by_id(job.id, mut s.provider)
			s.reload_both()
			s.select_by_path(dst)
			s.status = 'Renamed to "${trimmed}" (#${job.id})'
		}
		.goto_path {
			if trimmed.len == 0 {
				s.status = 'Path cannot be empty.'
				return
			}
			mut raw := trimmed
			sq := "'"
			if (raw.starts_with('"') && raw.ends_with('"')) || (raw.starts_with(sq) && raw.ends_with(sq)) {
				raw = raw[1..raw.len - 1].trim_space()
			}
			if raw.len == 0 {
				return
			}
			if raw == '~' || raw.starts_with('~/') || raw.starts_with('~\\') {
				raw = os.home_dir().replace('\\', '/') + raw[1..]
			}
			clean := raw.replace('\\', '/')
			if clean.contains('::') {
				arc := clean.all_before('::')
				if !s.provider.exists(arc) && !os.exists(arc) {
					s.status = 'Archive not found: ${arc}'
					return
				}
				s.navigate(s.active_pane, clean, true)
				s.set_mode(.browser)
				s.close_modal()
				s.status = 'Jumped inside archive: ${clean}'
				return
			}
			if !s.provider.exists(clean) && !os.exists(clean) {
				s.status = 'Path not found: ${clean}'
				return
			}
			mut dir := clean
			mut select_path := ''
			mut is_dir := os.is_dir(clean)
			if st := s.provider.stat(clean) {
				is_dir = st.kind == .dir
			}
			if !is_dir {
				dir = domain.parent_path(clean)
				select_path = clean
			}
			s.navigate(s.active_pane, dir, true)
			if select_path.len > 0 {
				s.select_by_path(select_path)
			}
			s.set_mode(.browser)
			s.close_modal()
			s.status = 'Navigated to ${dir}'
			return
		}
		.confirm_delete {
			paths := s.pending_delete_paths.clone()
			s.close_modal()
			s.execute_delete_paths(paths)
			return
		}
		.add_tag {
			entry := s.active_pane_ref().selected_entry() or {
				s.close_modal()
				return
			}
			tag := trimmed.trim_left('#').to_lower()
			if tag.len > 0 {
				mut existing := s.custom_tags[entry.path] or { []string{} }
				if tag !in existing {
					existing << tag
					s.custom_tags[entry.path] = existing
					if s.idx_ready {
						s.idx.save_tag(entry.path, tag) or {}
					}
				}
				s.status = 'Tagged "${entry.name}" with #${tag}'
			}
		}
		else {}
	}
	s.close_modal()
}

pub fn (mut s AppState) enqueue_copy_to_other() {
	entry := s.active_pane_ref().selected_entry() or {
		s.status = 'Nothing selected to copy.'
		return
	}
	s.enqueue_transfer_checked('copy', [entry.path])
}

pub fn (mut s AppState) enqueue_move_to_other() {
	entry := s.active_pane_ref().selected_entry() or {
		s.status = 'Nothing selected to move.'
		return
	}
	s.enqueue_transfer_checked('move', [entry.path])
}

pub fn (mut s AppState) enqueue_delete_selected() {
	src_pane := s.active_pane_ref()
	entry := src_pane.selected_entry() or {
		s.status = 'Nothing selected to delete.'
		return
	}
	job := s.engine.enqueue(.delete, entry.path, '', .skip)
	s.status = 'Queued DELETE #${job.id}: ${entry.name} (review in OPERATIONS)'
}

pub fn (mut s AppState) run_queue() {
	if s.engine.pending_count() == 0 {
		s.status = 'No pending operations in queue.'
		return
	}
	started := s.engine.run_all_async(mut s.provider)
	if started {
		s.status = 'Background worker executing queued operations...'
	} else {
		s.status = 'Background worker is already busy.'
	}
}

pub fn (mut s AppState) tick() bool {
	s.telemetry.sample()
	s.tick_count++
	mut changed := false
	cpu_delta := math.abs(f64(s.telemetry.cpu_pct - s.last_cpu_pct))
	ram_delta := math.abs(f64(s.telemetry.ram_pct - s.last_ram_pct))
	// Sample every tick but only repaint for telemetry on meaningful shifts or every ~4.5s.
	if s.last_cpu_pct < 0 || cpu_delta >= 6.0 || ram_delta >= 3.0 || s.tick_count % 3 == 0 {
		if s.telemetry.cpu_pct != s.last_cpu_pct || s.telemetry.ram_pct != s.last_ram_pct {
			s.last_cpu_pct = s.telemetry.cpu_pct
			s.last_ram_pct = s.telemetry.ram_pct
			changed = true
		}
	}
	s.scan_mu.lock()
	dirty_stats := s.stats_dirty
	if dirty_stats {
		s.stats_dirty = false
	}
	dirty_idx := s.index_dirty
	mut pending_batch := []domain.Entry{}
	if dirty_idx {
		pending_batch = s.index_pending.clone()
		s.index_pending = []domain.Entry{}
		s.index_dirty = false
	}
	got_stream := s.stream_ready
	mut st_side := s.stream_side
	mut st_path := ''
	mut st_entries := []domain.Entry{}
	if got_stream {
		st_path = s.stream_path
		st_entries = s.stream_entries.clone()
		s.stream_entries = []domain.Entry{}
		s.stream_ready = false
	}
	got_update := s.update_check_done
	mut update_res := UpdateCheckResult{}
	if got_update {
		update_res = s.update_check_result
		s.update_check_done = false
	}
	got_upd_done := s.update_done_ready
	mut upd_msg := ''
	mut upd_err := ''
	if got_upd_done {
		upd_msg = s.update_done_msg
		upd_err = s.update_done_err
		s.update_done_ready = false
		s.update_installing = false
	}
	got_bg_toast := s.bg_toast_ready
	mut bg_toast_msg := ''
	mut bg_toast_color := ''
	mut bg_toast_undo := false
	if got_bg_toast {
		bg_toast_msg = s.bg_toast_msg
		bg_toast_color = s.bg_toast_color
		bg_toast_undo = s.bg_toast_undo
		s.bg_toast_ready = false
		s.bg_toast_msg = ''
	}
	got_wsl_probe := s.wsl_probe_ready
	mut wsl_pending := []string{}
	if got_wsl_probe {
		wsl_pending = s.wsl_pending_distros.clone()
		s.wsl_pending_distros = []string{}
		s.wsl_probe_ready = false
	}
	got_cs := s.checksum_pending_ready && s.checksum_pending_req == s.checksum_req_id
	mut cs_suite := ops.ChecksumSuite{}
	mut cs_err := ''
	if got_cs {
		cs_suite = s.checksum_pending_suite
		cs_err = s.checksum_pending_err
		s.checksum_pending_ready = false
		s.checksum_pending_err = ''
		s.checksum_loading = false
	} else if s.checksum_pending_ready {
		s.checksum_pending_ready = false
		s.checksum_loading = false
	}
	got_av := s.av_pending_ready && s.av_pending_req == s.av_req_id
	mut av_path := ''
	mut av_meta := ''
	if got_av {
		av_path = s.av_pending_path
		av_meta = s.av_pending_meta
		s.av_pending_ready = false
		s.av_pending_path = ''
		s.av_pending_meta = ''
	} else if s.av_pending_ready {
		s.av_pending_ready = false
	}
	got_journal_resume := s.journal_resume_ready
	mut jr_completed := 0
	mut jr_skipped := 0
	mut jr_failed := 0
	mut jr_error := ''
	if got_journal_resume {
		jr_completed = s.journal_resume_completed
		jr_skipped = s.journal_resume_skipped
		jr_failed = s.journal_resume_failed
		jr_error = s.journal_resume_error
		s.journal_resume_ready = false
	}
	s.scan_mu.unlock()
	if got_journal_resume {
		s.journal_resuming = false
		jp := ops.load_journal(ops.default_journal_path())
		s.journal_corrupt = jp.corrupt
		s.journal_pending = jp.pending_count()
		s.reload_both()
		if jr_failed > 0 {
			if jr_error.len > 0 {
				s.status = 'Resume failed (${jr_failed}): ${jr_error}'
			} else {
				s.status = 'Resumed ${jr_completed}, skipped ${jr_skipped}, failed ${jr_failed}.'
			}
			s.push_toast('RESUME: ${jr_completed} OK / ${jr_failed} ERR', 'amber')
		} else {
			s.status = 'Resumed ${jr_completed} transfer(s) (${jr_skipped} already done).'
			s.push_toast('RESUMED ${jr_completed} TRANSFER(S)', 'green')
		}
		changed = true
	}
	if got_bg_toast && bg_toast_msg.len > 0 {
		if bg_toast_undo {
			s.push_toast_undo(bg_toast_msg, bg_toast_color)
		} else {
			s.push_toast(bg_toast_msg, bg_toast_color)
		}
		changed = true
	}
	if got_wsl_probe && wsl_pending.len > 0 {
		for d in wsl_pending {
			wsl_p := '//wsl$/${d}'
			mut exists := false
			for bm in s.bookmarks {
				if bm.path == wsl_p {
					exists = true
					break
				}
			}
			if !exists {
				s.bookmarks << domain.Bookmark{ label: 'WSL: ${d}', path: wsl_p, tag: 'code' }
			}
		}
		changed = true
	}
	if got_cs {
		if cs_err.len > 0 {
			s.status = 'Checksum error: ${cs_err}'
			s.push_toast('CHECKSUM FAILED', 'red')
		} else {
			s.checksum_suite = cs_suite
			s.preview_hash = cs_suite.sha256
			s.checksum_ready = true
			s.modal = .checksum_suite
			s.status = 'Computed MD5 / SHA-1 / SHA-256 / SHA-512 for ${cs_suite.name}.'
		}
		changed = true
	}
	if got_av {
		mut cur_path := ''
		mut sel_name := ''
		mut sel_size := ''
		if sel := s.active_pane_ref().selected_entry() {
			cur_path = sel.path
			sel_name = sel.name
			sel_size = domain.format_bytes(sel.size)
		}
		if cur_path == av_path {
			if av_meta.len > 0 {
				s.preview_text = 'Media: ${sel_name}\nSize: ${sel_size}\n${av_meta}'
			} else {
				s.preview_text = 'Media: ${sel_name}\nSize: ${sel_size}\nType: media (ffprobe metadata unavailable)'
			}
			changed = true
		}
	}
	if got_update {
		s.update_info = update_res
		s.update_available = update_res.available
		if update_res.available {
			s.status = 'Update v${update_res.latest_ver} available — click UPDATE in bottom bar.'
			changed = true
		} else if s.update_open_on_done {
			s.status = update_res.message
			changed = true
		}
		if s.update_open_on_done {
			s.update_open_on_done = false
			s.update_progress_msg = ''
			s.update_error_msg = ''
			s.modal = .updater
			changed = true
		}
	}
	if got_upd_done {
		if upd_err.len > 0 {
			s.update_error_msg = upd_err
			s.update_progress_msg = ''
			s.status = 'Update failed: ${upd_err}'
		} else {
			s.update_error_msg = ''
			s.update_progress_msg = upd_msg
			s.status = upd_msg
		}
		changed = true
	}
	if got_stream {
		mut target_pane := if st_side == .left { &s.left } else { &s.right }
		if target_pane.path == st_path && st_entries.len > target_pane.entries.len {
			target_pane.entries = st_entries
			s.apply_filter(st_side)
			s.status = '${target_pane.filtered.len} items in ${st_path} (streamed)'
			changed = true
		}
	}
	if dirty_idx && s.idx_ready && pending_batch.len > 0 {
		s.idx.upsert_batch(pending_batch) or {}
		s.indexed_count = s.idx.entry_count()
		changed = true
	}
	if dirty_stats {
		s.apply_cached_dir_stats(.left)
		s.apply_cached_dir_stats(.right)
		changed = true
	}
	// Drain single-instance forwarded folder launches.
	if s.single_instance && !s.using_demo {
		forwarded := fs.drain_single_instance_inbox()
		for fp in forwarded {
			s.new_tab()
			s.open_external_path(fp)
			s.push_toast('Opened ${os.file_name(fp)}', 'cyan')
			changed = true
		}
	}
	// Drain completed Flat / Branch view scan results.
	s.scan_mu.lock()
	got_flat := s.flat_pending_ready && s.flat_pending_req == s.flat_req_id
	mut flat_side := s.flat_pending_side
	mut flat_path := s.flat_pending_path
	mut flat_entries := []domain.Entry{}
	if got_flat {
		flat_entries = s.flat_pending_entries.clone()
		s.flat_pending_entries = []domain.Entry{}
		s.flat_pending_ready = false
	}
	s.scan_mu.unlock()
	if got_flat {
		mut fp := if flat_side == .left { &s.left } else { &s.right }
		flat_on := if flat_side == .left { s.flat_view_left } else { s.flat_view_right }
		if flat_on && fp.path == flat_path {
			fp.entries = flat_entries
			fp.scroll_offset = 0
			s.apply_filter(flat_side)
			s.status = 'Flat View: ${fp.filtered.len} file(s) under ${flat_path}'
			s.push_toast('FLAT: ${fp.filtered.len} files', 'green')
			changed = true
		}
	}
	s.scan_mu.lock()
	got_git := s.git_pending_ready && s.git_pending_req == s.git_req_id
	mut new_git_snap := domain.GitSnapshot{}
	mut new_git_files := []domain.GitCommitFile{}
	mut new_git_sel := ''
	if got_git {
		new_git_snap = s.git_pending_snap
		new_git_files = s.git_pending_files.clone()
		new_git_sel = s.git_pending_sel_commit
		s.git_pending_ready = false
		s.git_pending_files = []domain.GitCommitFile{}
		s.git_loading = false
		s.git_stats_inflight = ''
		s.git_stats_attempted = map[string]bool{}
	}
	got_git_stats := s.git_stats_pending_ready && s.git_stats_pending_req == s.git_req_id
	mut git_stats_batch := map[string]fs.GitStat{}
	if got_git_stats {
		git_stats_batch = s.git_stats_pending.clone()
		s.git_stats_pending_ready = false
		s.git_stats_pending = map[string]fs.GitStat{}
	}
	s.scan_mu.unlock()
	if got_git {
		s.git_snapshot = new_git_snap
		s.git_selected_commit = new_git_sel
		s.git_commit_files = new_git_files
		if s.git_selected_status >= s.git_snapshot.status_entries.len {
			s.git_selected_status = -1
		}
		if s.mode == .graph && s.graph_view == 'git' {
			s.status = if s.git_snapshot.available {
				'Git Matrix — ${s.git_snapshot.repo_name} · ${s.git_snapshot.commits.len} commit(s).'
			} else {
				'Git Matrix — no repository here.'
			}
			if s.git_snapshot.available {
				s.request_git_stats(0, 16)
			}
		}
		changed = true
	}
	if got_git_stats && git_stats_batch.len > 0 && s.git_snapshot.available {
		mut commits := s.git_snapshot.commits.clone()
		mut applied := false
		for i in 0 .. commits.len {
			st := git_stats_batch[commits[i].hash] or { continue }
			mut c := commits[i]
			c.files = st.files
			c.insertions = st.insertions
			c.deletions = st.deletions
			c.stats_loaded = true
			commits[i] = c
			applied = true
		}
		if applied {
			s.git_snapshot.commits = commits
			changed = true
		}
	}
	s.scan_mu.lock()
	got_scoped_search := s.search_pending_ready && s.search_pending_req == s.search_req_id
	mut scoped_hits := []domain.Entry{}
	if got_scoped_search {
		scoped_hits = s.search_pending_hits.clone()
		s.search_pending_ready = false
		s.search_pending_hits = []domain.Entry{}
		s.search_loading = false
	}
	s.scan_mu.unlock()
	if got_scoped_search {
		s.search_results = scoped_hits
		s.search_page = 0
		if s.search_scope_root.len > 0 {
			scope_name := s.search_scope_root.all_after_last('/')
			s.status = 'Recursive search in ${if scope_name.len > 0 { scope_name } else { s.search_scope_root }}: ${scoped_hits.len} match(es).'
		} else {
			s.status = 'Recursive search: ${scoped_hits.len} match(es).'
		}
		changed = true
	}
	s.recovery_issues = s.engine.recovery_issues()
	if s.engine.consume_dirty_ui() {
		s.reload_both()
		if !s.engine.is_busy() {
			s.status = 'Background queue finished — panes refreshed.'
			if !s.using_demo {
				jp := ops.load_journal(ops.default_journal_path())
				s.journal_corrupt = jp.corrupt
				jpc := jp.pending_count()
				if jpc != s.journal_pending {
					s.journal_pending = jpc
					changed = true
				}
			}
		}
		changed = true
	}
	if s.toast_msg.len > 0 && time.now().unix() >= s.toast_expires {
		s.toast_msg = ''
		changed = true
	}
	if !s.using_demo && !s.engine.is_busy() {
		if s.watcher.check_changed(s.left.path) {
			s.navigate(.left, s.left.path, false)
			s.status = 'Detected external change in ${s.left.path}'
			changed = true
		}
		if s.watcher.check_changed(s.right.path) {
			s.navigate(.right, s.right.path, false)
			s.status = 'Detected external change in ${s.right.path}'
			changed = true
		}
	}
	if s.config_dirty && !s.using_demo {
		s.persist_config()
		s.config_dirty = false
	}
	return changed
}

pub fn (mut s AppState) init_index(path string) {
	if s.idx_ready {
		s.idx.close()
		s.idx_ready = false
	}
	idx := index.open_sqlite_index(path) or {
		s.status = 'SQLite index unavailable: ${err.msg()}'
		return
	}
	s.idx = idx
	s.idx_ready = true
	s.indexed_count = s.idx.entry_count()
	s.saved_searches = s.idx.list_saved_searches()
	loaded_tags := s.idx.load_all_tags()
	for k, v in loaded_tags {
		s.custom_tags[k] = v
	}
}

pub fn (mut s AppState) apply_persisted_config() {
	cfg := load_config_checked(config_path()) or {
		s.config_error = err.msg()
		s.status = 'Config error — using defaults (file preserved): ${err.msg()}'
		s.push_toast('CONFIG CORRUPT — FILE PRESERVED', 'amber')
		return
	}
	s.config_error = ''
	s.high_contrast = cfg.high_contrast
	s.reduced_effects = cfg.reduced_effects
	s.show_bottom_dock = cfg.show_bottom_dock
	s.show_hidden = cfg.show_hidden
	s.use_trash = cfg.use_trash
	s.density = if cfg.compact_density { .compact } else { .comfortable }
	s.side_w = cfg.side_w
	s.insp_w = cfg.insp_w
	s.dock_h = cfg.dock_h
	s.pane_split = cfg.pane_split
	s.folders_first = cfg.folders_first
	s.sync_panes = cfg.sync_panes
	s.single_instance = cfg.single_instance
	s.named_layouts = cfg.named_layouts.clone()
	for fv in cfg.folder_views {
		parts := fv.split('|')
		if parts.len >= 4 {
			s.folder_views[parts[0].to_lower()] = '${parts[1]}|${parts[2]}|${parts[3]}'
		}
	}
	s.theme_accent = if cfg.theme_accent.len > 0 { cfg.theme_accent } else { 'yellow' }
	s.left.view_mode = if cfg.left_view_grid { .grid } else { .list }
	s.right.view_mode = if cfg.right_view_grid { .grid } else { .list }
	for r in cfg.recent_dirs {
		if r.len > 0 && r !in s.recent_dirs && s.recent_dirs.len < 15 {
			s.recent_dirs << r
		}
	}
	if cfg.saved_tabs.len > 0 {
		mut restored := []WorkspaceTab{}
		for row in cfg.saved_tabs {
			parts := row.split('|')
			if parts.len >= 2 && (os.is_dir(parts[0]) || parts[0].contains('::'))
				&& (os.is_dir(parts[1]) || parts[1].contains('::')) {
				title := if parts.len >= 3 && parts[2].len > 0 { parts[2] } else { parts[0].all_after_last('/') }
				restored << WorkspaceTab{
					title:      if title.len > 0 { title } else { 'Root' }
					left_path:  parts[0]
					right_path: parts[1]
				}
			}
		}
		if restored.len > 0 {
			s.tabs = restored
			s.active_tab_idx = 0
			s.navigate_pair(restored[0].left_path, restored[0].right_path, true)
			s.tabs[0].title = restored[0].title
		}
	}
	match cfg.last_mode {
		'browser' { s.set_mode(.browser) }
		'spatial' { s.set_mode(.spatial) }
		'graph' { s.set_mode(.graph) }
		'search' { s.set_mode(.search) }
		'operations' { s.set_mode(.operations) }
		'plugins' { s.set_mode(.plugins) }
		'compare' { s.set_mode(.compare) }
		else {}
	}
	if mut s.provider is fs.LocalFS {
		s.provider.use_trash = cfg.use_trash
	}
	s.config_dirty = false
}

pub fn (s &AppState) persist_config() {
	if s.config_error.len > 0 {
		return
	}
	mut saved_tabs := []string{}
	for i, t in s.tabs {
		if i >= 8 {
			break
		}
		lp := if i == s.active_tab_idx { s.left.path } else { t.left_path }
		rp := if i == s.active_tab_idx { s.right.path } else { t.right_path }
		saved_tabs << '${lp}|${rp}|${t.title}'
	}
	mode_name := match s.mode {
		.browser { 'browser' }
		.spatial { 'spatial' }
		.graph { 'graph' }
		.search { 'search' }
		.operations { 'operations' }
		.plugins { 'plugins' }
		.compare { 'compare' }
	}
	mut fv_list := []string{}
	mut fv_keys := []string{cap: s.folder_views.len}
	for k, _ in s.folder_views {
		fv_keys << k
	}
	fv_keys.sort()
	for k in fv_keys {
		if fv_list.len >= 100 {
			break
		}
		fv_list << '${k}|${s.folder_views[k]}'
	}
	save_config(config_path(), PersistedConfig{
		high_contrast:    s.high_contrast
		reduced_effects:  s.reduced_effects
		show_bottom_dock: s.show_bottom_dock
		show_hidden:      s.show_hidden
		use_trash:        s.use_trash
		compact_density:  s.density == .compact
		folders_first:    s.folders_first
		sync_panes:       s.sync_panes
		single_instance:  s.single_instance
		side_w:           s.side_w
		insp_w:           s.insp_w
		dock_h:           s.dock_h
		pane_split:       s.pane_split
		theme_accent:     s.theme_accent
		left_view_grid:   s.left.view_mode == .grid
		right_view_grid:  s.right.view_mode == .grid
		last_mode:        mode_name
		saved_tabs:       saved_tabs
		recent_dirs:      s.recent_dirs
		named_layouts:    s.named_layouts
		folder_views:     fv_list
	}) or {}
}

pub fn (mut s AppState) save_current_search() {
	q := s.search_query.trim_space()
	if q.len == 0 {
		s.status = 'Enter a search query first.'
		return
	}
	if s.idx_ready {
		s.idx.save_search(q, q) or {}
		s.saved_searches = s.idx.list_saved_searches()
	} else if q !in s.saved_searches {
		s.saved_searches << q
	}
	s.status = 'Saved search "${q}".'
}

pub fn (mut s AppState) scan_duplicates() {
	groups := ops.find_duplicates(s.active_pane_ref().filtered, s.using_demo)
	s.dup_groups = groups
	if groups.len == 0 {
		s.dup_summary = '0 duplicate groups in ${s.active_pane_ref().path}.'
		s.status = s.dup_summary
		s.mode = .search
		return
	}
	mut total_dups := 0
	mut dup_entries := []domain.Entry{}
	for g in groups {
		total_dups += g.paths.len
		for p in g.paths {
			dup_entries << domain.Entry{
				provider_id: if s.using_demo { 'memory' } else { 'local' }
				path:        p
				name:        p.all_after_last('/')
				kind:        .file
				size:        g.size
				extension:   domain.file_ext(p)
				tags:        ['duplicate']
			}
		}
	}
	s.search_results = dup_entries
	s.search_page = 0
	s.dup_summary = '${groups.len} duplicate group(s) (${total_dups} files) found!'
	s.status = s.dup_summary
	s.set_mode(.search)
}

pub fn (mut s AppState) check_updates() {
	env_repo := os.getenv('ATLAS_REPO').trim_space()
	repo := if env_repo.len > 0 { env_repo } else { 'indoctrinatedrecluse/Atlas' }
	s.update_open_on_done = true
	s.update_progress_msg = 'Checking GitHub Releases...'
	s.update_error_msg = ''
	s.modal = .updater
	s.status = 'Checking for ATLAS updates...'
	spawn fn (mut st AppState, slug string) {
		res := check_for_update(slug)
		st.scan_mu.lock()
		st.update_check_result = res
		st.update_check_done = true
		st.scan_mu.unlock()
	}(mut s, repo)
}

pub fn (mut s AppState) open_updater_modal() {
	s.update_error_msg = ''
	if s.update_info.latest_ver.len == 0 && !s.update_available {
		s.check_updates()
		return
	}
	s.modal = .updater
}

pub fn (mut s AppState) start_update_install() {
	if s.update_installing || !s.update_info.available {
		return
	}
	s.update_installing = true
	s.update_error_msg = ''
	s.update_progress_msg = if s.update_info.installed_mode {
		'Downloading installer & verifying SHA-256...'
	} else {
		'Downloading portable ZIP & verifying SHA-256...'
	}
	s.status = s.update_progress_msg
	info := s.update_info
	spawn fn (mut st AppState, res UpdateCheckResult) {
		dest := download_and_verify_update(res) or {
			st.scan_mu.lock()
			st.update_done_err = err.msg()
			st.update_done_msg = ''
			st.update_done_ready = true
			st.scan_mu.unlock()
			return
		}
		if res.installed_mode {
			launch_silent_installer(dest, res.install_dir) or {
				st.scan_mu.lock()
				st.update_done_err = err.msg()
				st.update_done_msg = ''
				st.update_done_ready = true
				st.scan_mu.unlock()
				return
			}
			st.scan_mu.lock()
			st.update_done_err = ''
			st.update_done_msg = 'Verified! Launching installer & closing ATLAS...'
			st.update_ready_quit = true
			st.update_done_ready = true
			st.scan_mu.unlock()
		} else {
			_ = fs.reveal_in_explorer(dest) or { '' }
			st.scan_mu.lock()
			st.update_done_err = ''
			st.update_done_msg = 'Verified portable ZIP saved & revealed: ${dest}'
			st.update_done_ready = true
			st.scan_mu.unlock()
		}
	}(mut s, info)
}

// start_auto_update_check runs one release-manifest check off the UI thread at app open.
// Only an available update is surfaced (via tick); up-to-date/offline stays silent.
pub fn (mut s AppState) start_auto_update_check() {
	if s.using_demo {
		return
	}
	env_repo := os.getenv('ATLAS_REPO').trim_space()
	repo := if env_repo.len > 0 { env_repo } else { 'indoctrinatedrecluse/Atlas' }
	spawn fn (mut st AppState, slug string) {
		res := check_for_update(slug)
		st.scan_mu.lock()
		st.update_check_result = res
		st.update_check_done = true
		st.scan_mu.unlock()
	}(mut s, repo)
}

pub fn (mut s AppState) open_url(url string) {
	msg := fs.open_external_url(url) or {
		s.status = 'Open URL failed: ${err.msg()}'
		return
	}
	s.status = msg
}

pub fn (mut s AppState) launch_terminal() {
	mut raw := if s.using_demo { os.getwd() } else { s.active_pane_ref().path }
	if raw.contains('::') {
		raw = domain.parent_path(raw.all_before('::'))
	}
	msg := fs.open_terminal_at(raw) or {
		s.status = 'Terminal launch failed: ${err.msg()}'
		return
	}
	s.status = msg
}

// launch_terminal_at_context opens Windows Terminal / PowerShell inside the right-clicked
// folder (or the containing folder for files and virtual archive entries).
pub fn (mut s AppState) launch_terminal_at_context() {
	mut target := if s.using_demo { os.getwd() } else { s.active_pane_ref().path }
	if !s.using_demo {
		if sel := s.active_pane_ref().selected_entry() {
			target = if sel.path.contains('::') {
				domain.parent_path(sel.path.all_before('::'))
			} else if sel.kind == .dir {
				sel.path
			} else {
				domain.parent_path(sel.path)
			}
		} else if target.contains('::') {
			target = domain.parent_path(target.all_before('::'))
		}
	}
	msg := fs.open_terminal_at(target) or {
		s.status = 'Terminal launch failed: ${err.msg()}'
		return
	}
	s.status = msg
}

pub fn (mut s AppState) undo_last_op() {
	msg := s.engine.undo_last(mut s.provider) or {
		s.status = 'Undo: ${err.msg()}'
		return
	}
	s.reload_both()
	s.status = msg
}

pub fn (mut s AppState) redo_last_op() {
	msg := s.engine.redo_last(mut s.provider) or {
		s.status = 'Redo: ${err.msg()}'
		return
	}
	s.reload_both()
	s.status = msg
}

// start_async_index crawls active roots off the UI thread and queues one WAL batch commit.
pub fn (mut s AppState) start_async_index() {
	if s.using_demo {
		return
	}
	roots := [s.left.path, s.right.path]
	spawn fn (mut st AppState, start_roots []string) {
		local := fs.new_local_fs()
		mut visited := map[string]bool{}
		mut queue := start_roots.clone()
		mut head := 0
		mut scanned := 0
		mut batch := []domain.Entry{cap: 512}
		sw := time.new_stopwatch()
		for head < queue.len && scanned < 120 && batch.len < 3000 && sw.elapsed().milliseconds() < 1500 {
			dir := queue[head]
			head++
			if visited[dir] {
				continue
			}
			visited[dir] = true
			scanned++
			entries := local.list(dir) or { continue }
			for e in entries {
				if e.name in ['node_modules', '.git', 'target', '.dart_tool', '\$RECYCLE.BIN', '\$Recycle.Bin', 'System Volume Information'] {
					continue
				}
				batch << e
				if batch.len >= 3000 || sw.elapsed().milliseconds() >= 1500 {
					break
				}
				if e.kind == .dir && queue.len - head < 256 {
					queue << e.path
				}
			}
		}
		if batch.len > 0 {
			st.scan_mu.lock()
			st.index_pending << batch
			st.index_dirty = true
			st.scan_mu.unlock()
		}
	}(mut s, roots)
}

pub fn (mut s AppState) rebuild_index() {
	if !s.idx_ready {
		s.init_index(':memory:')
	}
	if !s.idx_ready {
		return
	}
	sw := time.new_stopwatch()
	mut visited := map[string]bool{}
	mut queue := [s.left.path, s.right.path]
	mut head := 0
	mut scanned := 0
	mut batch := []domain.Entry{cap: 512}
	for head < queue.len && scanned < 60 && batch.len < 2000 && sw.elapsed().milliseconds() < 250 {
		dir := queue[head]
		head++
		if visited[dir] {
			continue
		}
		visited[dir] = true
		scanned++
		entries := s.provider.list(dir) or { continue }
		for e in entries {
			if e.name in ['node_modules', '.git', 'target', '.dart_tool', '\$RECYCLE.BIN', '\$Recycle.Bin', 'System Volume Information'] {
				continue
			}
			batch << domain.Entry{
				...e
				tags: s.entry_tags(e)
			}
			if batch.len >= 2000 || sw.elapsed().milliseconds() >= 250 {
				break
			}
			if e.kind == .dir && queue.len - head < 128 {
				queue << e.path
			}
		}
	}
	_ = s.idx.upsert_batch(batch) or { 0 }
	s.indexed_count = s.idx.entry_count()
	ms := sw.elapsed().milliseconds()
	mode_lbl := if s.idx.has_fts5 { 'FTS5' } else { 'SQL' }
	s.status = 'Indexed ${s.indexed_count} entries (${mode_lbl}, batch WAL) in ${ms} ms.'
}

pub fn (mut s AppState) update_splitter_drag(x f64, y f64, win_w f64, win_h f64) {
	match s.drag_split {
		'side' {
			s.side_w = math.max(150.0, math.min(360.0, x - 11.0))
		}
		'insp' {
			s.insp_w = math.max(220.0, math.min(460.0, win_w - x - 11.0))
		}
		'pane' {
			center_x := s.side_w + 14.0
			center_w := math.max(400.0, win_w - s.side_w - s.insp_w - 28.0)
			s.pane_split = math.max(0.25, math.min(0.75, (x - center_x) / center_w))
		}
		'dock' {
			status_h := 30.0
			s.dock_h = math.max(116.0, math.min(320.0, win_h - status_h - 8.0 - y))
		}
		else {}
	}
}

pub fn (mut s AppState) end_splitter_drag() {
	if s.drag_split.len > 0 {
		s.drag_split = ''
		s.persist_config()
	}
}

pub fn (mut s AppState) toggle_recycle_bin() {
	s.use_trash = !s.use_trash
	if mut s.provider is fs.LocalFS {
		s.provider.use_trash = s.use_trash
	}
	s.status = if s.use_trash {
		'Delete mode: Windows Recycle Bin (safe).'
	} else {
		'Delete mode: PERMANENT delete.'
	}
}

pub fn (mut s AppState) run_bench_10k() {
	if !s.using_demo {
		s.switch_provider_mode(true)
	}
	if mut s.provider is fs.MemoryFS {
		s.provider.seed_benchmark_10k('D:/Bench10K')
		sw := time.new_stopwatch()
		entries := s.provider.list('D:/Bench10K') or {
			s.status = 'Bench error: ${err.msg()}'
			return
		}
		_ = domain.sort_entries(entries, .size, .desc)
		ms := sw.elapsed().milliseconds()
		s.active_pane = .left
		s.left.view_mode = .list
		s.navigate(.left, 'D:/Bench10K', true)
		s.mode = .browser
		s.status = 'BENCH 10K: listed + sorted ${entries.len} entries in ${ms} ms (virtualized).'
	}
}

pub fn (mut s AppState) verify_hash_against_clipboard(clip string) {
	if s.preview_hash.len != 64 {
		s.hash_match_status = ''
		return
	}
	want := clip.trim_space().to_lower()
	if want.len == 64 && want.bytes().all((it >= `0` && it <= `9`) || (it >= `a` && it <= `f`)) {
		if s.preview_hash.to_lower() == want {
			s.hash_match_status = 'match'
			s.push_toast('SHA-256 MATCH with clipboard!', 'green')
			s.status = 'SHA-256 MATCH — matches clipboard digest.'
		} else {
			s.hash_match_status = 'mismatch'
			s.push_toast('SHA-256 MISMATCH with clipboard!', 'red')
			s.status = 'WARNING: SHA-256 MISMATCH against clipboard digest!'
		}
	} else {
		s.hash_match_status = ''
	}
}

pub fn (mut s AppState) enqueue_transfer_checked(kind string, src_paths []string) {
	dst_dir := s.other_pane_ref().path
	s.enqueue_transfer_to(kind, src_paths, dst_dir)
}

pub fn (mut s AppState) enqueue_transfer_to(kind string, src_paths []string, dst_dir string) {
	if src_paths.len == 0 {
		return
	}
	op_kind := if kind == 'move' { ops.JobKind.move } else { ops.JobKind.copy }
	mut queued := 0
	for i, sp in src_paths {
		name := sp.all_after_last('/')
		dst := domain.normalize_join(dst_dir, name)
		if s.provider.exists(dst) {
			s.conflict_kind = kind
			s.conflict_src = sp
			s.conflict_dst = dst
			s.conflict_dst_dir = dst_dir
			s.conflict_remaining = if i + 1 < src_paths.len { src_paths[i + 1..].clone() } else { []string{} }
			s.conflict_apply_all = false
			s.modal = .conflict
			s.status = 'Conflict detected for ${name} — choose Skip, Keep Both, or Overwrite.'
			return
		}
		s.engine.enqueue(op_kind, sp, dst, .skip)
		queued++
	}
	if queued > 0 {
		s.push_toast('Queued ${kind.to_upper()} for ${queued} item(s)', 'yellow')
		s.status = 'Queued ${kind.to_upper()} for ${queued} item(s) -> ${dst_dir}'
	}
}

pub fn (mut s AppState) resolve_conflict_choice(choice string) {
	policy := match choice {
		'overwrite' { ops.ConflictPolicy.overwrite }
		'keep_both' { ops.ConflictPolicy.rename_copy }
		else { ops.ConflictPolicy.skip }
	}
	op_kind := if s.conflict_kind == 'move' { ops.JobKind.move } else { ops.JobKind.copy }
	dst_dir := if s.conflict_dst_dir.len > 0 {
		s.conflict_dst_dir
	} else if s.conflict_dst.len > 0 {
		domain.parent_path(s.conflict_dst)
	} else {
		s.other_pane_ref().path
	}
	if choice != 'skip' && s.conflict_src.len > 0 {
		s.engine.enqueue(op_kind, s.conflict_src, s.conflict_dst, policy)
	}
	rem := s.conflict_remaining.clone()
	apply_all := s.conflict_apply_all
	kind := s.conflict_kind
	s.conflict_src = ''
	s.conflict_dst = ''
	s.conflict_dst_dir = ''
	s.conflict_remaining = []string{}
	s.modal = .none
	if rem.len == 0 {
		s.push_toast('Conflict resolved (${choice.replace('_', ' ')})', 'cyan')
		return
	}
	if apply_all {
		for sp in rem {
			dst := domain.normalize_join(dst_dir, sp.all_after_last('/'))
			s.engine.enqueue(op_kind, sp, dst, policy)
		}
		s.push_toast('Applied ${choice.replace('_', ' ')} to remaining ${rem.len} item(s)', 'cyan')
		return
	}
	s.enqueue_transfer_to(kind, rem, dst_dir)
}

pub fn (mut s AppState) compute_selected_hash() {
	s.hash_match_status = ''
	entry := s.active_pane_ref().selected_entry() or {
		s.status = 'Select a file to hash.'
		return
	}
	if entry.kind == .dir || entry.kind == .symlink {
		s.preview_hash = 'N/A (not a regular file)'
		return
	}
	if entry.path.contains('::') {
		s.preview_hash = 'N/A (virtual archive entry)'
		return
	}
	if s.using_demo {
		s.preview_hash = 'demo-sha256:e3b0c44298fc1c149afbf4c8996fb924'
		s.status = 'Computed demo hash for ${entry.name}'
		return
	}
	h := fs.file_sha256(entry.path) or {
		s.preview_hash = 'Error: ${err.msg()}'
		return
	}
	s.preview_hash = h
	s.status = 'SHA-256 verified for ${entry.name}'
}

fn (mut s AppState) invalidate_scoped_search() {
	s.scan_mu.lock()
	s.search_req_id++
	s.search_loading = false
	s.search_pending_ready = false
	s.scan_mu.unlock()
}

pub fn (mut s AppState) run_everything_search(query string) {
	s.invalidate_scoped_search()
	s.search_query = query
	s.search_page = 0
	if !s.everything.available {
		s.status = s.everything.message
		return
	}
	sw := time.new_stopwatch()
	scope := s.search_scope_root
	raw_hits := fs.search_everything_scoped(s.everything, query, scope, 80) or {
		s.status = 'Everything: ${err.msg()}'
		return
	}
	mut hits := raw_hits.clone()
	mut scope_suffix := ''
	if scope.len > 0 {
		root_low := scope.trim_right('/').replace('\\', '/').to_lower()
		prefix := root_low + '/'
		hits = raw_hits.filter(it.path.replace('\\', '/').to_lower().starts_with(prefix))
		scope_suffix = ' (scope: ${scope})'
	}
	ms := sw.elapsed().milliseconds()
	s.search_results = hits
	s.search_page = 0
	s.status = 'Everything search "${query}": ${hits.len} match(es) in ${ms} ms.${scope_suffix}'
}

pub fn (mut s AppState) run_search(query string) {
	s.invalidate_scoped_search()
	s.search_sel = -1
	s.search_query = query
	s.search_page = 0
	q := query.trim_space().to_lower()
	if q.len == 0 {
		s.search_results = []domain.Entry{}
		return
	}
	if s.idx_ready && s.indexed_count > 0 {
		sw := time.new_stopwatch()
		hits := s.idx.search(domain.Query{ text: q })
		ms := sw.elapsed().milliseconds()
		s.search_results = hits
		engine_lbl := if s.idx.has_fts5 { 'FTS5' } else { 'SQL' }
		s.status = '${engine_lbl} search "${query}": ${hits.len} match(es) in ${ms} ms (${s.indexed_count} indexed).'
		return
	}
	mut hits := []domain.Entry{}
	mut visited := map[string]bool{}
	mut queue := [s.left.path, s.right.path]
	mut head := 0
	mut scanned := 0
	for head < queue.len && scanned < 250 && hits.len < 80 {
		dir := queue[head]
		head++
		if visited[dir] {
			continue
		}
		visited[dir] = true
		scanned++
		entries := s.provider.list(dir) or { continue }
		for e in entries {
			tags := s.entry_tags(e)
			if e.name.to_lower().contains(q) || e.extension.contains(q) || q in tags {
				hits << e
			}
			if e.kind == .dir && queue.len - head < 200 {
				queue << e.path
			}
		}
	}
	s.search_results = hits
	s.status = 'Live search "${query}": ${hits.len} match(es) (${scanned} dirs scanned).'
}

pub fn (mut s AppState) toggle_plugin(id string) {
	for i := 0; i < s.plugins.len; i++ {
		if s.plugins[i].id == id {
			if s.plugins[i].builtin {
				s.status = '${s.plugins[i].name} is a detected system capability (read-only).'
				return
			}
			if !s.plugins[i].available {
				s.status = 'Cannot enable ${s.plugins[i].name}: entrypoint "${s.plugins[i].entrypoint}" is missing.'
				return
			}
			s.plugins[i] = domain.PluginManifest{
				...s.plugins[i]
				enabled: !s.plugins[i].enabled
			}
			state_label := if s.plugins[i].enabled { 'enabled' } else { 'disabled' }
			s.status = 'Plugin ${s.plugins[i].name} ${state_label}.'
			return
		}
	}
}

pub fn (mut s AppState) run_plugin(id string) {
	mut found := domain.PluginManifest{}
	mut exists := false
	for pl in s.plugins {
		if pl.id == id {
			found = pl
			exists = true
			break
		}
	}
	if !exists {
		return
	}
	if !found.available {
		s.status = '${found.name} unavailable: entrypoint "${found.entrypoint}" is missing.'
		return
	}
	if !found.enabled {
		s.status = 'Enable ${found.name} before running it.'
		return
	}
	if 'report_export' !in found.capabilities {
		s.status = '${found.name} exposes no runnable command.'
		return
	}
	target := s.active_pane_ref().path
	res := plugins.run_report_plugin(found, target)
	if !res.ok {
		s.status = '${found.name} failed: ${res.message}'
		return
	}
	mut fname := 'atlas_disk_report.txt'
	mut out_path := domain.normalize_join(target, fname)
	mut n := 2
	for s.provider.exists(out_path) {
		fname = 'atlas_disk_report_${n}.txt'
		out_path = domain.normalize_join(target, fname)
		n++
	}
	s.provider.write_bytes(out_path, res.output.bytes()) or {
		s.status = '${found.name}: could not write report: ${err.msg()}'
		return
	}
	s.reload_both()
	s.select_by_path(out_path)
	s.status = '${found.name}: ${res.message} Saved ${fname}.'
}

pub fn (mut s AppState) refresh_preview() {
	entry := s.active_pane_ref().selected_entry() or {
		s.preview_img_path = ''
		s.preview_img_meta = ''
		s.preview_ext = ''
		s.preview_cache_key = ''
		s.preview_text = 'Select a file or folder to inspect.'
		return
	}
	cache_key := '${entry.path}|${entry.modified}|${entry.size}'
	if cache_key == s.preview_cache_key {
		return
	}
	s.preview_cache_key = cache_key
	s.scan_mu.lock()
	s.av_req_id++
	av_req := s.av_req_id
	s.scan_mu.unlock()
	s.preview_img_path = ''
	s.preview_img_meta = ''
	s.preview_hex_bytes = []u8{}
	s.preview_diff_text = ''
	s.preview_ext = entry.extension
	if entry.kind == .dir {
		s.preview_text = 'Directory: ${entry.path}\nItems: ${entry.item_count}\nModified: ${entry.formatted_modified()}'
		return
	}
	if entry.kind == .symlink {
		s.preview_text = 'Symbolic link\nSource: ${entry.path}\nTarget: ${entry.target}'
		return
	}
	if entry.path.contains('::') {
		s.preview_text = 'Archive entry (virtual)\nPath: ${entry.path}\nSize: ${domain.format_bytes(entry.size)}'
		return
	}
	if !s.using_demo && entry.kind == .archive && os.exists(entry.path) {
		items := fs.list_archive_entries(entry.path, 40) or {
			s.preview_text = 'Archive preview error: ${err.msg()}'
			return
		}
		mut lines := ['ARCHIVE VFS (${items.len} shown):']
		for it in items {
			lines << (if it.kind == .dir { '  [D] ${it.name}/' } else { '      ${it.name}' })
		}
		s.preview_text = lines.join('\n')
		return
	}
	if !s.using_demo && entry.extension in ['png', 'jpg', 'jpeg', 'bmp', 'gif'] && os.exists(entry.path) {
		s.preview_img_path = entry.path
		if m := fs.read_image_meta(entry.path) {
			s.preview_img_meta = if m.exif.len > 0 { '${m.detail}\n${m.exif}' } else { m.detail }
		}
		meta_line := if s.preview_img_meta.len > 0 { '\n${s.preview_img_meta}' } else { '' }
		s.preview_text = 'Image: ${entry.name}${meta_line}\nSize: ${domain.format_bytes(entry.size)}\nModified: ${entry.formatted_modified()}'
		return
	}
	if !s.using_demo && entry.extension in ['mp4', 'mkv', 'mov', 'avi', 'webm', 'mp3', 'flac', 'wav', 'ogg', 'm4a'] && os.exists(entry.path) {
		req := av_req
		path_copy := entry.path
		s.preview_text = 'Media: ${entry.name}\nSize: ${domain.format_bytes(entry.size)}\nReading media metadata...'
		spawn fn [mut s, path_copy, req] () {
			meta := fs.read_av_meta(path_copy) or { '' }
			s.scan_mu.lock()
			if req == s.av_req_id {
				s.av_pending_req = req
				s.av_pending_path = path_copy
				s.av_pending_meta = meta
				s.av_pending_ready = true
			}
			s.scan_mu.unlock()
		}()
		return
	}
	if domain.is_text_ext(entry.extension) || s.using_demo {
		raw := s.provider.read_bytes(entry.path, 4096) or {
			s.preview_text = 'Unable to read preview: ${err.msg()}'
			return
		}
		s.preview_text = domain.sanitize_text_preview(raw, 2000)
		return
	}
	if raw := s.provider.read_bytes(entry.path, 1024) {
		s.preview_hex_bytes = raw
	}
	s.preview_text = 'Binary file: ${entry.name}\nSize: ${domain.format_bytes(entry.size)}\nType: ${domain.kind_badge(entry)}'
}


// ── Compare / Sync Matrix ─────────────────────────────────────────────────

// refresh_compare rebuilds the left-vs-right diff rows while COMPARE mode is active.
pub fn (mut s AppState) refresh_compare() {
	if s.mode != .compare {
		return
	}
	mut right_map := map[string]domain.Entry{}
	for e in s.right.filtered {
		right_map[e.name.to_lower()] = e
	}
	mut seen := map[string]bool{}
	mut rows := []CompareRow{}
	mut same_n := 0
	mut diff_n := 0
	mut lo_n := 0
	mut ro_n := 0
	for le in s.left.filtered {
		key := le.name.to_lower()
		seen[key] = true
		if re := right_map[key] {
			mut st := 'sync'
			mut detail := ''
			if le.kind != re.kind {
				st = 'diff'
				detail = 'KIND ${le.kind} vs ${re.kind}'
			} else if le.kind != .dir {
				if le.size != re.size {
					st = 'diff'
					detail = 'SIZE ${domain.format_bytes(le.size)} vs ${domain.format_bytes(re.size)}'
				} else if le.modified > re.modified + 2 {
					st = 'diff'
					detail = 'L NEWER'
				} else if re.modified > le.modified + 2 {
					st = 'diff'
					detail = 'R NEWER'
				}
			}
			if st == 'diff' {
				diff_n++
			} else {
				same_n++
			}
			rows << CompareRow{
				name:       le.name
				left_path:  le.path
				right_path: re.path
				has_left:   true
				has_right:  true
				is_dir:     le.kind == .dir || re.kind == .dir
				left_size:  le.size
				right_size: re.size
				left_mod:   le.modified
				right_mod:  re.modified
				status:     st
				detail:     detail
			}
		} else {
			lo_n++
			rows << CompareRow{
				name:      le.name
				left_path: le.path
				has_left:  true
				is_dir:    le.kind == .dir
				left_size: le.size
				left_mod:  le.modified
				status:    'left'
				detail:    if le.kind == .dir { 'DIR' } else { domain.format_bytes(le.size) }
			}
		}
	}
	for re in s.right.filtered {
		key := re.name.to_lower()
		if seen[key] {
			continue
		}
		ro_n++
		rows << CompareRow{
			name:       re.name
			right_path: re.path
			has_right:  true
			is_dir:     re.kind == .dir
			right_size: re.size
			right_mod:  re.modified
			status:     'right'
			detail:     if re.kind == .dir { 'DIR' } else { domain.format_bytes(re.size) }
		}
	}
	rows.sort_with_compare(fn (a &CompareRow, b &CompareRow) int {
		al := a.name.to_lower()
		bl := b.name.to_lower()
		return if al < bl { -1 } else if al > bl { 1 } else { 0 }
	})
	if s.compare_filter.len > 0 {
		rows = rows.filter(it.status == s.compare_filter)
	}
	s.compare_rows = rows
	s.compare_selected = -1
	s.compare_same = same_n
	s.compare_diff = diff_n
	s.compare_left_only = lo_n
	s.compare_right_only = ro_n
	s.compare_page = 0
}

pub fn (mut s AppState) set_compare_filter(status string) {
	s.compare_filter = if s.compare_filter == status { '' } else { status }
	s.refresh_compare()
}

// compare_push copies one differing row from one pane to the other with overwrite.
pub fn (mut s AppState) compare_push(idx int, left_to_right bool) {
	if idx < 0 || idx >= s.compare_rows.len {
		return
	}
	r := s.compare_rows[idx]
	mut src := r.left_path
	mut dst := domain.normalize_join(s.right.path, r.name)
	mut dir_lbl := 'LEFT -> RIGHT'
	if !left_to_right {
		src = r.right_path
		dst = domain.normalize_join(s.left.path, r.name)
		dir_lbl = 'RIGHT -> LEFT'
	}
	if src.len == 0 {
		s.status = 'No source entry for ${r.name}.'
		return
	}
	if dst.contains('::') || src.contains('::') {
		s.status = 'Sync requires local folders (virtual archives are read-only).'
		return
	}
	job := s.engine.enqueue(.copy, src, dst, .overwrite)
	if res := s.engine.run_job_by_id(job.id, mut s.provider) {
		if res.status == .completed {
			s.reload_both()
			s.status = 'Synced ${r.name} ${dir_lbl} (#${job.id})'
		} else {
			s.status = 'Sync failed for ${r.name}: ${res.message}'
		}
	}
}

// compare_sync_missing pushes every left-only/right-only/different row in one direction.
pub fn (mut s AppState) compare_sync_missing(left_to_right bool) {
	if s.compare_rows.len == 0 {
		s.status = 'Nothing to compare.'
		return
	}
	mut pushed := 0
	mut failed := 0
	for r in s.compare_rows {
		need := if left_to_right {
			r.has_left && (!r.has_right || r.status == 'diff')
		} else {
			r.has_right && (!r.has_left || r.status == 'diff')
		}
		if !need {
			continue
		}
		mut src := r.left_path
		mut dst := domain.normalize_join(s.right.path, r.name)
		if !left_to_right {
			src = r.right_path
			dst = domain.normalize_join(s.left.path, r.name)
		}
		if src.len == 0 || dst.contains('::') || src.contains('::') {
			failed++
			continue
		}
		job := s.engine.enqueue(.copy, src, dst, .overwrite)
		if res := s.engine.run_job_by_id(job.id, mut s.provider) {
			if res.status == .completed {
				pushed++
			} else {
				failed++
			}
		} else {
			failed++
		}
	}
	if pushed > 0 {
		s.reload_both()
	}
	dir_lbl := if left_to_right { 'LEFT -> RIGHT' } else { 'RIGHT -> LEFT' }
	if pushed == 0 && failed == 0 {
		s.status = 'Already in sync ${dir_lbl} (nothing to push).'
	} else if failed > 0 {
		s.status = 'Synced ${pushed} item(s) ${dir_lbl}, ${failed} failed.'
	} else {
		s.status = 'Synced ${pushed} item(s) ${dir_lbl}.'
	}
}

// compare_open jumps to a compare row's entry in Browser mode.
pub fn (mut s AppState) compare_open(idx int) {
	if idx < 0 || idx >= s.compare_rows.len {
		return
	}
	r := s.compare_rows[idx]
	if r.has_left {
		s.active_pane = .left
		s.navigate(.left, domain.parent_path(r.left_path), true)
		s.select_by_path(r.left_path)
	} else if r.has_right {
		s.active_pane = .right
		s.navigate(.right, domain.parent_path(r.right_path), true)
		s.select_by_path(r.right_path)
	}
	s.set_mode(.browser)
	s.status = 'Opened ${r.name}'
}

// swap_panes exchanges the left and right panes in place.
pub fn (mut s AppState) swap_panes() {
	tmp := s.left
	s.left = s.right
	s.right = tmp
	s.active_pane = if s.active_pane == .left { .right } else { .left }
	s.sync_active_tab()
	s.preview_hash = ''
	s.refresh_preview()
	s.refresh_compare()
	s.status = 'Swapped left and right panes.'
}
