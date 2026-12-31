module fs

import os

// open_default_app opens a file/folder with the OS default handler (arg array only).
pub fn open_default_app(path string) !string {
	if !os.exists(path) {
		return error('path does not exist: ${path}')
	}
	$if windows {
		exp := os.find_abs_path_of_executable('explorer') or {
			return error('explorer.exe not found')
		}
		mut p := os.new_process(exp)
		p.create_no_window = true
		p.set_args([path.replace('/', '\\')])
		p.run()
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
		mut p := os.new_process(rdll)
		p.create_no_window = true
		p.set_args(['shell32.dll,OpenAs_RunDLL', path.replace('/', '\\')])
		p.run()
		return 'Opened "Open With..." for ${os.file_name(path)}'
	} $else {
		return error('open_with_dialog not supported on this platform')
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
		mut p := os.new_process(exp)
		p.create_no_window = true
		p.set_args(['/select,${path.replace('/', '\\')}'])
		p.run()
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
	mut p := os.new_process(code_bin)
	p.create_no_window = true
	p.set_args([path.replace('/', '\\')])
	p.run()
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
		mut p := os.new_process(rdll)
		p.create_no_window = true
		p.set_args(['url.dll,FileProtocolHandler', url])
		p.run()
		return 'Opened ${url}'
	} $else {
		return error('open_external_url not supported on this platform')
	}
}
