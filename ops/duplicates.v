module ops

import domain
import fs

pub struct DuplicateGroup {
pub:
	hash  string
	size  i64
	paths []string
}

// find_duplicates implements the dossier's two-stage detector (§3.2):
//   Stage 1: group candidates by exact byte size (fast O(N)).
//   Stage 2: verify content equality via SHA-256 only on size-matched groups.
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
		mut by_hash := map[string][]string{}
		for c in candidates {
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
	return groups
}
