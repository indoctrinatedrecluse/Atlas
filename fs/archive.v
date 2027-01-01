module fs

import os
import rand
import time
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

// validate_archive_entry_path enforces a strict extraction trust boundary:
// rejects control chars/newlines, absolute paths, Windows drive letters, UNC paths,
// and any `..` path-traversal segment.
pub fn validate_archive_entry_path(raw string) !string {
	if raw.len == 0 {
		return error('empty archive entry path')
	}
	for ch in raw.bytes() {
		if ch == 0 || ch == `\n` || ch == `\r` {
			return error('ambiguous control/newline character in archive entry')
		}
	}
	norm_entry := raw.replace('\\', '/')
	if norm_entry.starts_with('/') || norm_entry.starts_with('//') {
		return error('rejected absolute archive entry: ${raw}')
	}
	if norm_entry.len >= 2 && norm_entry[1] == `:` {
		return error('rejected drive-prefixed archive entry: ${raw}')
	}
	for seg in norm_entry.split('/') {
		if seg == '..' {
			return error('rejected path-traversal archive entry: ${raw}')
		}
	}
	return norm_entry.trim_right('/')
}

// inspect_archive_verbose_line checks one `tar -tvf` line for unsafe entry types
// (symlinks, hardlinks, devices, FIFOs) and returns the validated relative path.
pub fn inspect_archive_verbose_line(line string) !string {
	t := line.trim_space()
	if t.len == 0 {
		return ''
	}
	// First byte in bsdtar/GNU tar -tvf output is the entry type:
	// '-' regular file, 'd' directory, 'l' symlink, 'h' hardlink, 'c'/'b' device, 'p' FIFO.
	kind := t[0]
	match kind {
		`l` { return error('rejected symlink entry in archive: ${t}') }
		`h` { return error('rejected hardlink entry in archive: ${t}') }
		`c`, `b`, `p` { return error('rejected special device/FIFO entry in archive: ${t}') }
		`-`, `d` {}
		else {
			return error('rejected unsupported archive entry type (${kind.ascii_str()}): ${t}')
		}
	}
	// Strip arrow targets if present (defensive) and locate the path column (field 9+ or after timestamp).
	mut parts := t.fields()
	if parts.len < 9 {
		// bsdtar on Windows sometimes prints 8+ fields depending on locale; grab last non-empty token.
		if parts.len < 2 {
			return error('malformed archive listing line: ${t}')
		}
		return validate_archive_entry_path(parts[parts.len - 1])
	}
	path_guess := parts[8..].join(' ')
	return validate_archive_entry_path(path_guess)
}

// inspect_archive_safety validates all entries in an archive BEFORE extraction.
pub fn inspect_archive_safety(archive_path string) ![]string {
	if !os.exists(archive_path) {
		return error('archive not found: ${archive_path}')
	}
	tar_bin := resolve_tar() or { return error('tar (libarchive) not found on PATH') }
	mut proc := os.new_process(tar_bin)
	proc.create_no_window = true
	proc.set_args(['-tvf', archive_path])
	proc.set_redirect_stdio()
	proc.run()
	raw := proc.stdout_slurp()
	err_txt := proc.stderr_slurp()
	proc.wait()
	proc.close()
	if proc.code != 0 && raw.trim_space().len == 0 {
		return error('archive inspection failed: ${err_txt.trim_space()}')
	}
	mut entries := []string{}
	for line in raw.split_into_lines() {
		rel := inspect_archive_verbose_line(line)!
		if rel.len > 0 {
			entries << rel
		}
	}
	return entries
}

// ArchiveAdapter wraps bsdtar/libarchive strictly via argument arrays (§6, §7.2).
pub fn list_archive_entries(archive_path string, max_entries int) ![]domain.Entry {
	return list_archive_dir(archive_path, '', max_entries)
}

// list_archive_dir lists immediate children inside an archive at inner_prefix.
// Entries containing ambiguous newlines or traversal segments are skipped cleanly.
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
		clean := validate_archive_entry_path(line.trim_space()) or { continue }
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
		is_dir := line.trim_space().ends_with('/') || rest.contains('/')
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

fn verify_no_symlinks_recursive(dir string) ! {
	entries := os.ls(dir) or { return }
	for name in entries {
		full := os.join_path(dir, name)
		if os.is_link(full) {
			return error('extracted archive unexpectedly contained symlink: ${name}')
		}
		if os.is_dir(full) {
			verify_no_symlinks_recursive(full)!
		}
	}
}

fn move_tree_into(src_dir string, dst_dir string) !int {
	if !os.is_dir(dst_dir) {
		os.mkdir_all(dst_dir)!
	}
	mut moved := 0
	for name in os.ls(src_dir) or { return error('failed to read staging dir: ${err.msg()}') } {
		sp := os.join_path(src_dir, name)
		dp := os.join_path(dst_dir, name)
		if os.is_dir(sp) && !os.is_link(sp) {
			moved += move_tree_into(sp, dp)!
		} else {
			if !replace_file_atomic(sp, dp) {
				return error('failed to commit extracted file ${name} -> ${dp}')
			}
			moved++
		}
	}
	return moved
}

// extract_archive safely validates and extracts an archive via a staging directory
// so traversal escapes, symlinks, hardlinks, and partial writes never pollute dst_dir.
pub fn extract_archive(archive_path string, dst_dir string) ! {
	_ = extract_archive_safe(archive_path, dst_dir)!
}

pub fn extract_archive_safe(archive_path string, dst_dir string) !int {
	// 1. Pre-flight trust boundary inspection (rejects .., absolute paths, symlinks, hardlinks, devices).
	_ = inspect_archive_safety(archive_path)!
	if !os.is_dir(dst_dir) {
		os.mkdir_all(dst_dir)!
	}
	tar_bin := resolve_tar() or { return error('tar (libarchive) not found on PATH') }
	stage_parent := os.dir(dst_dir.trim_right('/').trim_right('\\'))
	stage_dir := domain.normalize_join(if stage_parent.len > 0 { stage_parent } else { dst_dir }, '.__atlas_ext_${os.getpid()}_${time.now().unix_nano()}_${rand.hex(6)}')
	os.mkdir_all(stage_dir)!
	mut cleanup_ok := true
	mut cleanup_err := ''
	defer {
		if os.is_dir(stage_dir) {
			os.rmdir_all(stage_dir) or {
				cleanup_ok = false
				cleanup_err = err.msg()
			}
		}
	}

	mut proc := os.new_process(tar_bin)
	proc.create_no_window = true
	proc.set_args(['-xf', archive_path, '-C', stage_dir])
	proc.set_redirect_stdio()
	proc.run()
	err_txt := proc.stderr_slurp()
	proc.wait()
	proc.close()
	if proc.code != 0 {
		msg := 'archive extraction failed: ${err_txt.trim_space()}'
		if !cleanup_ok {
			return error('${msg} (cleanup failed: ${cleanup_err})')
		}
		return error(msg)
	}
	// 2. Post-extract belt-and-suspenders symlink check.
	verify_no_symlinks_recursive(stage_dir) or {
		msg := err.msg()
		if !cleanup_ok {
			return error('${msg} (cleanup failed: ${cleanup_err})')
		}
		return error(msg)
	}
	// 3. Commit validated files into dst_dir cleanly.
	count := move_tree_into(stage_dir, dst_dir)!
	return count
}

// create_zip_archive compresses one or more files/folders into a staged temporary archive
// and atomically commits ONLY after tar succeeds (power cuts never corrupt an existing .zip).
pub fn create_zip_archive(base_dir string, rel_names []string, out_zip string) ! {
	if rel_names.len == 0 {
		return error('no items selected to zip')
	}
	tar_bin := resolve_tar() or { return error('tar (libarchive) not found on PATH') }
	out_dir := os.dir(out_zip)
	tmp_zip := reserve_exclusive_temp(out_dir, '.atlas_zip')!
	// bsdtar -a detects format from file extension — give the staging file a .zip suffix.
	staged_zip := '${tmp_zip}.zip'
	os.rm(tmp_zip) or {}

	mut args := ['-a', '-cf', staged_zip, '-C', base_dir]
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
		os.rm(staged_zip) or {}
		return error('zip creation failed: ${err_txt.trim_space()}')
	}
	if !os.exists(staged_zip) || os.file_size(staged_zip) == 0 {
		os.rm(staged_zip) or {}
		return error('zip creation produced empty archive')
	}
	if !replace_file_atomic(staged_zip, out_zip) {
		os.rm(staged_zip) or {}
		return error('failed to commit archive ${out_zip}')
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
