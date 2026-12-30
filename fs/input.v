@[has_globals]
module fs

#include <windows.h>

type FnGetAsyncKeyState = fn (v_key int) i16

__global g_input_init = false
__global g_get_async_key_state = voidptr(unsafe { nil })

// click_modifiers reports whether Ctrl and Shift are held right now (Win32 only).
// The function pointer is resolved once to avoid repeated LoadLibraryA refcount bumps.
pub fn click_modifiers() (bool, bool) {
	$if windows {
		if !g_input_init {
			g_input_init = true
			user32 := C.LoadLibraryA(c'user32.dll')
			if user32 != unsafe { nil } {
				g_get_async_key_state = C.GetProcAddress(user32, c'GetAsyncKeyState')
			}
		}
		if g_get_async_key_state != unsafe { nil } {
			get_key := unsafe { FnGetAsyncKeyState(g_get_async_key_state) }
			ctrl := unsafe { get_key(0x11) } < 0
			shift := unsafe { get_key(0x10) } < 0
			return ctrl, shift
		}
	}
	return false, false
}
