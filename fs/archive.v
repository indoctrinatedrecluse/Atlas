module fs

import os
import domain

// resolve_tar prefers Windows' bundled bsdtar (System32\tar.exe) over GNU tar
// from MSYS/Git-Bash PATH, which cannot handle Windows drive paths or -a zip writing.
pub fn resolve_tar() ?string {
	$if windows {
		if root := os.getenv_opt('SystemRoot') {
			sys_tar := os.join_path(root, 'System32', 'tar.exe')
			if os.exists(sys_tar) {
				return sys_tar
			}
		}
		if sys_tar := os.find_abs_path_of_executable('bsdtar') {
			return sys_tar
		}
	}
	if tar_bin := os.find_abs_path_of_executable('tar') {
		return tar_bin
	}
	return none
}

// ArchiveAdapter wraps bsdtar/libarchive (built into Windows 11, macOS, Linux)
// strictly via argument arrays — never shell string concatenation (§6, §7.2).
pub fn list_archive_entries(archive_path string, max_entries int) ![]domain.Entry {
	return list_archive_dir(archive_path, '', max_entries)
}

// list_archive_dir lists immediate children inside an archive at inner_prefix
// so users can browse .zip/.7z/.tar.gz archives like real folders.
pub fn list_archive_dir(archive_path string, inner_prefix string, max_entries int) ![]domain.Entry {
	if !os.exists(archive_path) {
		return error('archive not found: ${archive_path}')
	}
	tar_bin := resolve_tar() or { return error('tar (libarchive) not found on PATH') }
	mut proc := os.new_process(tar_bin)
	proc.create_no_window = true
	proc.set_args(['-tf', archive_path])
	proc.set_redirect_stdio()
	proc.run()
	raw := proc.stdout_slurp()
	err_txt := proc.stderr_slurp()
	proc.wait()
	proc.close()
	if proc.code != 0 && raw.trim_space().len == 0 {
		return error('archive list failed: ${err_txt.trim_space()}')
	}
	prefix := inner_prefix.replace('\\', '/').trim_left('/').trim_right('/')
	match_pfx := if prefix.len > 0 { '${prefix}/' } else { '' }
	limit := if max_entries > 0 { max_entries } else { 500 }
	mut seen := map[string]bool{}
	mut out := []domain.Entry{}
	norm_arc := archive_path.replace('\\', '/')

	for line in raw.split_into_lines() {
		clean := line.trim_space().replace('\\', '/').trim_left('/')
		if clean.len == 0 {
			continue
		}
		if match_pfx.len > 0 && !clean.starts_with(match_pfx) {
			continue
		}
		rest := if match_pfx.len > 0 { clean[match_pfx.len..] } else { clean }
		if rest.len == 0 {
			continue
		}
		is_dir := rest.ends_with('/') || rest.contains('/')
		seg := rest.all_before('/')
		if seg.len == 0 || seg in seen {
			continue
		}
		seen[seg] = true
		if out.len >= limit {
			break
		}
		inner_full := if match_pfx.len > 0 { '${match_pfx}${seg}' } else { seg }
		ext := if is_dir { '' } else { domain.file_ext(seg) }
		out << domain.Entry{
			provider_id: 'archive'
			path:        '${norm_arc}::${inner_full}'
			name:        seg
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
	tar_bin := resolve_tar() or { return error('tar (libarchive) not found on PATH') }
	mut proc := os.new_process(tar_bin)
	proc.create_no_window = true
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

// create_zip_archive compresses one or more files/folders into a .zip archive
// using bsdtar's native zip writer (-a) strictly via argument arrays.
pub fn create_zip_archive(base_dir string, rel_names []string, out_zip string) ! {
	if rel_names.len == 0 {
		return error('no items selected to zip')
	}
	tar_bin := resolve_tar() or { return error('tar (libarchive) not found on PATH') }
	mut args := ['-a', '-cf', out_zip, '-C', base_dir]
	for n in rel_names {
		args << n
	}
	mut proc := os.new_process(tar_bin)
	proc.create_no_window = true
	proc.set_args(args)
	proc.set_redirect_stdio()
	proc.run()
	err_txt := proc.stderr_slurp()
	proc.wait()
	proc.close()
	if proc.code != 0 {
		return error('zip creation failed: ${err_txt.trim_space()}')
	}
}

// archive_tool_summary reports which safe archive backends are available locally.
pub fn archive_tool_summary() string {
	mut tools := []string{}
	if _ := resolve_tar() {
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
