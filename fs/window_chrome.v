@[has_globals]
module fs

import os

#include <windows.h>

const gwlp_wndproc = -4
const gwl_style = -16
const gwl_exstyle = -20
const wm_getminmaxinfo = u32(0x0024)
const wm_setcursor = u32(0x0020)
const ht_client = 1
const image_cursor = u32(2)
const wc_lr_loadfromfile = u32(0x0010)
const wc_lr_defaultsize = u32(0x0040)
const idc_arrow = 32512

type WcFnFindWindowW = fn (cls &u16, title &u16) voidptr
type WcFnGetWindowLongPtrW = fn (hwnd voidptr, index int) i64
type WcFnSetWindowLongPtrW = fn (hwnd voidptr, index int, new_long i64) i64
type WcFnCallWindowProcW = fn (prev i64, hwnd voidptr, msg u32, wp u64, lp i64) i64
type WcFnGetCursor = fn () voidptr
type WcFnSetCursor = fn (hcursor voidptr) voidptr
type WcFnLoadCursorW = fn (hinst voidptr, name voidptr) voidptr
type WcFnLoadImageW = fn (hinst voidptr, name &u16, img_type u32, cx int, cy int, flags u32) voidptr
type WcFnGetDpiForWindow = fn (hwnd voidptr) u32
type WcFnAdjustWindowRectEx = fn (rect &WinRect, style u32, menu int, exstyle u32) int
type WcFnAdjustWindowRectExForDpi = fn (rect &WinRect, style u32, menu int, exstyle u32, dpi u32) int

struct WinRect {
	left   i32
	top    i32
	right  i32
	bottom i32
}

struct MinMaxInfo {
	reserved_x i32
	reserved_y i32
	max_x      i32
	max_y      i32
	max_pos_x  i32
	max_pos_y  i32
	min_x      i32
	min_y      i32
}

struct WindowChromeState {
mut:
	find_window  voidptr
	get_long     voidptr
	set_long     voidptr
	call_proc    voidptr
	get_cursor   voidptr
	set_cursor   voidptr
	load_cursor  voidptr
	load_image   voidptr
	get_dpi         voidptr
	adjust_rect     voidptr
	adjust_rect_dpi voidptr
	old_proc        i64
	cyber_cursor i64
	arrow_cursor i64
	min_w        int
	min_h        int
	subclass_cb  voidptr
}

__global wc_state = &WindowChromeState(unsafe { nil })

@[export: 'atlas_window_subclass_proc']
fn atlas_window_subclass_proc(hwnd voidptr, msg u32, wp u64, lp i64) i64 {
	st := wc_state
	if st == unsafe { nil } || st.old_proc == 0 {
		return 0
	}
	call_proc := unsafe { WcFnCallWindowProcW(st.call_proc) }
	if msg == wm_getminmaxinfo {
		res := call_proc(st.old_proc, hwnd, msg, wp, lp)
		if lp != 0 && st.min_w > 0 && st.min_h > 0 {
			mut scale := f64(1.0)
			dpi := unsafe { WcFnGetDpiForWindow(st.get_dpi)(hwnd) }
			if dpi > 0 {
				scale = f64(dpi) / 96.0
			}
			style := u32(unsafe { WcFnGetWindowLongPtrW(st.get_long)(hwnd, gwl_style) } & 0xffffffff)
			exstyle := u32(unsafe { WcFnGetWindowLongPtrW(st.get_long)(hwnd, gwl_exstyle) } & 0xffffffff)
			mut rc := WinRect{
				right:  i32(int(f64(st.min_w) * scale))
				bottom: i32(int(f64(st.min_h) * scale))
			}
			if st.adjust_rect_dpi != unsafe { nil } && dpi > 0 {
				unsafe { WcFnAdjustWindowRectExForDpi(st.adjust_rect_dpi)(&rc, style, 0, exstyle, dpi) }
			} else {
				unsafe { WcFnAdjustWindowRectEx(st.adjust_rect)(&rc, style, 0, exstyle) }
			}
			unsafe {
				mut info := &MinMaxInfo(voidptr(lp))
				track_w := int(rc.right) - int(rc.left)
				track_h := int(rc.bottom) - int(rc.top)
				if track_w > info.min_x {
					info.min_x = track_w
				}
				if track_h > info.min_y {
					info.min_y = track_h
				}
			}
		}
		return res
	}
	if msg == wm_setcursor {
		res := call_proc(st.old_proc, hwnd, msg, wp, lp)
		if int(lp & 0xffff) == ht_client && st.cyber_cursor != 0 {
			get_cur := unsafe { WcFnGetCursor(st.get_cursor) }
			cur := get_cur()
			if cur == unsafe { nil } || cur == voidptr(st.arrow_cursor) {
				set_cur := unsafe { WcFnSetCursor(st.set_cursor) }
				set_cur(voidptr(st.cyber_cursor))
				return 1
			}
		}
		return res
	}
	return call_proc(st.old_proc, hwnd, msg, wp, lp)
}

// apply_window_chrome subclasses the live Win32 window to enforce a minimum
// client size and swap the default arrow cursor for a custom cursor inside
// the client area. Non-arrow cursors (hand, I-beam, resize) are left alone.
pub fn apply_window_chrome(window_title string, cursor_path string, min_client_w int, min_client_h int) bool {
	$if windows {
		user32 := C.LoadLibraryA(c'user32.dll')
		if user32 == unsafe { nil } {
			return false
		}
		mut st := &WindowChromeState{
			min_w:       min_client_w
			min_h:       min_client_h
			subclass_cb: voidptr(atlas_window_subclass_proc)
		}
		st.find_window = C.GetProcAddress(user32, c'FindWindowW')
		st.get_long = C.GetProcAddress(user32, c'GetWindowLongPtrW')
		st.set_long = C.GetProcAddress(user32, c'SetWindowLongPtrW')
		st.call_proc = C.GetProcAddress(user32, c'CallWindowProcW')
		st.get_cursor = C.GetProcAddress(user32, c'GetCursor')
		st.set_cursor = C.GetProcAddress(user32, c'SetCursor')
		st.load_cursor = C.GetProcAddress(user32, c'LoadCursorW')
		st.load_image = C.GetProcAddress(user32, c'LoadImageW')
		st.get_dpi = C.GetProcAddress(user32, c'GetDpiForWindow')
		st.adjust_rect = C.GetProcAddress(user32, c'AdjustWindowRectEx')
		st.adjust_rect_dpi = C.GetProcAddress(user32, c'AdjustWindowRectExForDpi')
		if st.find_window == unsafe { nil } || st.get_long == unsafe { nil }
			|| st.set_long == unsafe { nil } || st.call_proc == unsafe { nil }
			|| st.get_cursor == unsafe { nil } || st.set_cursor == unsafe { nil }
			|| st.load_cursor == unsafe { nil } || st.adjust_rect == unsafe { nil }
			|| st.get_dpi == unsafe { nil } {
			return false
		}
		find_window := unsafe { WcFnFindWindowW(st.find_window) }
		get_long := unsafe { WcFnGetWindowLongPtrW(st.get_long) }
		set_long := unsafe { WcFnSetWindowLongPtrW(st.set_long) }
		hwnd := find_window(unsafe { nil }, window_title.to_wide())
		if hwnd == unsafe { nil } {
			return false
		}
		current := get_long(hwnd, gwlp_wndproc)
		if current == i64(st.subclass_cb) {
			return true
		}
		st.old_proc = current
		if cursor_path.len > 0 && os.exists(cursor_path) && st.load_image != unsafe { nil } {
			wpath := cursor_path.replace('/', '\\').to_wide()
			load_image := unsafe { WcFnLoadImageW(st.load_image) }
			hc := load_image(unsafe { nil }, wpath, image_cursor, 0, 0, wc_lr_loadfromfile | wc_lr_defaultsize)
			if hc != unsafe { nil } {
				st.cyber_cursor = i64(hc)
			}
		}
		load_cursor := unsafe { WcFnLoadCursorW(st.load_cursor) }
		arrow := load_cursor(unsafe { nil }, voidptr(idc_arrow))
		st.arrow_cursor = i64(arrow)
		wc_state = st
		prev := set_long(hwnd, gwlp_wndproc, i64(st.subclass_cb))
		if prev == 0 {
			wc_state = &WindowChromeState(unsafe { nil })
			return false
		}
		return true
	} $else {
		return false
	}
}
