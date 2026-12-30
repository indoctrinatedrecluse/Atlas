module fs

import os

// find_terminal resolves the best available Windows terminal in order:
// 1. Windows Terminal (wt.exe)
// 2. Legacy Windows PowerShell (PATH or explicit System32 path)
// 3. Command Prompt (cmd.exe)
pub fn find_terminal() !(string, string) {
	$if windows {
		if wt := os.find_abs_path_of_executable('wt') {
			return wt, 'Windows Terminal'
		}
		if ps := os.find_abs_path_of_executable('powershell') {
			return ps, 'PowerShell'
		}
		sys_root := os.getenv_opt('SystemRoot') or { 'C:\\Windows' }
		legacy_ps := os.join_path(sys_root, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe')
		if os.exists(legacy_ps) {
			return legacy_ps, 'PowerShell'
		}
		if cmd := os.find_abs_path_of_executable('cmd') {
			return cmd, 'Command Prompt'
		}
		legacy_cmd := os.join_path(sys_root, 'System32', 'cmd.exe')
		if os.exists(legacy_cmd) {
			return legacy_cmd, 'Command Prompt'
		}
		return error('no supported terminal found')
	} $else {
		return error('external terminal launch not yet wired on this platform')
	}
}

// open_terminal_at launches Windows Terminal (if installed), otherwise legacy Windows
// PowerShell (checking both PATH and System32), and finally cmd.exe as a last resort.
// Uses argument arrays only — never shell concatenation (§6).
pub fn open_terminal_at(dir string) !string {
	raw := if os.is_dir(dir) { dir } else { os.dir(dir) }
	target := raw.replace('/', '\\')
	$if windows {
		bin, label := find_terminal()!
		mut p := os.new_process(bin)
		match label {
			'Windows Terminal' {
				// Avoid trailing-backslash quote edge case on drive roots like C:\
				safe_dir := if target.len == 3 && target[1] == `:` && target[2] == `\\` {
					'${target}.'
				} else {
					target.trim_right('\\')
				}
				p.set_args(['-d', safe_dir])
			}
			'PowerShell' {
				p.set_args(['-NoExit', '-Command', "Set-Location -LiteralPath '${target.replace("'", "''")}'"])
			}
			else {
				// Command Prompt fallback
				p.set_args(['/K', 'cd', '/d', target])
			}
		}
		p.run()
		return 'Launched ${label} at ${target}'
	} $else {
		return error('external terminal launch not yet wired on this platform')
	}
}
