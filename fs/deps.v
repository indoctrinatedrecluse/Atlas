module fs

import os
import domain

// scan_project_graph_edges inspects real files & folders on disk to build deterministic
// relationship edges: actual source imports/includes, subdirectory module links,
// symlinks, stem pairs, and same-extension clusters (§3.4).
pub fn scan_project_graph_edges(root_path string, entries []domain.Entry) []domain.GraphEdge {
	mut edges := []domain.GraphEdge{}
	mut dir_by_name := map[string]domain.Entry{}
	mut entry_by_path := map[string]domain.Entry{}

	for e in entries {
		entry_by_path[e.path] = e
		if e.kind == .dir {
			dir_by_name[e.name.to_lower()] = e
		}
	}

	// 1. Parse direct imports in top-level source files + one level into subdirectories
	mut source_files := []domain.Entry{}
	for e in entries {
		if e.kind == .file && e.extension in ['v', 'py', 'go', 'js', 'ts', 'c', 'h', 'rs'] {
			source_files << e
		} else if e.kind == .dir && source_files.len < 24 {
			sub_names := os.ls(e.path) or { continue }
			for sn in sub_names {
				ext := domain.file_ext(sn)
				if ext in ['v', 'py', 'go', 'js', 'ts', 'c', 'h', 'rs'] {
					full := os.join_path(e.path, sn).replace('\\', '/')
					source_files << domain.Entry{
						provider_id: 'local'
						path:        full
						name:        sn
						kind:        .file
						extension:   ext
					}
					if source_files.len >= 32 {
						break
					}
				}
			}
		}
	}

	mut seen_edge := map[string]bool{}
	for sf in source_files {
		// Bounded 8 KB read — never loads multi-MB bundled files into RAM on the UI thread!
		mut f := os.open(sf.path) or { continue }
		mut buf := []u8{len: 8192}
		n := f.read(mut buf) or {
			f.close()
			continue
		}
		f.close()
		if n <= 0 {
			continue
		}
		text := buf[..n].bytestr()
		from_dir := domain.parent_path(sf.path)
		from_label_path := if from_dir != root_path && from_dir in entry_by_path { from_dir } else { sf.path }

		for line in text.split_into_lines() {
			t := line.trim_space()
			mut target_mod := ''
			if sf.extension == 'v' && t.starts_with('import ') {
				parts := t[7..].trim_space().split(' ')
				if parts.len > 0 {
					target_mod = parts[0].all_before('.').to_lower()
				}
			} else if sf.extension in ['py'] && (t.starts_with('import ') || t.starts_with('from ')) {
				parts := t.split(' ')
				if parts.len > 1 {
					target_mod = parts[1].all_before('.').to_lower()
				}
			} else if sf.extension in ['c', 'h'] && t.starts_with('#include') {
				if idx := t.index('"') {
					rest := t[idx + 1..]
					if end := rest.index('"') {
						target_mod = rest[..end].all_after_last('/').to_lower()
					}
				}
			}
			if target_mod.len == 0 {
				continue
			}
			if target_dir := dir_by_name[target_mod] {
				if target_dir.path == from_label_path {
					continue
				}
				key := '${from_label_path}->${target_dir.path}'
				if key !in seen_edge {
					seen_edge[key] = true
					edges << domain.GraphEdge{
						from_path: from_label_path
						to_path:   target_dir.path
						kind:      .stem_pair
						detail:    'imports ${target_mod}'
					}
				}
			}
			if edges.len >= 18 {
				break
			}
		}
		if edges.len >= 18 {
			break
		}
	}

	// 2. Append deterministic stem / symlink / duplicate-size / extension links
	fallback := domain.build_graph_edges(entries)
	for ed in fallback {
		key := '${ed.from_path}->${ed.to_path}'
		if key !in seen_edge && edges.len < 24 {
			seen_edge[key] = true
			edges << ed
		}
	}
	return edges
}
