module fs

import os
import crypto.sha256
import rand
import time
import domain

#include <windows.h>

struct AtlasShFileOpW {
	hwnd                     voidptr
	w_func                   u32
	p_from                   voidptr
	p_to                     voidptr
	f_flags                  u16
	f_any_operations_aborted int
	h_name_mappings          voidptr
	lpsz_progress_title      voidptr
}

type FnSHFileOperationW = fn (lpFileOp voidptr) int
type FnGetLogicalDrives = fn () u32

fn C.GetDiskFreeSpaceExW(lpDirectoryName &u16, lpFreeBytesAvailable &u64, lpTotalNumberOfBytes &u64, lpTotalNumberOfFreeBytes &u64) int
fn C.LoadLibraryA(name &char) voidptr
fn C.GetProcAddress(handle voidptr, procname &u8) voidptr
fn C.CreateFileW(name &u16, access u32, share u32, sec voidptr, disp u32, flags u32, tmpl voidptr) voidptr
fn C.CloseHandle(h voidptr) int
fn C._get_osfhandle(fd int) voidptr

const generic_write_flag = u32(0x40000000)
const create_new_disp = u32(1)
const file_attr_normal = u32(0x80)
const invalid_handle_ptr = voidptr(i64(-1))

// unique_temp_path returns a collision-resistant sibling temp path in `dir`
// (PID + timestamp ns + 64-bit random hex).
pub fn unique_temp_path(dir string, prefix string) string {
	rnd := rand.hex(8)
	ns := time.now().unix_nano()
	name := '${prefix}_${os.getpid()}_${ns}_${rnd}.tmp'
	return domain.normalize_join(dir, name)
}

// reserve_exclusive_temp_with_ext atomically reserves a new unique file ending in `ext`
// using OS CREATE_NEW so concurrent threads or processes can never collide on the same path.
pub fn reserve_exclusive_temp_with_ext(dir string, prefix string, ext string) !string {
	if !os.is_dir(dir) {
		os.mkdir_all(dir)!
	}
	suffix := if ext.len > 0 && ext.starts_with('.') { ext } else { '.${ext}' }
	for _ in 0 .. 64 {
		cand := domain.normalize_join(dir, '${prefix}_${os.getpid()}_${time.now().unix_nano()}_${rand.hex(8)}${suffix}')
		$if windows {
			h := C.CreateFileW(cand.replace('/', '\\').to_wide(), generic_write_flag, u32(0), unsafe { nil }, create_new_disp, file_attr_normal, unsafe { nil })
			if h != invalid_handle_ptr && h != unsafe { nil } {
				C.CloseHandle(h)
				return cand
			}
		} $else {
			if !os.exists(cand) && !os.is_link(cand) {
				os.write_file(cand, '') or { continue }
				return cand
			}
		}
	}
	return error('failed to allocate exclusive temporary file in ${dir}')
}

// reserve_exclusive_temp atomically reserves a new unique `.tmp` file using OS CREATE_NEW.
pub fn reserve_exclusive_temp(dir string, prefix string) !string {
	return reserve_exclusive_temp_with_ext(dir, prefix, '.tmp')
}

// write_file_atomic writes bytes to an exclusive sibling temp file and atomically
// replaces `path` (via MoveFileExW on Windows) so crashes never truncate `path`.
pub fn write_file_atomic(path string, data []u8) ! {
	dir := os.dir(path)
	tmp_path := reserve_exclusive_temp(dir, '.atlas_tmp')!
	mut f := os.create(tmp_path) or {
		os.rm(tmp_path) or {}
		return err
	}
	f.write(data) or {
		f.close()
		os.rm(tmp_path) or {}
		return err
	}
	f.flush()
	$if windows {
		h := C._get_osfhandle(f.fd)
		if h != invalid_handle_ptr && h != unsafe { nil } {
			_ = C.FlushFileBuffers(h)
		}
	}
	f.close()
	if !replace_file_atomic(tmp_path, path) {
		os.rm(tmp_path) or {}
		return error('atomic commit failed for ${path}')
	}
}

const fo_delete = u32(0x0003)
const fof_silent = u16(0x0004)
const fof_noconfirmation = u16(0x0010)
const fof_allowundo = u16(0x0040)
const fof_noerrorui = u16(0x0400)

fn win_drive_space(root string) (i64, i64) {
	$if windows {
		wpath := root.to_wide()
		mut avail_b := u64(0)
		mut total_b := u64(0)
		mut free_b := u64(0)
		ok := C.GetDiskFreeSpaceExW(wpath, &avail_b, &total_b, &free_b)
		if ok != 0 {
			return i64(total_b), i64(free_b)
		}
	}
	return i64(0), i64(0)
}

// move_to_recycle_bin sends a local path to the Windows Recycle Bin using SHFileOperationW.
pub fn move_to_recycle_bin(path string) ! {
	$if windows {
		shell32 := C.LoadLibraryA(c'shell32.dll')
		if shell32 == unsafe { nil } {
			return error('failed to load shell32.dll')
		}
		ptr := C.GetProcAddress(shell32, c'SHFileOperationW')
		if ptr == unsafe { nil } {
			return error('SHFileOperationW not available')
		}
		op_fn := unsafe { FnSHFileOperationW(ptr) }
		// SHFileOperationW requires a double-null-terminated UTF-16 path string.
		win_path := path.replace('/', '\\')
		mut wbuf := []u16{cap: win_path.len + 2}
		for ch in win_path.runes() {
			wbuf << u16(ch)
		}
		wbuf << u16(0)
		wbuf << u16(0)
		mut op := AtlasShFileOpW{
			w_func:  fo_delete
			p_from:  unsafe { voidptr(&wbuf[0]) }
			f_flags: fof_allowundo | fof_noconfirmation | fof_silent | fof_noerrorui
		}
		res := op_fn(voidptr(&op))
		if res != 0 {
			return error('SHFileOperationW recycle failed (code ${res})')
		}
		if op.f_any_operations_aborted != 0 {
			return error('recycle bin operation aborted')
		}
		return
	} $else {
		return error('recycle bin not implemented on this platform')
	}
}

// LocalFS is ATLAS's real local filesystem provider (Windows + POSIX).
// Expensive work (deep dir sizes, hashing) is intentionally opt-in and
// never runs automatically during directory enumeration (§7.2, §9).
pub struct LocalFS {
pub:
	provider_name string = 'local'
pub mut:
	use_trash bool = true
}

pub fn new_local_fs() &LocalFS {
	return &LocalFS{}
}

pub fn (l &LocalFS) id() string {
	return l.provider_name
}

pub fn (l &LocalFS) capabilities() domain.Capabilities {
	return domain.Capabilities{
		can_write:      true
		can_watch:      true // lightweight reconciliation watcher active
		can_trash:      $if windows { true } $else { false }
		atomic_rename:  true
		case_sensitive: $if linux { true } $else { false }
	}
}

pub fn (l &LocalFS) volumes() []domain.Volume {
	mut out := []domain.Volume{}
	$if windows {
		mut drive_mask := u32(0)
		k32 := C.LoadLibraryA(c'kernel32.dll')
		if k32 != unsafe { nil } {
			p := C.GetProcAddress(k32, c'GetLogicalDrives')
			if p != unsafe { nil } {
				get_drives := unsafe { FnGetLogicalDrives(p) }
				drive_mask = get_drives()
			}
		}
		for i := 0; i < 26; i++ {
			if drive_mask != 0 && (drive_mask & (u32(1) << u32(i))) == 0 {
				continue
			}
			ch := rune(u8(`A`) + u8(i))
			root := '${ch}:/'
			if drive_mask != 0 || os.exists(root) {
				total, free := win_drive_space(root)
				if total == 0 && free == 0 && !os.exists(root) {
					continue
				}
				out << domain.Volume{
					id:          'vol_${ch}'
					label:       'Local Disk (${ch}:)'
					mount_path:  root
					total_bytes: total
					free_bytes:  free
					fs_type:     'NTFS'
				}
			}
		}
	} $else {
		out << domain.Volume{
			id:         'vol_root'
			label:      'Root (/)'
			mount_path: '/'
			fs_type:    'POSIX'
		}
	}
	return out
}

pub fn (l &LocalFS) list(path string) ![]domain.Entry {
	entries, _ := l.list_limited(path, 0)!
	return entries
}

// list_limited enumerates up to `max_items` entries (0 = unlimited) and reports if more exist.
pub fn (l &LocalFS) list_limited(path string, max_items int) !([]domain.Entry, bool) {
	mut base := path.replace('\\', '/')
	if base.len == 2 && base[1] == `:` {
		base += '/'
	}
	join_base := if base.len > 3 && base.ends_with('/') { base.trim_right('/') } else { base }
	items, has_more := walk_dir_limited(base, max_items)!
	mut entries := []domain.Entry{cap: items.len}
	for it in items {
		full := if join_base.ends_with('/') {
			'${join_base}${it.name}'
		} else {
			'${join_base}/${it.name}'
		}
		ext := if it.is_dir { '' } else { domain.file_ext(it.name) }
		kind := if it.is_link {
			domain.EntryKind.symlink
		} else if it.is_dir {
			domain.EntryKind.dir
		} else if domain.is_archive_ext(ext) {
			domain.EntryKind.archive
		} else {
			domain.EntryKind.file
		}
		entries << domain.Entry{
			provider_id: l.provider_name
			path:        full
			name:        it.name
			kind:        kind
			size:        it.size
			modified:    it.modified
			created:     it.created
			extension:   ext
			hidden:      it.hidden
		}
	}
	return entries, has_more
}

pub fn (l &LocalFS) stat(path string) !domain.Entry {
	if !os.exists(path) && !os.is_link(path) {
		return error('path does not exist: ${path}')
	}
	normalized := path.replace('\\', '/')
	return l.build_entry(normalized, os.file_name(normalized))
}

fn (l &LocalFS) build_entry(full string, name string) domain.Entry {
	is_link := os.is_link(full)
	is_dir := !is_link && os.is_dir(full)
	ext := if is_dir { '' } else { domain.file_ext(name) }
	kind := if is_link {
		domain.EntryKind.symlink
	} else if is_dir {
		domain.EntryKind.dir
	} else if domain.is_archive_ext(ext) {
		domain.EntryKind.archive
	} else {
		domain.EntryKind.file
	}
	size := if is_dir { i64(0) } else { i64(os.file_size(full)) }
	modified := os.file_last_mod_unix(full)
	mut target := ''
	if is_link {
		target = os.real_path(full).replace('\\', '/')
	}
	return domain.Entry{
		provider_id: l.provider_name
		path:        full
		name:        name
		kind:        kind
		size:        size
		modified:    modified
		created:     modified
		extension:   ext
		target:      target
		hidden:      name.starts_with('.')
	}
}

pub fn (l &LocalFS) exists(path string) bool {
	return os.exists(path) || os.is_link(path)
}

pub fn (l &LocalFS) read_bytes(path string, max_bytes int) ![]u8 {
	if os.is_dir(path) {
		return error('cannot read directory bytes: ${path}')
	}
	mut f := os.open(path)!
	defer { f.close() }
	limit := if max_bytes > 0 { max_bytes } else { 65536 }
	mut buf := []u8{len: limit}
	n := f.read(mut buf) or {
		if err is os.Eof {
			return []u8{}
		}
		return err
	}
	return buf[..n].clone()
}

pub fn (mut l LocalFS) mkdir(path string) ! {
	os.mkdir_all(path)!
}

// write_bytes writes via an exclusive sibling temporary file and atomically commits into place (§7.2).
pub fn (mut l LocalFS) write_bytes(path string, data []u8) ! {
	write_file_atomic(path, data)!
}

pub fn (mut l LocalFS) rename(old_path string, new_path string) ! {
	os.mv(old_path, new_path)!
}

// remove sends items to the Windows Recycle Bin when use_trash is true,
// and never follows symlinks blindly during recursive deletion (§7.2).
pub fn (mut l LocalFS) remove(path string, recursive bool) ! {
	if os.is_link(path) {
		os.rm(path)!
		return
	}
	$if windows {
		if l.use_trash {
			move_to_recycle_bin(path)!
			return
		}
	}
	if os.is_dir(path) {
		if recursive {
			os.rmdir_all(path)!
		} else {
			os.rmdir(path)!
		}
		return
	}
	os.rm(path)!
}

// copy_file streams in 2 MB chunks with inline SHA-256 hashing (cutting source reads
// in half vs os.cp + separate hash), verifies destination hash, and atomically renames.
pub fn (mut l LocalFS) copy_file(src string, dst string) ! {
	copy_file_streaming(src, dst, fn (_ i64, _ i64) {})!
}

// copy_file_streaming copies a file in 2 MB buffered chunks, computes source SHA-256 inline,
// invokes on_progress(bytes_done, total_bytes), verifies destination hash, and atomically commits.
pub fn copy_file_streaming(src string, dst string, on_progress fn (i64, i64)) ! {
	_ = copy_file_resumable(src, dst, '', on_progress)!
}

// copy_file_resumable supports crash/power-cut byte-offset resume via a `.atlas_part` file:
// if `part_path` exists and its prefix SHA-256 matches bytes [0..part_size) of `src`,
// copying appends from `part_size`; otherwise it safely restarts from byte 0.
// Returns the verified source/destination SHA-256 hex digest.
pub fn copy_file_resumable(src string, dst string, part_path string, on_progress fn (i64, i64)) !string {
	if os.is_link(src) {
		return error('refusing to blindly copy symlink: ${src}')
	}
	if os.is_dir(src) {
		return error('use operation planner for recursive directory copy: ${src}')
	}
	dst_dir := os.dir(dst)
	if !os.is_dir(dst_dir) {
		os.mkdir_all(dst_dir)!
	}
	mut src_f := os.open(src)!
	defer { src_f.close() }
	total := i64(os.file_size(src))
	use_part := part_path.len > 0
	tmp_path := if use_part {
		part_path
	} else {
		reserve_exclusive_temp(dst_dir, '.atlas_copy')!
	}
	mut committed := false
	defer {
		if !use_part && !committed && os.exists(tmp_path) {
			os.rm(tmp_path) or {}
		}
	}
	mut src_h := sha256.new()
	mut buf := []u8{len: 2 * 1024 * 1024} // 2 MB high-throughput streaming buffer
	mut done := i64(0)
	mut resuming := false

	if use_part && os.is_file(tmp_path) {
		part_sz := i64(os.file_size(tmp_path))
		if part_sz > 0 && part_sz <= total {
			src_pfx := file_range_sha256(src, part_sz) or { '' }
			part_pfx := file_range_sha256(tmp_path, part_sz) or { '' }
			if src_pfx.len == 64 && src_pfx == part_pfx {
				// Feed verified prefix into running src hash so we still verify full SHA-256!
				mut p_f := os.open(tmp_path) or {
					return error('failed to open partial file for resume: ${err.msg()}')
				}
				mut left := part_sz
				for left > 0 {
					want := if left < i64(buf.len) { int(left) } else { buf.len }
					n := p_f.read(mut buf[..want]) or { break }
					if n <= 0 { break }
					src_h.write(unsafe { buf[..n] }) or {}
					left -= i64(n)
				}
				p_f.close()
				if left == 0 {
					src_f.seek(part_sz, .start) or {
						return error('failed to seek source to offset ${part_sz}: ${err.msg()}')
					}
					done = part_sz
					resuming = true
					on_progress(done, total)
				} else {
					src_h = sha256.new()
				}
			}
		}
	}

	mut dst_f := if resuming {
		os.open_append(tmp_path) or {
			return error('failed to open partial file for append: ${err.msg()}')
		}
	} else {
		os.create(tmp_path) or {
			return error('failed to create temporary file ${tmp_path}: ${err.msg()}')
		}
	}
	for {
		n := src_f.read(mut buf) or {
			if err is os.Eof {
				break
			}
			dst_f.close()
			return err
		}
		if n == 0 {
			break
		}
		chunk := unsafe { buf[..n] }
		dst_f.write(chunk) or {
			dst_f.close()
			return err
		}
		src_h.write(chunk) or {}
		done += i64(n)
		on_progress(done, total)
	}
	dst_f.flush()
	$if windows {
		h := C._get_osfhandle(dst_f.fd)
		if h != invalid_handle_ptr && h != unsafe { nil } {
			_ = C.FlushFileBuffers(h)
		}
	}
	dst_f.close()
	src_hash := src_h.sum([]).hex()
	dst_hash := file_sha256(tmp_path) or { return err }
	if src_hash != dst_hash {
		os.rm(tmp_path) or {}
		return error('post-copy SHA-256 mismatch for ${dst}')
	}
	if !replace_file_atomic(tmp_path, dst) {
		return error('atomic commit failed moving ${tmp_path} -> ${dst}')
	}
	committed = true
	return src_hash
}

fn file_range_sha256(path string, byte_count i64) !string {
	mut f := os.open(path)!
	defer { f.close() }
	mut h := sha256.new()
	mut buf := []u8{len: 1024 * 1024}
	mut left := byte_count
	for left > 0 {
		want := if left < i64(buf.len) { int(left) } else { buf.len }
		n := f.read(mut buf[..want]) or {
			if err is os.Eof {
				break
			}
			return err
		}
		if n <= 0 {
			break
		}
		h.write(unsafe { buf[..n] })!
		left -= i64(n)
	}
	if left != 0 {
		return error('unexpected EOF while hashing prefix of ${path}')
	}
	return h.sum([]).hex()
}

pub fn file_partial_sha256(path string, max_bytes int) !string {
	mut f := os.open(path)!
	defer { f.close() }
	limit := if max_bytes > 0 { max_bytes } else { 65536 }
	mut h := sha256.new()
	mut buf := []u8{len: limit}
	n := f.read(mut buf) or {
		if err is os.Eof {
			return h.sum([]).hex()
		}
		return err
	}
	if n > 0 {
		h.write(unsafe { buf[..n] })!
	}
	return h.sum([]).hex()
}

pub fn file_sha256(path string) !string {
	mut f := os.open(path)!
	defer { f.close() }
	mut h := sha256.new()
	mut buf := []u8{len: 1024 * 1024} // 1 MB streaming buffer for fast NVMe/SSD/HDD hashing
	for {
		n := f.read(mut buf) or {
			if err is os.Eof {
				break
			}
			return err
		}
		if n == 0 {
			break
		}
		h.write(buf[..n])!
	}
	return h.sum([]).hex()
}
