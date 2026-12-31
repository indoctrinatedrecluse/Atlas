module fs

import os
import domain

pub struct EverythingStatus {
pub:
	available bool
	exe_path  string
	message   string
}

// probe_everything detects voidtools Everything CLI (es.exe) for sub-5 ms
// system-wide NTFS filename search without crawling drives.
pub fn probe_everything() EverythingStatus {
	$if windows {
		if es := os.find_abs_path_of_executable('es') {
			return EverythingStatus{
				available: true
				exe_path:  es
				message:   'Everything CLI ready (${es})'
			}
		}
		candidates := [
			'C:\\Program Files\\Everything\\es.exe',
			'C:\\Program Files (x86)\\Everything\\es.exe',
		]
		for c in candidates {
			if os.exists(c) {
				return EverythingStatus{
					available: true
					exe_path:  c
					message:   'Everything CLI ready (${c})'
				}
			}
		}
	}
	return EverythingStatus{
		available: false
		message:   'Everything CLI (es.exe) not found — using SQLite FTS5.'
	}
}

// search_everything queries Everything via safe arg arrays (no shell concatenation)
// and returns up to `limit` real domain.Entry matches across all indexed drives.
pub fn search_everything(status EverythingStatus, query string, limit int) ![]domain.Entry {
	return search_everything_scoped(status, query, '', limit)
}

// search_everything_scoped restricts results directly inside Everything via `-path`
// so global hits outside the scope folder never crowd out matching files.
pub fn search_everything_scoped(status EverythingStatus, query string, scope_root string, limit int) ![]domain.Entry {
	if !status.available || status.exe_path.len == 0 {
		return error('Everything CLI is not installed')
	}
	q := query.trim_space()
	if q.len == 0 {
		return []domain.Entry{}
	}
	max_n := if limit > 0 { limit } else { 80 }
	mut args := ['-n', max_n.str()]
	scope := scope_root.trim_space()
	if scope.len > 0 {
		win_scope := scope.replace('/', '\\').trim_right('\\')
		args << ['-path', if win_scope.len == 2 && win_scope[1] == `:` { '${win_scope}\\' } else { win_scope }]
	}
	args << q
	mut p := os.new_process(status.exe_path)
	p.create_no_window = true
	p.set_args(args)
	p.set_redirect_stdio()
	p.run()
	out := p.stdout_slurp()
	err_out := p.stderr_slurp()
	p.wait()
	p.close()
	if p.code != 0 {
		msg := if err_out.trim_space().len > 0 { err_out.trim_space() } else { 'Everything IPC unavailable (is Everything running?)' }
		return error(msg)
	}
	mut hits := []domain.Entry{}
	for raw_line in out.split_into_lines() {
		clean := raw_line.trim_space().replace('\\', '/')
		if clean.len == 0 {
			continue
		}
		is_dir := os.is_dir(clean)
		name := clean.all_after_last('/')
		ext := if is_dir { '' } else { domain.file_ext(name) }
		hits << domain.Entry{
			provider_id: 'local'
			path:        clean
			name:        if name.len > 0 { name } else { clean }
			kind:        if is_dir {
				domain.EntryKind.dir
			} else if domain.is_archive_ext(ext) {
				domain.EntryKind.archive
			} else {
				domain.EntryKind.file
			}
			size:        if is_dir { i64(0) } else { i64(os.file_size(clean)) }
			modified:    os.file_last_mod_unix(clean)
			extension:   ext
			hidden:      name.starts_with('.')
		}
	}
	return hits
}
