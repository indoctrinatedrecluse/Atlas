module fs

#include <windows.h>

type FnGetAsyncKeyState = fn (v_key int) i16

// click_modifiers reports whether Ctrl and Shift are held right now (Win32 only).
pub fn click_modifiers() (bool, bool) {
	$if windows {
		user32 := C.LoadLibraryA(c'user32.dll')
		if user32 != unsafe { nil } {
			p := C.GetProcAddress(user32, c'GetAsyncKeyState')
			if p != unsafe { nil } {
				get_key := unsafe { FnGetAsyncKeyState(p) }
				ctrl := unsafe { get_key(0x11) } < 0
				shift := unsafe { get_key(0x10) } < 0
				return ctrl, shift
			}
		}
	}
	return false, false
}
