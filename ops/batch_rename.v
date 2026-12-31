module ops

import domain
import os
import regex

pub struct BatchRenameRule {
pub mut:
	pattern       string = '{name}'
	find          string
	replace       string
	use_regex     bool
	case_mode     string = 'keep' // 'keep' | 'lower' | 'upper' | 'title'
	ext_only      bool
	counter_start int = 1
	counter_pad   int = 2
}

pub struct BatchRenamePreview {
pub:
	old_path  string
	old_name  string
	new_name  string
	changed   bool
	collision bool
}

fn title_case(s string) string {
	mut out := []u8{cap: s.len}
	mut cap_next := true
	for b in s.bytes() {
		if b == ` ` || b == `_` || b == `-` || b == `.` {
			out << b
			cap_next = true
		} else if cap_next && b >= `a` && b <= `z` {
			out << b - 32
			cap_next = false
		} else if !cap_next && b >= `A` && b <= `Z` {
			out << b + 32
		} else {
			out << b
			cap_next = false
		}
	}
	return out.bytestr()
}

fn apply_case(s string, mode string) string {
	return match mode {
		'lower' { s.to_lower() }
		'upper' { s.to_upper() }
		'title' { title_case(s) }
		else { s }
	}
}

fn format_counter(n int, pad int) string {
	s := n.str()
	if s.len >= pad {
		return s
	}
	return '0'.repeat(pad - s.len) + s
}

// batch_rule_error returns a human-readable message when the rule cannot be applied.
pub fn batch_rule_error(rule BatchRenameRule) string {
	if rule.use_regex && rule.find.len > 0 {
		_ := regex.regex_opt(rule.find) or {
			return 'Invalid regex: ${err.msg()}'
		}
	}
	return ''
}

fn invalid_filename(name string) bool {
	if name.len == 0 || name == '.' || name == '..' {
		return true
	}
	// Windows rejects trailing dots and spaces.
	if name.ends_with('.') || name.ends_with(' ') {
		return true
	}
	for bad in ['/', '\\', ':', '*', '?', '"', '<', '>', '|'] {
		if name.contains(bad) {
			return true
		}
	}
	// Windows reserved DOS device names (with or without extension).
	stem := name.all_before('.').trim_space().to_upper()
	if stem in ['CON', 'PRN', 'AUX', 'NUL', 'COM1', 'COM2', 'COM3', 'COM4', 'COM5', 'COM6', 'COM7',
		'COM8', 'COM9', 'LPT1', 'LPT2', 'LPT3', 'LPT4', 'LPT5', 'LPT6', 'LPT7', 'LPT8', 'LPT9'] {
		return true
	}
	return false
}

// preview_batch_rename computes deterministic before -> after names with collision detection.
pub fn preview_batch_rename(entries []domain.Entry, rule BatchRenameRule) []BatchRenamePreview {
	return preview_batch_rename_checked(entries, rule, false)
}

// preview_batch_rename_checked also flags targets that already exist on disk
// (ignoring paths that are themselves being renamed away by this batch).
pub fn preview_batch_rename_checked(entries []domain.Entry, rule BatchRenameRule, check_disk bool) []BatchRenamePreview {
	mut results := []BatchRenamePreview{cap: entries.len}
	mut seen := map[string]int{}
	pat := if rule.pattern.trim_space().len > 0 { rule.pattern } else { '{name}' }
	mut re := regex.RE{}
	mut re_ok := false
	if rule.use_regex && rule.find.len > 0 {
		re = regex.regex_opt(rule.find) or { regex.RE{} }
		re_ok = batch_rule_error(rule).len == 0
	}
	for i, e in entries {
		dot_idx := e.name.last_index('.') or { -1 }
		has_ext := e.kind != .dir && dot_idx > 0
		mut stem := if has_ext { e.name[..dot_idx] } else { e.name }
		mut ext := if has_ext { e.name[dot_idx..] } else { '' }
		num_str := format_counter(rule.counter_start + i, rule.counter_pad)
		mut next_stem := stem
		mut next_ext := ext

		if rule.ext_only {
			if rule.find.len > 0 {
				if rule.use_regex && re_ok {
					next_ext = re.replace(next_ext, rule.replace)
				} else {
					next_ext = next_ext.replace(rule.find, rule.replace)
				}
			}
			next_ext = apply_case(next_ext, rule.case_mode)
		} else {
			if pat.contains('{name}') || pat.contains('{n}') || pat.contains('{ext}') {
				raw_ext := if ext.starts_with('.') { ext[1..] } else { ext }
				rendered := pat
					.replace('{name}', stem)
					.replace('{n}', num_str)
					.replace('{ext}', raw_ext)
				if pat.contains('{ext}') {
					next_stem = rendered
					next_ext = ''
				} else {
					next_stem = rendered
				}
			} else if rule.find.len == 0 && rule.case_mode == 'keep' {
				next_stem = '${pat}_${num_str}'
			}
			if rule.find.len > 0 {
				if rule.use_regex && re_ok {
					next_stem = re.replace(next_stem, rule.replace)
				} else {
					next_stem = next_stem.replace(rule.find, rule.replace)
				}
			}
			next_stem = apply_case(next_stem, rule.case_mode)
			if rule.case_mode == 'lower' || rule.case_mode == 'upper' {
				next_ext = apply_case(next_ext, rule.case_mode)
			}
		}
		final_name := '${next_stem}${next_ext}'.trim_space()
		key := final_name.to_lower()
		seen[key] = (seen[key] or { 0 }) + 1
		results << BatchRenamePreview{
			old_path:  e.path
			old_name:  e.name
			new_name:  final_name
			changed:   final_name != e.name && !invalid_filename(final_name)
			collision: invalid_filename(final_name)
		}
	}
	mut moving := map[string]bool{}
	for r in results {
		if r.changed {
			moving[r.old_path.replace('\\', '/').to_lower()] = true
		}
	}
	for i := 0; i < results.len; i++ {
		mut collide := results[i].collision
		if (seen[results[i].new_name.to_lower()] or { 0 }) > 1 {
			collide = true
		}
		if check_disk && !collide && results[i].new_name.len > 0 {
			dir := domain.parent_path(results[i].old_path)
			dst := domain.normalize_join(dir, results[i].new_name)
			dst_key := dst.replace('\\', '/').to_lower()
			own_old := results[i].old_path.replace('\\', '/').to_lower()
			if dst_key != own_old && !moving[dst_key] && os.exists(dst) {
				collide = true
			}
		}
		if collide {
			results[i] = BatchRenamePreview{
				old_path:  results[i].old_path
				old_name:  results[i].old_name
				new_name:  results[i].new_name
				changed:   results[i].changed
				collision: true
			}
		}
	}
	return results
}
