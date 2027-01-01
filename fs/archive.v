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

fn is_windows_reserved_name(seg string) bool {
	base := seg.all_before('.').to_upper()
	if base in ['CON', 'PRN', 'AUX', 'NUL'] {
		return true
	}
	if base.len == 4 && (base.starts_with('COM') || base.starts_with('LPT')) {
		last := base[3]
		return last >= `1` && last <= `9`
	}
	return false
}

// validate_archive_entry_path enforces a strict extraction trust boundary:
// rejects control chars/newlines, absolute paths, Windows drive letters, UNC paths,
// NTFS ADS colons, trailing dots/spaces, reserved device names, and `..` traversal.
pub fn validate_archive_entry_path(raw string) !string {
	if raw.len == 0 {
		return error('empty archive entry path')
	}
	for ch in raw.bytes() {
		if ch < 0x20 || ch == 0x7f {
			return error('ambiguous control/newline character in archive entry')
		}
	}
	norm_entry := raw.replace('\\', '/')
	if norm_entry.starts_with('/') || norm_entry.starts_with('//') {
		return error('rejected absolute archive entry: ${raw}')
	}
	if norm_entry.contains(':') {
		return error('rejected colon-prefixed archive entry (drive/ADS): ${raw}')
	}
	trimmed := norm_entry.trim_right('/')
	for seg in trimmed.split('/') {
		if seg.len == 0 {
			continue
		}
		if seg == '..' {
			return error('rejected path-traversal archive entry: ${raw}')
		}
		if seg.ends_with(' ') || seg.ends_with('.') {
			return error('rejected trailing dot/space archive entry: ${raw}')
		}
		if is_windows_reserved_name(seg) {
			return error('rejected Windows reserved device name in archive entry: ${raw}')
		}
	}
	return trimmed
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
		// bsdtar on Windows/locales can omit owner/group columns; validate every
		// non-timestamp token so traversal in any earlier path token is caught.
		if parts.len < 2 {
			return error('malformed archive listing line: ${t}')
		}
		mut name_parts := []string{}
		mut saw_time := false
		for tok in parts[1..] {
			digits_only := tok.replace(':', '').bytes().all(it >= `0` && it <= `9`)
			if !saw_time && tok.contains(':') && digits_only && tok.len >= 4 && tok.len <= 5 {
				saw_time = true
				continue
			}
			v := validate_archive_entry_path(tok) or {
				return error('unsafe archive entry token "${tok}": ${err.msg()}')
			}
			if saw_time && v.len > 0 {
				name_parts << v
			} else if !saw_time && v.len > 0 {
				name_parts = [v]
			}
		}
		if name_parts.len == 0 {
			return error('malformed archive listing line: ${t}')
		}
		return validate_archive_entry_path(name_parts.join(' '))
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

// verify_staged_tree validates the actual extracted tree against the same trust
// boundary as the preflight listing (defends against archive swap TOCTOU races).
fn verify_staged_tree(dir string, rel_prefix string) ! {
	for name in os.ls(dir) or { return error('failed to read staging dir: ${err.msg()}') } {
		full := os.join_path(dir, name)
		rel := if rel_prefix.len > 0 { '${rel_prefix}/${name}' } else { name }
		_ = validate_archive_entry_path(rel) or {
			return error('unsafe extracted entry: ${err.msg()}')
		}
		if os.is_link(full) {
			return error('extracted archive unexpectedly contained symlink: ${rel}')
		}
		if os.is_dir(full) {
			verify_staged_tree(full, rel)!
		} else if !os.is_file(full) {
			return error('extracted archive contained non-regular entry: ${rel}')
		}
	}
}

struct MoveUndo {
mut:
	created_files []string
	created_dirs  []string
}

fn move_tree_into_ex(src_dir string, dst_dir string, mut undo MoveUndo) !int {
	if os.is_link(dst_dir) {
		return error('refusing to extract into symlink destination: ${dst_dir}')
	}
	if !os.is_dir(dst_dir) {
		os.mkdir_all(dst_dir)!
		undo.created_dirs << dst_dir
	}
	mut moved := 0
	for name in os.ls(src_dir) or { return error('failed to read staging dir: ${err.msg()}') } {
		sp := os.join_path(src_dir, name)
		dp := os.join_path(dst_dir, name)
		if os.is_link(sp) {
			return error('refusing to move symlink out of staging dir: ${name}')
		}
		if os.is_link(dp) {
			return error('refusing to overwrite pre-existing symlink at destination: ${dp}')
		}
		if os.is_dir(sp) {
			moved += move_tree_into_ex(sp, dp, mut undo)!
		} else {
			existed := os.exists(dp) || os.is_link(dp)
			if !replace_file_atomic(sp, dp) {
				return error('failed to commit extracted file ${name} -> ${dp}')
			}
			if !existed {
				undo.created_files << dp
			}
			moved++
		}
	}
	return moved
}

fn rollback_move_undo(mut undo MoveUndo) []string {
	mut issues := []string{}
	for i := undo.created_files.len - 1; i >= 0; i-- {
		p := undo.created_files[i]
		if os.exists(p) {
			os.rm(p) or { issues << '${p}: ${err.msg()}' }
		}
	}
	for i := undo.created_dirs.len - 1; i >= 0; i-- {
		d := undo.created_dirs[i]
		if os.is_dir(d) {
			os.rmdir(d) or {
				if os.ls(d) or { []string{} }.len > 0 {
					// non-empty dir left behind by failed rollback is worth reporting
					issues << '${d}: ${err.msg()}'
				}
			}
		}
	}
	return issues
}

fn move_tree_into(src_dir string, dst_dir string) !int {
	mut undo := MoveUndo{}
	moved := move_tree_into_ex(src_dir, dst_dir, mut undo) or {
		orig := err.msg()
		issues := rollback_move_undo(mut undo)
		if issues.len > 0 {
			return error('${orig} (rollback incomplete: ${issues.join('; ')})')
		}
		return error(orig)
	}
	return moved
}

fn cleanup_stage_dir(stage_dir string) string {
	if os.is_dir(stage_dir) {
		os.rmdir_all(stage_dir) or { return err.msg() }
	}
	return ''
}

fn archive_staging_cleanup(stage_dir string, snapshot string) string {
	mut issues := []string{}
	cl := cleanup_stage_dir(stage_dir)
	if cl.len > 0 {
		issues << 'stage: ${cl}'
	}
	if snapshot.len > 0 && os.exists(snapshot) {
		os.rm(snapshot) or { issues << 'snapshot: ${err.msg()}' }
	}
	if issues.len > 0 {
		return ' (staging cleanup failed: ${issues.join('; ')})'
	}
	return ''
}

// extract_archive safely validates and extracts an archive via a staging directory
// so traversal escapes, symlinks, hardlinks, and partial writes never pollute dst_dir.
pub fn extract_archive(archive_path string, dst_dir string) ! {
	_ = extract_archive_safe(archive_path, dst_dir)!
}

pub fn extract_archive_safe(archive_path string, dst_dir string) !int {
	if !os.is_file(archive_path) {
		return error('archive not found: ${archive_path}')
	}
	tar_bin := resolve_tar() or { return error('tar (libarchive) not found on PATH') }
	stage_parent := os.dir(dst_dir.trim_right('/').trim_right('\\'))
	stage_base := if stage_parent.len > 0 { stage_parent } else { dst_dir }
	if !os.is_dir(stage_base) {
		os.mkdir_all(stage_base) or { return error('failed to create staging parent: ${err.msg()}') }
	}
	stage_dir := domain.normalize_join(stage_base, '.__atlas_ext_${os.getpid()}_${time.now().unix_nano()}_${rand.hex(6)}')
	os.mkdir_all(stage_dir) or { return error('failed to create staging dir: ${err.msg()}') }
	// Snapshot the archive into a private file so preflight inspection and extraction
	// operate on the exact same immutable bytes even if the original path is swapped.
	snapshot := reserve_exclusive_temp_with_ext(stage_base, '.atlas_arc', '.snapshot') or {
		_ = cleanup_stage_dir(stage_dir)
		return error('failed to reserve archive snapshot: ${err.msg()}')
	}
	copy_file_resumable(archive_path, snapshot, '', fn (_ i64, _ i64) {}) or {
		msg := 'failed to snapshot archive for inspection: ${err.msg()}'
		return error('${msg}${archive_staging_cleanup(stage_dir, snapshot)}')
	}
	// 1. Pre-flight trust boundary inspection (rejects .., absolute paths, symlinks, hardlinks, devices).
	inspect_archive_safety(snapshot) or {
		return error('${err.msg()}${archive_staging_cleanup(stage_dir, snapshot)}')
	}

	mut proc := os.new_process(tar_bin)
	proc.create_no_window = true
	proc.set_args(['-xf', snapshot, '-C', stage_dir])
	proc.set_redirect_stdio()
	proc.run()
	err_txt := proc.stderr_slurp()
	proc.wait()
	code := proc.code
	proc.close()
	if code != 0 {
		msg := 'archive extraction failed: ${err_txt.trim_space()}'
		return error('${msg}${archive_staging_cleanup(stage_dir, snapshot)}')
	}
	// 2. Post-extract belt-and-suspenders containment checks.
	verify_no_symlinks_recursive(stage_dir) or {
		return error('${err.msg()}${archive_staging_cleanup(stage_dir, snapshot)}')
	}
	verify_staged_tree(stage_dir, '') or {
		return error('${err.msg()}${archive_staging_cleanup(stage_dir, snapshot)}')
	}
	// 3. Commit validated files into dst_dir cleanly (rolls back on failure).
	count := move_tree_into(stage_dir, dst_dir) or {
		return error('${err.msg()}${archive_staging_cleanup(stage_dir, snapshot)}')
	}
	cl := archive_staging_cleanup(stage_dir, snapshot)
	if cl.len > 0 {
		return error('extracted ${count} file(s) but staging cleanup failed${cl}')
	}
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
	// Reserve the final staging path exclusively (with .zip suffix so bsdtar -a picks ZIP).
	staged_zip := reserve_exclusive_temp_with_ext(out_dir, '.atlas_zip', '.zip')!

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
