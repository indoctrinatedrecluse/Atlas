module domain

// FileSystemProvider abstracts local Windows, POSIX, archives, remotes, and
// in-memory test filesystems behind one interface (§7.1).
pub interface FileSystemProvider {
	id() string
	capabilities() Capabilities
	volumes() []Volume
	list(path string) ![]Entry
	stat(path string) !Entry
	exists(path string) bool
	read_bytes(path string, max_bytes int) ![]u8
mut:
	mkdir(path string) !
	write_bytes(path string, data []u8) !
	rename(old_path string, new_path string) !
	remove(path string, recursive bool) !
	copy_file(src string, dst string) !
}

// PreviewProvider describes optional thumbnail & preview handlers (§7.1).
pub interface PreviewProvider {
	id() string
	supported_extensions() []string
	can_preview(entry Entry) bool
	summary_text(entry Entry, bytes []u8) string
}

// IndexProvider defines the contract for SQLite + FTS5 indexing (Phase 2).
pub interface IndexProvider {
	search(query Query) []Entry
	entry_count() int
mut:
	upsert(entry Entry) !
	remove_path(path string) !
}
