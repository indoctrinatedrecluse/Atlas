module fs

import os

// open_terminal_at launches Windows Terminal (wt.exe) or PowerShell in the target directory
// using argument arrays only — never shell concatenation (§6).
pub fn open_terminal_at(dir string) !string {
	target := if os.is_dir(dir) { dir } else { os.dir(dir) }
	$if windows {
		if wt := os.find_abs_path_of_executable('wt') {
			mut p := os.new_process(wt)
			p.set_args(['-d', target])
			p.run()
			return 'Launched Windows Terminal at ${target}'
		}
		if ps := os.find_abs_path_of_executable('powershell') {
			mut p := os.new_process(ps)
			p.set_args(['-NoExit', '-Command', "Set-Location -LiteralPath '${target.replace("'", "''")}'"])
			p.run()
			return 'Launched PowerShell at ${target}'
		}
		return error('no supported terminal found on PATH')
	} $else {
		return error('external terminal launch not yet wired on this platform')
	}
}
