module ops

import domain
import fs

pub struct DuplicateGroup {
pub:
	hash  string
	size  i64
	paths []string
}

// find_duplicates implements a fast three-stage detector (§3.2):
//   Stage 1: group candidates by exact byte size (O(N)).
//   Stage 2: partial 64 KB head SHA-256 pre-filter (skips reading huge non-matching files!).
//   Stage 3: full streaming 1 MB SHA-256 only on size + head matched groups.
pub fn find_duplicates(entries []domain.Entry, using_demo bool) []DuplicateGroup {
	mut by_size := map[i64][]domain.Entry{}
	for e in entries {
		if e.kind != .file || e.size <= 0 {
			continue
		}
		mut grp := by_size[e.size] or { []domain.Entry{} }
		grp << e
		by_size[e.size] = grp
	}

	mut groups := []DuplicateGroup{}
	for sz, candidates in by_size {
		if candidates.len < 2 {
			continue
		}
		if using_demo {
			groups << DuplicateGroup{
				hash:  'demo-size-match'
				size:  sz
				paths: candidates.map(it.path)
			}
			continue
		}
		// Stage 2: 64 KB partial-hash pre-filter avoids reading multi-GB files unnecessarily.
		mut by_head := map[string][]domain.Entry{}
		for c in candidates {
			if sz <= 65536 {
				mut p := by_head['small'] or { []domain.Entry{} }
				p << c
				by_head['small'] = p
				continue
			}
			hh := fs.file_partial_sha256(c.path, 65536) or { continue }
			mut p := by_head[hh] or { []domain.Entry{} }
			p << c
			by_head[hh] = p
		}
		for _, head_group in by_head {
			if head_group.len < 2 {
				continue
			}
			// Stage 3: full SHA-256 verification.
			mut by_hash := map[string][]string{}
			for c in head_group {
				h := fs.file_sha256(c.path) or { continue }
				mut paths := by_hash[h] or { []string{} }
				paths << c.path
				by_hash[h] = paths
			}
			for h, paths in by_hash {
				if paths.len >= 2 {
					groups << DuplicateGroup{
						hash:  h
						size:  sz
						paths: paths
					}
				}
			}
		}
	}
	return groups
}
