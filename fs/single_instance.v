module fs

import os

$if windows {
	#flag -lkernel32

	fn C.CreateMutexW(attrs voidptr, initial_owner int, name &u16) voidptr
	fn C.GetLastError() u32
}

const error_already_exists = u32(183)

// single_instance_inbox_path returns the IPC file used to pass folder args to a running ATLAS.
pub fn single_instance_inbox_path() string {
	base := os.join_path(os.getwd(), '.atlas')
	appdata := os.getenv('APPDATA').trim_space()
	dir := if appdata.len > 0 { os.join_path(appdata, 'ATLAS') } else { base }
	return os.join_path(dir, 'open_inbox.txt')
}

// acquire_single_instance returns true if this process is the primary ATLAS instance.
// If another instance is already running, it forwards `arg_path` (if any) via the inbox file.
pub fn acquire_single_instance(arg_path string) bool {
	$if windows {
		h := C.CreateMutexW(unsafe { nil }, 0, 'Local\\ATLAS_FileManager_SingleInstance'.to_wide())
		if h != unsafe { nil } && C.GetLastError() == error_already_exists {
			if arg_path.len > 0 {
				inbox := single_instance_inbox_path()
				dir := os.dir(inbox)
				if !os.is_dir(dir) {
					os.mkdir_all(dir) or {}
				}
				mut f := os.open_append(inbox) or { return false }
				f.writeln(arg_path.replace('\\', '/')) or {}
				f.close()
			}
			return false
		}
	}
	return true
}

// drain_single_instance_inbox consumes any paths forwarded by secondary ATLAS launches.
pub fn drain_single_instance_inbox() []string {
	inbox := single_instance_inbox_path()
	if !os.exists(inbox) {
		return []string{}
	}
	raw := os.read_file(inbox) or { return []string{} }
	os.rm(inbox) or {}
	mut paths := []string{}
	for line in raw.split_into_lines() {
		p := line.trim_space()
		if p.len > 0 {
			paths << p
		}
	}
	return paths
}
