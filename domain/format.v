module domain

import os

// format_bytes formats byte counts with IEC units for crisp technical readouts.
pub fn format_bytes(bytes i64) string {
	if bytes < 0 {
		return '—'
	}
	if bytes < 1024 {
		return '${bytes} B'
	}
	units := ['KB', 'MB', 'GB', 'TB', 'PB']
	mut val := f64(bytes)
	mut idx := -1
	for val >= 1024.0 && idx < units.len - 1 {
		val /= 1024.0
		idx++
	}
	if val >= 100.0 {
		return '${val:.0f} ${units[idx]}'
	}
	if val >= 10.0 {
		return '${val:.1f} ${units[idx]}'
	}
	return '${val:.2f} ${units[idx]}'
}

// file_ext returns the lowercase extension without the leading dot.
pub fn file_ext(name string) string {
	dot := name.last_index('.') or { return '' }
	if dot == 0 || dot >= name.len - 1 {
		return ''
	}
	return name[dot + 1..].to_lower()
}

// kind_badge returns a compact monospaced type tag for list rows.
pub fn kind_badge(e Entry) string {
	return match e.kind {
		.dir { 'DIR' }
		.symlink { 'LNK' }
		.archive { 'ARC' }
		.file {
			if e.extension.len > 0 {
				ext := e.extension.to_upper()
				if ext.len > 4 { ext[..4] } else { ext }
			} else {
				'FILE'
			}
		}
	}
}

// asset_category maps extensions to ATLAS's semantic accent categories (§2.2).
pub fn asset_category(e Entry) string {
	if e.kind == .dir {
		return 'dir'
	}
	if e.kind == .symlink {
		return 'link'
	}
	if e.kind == .archive {
		return 'archive'
	}
	return match e.extension {
		'png', 'jpg', 'jpeg', 'webp', 'exr', 'hdr', 'svg', 'psd', 'tga', 'bmp', 'gif', 'mp4', 'mkv', 'mov', 'wav', 'flac', 'mp3', 'ogg', 'glb', 'gltf', 'obj', 'fbx' {
			'media'
		}
		'v', 'vml', 'c', 'h', 'cpp', 'rs', 'go', 'py', 'ts', 'js', 'json', 'toml', 'yaml', 'yml', 'sql', 'sh', 'ps1', 'md', 'txt', 'css', 'html' {
			'code'
		}
		'zip', '7z', 'tar', 'gz', 'rar', 'xz', 'iso' {
			'archive'
		}
		'exe', 'dll', 'bin', 'lib', 'so' {
			'binary'
		}
		'sys', 'dmp', 'tmp', 'log', 'dat' {
			'system'
		}
		else {
			'other'
		}
	}
}

// sort_entries always keeps directories grouped ahead of files.
pub fn sort_entries(entries []Entry, field SortField, dir SortDir) []Entry {
	mut out := entries.clone()
	sort_entries_in_place(mut out, field, dir)
	return out
}

// sort_entries_in_place sorts an owned slice without cloning it first.
pub fn sort_entries_in_place(mut entries []Entry, field SortField, dir SortDir) {
	sort_entries_with_options(mut entries, field, dir, true)
}

fn entry_sort_label(e &Entry) string {
	return if e.display_name.len > 0 { e.display_name.to_lower() } else { e.name.to_lower() }
}

// sort_entries_with_options supports toggling folders-first grouping plus ext/count sorts.
pub fn sort_entries_with_options(mut entries []Entry, field SortField, dir SortDir, folders_first bool) {
	entries.sort_with_compare(fn [field, dir, folders_first] (a &Entry, b &Entry) int {
		if folders_first {
			a_dir := a.kind == .dir
			b_dir := b.kind == .dir
			if a_dir != b_dir {
				return if a_dir { -1 } else { 1 }
			}
		}
		mut cmp := 0
		match field {
			.name {
				al := entry_sort_label(a)
				bl := entry_sort_label(b)
				cmp = if al < bl { -1 } else if al > bl { 1 } else { 0 }
			}
			.size {
				cmp = if a.size < b.size { -1 } else if a.size > b.size { 1 } else { 0 }
			}
			.modified {
				cmp = if a.modified < b.modified { -1 } else if a.modified > b.modified { 1 } else { 0 }
			}
			.kind {
				ak := kind_badge(*a)
				bk := kind_badge(*b)
				cmp = if ak < bk { -1 } else if ak > bk { 1 } else { 0 }
			}
			.ext {
				ae := if a.kind == .dir { '' } else { a.extension.to_lower() }
				be := if b.kind == .dir { '' } else { b.extension.to_lower() }
				cmp = if ae < be { -1 } else if ae > be { 1 } else { 0 }
			}
			.count {
				cmp = if a.item_count < b.item_count { -1 } else if a.item_count > b.item_count { 1 } else { 0 }
			}
		}
		if cmp == 0 {
			al := entry_sort_label(a)
			bl := entry_sort_label(b)
			cmp = if al < bl { -1 } else if al > bl { 1 } else { 0 }
		}
		return if dir == .asc { cmp } else { -cmp }
	})
}

// glob_match performs simple case-insensitive * and ? glob matching for pattern selection.
pub fn glob_match(pattern string, text string) bool {
	p := pattern.to_lower()
	t := text.to_lower()
	if p.len == 0 || p == '*' {
		return true
	}
	mut pi := 0
	mut ti := 0
	mut star := -1
	mut match_i := 0
	for ti < t.len {
		if pi < p.len && (p[pi] == `?` || p[pi] == t[ti]) {
			pi++
			ti++
		} else if pi < p.len && p[pi] == `*` {
			star = pi
			match_i = ti
			pi++
		} else if star != -1 {
			pi = star + 1
			match_i++
			ti = match_i
		} else {
			return false
		}
	}
	for pi < p.len && p[pi] == `*` {
		pi++
	}
	return pi == p.len
}

// breadcrumbs splits a path into navigable (label, full_path) segments.
pub struct Breadcrumb {
pub:
	label string
	path  string
}

pub fn breadcrumbs(raw_path string) []Breadcrumb {
	norm := raw_path.replace('\\', '/').trim_right('/')
	if norm.len == 0 {
		return [Breadcrumb{ label: '/', path: '/' }]
	}
	// Windows drive root like "C:" or "D:/Dev"
	parts := norm.split('/').filter(it.len > 0)
	mut out := []Breadcrumb{}
	mut acc := ''
	for i, part in parts {
		if i == 0 && part.ends_with(':') {
			acc = '${part}/'
			out << Breadcrumb{ label: part, path: acc }
		} else if i == 0 && norm.starts_with('/') {
			acc = '/${part}'
			out << Breadcrumb{ label: part, path: acc }
		} else if acc.ends_with('/') {
			acc = '${acc}${part}'
			out << Breadcrumb{ label: part, path: acc }
		} else {
			acc = '${acc}/${part}'
			out << Breadcrumb{ label: part, path: acc }
		}
	}
	if out.len == 0 {
		out << Breadcrumb{ label: norm, path: norm }
	}
	return out
}

// parent_path returns the parent directory for a normalized virtual or local path.
pub fn parent_path(raw_path string) string {
	norm := raw_path.replace('\\', '/').trim_right('/')
	if norm.len == 0 || norm == '/' {
		return '/'
	}
	if norm.len == 2 && norm[1] == `:` {
		return '${norm}/'
	}
	p := os.dir(norm).replace('\\', '/')
	if p == '.' || p.len == 0 {
		return norm
	}
	if p.len == 2 && p[1] == `:` {
		return '${p}/'
	}
	return p
}

// normalize_join joins a directory and child name using forward slashes cleanly.
pub fn normalize_join(base string, name string) string {
	clean_base := base.replace('\\', '/').trim_right('/')
	clean_name := name.replace('\\', '/').trim_left('/')
	if clean_base.len == 0 {
		return '/${clean_name}'
	}
	return '${clean_base}/${clean_name}'
}

// asset_stem strips common PBR/variant suffixes (e.g. wall_normal.png -> wall)
// for deterministic Graph mode grouping.
pub fn asset_stem(name string) string {
	ext := file_ext(name)
	base := if ext.len > 0 { name[..name.len - ext.len - 1] } else { name }
	lower := base.to_lower()
	suffixes := ['_normal', '_norm', '_roughness', '_rough', '_specular', '_spec', '_albedo',
		'_diffuse', '_diff', '_emissive', '_emit', '_ao', '_metallic', '_metal', '_height',
		'_mask', '_backup', '_copy', '_final', '_v1', '_v2', '_v3', '_test']
	for s in suffixes {
		if lower.ends_with(s) && lower.len > s.len {
			return lower[..lower.len - s.len]
		}
	}
	return lower
}

// build_graph_edges finds deterministic relationships in a directory listing (§3.4).
pub fn build_graph_edges(entries []Entry) []GraphEdge {
	mut edges := []GraphEdge{}
	mut by_stem := map[string][]Entry{}
	mut by_size := map[i64][]Entry{}

	for e in entries {
		if e.kind == .symlink && e.target.len > 0 {
			edges << GraphEdge{
				from_path: e.path
				to_path:   e.target
				kind:      .symlink_target
				detail:    'links to ${e.target}'
			}
		}
		if e.kind != .file {
			continue
		}
		stem := asset_stem(e.name)
		if stem.len >= 2 {
			mut grp := by_stem[stem] or { []Entry{} }
			grp << e
			by_stem[stem] = grp
		}
		if e.size > 0 {
			mut sgrp := by_size[e.size] or { []Entry{} }
			sgrp << e
			by_size[e.size] = sgrp
		}
	}

	for stem, grp in by_stem {
		if grp.len < 2 {
			continue
		}
		for i := 1; i < grp.len; i++ {
			edges << GraphEdge{
				from_path: grp[0].path
				to_path:   grp[i].path
				kind:      .stem_pair
				detail:    'shared stem "${stem}"'
			}
		}
	}
	for size, sgrp in by_size {
		if sgrp.len < 2 {
			continue
		}
		for i := 1; i < sgrp.len; i++ {
			edges << GraphEdge{
				from_path: sgrp[0].path
				to_path:   sgrp[i].path
				kind:      .duplicate_size
				detail:    'same size (${format_bytes(size)})'
			}
		}
	}
	// If no stem/symlink/duplicate matches exist, surface real shared-extension & prefix clusters
	// (e.g. atlas.exe <-> atlas_native.exe, README.md <-> notes.md, app/ <-> core/) so Graph stays informative.
	if edges.len == 0 {
		mut by_ext := map[string][]Entry{}
		mut dirs := []Entry{}
		mut files := []Entry{}
		for e in entries {
			if e.kind == .dir {
				dirs << e
			} else {
				files << e
				if e.extension.len > 0 {
					mut g := by_ext[e.extension] or { []Entry{} }
					g << e
					by_ext[e.extension] = g
				}
			}
		}
		for ext, g in by_ext {
			if g.len < 2 {
				continue
			}
			for i := 1; i < g.len && edges.len < 8; i++ {
				edges << GraphEdge{
					from_path: g[0].path
					to_path:   g[i].path
					kind:      .same_extension
					detail:    '.${ext} cluster'
				}
			}
		}
		if edges.len == 0 && files.len > 0 && dirs.len > 0 {
			hub := files[0]
			for i := 0; i < dirs.len && edges.len < 4; i++ {
				edges << GraphEdge{
					from_path: hub.path
					to_path:   dirs[i].path
					kind:      .same_extension
					detail:    'sibling dir'
				}
			}
		}
	}
	return edges
}

// is_archive_ext reports common archive formats recognized by ATLAS.
pub fn is_archive_ext(ext string) bool {
	return ext in ['zip', '7z', 'tar', 'gz', 'rar', 'xz', 'iso', 'bz2']
}

// is_text_ext reports formats eligible for quick text preview.
pub fn is_text_ext(ext string) bool {
	return ext in ['v', 'vml', 'md', 'txt', 'json', 'toml', 'yaml', 'yml', 'css', 'html', 'js',
		'ts', 'py', 'go', 'rs', 'c', 'h', 'sh', 'ps1', 'sql', 'ini', 'log', 'csv']
}

// sanitize_text_preview clamps preview text safely for large files (§3.3).
pub fn sanitize_text_preview(bytes []u8, max_chars int) string {
	if bytes.len == 0 {
		return '(empty file)'
	}
	limit := if bytes.len < max_chars { bytes.len } else { max_chars }
	mut out := []u8{cap: limit}
	for i := 0; i < limit; i++ {
		b := bytes[i]
		if b == 0 {
			return '[binary content — ${format_bytes(i64(bytes.len))} loaded]'
		}
		if b == `\r` {
			continue
		}
		out << b
	}
	if bytes.len > limit {
		return out.bytestr() + '\n\n… (truncated at ${limit} bytes)'
	}
	return out.bytestr()
}
