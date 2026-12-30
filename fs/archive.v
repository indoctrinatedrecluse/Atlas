module fs

import os
import domain

// ArchiveAdapter wraps bsdtar/libarchive (built into Windows 11, macOS, Linux)
// strictly via argument arrays — never shell string concatenation (§6, §7.2).
pub fn list_archive_entries(archive_path string, max_entries int) ![]domain.Entry {
	if !os.exists(archive_path) {
		return error('archive not found: ${archive_path}')
	}
	tar_bin := os.find_abs_path_of_executable('tar') or {
		return error('tar (libarchive) not found on PATH')
	}
	mut proc := os.new_process(tar_bin)
	proc.set_args(['-tf', archive_path])
	proc.set_redirect_stdio()
	proc.run()
	mut raw := ''
	for proc.is_alive() {
		raw += proc.stdout_slurp()
	}
	raw += proc.stdout_slurp()
	err_txt := proc.stderr_slurp()
	proc.wait()
	proc.close()
	if proc.code != 0 && raw.trim_space().len == 0 {
		return error('archive list failed: ${err_txt.trim_space()}')
	}
	limit := if max_entries > 0 { max_entries } else { 500 }
	mut out := []domain.Entry{}
	for line in raw.split_into_lines() {
		clean := line.trim_space().replace('\\', '/')
		if clean.len == 0 {
			continue
		}
		if out.len >= limit {
			break
		}
		is_dir := clean.ends_with('/')
		trimmed := clean.trim_right('/')
		name := trimmed.all_after_last('/')
		ext := if is_dir { '' } else { domain.file_ext(name) }
		out << domain.Entry{
			provider_id: 'archive'
			path:        '${archive_path}::${trimmed}'
			name:        name
			kind:        if is_dir { domain.EntryKind.dir } else { domain.EntryKind.file }
			extension:   ext
			tags:        ['archive']
		}
	}
	return out
}

// extract_archive safely extracts an archive into dst_dir using argument arrays.
pub fn extract_archive(archive_path string, dst_dir string) ! {
	if !os.exists(archive_path) {
		return error('archive not found: ${archive_path}')
	}
	if !os.is_dir(dst_dir) {
		os.mkdir_all(dst_dir)!
	}
	tar_bin := os.find_abs_path_of_executable('tar') or {
		return error('tar (libarchive) not found on PATH')
	}
	mut proc := os.new_process(tar_bin)
	proc.set_args(['-xf', archive_path, '-C', dst_dir])
	proc.set_redirect_stdio()
	proc.run()
	err_txt := proc.stderr_slurp()
	proc.wait()
	proc.close()
	if proc.code != 0 {
		return error('archive extraction failed: ${err_txt.trim_space()}')
	}
}

// archive_tool_summary reports which safe archive backends are available locally.
pub fn archive_tool_summary() string {
	mut tools := []string{}
	if _ := os.find_abs_path_of_executable('tar') {
		tools << 'tar (libarchive)'
	}
	if _ := os.find_abs_path_of_executable('7z') {
		tools << '7-Zip'
	}
	if tools.len == 0 {
		return 'No archive backend detected'
	}
	return tools.join(' · ')
}
