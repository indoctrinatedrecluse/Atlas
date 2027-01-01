@[has_globals]
module fs

import os

struct AtlasFileTime {
	low  u32
	high u32
}

// AtlasFindDataW mirrors Win32 WIN32_FIND_DATAW byte-for-byte on x64 Windows (592 bytes).
struct AtlasFindDataW {
	file_attributes     u32
	creation_time       AtlasFileTime
	last_access_time    AtlasFileTime
	last_write_time     AtlasFileTime
	file_size_high      u32
	file_size_low       u32
	reserved0           u32
	reserved1           u32
	file_name           [260]u16
	alternate_file_name [14]u16
}

type FnFindFirstFileExW = fn (lpFileName &u16, fInfoLevelId int, lpFindFileData voidptr, fSearchOp int, lpSearchFilter voidptr, dwAdditionalFlags u32) voidptr
type FnFindNextFileW = fn (hFindFile voidptr, lpFindFileData voidptr) int
type FnFindClose = fn (hFindFile voidptr) int

const file_attr_hidden = u32(0x00000002)
const file_attr_directory = u32(0x00000010)
const file_attr_reparse_point = u32(0x00000400)
const find_ex_info_basic = 1
const find_ex_search_name_match = 0
const find_first_ex_large_fetch = u32(0x00000002)
const win_epoch_diff = i64(11644473600)
const invalid_handle_val = voidptr(i64(-1))

pub struct FastDirItem {
pub:
	name     string
	is_dir   bool
	is_link  bool
	hidden   bool
	size     i64
	modified i64
	created  i64
}

fn filetime_to_unix(ft AtlasFileTime) i64 {
	ticks := (u64(ft.high) << 32) | u64(ft.low)
	if ticks == 0 {
		return 0
	}
	secs := i64(ticks / 10_000_000) - win_epoch_diff
	return if secs > 0 { secs } else { 0 }
}

fn wide_buf_to_string(buf [260]u16) string {
	mut n := 0
	for n < 260 && buf[n] != 0 {
		n++
	}
	if n == 0 {
		return ''
	}
	return unsafe { string_from_wide2(&buf[0], n) }
}

// walk_dir_fast enumerates a directory in ONE kernel pass using Win32 FindFirstFileExW
// (FindExInfoBasic + FIND_FIRST_EX_LARGE_FETCH), avoiding 5+ extra stat syscalls per file.
pub fn walk_dir_fast(dir string) ![]FastDirItem {
	items, _ := walk_dir_limited(dir, 0)!
	return items
}

__global g_find_file_init = false
__global g_find_first_ex_w = voidptr(unsafe { nil })
__global g_find_next_w = voidptr(unsafe { nil })
__global g_find_close_w = voidptr(unsafe { nil })

// walk_dir_limited returns up to `max_items` entries (0 = unlimited) plus whether more exist.
// Enables instant first-paint streaming for giant 50K+ file folders!
pub fn walk_dir_limited(dir string, max_items int) !([]FastDirItem, bool) {
	$if windows {
		if !g_find_file_init {
			g_find_file_init = true
			k32 := C.LoadLibraryA(c'kernel32.dll')
			if k32 != unsafe { nil } {
				g_find_first_ex_w = C.GetProcAddress(k32, c'FindFirstFileExW')
				g_find_next_w = C.GetProcAddress(k32, c'FindNextFileW')
				g_find_close_w = C.GetProcAddress(k32, c'FindClose')
			}
		}
		if g_find_first_ex_w == unsafe { nil } || g_find_next_w == unsafe { nil } || g_find_close_w == unsafe { nil } {
			return error('FindFirstFileExW API unavailable')
		}
		find_first := unsafe { FnFindFirstFileExW(g_find_first_ex_w) }
		find_next := unsafe { FnFindNextFileW(g_find_next_w) }
		find_close := unsafe { FnFindClose(g_find_close_w) }

		mut clean := dir.replace('/', '\\').trim_right('\\')
		if clean.len == 2 && clean[1] == `:` {
			clean += '\\'
		} else {
			clean += '\\'
		}
		pattern := '${clean}*'
		wpat := pattern.to_wide()

		mut fd := AtlasFindDataW{}
		handle := find_first(wpat, find_ex_info_basic, voidptr(&fd), find_ex_search_name_match,
			unsafe { nil }, find_first_ex_large_fetch)
		if handle == invalid_handle_val || handle == unsafe { nil } {
			if !os.is_dir(dir) {
				return error('not a directory: ${dir}')
			}
			return []FastDirItem{}, false
		}
		defer {
			find_close(handle)
		}

		cap_n := if max_items > 0 { max_items } else { 64 }
		mut out := []FastDirItem{cap: cap_n}
		mut has_more := false
		for {
			name := wide_buf_to_string(fd.file_name)
			if name.len > 0 && name != '.' && name != '..' {
				if max_items > 0 && out.len >= max_items {
					has_more = true
					break
				}
				is_link := (fd.file_attributes & file_attr_reparse_point) != 0
				is_dir := !is_link && (fd.file_attributes & file_attr_directory) != 0
				sz := if is_dir {
					i64(0)
				} else {
					i64((u64(fd.file_size_high) << 32) | u64(fd.file_size_low))
				}
				out << FastDirItem{
					name:     name
					is_dir:   is_dir
					is_link:  is_link
					hidden:   (fd.file_attributes & file_attr_hidden) != 0 || name.starts_with('.')
					size:     sz
					modified: filetime_to_unix(fd.last_write_time)
					created:  filetime_to_unix(fd.creation_time)
				}
			}
			if find_next(handle, voidptr(&fd)) == 0 {
				break
			}
		}
		return out, has_more
	} $else {
		names := os.ls(dir)!
		mut has_more := false
		mut lim := names.len
		if max_items > 0 && names.len > max_items {
			lim = max_items
			has_more = true
		}
		mut out := []FastDirItem{cap: lim}
		for i := 0; i < lim; i++ {
			name := names[i]
			full := os.join_path(dir, name)
			is_link := os.is_link(full)
			is_dir := !is_link && os.is_dir(full)
			out << FastDirItem{
				name:     name
				is_dir:   is_dir
				is_link:  is_link
				hidden:   name.starts_with('.')
				size:     if is_dir { i64(0) } else { i64(os.file_size(full)) }
				modified: os.file_last_mod_unix(full)
				created:  os.file_last_mod_unix(full)
			}
		}
		return out, has_more
	}
}

type FnMoveFileExW = fn (existing &u16, new_name &u16, flags u32) int

__global g_move_file_init = false
__global g_move_file_ex_w = voidptr(unsafe { nil })

// replace_file_atomic renames tmp_path over dest_path in one Win32 call
// (MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH), so a crash can never
// leave a missing destination between delete and rename.
// The kernel32 function pointer is resolved once to avoid repeated refcount bumps.
pub fn replace_file_atomic(tmp_path string, dest_path string) bool {
	$if windows {
		if !g_move_file_init {
			g_move_file_init = true
			k32 := C.LoadLibraryA(c'kernel32.dll')
			if k32 != unsafe { nil } {
				g_move_file_ex_w = C.GetProcAddress(k32, c'MoveFileExW')
			}
		}
		if g_move_file_ex_w == unsafe { nil } {
			return false
		}
		move_ex := unsafe { FnMoveFileExW(g_move_file_ex_w) }
		return move_ex(tmp_path.to_wide(), dest_path.to_wide(), u32(0x1 | 0x8)) != 0
	}
	os.mv(tmp_path, dest_path) or { return false }
	return true
}
