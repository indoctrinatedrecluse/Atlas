@[has_globals]
module fs

import os

$if windows {
	#flag -lshell32
	#flag -lkernel32

	struct AtlasShellExecInfo {
	mut:
		cb_size       u32
		f_mask        u32
		hwnd          voidptr
		lp_verb       &u16 = unsafe { nil }
		lp_file       &u16 = unsafe { nil }
		lp_parameters &u16 = unsafe { nil }
		lp_directory  &u16 = unsafe { nil }
		n_show        int
		h_inst_app    voidptr
		lp_id_list    voidptr
		lp_class      &u16 = unsafe { nil }
		hkey_class    voidptr
		dw_hot_key    u32
		h_icon        voidptr
		h_process     voidptr
	}

	type FnShellExecuteExW = fn (p_exec_info &AtlasShellExecInfo) int
	type FnSHEmptyRecycleBinW = fn (hwnd voidptr, root_path &u16, flags u32) int

	fn C.CloseHandle(h voidptr) int
}

__global g_shell32_init = false
__global g_shell_execute_ex_w = voidptr(unsafe { nil })
__global g_sh_empty_recycle_bin_w = voidptr(unsafe { nil })

fn ensure_shell32_procs() {
	$if windows {
		if !g_shell32_init {
			g_shell32_init = true
			s32 := C.LoadLibraryA(c'shell32.dll')
			if s32 != unsafe { nil } {
				g_shell_execute_ex_w = C.GetProcAddress(s32, c'ShellExecuteExW')
				g_sh_empty_recycle_bin_w = C.GetProcAddress(s32, c'SHEmptyRecycleBinW')
			}
		}
	}
}

fn call_shell_execute_ex(mut sei AtlasShellExecInfo) bool {
	$if windows {
		ensure_shell32_procs()
		if g_shell_execute_ex_w == unsafe { nil } {
			return false
		}
		f := unsafe { FnShellExecuteExW(g_shell_execute_ex_w) }
		return f(&sei) != 0
	}
	return false
}

// spawn_detached launches a helper without blocking the caller; a background
// thread waits for exit and closes the OS process/thread handles.
fn spawn_detached(exe string, args []string) {
	spawn fn [exe, args] () {
		mut p := os.new_process(exe)
		p.create_no_window = true
		p.set_args(args)
		p.run()
		p.wait()
		p.close()
	}()
}

// open_default_app opens a file/folder with the OS default handler (arg array only).
pub fn open_default_app(path string) !string {
	if !os.exists(path) {
		return error('path does not exist: ${path}')
	}
	$if windows {
		exp := os.find_abs_path_of_executable('explorer') or {
			return error('explorer.exe not found')
		}
		spawn_detached(exp, [path.replace('/', '\\')])
		return 'Opened ${os.file_name(path)}'
	} $else {
		return error('open_default_app not wired on this platform')
	}
}

// open_with_dialog opens the native Windows "Open With..." picker.
pub fn open_with_dialog(path string) !string {
	if !os.exists(path) {
		return error('path does not exist: ${path}')
	}
	$if windows {
		rdll := os.find_abs_path_of_executable('rundll32') or {
			return error('rundll32.exe not found')
		}
		spawn_detached(rdll, ['shell32.dll,OpenAs_RunDLL', path.replace('/', '\\')])
		return 'Opened "Open With..." for ${os.file_name(path)}'
	} $else {
		return error('open_with_dialog not supported on this platform')
	}
}

// show_properties_dialog opens the native Windows Properties sheet (Alt+Enter).
pub fn show_properties_dialog(path string) !string {
	if !os.exists(path) {
		return error('path does not exist: ${path}')
	}
	$if windows {
		mut sei := AtlasShellExecInfo{}
		sei.cb_size = u32(sizeof(AtlasShellExecInfo))
		sei.f_mask = u32(0x0000000C) // SEE_MASK_INVOKEIDLIST
		sei.lp_verb = 'properties'.to_wide()
		sei.lp_file = path.replace('/', '\\').to_wide()
		sei.n_show = 5 // SW_SHOW
		if !call_shell_execute_ex(mut sei) {
			return error('could not open Properties for ${os.file_name(path)}')
		}
		return 'Opened Properties for ${os.file_name(path)}'
	} $else {
		return error('show_properties_dialog not supported on this platform')
	}
}

// run_elevated launches a file/executable or elevated PowerShell via UAC (runas).
pub fn run_elevated(path string, is_dir bool) !string {
	$if windows {
		mut sei := AtlasShellExecInfo{}
		sei.cb_size = u32(sizeof(AtlasShellExecInfo))
		sei.f_mask = u32(0x00000040) // SEE_MASK_NOCLOSEPROCESS
		sei.lp_verb = 'runas'.to_wide()
		if is_dir || path.len == 0 {
			dir := if path.len > 0 { path.replace('/', '\\') } else { 'C:\\' }
			sei.lp_file = 'powershell.exe'.to_wide()
			sei.lp_parameters = '-NoExit -Command Set-Location -LiteralPath \'${dir.replace("'", "''")}\''.to_wide()
		} else {
			sei.lp_file = path.replace('/', '\\').to_wide()
		}
		sei.n_show = 1 // SW_SHOWNORMAL
		ok := call_shell_execute_ex(mut sei)
		if sei.h_process != unsafe { nil } {
			C.CloseHandle(sei.h_process)
		}
		if !ok {
			return error('elevation canceled or denied')
		}
		return if is_dir { 'Launched elevated PowerShell' } else { 'Launched elevated: ${os.file_name(path)}' }
	} $else {
		return error('run_elevated not supported on this platform')
	}
}

// create_symlink creates a symbolic link (uses Developer Mode unprivileged flag when allowed).
pub fn create_symlink(link_path string, target_path string, is_dir bool) !string {
	if os.exists(link_path) {
		return error('destination already exists: ${link_path}')
	}
	$if windows {
		// 0x1 = SYMBOLIC_LINK_FLAG_DIRECTORY, 0x2 = ALLOW_UNPRIVILEGED_CREATE
		mut flags := u32(0x2)
		if is_dir {
			flags |= 0x1
		}
		ok := C.CreateSymbolicLinkW(link_path.replace('/', '\\').to_wide(), target_path.replace('/', '\\').to_wide(), flags)
		if ok != 0 {
			return 'Created symlink ${os.file_name(link_path)} -> ${os.file_name(target_path)}'
		}
		// Try without unprivileged flag or report clearly
		flags_strict := if is_dir { u32(0x1) } else { u32(0) }
		if C.CreateSymbolicLinkW(link_path.replace('/', '\\').to_wide(), target_path.replace('/', '\\').to_wide(), flags_strict) != 0 {
			return 'Created symlink ${os.file_name(link_path)} -> ${os.file_name(target_path)}'
		}
		return error('symlink requires Admin or Developer Mode (try Junction for folders)')
	} $else {
		os.symlink(target_path, link_path)!
		return 'Created symlink ${os.file_name(link_path)}'
	}
}

// create_junction creates an NTFS directory junction (works without admin rights!).
pub fn create_junction(link_path string, target_path string) !string {
	if !os.is_dir(target_path) {
		return error('junction target must be a folder')
	}
	if os.exists(link_path) {
		return error('destination already exists: ${link_path}')
	}
	$if windows {
		cmd := os.find_abs_path_of_executable('cmd') or { return error('cmd.exe not found') }
		mut p := os.new_process(cmd)
		p.create_no_window = true
		p.set_args(['/c', 'mklink', '/J', link_path.replace('/', '\\'), target_path.replace('/', '\\')])
		p.set_redirect_stdio()
		p.run()
		err_out := p.stderr_slurp()
		_ = p.stdout_slurp()
		p.wait()
		code := p.code
		p.close()
		if code != 0 {
			err_txt := err_out.trim_space()
			return error(if err_txt.len > 0 { err_txt } else { 'mklink /J failed (${code})' })
		}
		return 'Created junction ${os.file_name(link_path)} -> ${os.file_name(target_path)}'
	} $else {
		return error('junctions are Windows-only')
	}
}

// empty_recycle_bin empties the Windows Recycle Bin silently after app-level confirmation.
pub fn empty_recycle_bin() !string {
	$if windows {
		ensure_shell32_procs()
		if g_sh_empty_recycle_bin_w == unsafe { nil } {
			return error('SHEmptyRecycleBinW unavailable')
		}
		empty_fn := unsafe { FnSHEmptyRecycleBinW(g_sh_empty_recycle_bin_w) }
		// SHERB_NOCONFIRMATION (1) | SHERB_NOPROGRESSUI (2) | SHERB_NOSOUND (4)
		hr := empty_fn(unsafe { nil }, unsafe { nil }, u32(0x7))
		if hr != 0 && hr != -2147418113 { // S_OK or E_UNEXPECTED (already empty)
			return error('Recycle Bin empty returned 0x${u32(hr):08x}')
		}
		return 'Recycle Bin emptied'
	} $else {
		return error('empty_recycle_bin not supported on this platform')
	}
}

// open_recycle_bin opens shell:RecycleBinFolder in Windows Explorer.
pub fn open_recycle_bin() !string {
	$if windows {
		mut sei := AtlasShellExecInfo{}
		sei.cb_size = u32(sizeof(AtlasShellExecInfo))
		sei.f_mask = 0
		sei.lp_file = 'explorer.exe'.to_wide()
		sei.lp_parameters = 'shell:RecycleBinFolder'.to_wide()
		sei.n_show = 1
		if !call_shell_execute_ex(mut sei) {
			return error('could not open Recycle Bin')
		}
		return 'Opened Recycle Bin'
	} $else {
		return error('Recycle Bin not supported on this platform')
	}
}

// reveal_in_explorer opens Windows Explorer highlighting the selected file or folder.
pub fn reveal_in_explorer(path string) !string {
	if !os.exists(path) {
		return error('path does not exist: ${path}')
	}
	$if windows {
		exp := os.find_abs_path_of_executable('explorer') or {
			return error('explorer.exe not found')
		}
		spawn_detached(exp, ['/select,${path.replace('/', '\\')}'])
		return 'Revealed ${os.file_name(path)} in Explorer'
	} $else {
		return error('reveal_in_explorer not supported on this platform')
	}
}

// open_in_vscode launches Visual Studio Code on the selected file or folder.
pub fn open_in_vscode(path string) !string {
	code_bin := os.find_abs_path_of_executable('code') or {
		return error('VS Code (`code`) not found on PATH')
	}
	spawn_detached(code_bin, [path.replace('/', '\\')])
	return 'Opened ${os.file_name(path)} in VS Code'
}

// open_external_url opens an https:// link in the user's default browser.
pub fn open_external_url(url string) !string {
	if !url.starts_with('https://') && !url.starts_with('http://') {
		return error('refusing to open non-http URL: ${url}')
	}
	$if windows {
		rdll := os.find_abs_path_of_executable('rundll32') or {
			return error('rundll32.exe not found')
		}
		spawn_detached(rdll, ['url.dll,FileProtocolHandler', url])
		return 'Opened ${url}'
	} $else {
		return error('open_external_url not supported on this platform')
	}
}

// detect_onedrive_dir returns the local OneDrive folder if configured and present.
pub fn detect_onedrive_dir() string {
	for env in ['OneDrive', 'OneDriveConsumer', 'OneDriveCommercial'] {
		v := os.getenv(env).trim_space().replace('\\', '/')
		if v.len > 0 && os.is_dir(v) {
			return v
		}
	}
	return ''
}

// probe_wsl_distros lists installed WSL distro names without hanging on stopped WSL.
pub fn probe_wsl_distros() []string {
	$if windows {
		wsl := os.find_abs_path_of_executable('wsl') or { return []string{} }
		mut p := os.new_process(wsl)
		p.create_no_window = true
		p.set_args(['-l', '-q'])
		p.set_redirect_stdio()
		p.run()
		out := p.stdout_slurp()
		p.wait()
		code := p.code
		p.close()
		if code != 0 || out.len == 0 {
			return []string{}
		}
		mut text := ''
		if out.contains('\x00') && out.len >= 2 {
			mut chars := []u16{cap: out.len / 2}
			mut i := 0
			for i + 1 < out.len {
				lo := u16(out[i])
				hi := u16(out[i + 1])
				chars << (lo | (hi << 8))
				i += 2
			}
			if chars.len > 0 {
				mut start := 0
				if chars[0] == u16(0xFEFF) {
					start = 1
				}
				if start < chars.len {
					text = unsafe { string_from_wide2(&chars[start], chars.len - start) }
				}
			}
		} else {
			text = out
		}
		if text.len == 0 || text.contains('\x00') {
			text = out.replace('\x00', '')
		}
		mut distros := []string{}
		for raw in text.split_into_lines() {
			name := raw.trim_space()
			if name.len > 0 && !name.contains('/') && !name.contains('\\') && !name.contains('\x00') && distros.len < 6 {
				distros << name
			}
		}
		return distros
	}
	return []string{}
}
