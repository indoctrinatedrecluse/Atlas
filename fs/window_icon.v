module fs

import os

#include <windows.h>

type FnFindWindowW = fn (cls &u16, title &u16) voidptr
type FnLoadImageW = fn (hinst voidptr, name &u16, img_type u32, cx int, cy int, fu_load u32) voidptr
type FnSendMessageW = fn (hwnd voidptr, msg u32, wparam u64, lparam i64) i64

const wm_seticon = u32(0x0080)
const icon_small = u64(0)
const icon_big = u64(1)
const image_icon = u32(1)
const lr_loadfromfile = u32(0x0010)
const lr_defaultsize = u32(0x0040)

// apply_window_icon sets both ICON_SMALL (title bar) and ICON_BIG (taskbar / Alt+Tab)
// on the live Win32 window matching window_title using assets/atlas.ico.
pub fn apply_window_icon(window_title string, ico_path string) bool {
	$if windows {
		if ico_path.len == 0 || !os.exists(ico_path) {
			return false
		}
		user32 := C.LoadLibraryA(c'user32.dll')
		if user32 == unsafe { nil } {
			return false
		}
		find_ptr := C.GetProcAddress(user32, c'FindWindowW')
		load_ptr := C.GetProcAddress(user32, c'LoadImageW')
		send_ptr := C.GetProcAddress(user32, c'SendMessageW')
		if find_ptr == unsafe { nil } || load_ptr == unsafe { nil } || send_ptr == unsafe { nil } {
			return false
		}
		find_fn := unsafe { FnFindWindowW(find_ptr) }
		load_fn := unsafe { FnLoadImageW(load_ptr) }
		send_fn := unsafe { FnSendMessageW(send_ptr) }

		wtitle := window_title.to_wide()
		hwnd := find_fn(unsafe { nil }, wtitle)
		if hwnd == unsafe { nil } {
			return false
		}
		wpath := ico_path.replace('/', '\\').to_wide()
		h_big := load_fn(unsafe { nil }, wpath, image_icon, 256, 256, lr_loadfromfile)
		h_small := load_fn(unsafe { nil }, wpath, image_icon, 32, 32, lr_loadfromfile | lr_defaultsize)
		if h_big != unsafe { nil } {
			send_fn(hwnd, wm_seticon, icon_big, i64(h_big))
		}
		if h_small != unsafe { nil } {
			send_fn(hwnd, wm_seticon, icon_small, i64(h_small))
		}
		return h_big != unsafe { nil } || h_small != unsafe { nil }
	} $else {
		return false
	}
}
