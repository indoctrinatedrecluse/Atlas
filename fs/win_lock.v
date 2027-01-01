module fs

import os

const file_flag_delete_on_close = u32(0x04000000)

// OsFileLock holds an OS-level exclusive handle on a `.lock` file.
// On Windows, `dwShareMode = 0` prevents any other process from acquiring the
// same lock, and `FILE_FLAG_DELETE_ON_CLOSE` guarantees zero stale lock files
// even if the process terminates abruptly.
pub struct OsFileLock {
	handle voidptr
	path   string
}

// try_acquire_os_lock attempts a non-blocking exclusive OS lock at `lock_path`.
// Returns `none` if another process already holds the lock.
pub fn try_acquire_os_lock(lock_path string) ?OsFileLock {
	dir := os.dir(lock_path)
	if dir.len > 0 && !os.is_dir(dir) {
		return none
	}
	$if windows {
		win_path := lock_path.replace('/', '\\')
		h := C.CreateFileW(win_path.to_wide(), generic_write_flag, u32(0), unsafe { nil }, u32(4), file_attr_normal | file_flag_delete_on_close, unsafe { nil })
		if h == invalid_handle_ptr || h == unsafe { nil } {
			return none
		}
		return OsFileLock{
			handle: h
			path:   lock_path
		}
	} $else {
		if os.exists(lock_path) {
			return none
		}
		os.write_file(lock_path, '${os.getpid()}') or { return none }
		return OsFileLock{
			handle: unsafe { nil }
			path:   lock_path
		}
	}
}

// release closes the OS lock handle (automatically deleting the lock file on Windows).
pub fn (l OsFileLock) release() {
	$if windows {
		if l.handle != unsafe { nil } && l.handle != invalid_handle_ptr {
			C.CloseHandle(l.handle)
		}
	} $else {
		if l.path.len > 0 && os.exists(l.path) {
			os.rm(l.path) or {}
		}
	}
}
