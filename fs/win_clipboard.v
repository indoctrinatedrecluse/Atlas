module fs

import os

$if windows {
	#flag -luser32
	#flag -lkernel32
	#flag -lshell32

	fn C.OpenClipboard(hwnd voidptr) int
	fn C.CloseClipboard() int
	fn C.EmptyClipboard() int
	fn C.SetClipboardData(format u32, hmem voidptr) voidptr
	fn C.GetClipboardData(format u32) voidptr
	fn C.IsClipboardFormatAvailable(format u32) int
	fn C.RegisterClipboardFormatW(name &u16) u32
	fn C.GlobalAlloc(flags u32, bytes uint) voidptr
	fn C.GlobalLock(hmem voidptr) voidptr
	fn C.GlobalUnlock(hmem voidptr) int
	fn C.GlobalFree(hmem voidptr) voidptr
	fn C.DragQueryFileW(hdrop voidptr, i_file u32, lpsz_file &u16, cch u32) u32
}

const cf_hdrop = u32(15)
const gmem_moveable = u32(0x0002)
const gmem_zeroinit = u32(0x0040)
const ghnd = gmem_moveable | gmem_zeroinit
const drop_effect_copy = u32(1)
const drop_effect_move = u32(2)

pub struct OsClipboardFiles {
pub:
	paths []string
	cut   bool
}

// set_clipboard_files publishes real Windows CF_HDROP + Preferred DropEffect
// so files copied/cut in ATLAS can be pasted directly into Explorer, Discord, etc.
pub fn set_clipboard_files(paths []string, cut bool) bool {
	if paths.len == 0 {
		return false
	}
	$if windows {
		// DROPFILES header is 20 bytes:
		// DWORD pFiles (20), POINT pt (8), BOOL fNC (4), BOOL fWide (4)
		mut utf16_chars := 1 // trailing double-null
		mut wide_paths := [][]u16{cap: paths.len}
		for raw in paths {
			win_p := raw.replace('/', '\\')
			w_ptr := win_p.to_wide()
			mut len := 0
			unsafe {
				for w_ptr[len] != 0 {
					len++
				}
				mut arr := []u16{len: len + 1}
				for i := 0; i < len; i++ {
					arr[i] = w_ptr[i]
				}
				arr[len] = 0
				wide_paths << arr
				utf16_chars += len + 1
			}
		}
		header_bytes := 20
		total_bytes := header_bytes + utf16_chars * 2
		h_drop := C.GlobalAlloc(ghnd, uint(total_bytes))
		if h_drop == unsafe { nil } {
			return false
		}
		ptr := C.GlobalLock(h_drop)
		if ptr == unsafe { nil } {
			C.GlobalFree(h_drop)
			return false
		}
		unsafe {
			mut b := &u8(ptr)
			// pFiles = 20 (little-endian u32)
			b[0] = 20
			b[1] = 0
			b[2] = 0
			b[3] = 0
			// fWide = 1 at offset 16
			b[16] = 1
			b[17] = 0
			b[18] = 0
			b[19] = 0
			mut wdst := &u16(&u8(ptr) + header_bytes)
			mut pos := 0
			for wp in wide_paths {
				for ch in wp {
					wdst[pos] = ch
					pos++
				}
			}
			wdst[pos] = 0
		}
		C.GlobalUnlock(h_drop)

		// Preferred DropEffect format (copy = 1, move = 2)
		fmt_effect := C.RegisterClipboardFormatW('Preferred DropEffect'.to_wide())
		mut h_eff := voidptr(unsafe { nil })
		if fmt_effect != 0 {
			h_eff = C.GlobalAlloc(ghnd, uint(4))
			if h_eff != unsafe { nil } {
				eptr := C.GlobalLock(h_eff)
				if eptr != unsafe { nil } {
					unsafe {
						mut u := &u32(eptr)
						*u = if cut { drop_effect_move } else { drop_effect_copy }
					}
					C.GlobalUnlock(h_eff)
				} else {
					C.GlobalFree(h_eff)
					h_eff = unsafe { nil }
				}
			}
		}

		if C.OpenClipboard(unsafe { nil }) == 0 {
			C.GlobalFree(h_drop)
			if h_eff != unsafe { nil } {
				C.GlobalFree(h_eff)
			}
			return false
		}
		C.EmptyClipboard()
		ok := C.SetClipboardData(cf_hdrop, h_drop) != unsafe { nil }
		if !ok {
			C.GlobalFree(h_drop)
		}
		if fmt_effect != 0 && h_eff != unsafe { nil } {
			if C.SetClipboardData(fmt_effect, h_eff) == unsafe { nil } {
				C.GlobalFree(h_eff)
			}
		}
		C.CloseClipboard()
		return ok
	}
	return false
}

// get_clipboard_files reads CF_HDROP + Preferred DropEffect from the OS clipboard
// so files copied/cut in Windows Explorer can be pasted right inside ATLAS.
pub fn get_clipboard_files() ?OsClipboardFiles {
	$if windows {
		if C.IsClipboardFormatAvailable(cf_hdrop) == 0 {
			return none
		}
		if C.OpenClipboard(unsafe { nil }) == 0 {
			return none
		}
		defer {
			C.CloseClipboard()
		}
		h_drop := C.GetClipboardData(cf_hdrop)
		if h_drop == unsafe { nil } {
			return none
		}
		count := C.DragQueryFileW(h_drop, u32(0xFFFFFFFF), unsafe { nil }, 0)
		if count == 0 || count > 20000 {
			return none
		}
		mut out := []string{cap: int(count)}
		for i := u32(0); i < count; i++ {
			len := C.DragQueryFileW(h_drop, i, unsafe { nil }, 0)
			if len == 0 {
				continue
			}
			mut buf := []u16{len: int(len) + 1}
			got := C.DragQueryFileW(h_drop, i, unsafe { &buf[0] }, len + 1)
			if got > 0 {
				s := unsafe { string_from_wide2(&buf[0], int(got)) }
				norm_path := s.replace('\\', '/')
				if norm_path.len > 0 && os.exists(norm_path) {
					out << norm_path
				}
			}
		}
		if out.len == 0 {
			return none
		}
		mut is_cut := false
		fmt_effect := C.RegisterClipboardFormatW('Preferred DropEffect'.to_wide())
		if fmt_effect != 0 && C.IsClipboardFormatAvailable(fmt_effect) != 0 {
			h_eff := C.GetClipboardData(fmt_effect)
			if h_eff != unsafe { nil } {
				eptr := C.GlobalLock(h_eff)
				if eptr != unsafe { nil } {
					eff := unsafe { *(&u32(eptr)) }
					is_cut = (eff & drop_effect_move) != 0 && (eff & drop_effect_copy) == 0
					C.GlobalUnlock(h_eff)
				}
			}
		}
		return OsClipboardFiles{
			paths: out
			cut:   is_cut
		}
	}
	return none
}
