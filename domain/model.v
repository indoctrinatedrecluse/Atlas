module domain

import time

// AppMode enumerates the top-level workspace modes of the ATLAS shell.
pub enum AppMode {
	browser
	spatial
	graph
	compare
	search
	operations
	plugins
}

pub fn (m AppMode) label() string {
	return match m {
		.browser { 'BROWSER' }
		.spatial { 'SPATIAL' }
		.graph { 'GRAPH' }
		.compare { 'COMPARE' }
		.search { 'SEARCH' }
		.operations { 'OPERATIONS' }
		.plugins { 'PLUGINS' }
	}
}

pub fn (m AppMode) id() string {
	return match m {
		.browser { 'mode_browser' }
		.spatial { 'mode_spatial' }
		.graph { 'mode_graph' }
		.compare { 'mode_compare' }
		.search { 'mode_search' }
		.operations { 'mode_operations' }
		.plugins { 'mode_plugins' }
	}
}

pub const all_modes = [
	AppMode.browser,
	.spatial,
	.graph,
	.compare,
	.search,
	.operations,
	.plugins,
]

pub enum EntryKind {
	file
	dir
	symlink
	archive
}

pub enum SortField {
	name
	size
	modified
	kind
	ext
	count
}

pub enum SortDir {
	asc
	desc
}

pub enum PaneSide {
	left
	right
}

pub enum ViewDensity {
	compact
	comfortable
}

pub enum ViewMode {
	list
	grid
}

pub enum InspectorTab {
	inspector
	preview
	info
}

// Entry is a platform-neutral filesystem entry (§7.1).
pub struct Entry {
pub:
	provider_id  string
	path         string
	name         string
	display_name string // optional relative label (e.g. Flat View)
	kind         EntryKind
	size        i64
	modified    i64 // Unix timestamp (seconds)
	created     i64
	extension   string
	item_count  int // populated lazily for dirs when available
	target      string // symlink target, if kind == .symlink
	mime_hint   string
	tags        []string
	readonly    bool
	hidden      bool
}

pub fn (e Entry) is_dir() bool {
	return e.kind == .dir
}

pub fn (e Entry) formatted_modified() string {
	if e.modified <= 0 {
		return '—'
	}
	t := time.unix(e.modified)
	return '${t.year:04d}-${t.month:02d}-${t.day:02d} ${t.hour:02d}:${t.minute:02d}'
}

pub struct Volume {
pub:
	id          string
	label       string
	mount_path  string
	total_bytes i64
	free_bytes  i64
	fs_type     string
	removable   bool
}

pub fn (v Volume) used_bytes() i64 {
	used := v.total_bytes - v.free_bytes
	return if used > 0 { used } else { i64(0) }
}

pub fn (v Volume) used_ratio() f64 {
	if v.total_bytes <= 0 {
		return 0.0
	}
	ratio := f64(v.used_bytes()) / f64(v.total_bytes)
	if ratio < 0.0 {
		return 0.0
	}
	if ratio > 1.0 {
		return 1.0
	}
	return ratio
}

pub struct FileIdentity {
pub:
	provider_id string
	path        string
	size        i64
	modified    i64
}

pub struct Query {
pub:
	text       string
	root_path  string
	extensions []string
	min_size   i64
	max_size   i64
	dirs_only  bool
	files_only bool
}

pub struct Capabilities {
pub:
	can_write      bool = true
	can_watch      bool
	can_trash      bool
	atomic_rename  bool = true
	case_sensitive bool
}

pub struct Bookmark {
pub:
	label string
	path  string
	tag   string
}

pub struct PluginManifest {
pub:
	id              string
	name            string
	version         string
	api_version     string
	enabled         bool
	description     string
	permissions     []string
	capabilities    []string
	runtime         string // e.g. 'out-of-process JSON-RPC', 'Lua sandbox'
	entrypoint      string // relative executable name from manifest dir
	entrypoint_path string // resolved absolute path when available
	available       bool   // false when the entrypoint binary is missing
	builtin         bool   // detected host capability (read-only status, not a toggleable plugin)
}

// StemGroup links related assets sharing a base stem (e.g. wall_spec/wall_normal/wall_roughness).
pub struct StemGroup {
pub:
	stem    string
	dir     string
	entries []Entry
}

// GraphEdge represents a deterministic, non-hallucinated relationship between entries (§3.4).
pub enum EdgeKind {
	stem_pair
	symlink_target
	duplicate_size
	same_extension
}

pub fn (k EdgeKind) label() string {
	return match k {
		.stem_pair { 'STEM PAIR' }
		.symlink_target { 'SYMLINK' }
		.duplicate_size { 'SIZE MATCH' }
		.same_extension { 'EXT CLUSTER' }
	}
}

pub struct GraphEdge {
pub:
	from_path string
	to_path   string
	kind      EdgeKind
	detail    string
}

// GitCommit represents one commit in the repository timeline with its rendered lane.
pub struct GitCommit {
pub mut:
	hash         string
	short_hash   string
	author       string
	rel_time     string
	subject      string
	parents      []string
	refs         []string
	lane         int
	active_lanes int
	files        int
	insertions   int
	deletions    int
	stats_loaded bool
}

pub struct GitStatusEntry {
pub:
	path  string
	code  string
	label string
	index u8
	work  u8
}

pub struct GitBranch {
pub:
	name    string
	current bool
	remote  bool
	upstream string
}

pub struct GitCommitFile {
pub mut:
	path      string
	status    string
	additions int
	deletions int
}

pub struct GitSnapshot {
pub mut:
	available      bool
	git_bin        string
	repo_root      string
	repo_name      string
	branch         string
	detached       bool
	upstream       string
	ahead          int
	behind         int
	remote_url     string
	head_hash      string
	staged         int
	modified       int
	untracked      int
	conflicted     int
	status_entries []GitStatusEntry
	branches       []GitBranch
	commits        []GitCommit
	repos          []string
	message        string
}
