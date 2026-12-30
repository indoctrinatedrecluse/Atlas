module fs

import os
import domain

// probe_git locates the git executable (PATH first, then standard Git for Windows installs).
pub fn probe_git() string {
	$if windows {
		if g := os.find_abs_path_of_executable('git') {
			return g
		}
		for c in ['C:\\Program Files\\Git\\cmd\\git.exe', 'C:\\Program Files\\Git\\bin\\git.exe', 'C:\\Program Files (x86)\\Git\\cmd\\git.exe'] {
			if os.exists(c) {
				return c
			}
		}
		return ''
	}
	if g := os.find_abs_path_of_executable('git') {
		return g
	}
	return ''
}

fn git_run(git_bin string, root string, args []string) (int, string, string) {
	mut p := os.new_process(git_bin)
	mut full := ['--no-optional-locks']
	if root.len > 0 {
		full << ['-C', root, '-c', 'core.quotepath=false', '-c', 'color.ui=false']
	}
	full << args
	p.set_args(full)
	p.set_redirect_stdio()
	p.run()
	out := p.stdout_slurp()
	err_out := p.stderr_slurp()
	p.wait()
	code := p.code
	p.close()
	return code, out, err_out
}

// find_git_root walks up from path until a .git entry is found.
pub fn find_git_root(path string) string {
	mut clean := path.replace('\\', '/')
	if clean.contains('::') {
		clean = clean.all_before('::')
	}
	mut cur := clean.trim_right('/')
	if os.exists(cur) && !os.is_dir(cur) {
		cur = domain.parent_path(cur).trim_right('/')
	}
	for _ in 0 .. 16 {
		if cur.len == 0 {
			break
		}
		if os.exists('${cur}/.git') {
			return cur
		}
		parent := domain.parent_path(cur).trim_right('/')
		if parent == cur || parent.len == 0 {
			break
		}
		cur = parent
	}
	return ''
}

fn is_skipped_repo_dir(name string) bool {
	return name in ['node_modules', 'target', 'dist', 'build', '.venv', 'venv', '__pycache__', '.idea', '.vs', 'vendor', 'third_party']
}

fn collect_child_repos(base string, mut repos []string, depth int) {
	if repos.len >= 12 || depth > 2 {
		return
	}
	items := walk_dir_fast(base) or { return }
	mut sorted := items.clone()
	sorted.sort_with_compare(fn (a &FastDirItem, b &FastDirItem) int {
		return if a.name < b.name { -1 } else if a.name > b.name { 1 } else { 0 }
	})
	for it in sorted {
		if repos.len >= 12 {
			return
		}
		if !it.is_dir || it.name.starts_with('.') || is_skipped_repo_dir(it.name) {
			continue
		}
		child := '${base}/${it.name}'
		if os.exists('${child}/.git') {
			if child !in repos {
				repos << child
			}
		} else if depth < 2 {
			collect_child_repos(child, mut repos, depth + 1)
		}
	}
}

fn discover_repo_roots(base string, root string) []string {
	mut repos := []string{}
	if root.len > 0 {
		repos << root
	}
	primary := find_git_root(base)
	if primary.len > 0 && primary !in repos {
		repos << primary
	}
	collect_child_repos(base, mut repos, 0)
	// If base wasn't itself in a repo, also peek sibling repos under its parent (one level).
	if primary.len == 0 && repos.len < 12 {
		parent := domain.parent_path(base).trim_right('/')
		if parent.len > 0 && parent != base {
			items := walk_dir_fast(parent) or { []FastDirItem{} }
			mut sorted := items.clone()
			sorted.sort_with_compare(fn (a &FastDirItem, b &FastDirItem) int {
				return if a.name < b.name { -1 } else if a.name > b.name { 1 } else { 0 }
			})
			for it in sorted {
				if repos.len >= 12 {
					break
				}
				if !it.is_dir || it.name.starts_with('.') {
					continue
				}
				child := '${parent}/${it.name}'
				if os.exists('${child}/.git') && child !in repos {
					repos << child
				}
			}
		}
	}
	return repos
}

fn git_clean_path(p string) string {
	mut s := p.trim_space()
	if s.len >= 2 && s[0] == `"` && s[s.len - 1] == `"` {
		s = s[1..s.len - 1]
	}
	return s.replace('\\', '/')
}

fn parse_shortstat(line string) (int, int, int) {
	mut files := 0
	mut ins := 0
	mut dels := 0
	for part in line.split(',') {
		toks := part.trim_space().split(' ')
		if toks.len == 0 {
			continue
		}
		n := toks[0].int()
		if part.contains('file') {
			files = n
		} else if part.contains('insertion') {
			ins = n
		} else if part.contains('deletion') {
			dels = n
		}
	}
	return files, ins, dels
}

fn parse_git_refs(raw string) []string {
	mut out := []string{}
	for chunk in raw.split(',') {
		t := chunk.trim_space()
		if t.len == 0 {
			continue
		}
		if t.starts_with('HEAD -> ') {
			out << 'HEAD'
			b := t.all_after('HEAD -> ').trim_space()
			if b.len > 0 && b !in out {
				out << b
			}
			continue
		}
		if t.starts_with('tag: ') {
			out << 'TAG ${t.all_after('tag: ').trim_space()}'
			continue
		}
		if t !in out {
			out << t
		}
		if out.len >= 5 {
			break
		}
	}
	return out
}

fn assign_git_lanes(mut commits []domain.GitCommit) {
	mut lanes := []string{}
	for i in 0 .. commits.len {
		mut c := commits[i]
		mut idx := -1
		for li, lh in lanes {
			if lh == c.hash {
				idx = li
				break
			}
		}
		if idx < 0 {
			// New tip: pick the first free lane slot if possible, else append.
			mut slot := -1
			for li, lh in lanes {
				if lh.len == 0 {
					slot = li
					break
				}
			}
			if slot >= 0 {
				lanes[slot] = c.hash
				idx = slot
			} else {
				lanes << c.hash
				idx = lanes.len - 1
			}
		}
		c.lane = idx
		if c.parents.len == 0 {
			if idx >= 0 && idx < lanes.len {
				lanes[idx] = ''
			}
		} else {
			p0 := c.parents[0]
			if idx < lanes.len {
				lanes[idx] = p0
			}
			// Collapse duplicate parent lanes.
			for pi in 1 .. c.parents.len {
				if pi > 2 {
					break
				}
				ph := c.parents[pi]
				mut exists := false
				for lh in lanes {
					if lh == ph {
						exists = true
						break
					}
				}
				if !exists {
					lanes.insert(idx + pi, ph)
				}
			}
		}
		// Trim trailing free lanes.
		for lanes.len > 0 && lanes.last().len == 0 {
			lanes.delete_last()
		}
		mut active := 0
		for lh in lanes {
			if lh.len > 0 {
				active++
			}
		}
		c.active_lanes = if active > 1 { active } else { 1 }
		if c.lane > 5 {
			c.lane = 5
		}
		commits[i] = c
	}
}

fn status_char(c u8) string {
	return match c {
		32 { ' ' }
		63 { '?' }
		85 { 'U' }
		65 { 'A' }
		68 { 'D' }
		82 { 'R' }
		67 { 'C' }
		77 { 'M' }
		84 { 'T' }
		else { 'X' }
	}
}

fn status_label(x u8, y u8) string {
	if x == 63 && y == 63 {
		return 'UNTRACKED'
	}
	if x == 85 || y == 85 || (x == 65 && y == 65) || (x == 68 && y == 68) {
		return 'CONFLICT'
	}
	if x == 82 || y == 82 {
		return 'RENAMED'
	}
	if x == 67 || y == 67 {
		return 'COPIED'
	}
	if x == 65 || y == 65 {
		return 'ADDED'
	}
	if x == 68 || y == 68 {
		return 'DELETED'
	}
	return 'MODIFIED'
}

// scan_git_view builds a complete GitSnapshot for the pane folder (or explicit picked repo).
pub fn scan_git_view(pane_path string, picked string) domain.GitSnapshot {
	git_bin := probe_git()
	if git_bin.len == 0 {
		return domain.GitSnapshot{
			message: 'git executable not found — install Git for Windows to unlock repository history.'
		}
	}
	clean := pane_path.replace('\\', '/')
	base := if clean.contains('::') { clean.all_before('::') } else { clean }
	mut root := ''
	if picked.len > 0 && os.exists('${picked}/.git') {
		root = picked
	} else {
		primary := find_git_root(base)
		if primary.len > 0 {
			root = primary
		} else {
			repos := discover_repo_roots(base, '')
			if repos.len > 0 {
				root = repos[0]
			}
		}
	}
	mut snap := domain.GitSnapshot{
		git_bin: git_bin
		repos:   discover_repo_roots(base, root)
	}
	if root.len == 0 {
		snap.message = 'No git repository found at or above ${base}. Open a repo folder — or a parent folder with repos inside.'
		return snap
	}
	snap.available = true
	snap.repo_root = root
	snap.repo_name = root.all_after_last('/')
	if snap.repo_name.len == 0 {
		snap.repo_name = root
	}
	// Branch / detached HEAD
	code, out, _ := git_run(git_bin, root, ['symbolic-ref', '--quiet', '--short', 'HEAD'])
	if code == 0 && out.trim_space().len > 0 {
		snap.branch = out.trim_space()
	} else {
		snap.detached = true
		c2, o2, _ := git_run(git_bin, root, ['rev-parse', '--short', 'HEAD'])
		if c2 == 0 {
			snap.branch = 'detached@${o2.trim_space()}'
		} else {
			snap.branch = 'unborn'
		}
	}
	c3, o3, _ := git_run(git_bin, root, ['rev-parse', 'HEAD'])
	if c3 == 0 {
		snap.head_hash = o3.trim_space()
	}
	// Upstream + ahead/behind
	c4, o4, _ := git_run(git_bin, root, ['rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}'])
	if c4 == 0 && o4.trim_space().len > 0 {
		snap.upstream = o4.trim_space()
		c5, o5, _ := git_run(git_bin, root, ['rev-list', '--left-right', '--count', 'HEAD...@{u}'])
		if c5 == 0 {
			parts := o5.trim_space().split(' ')
			mut nums := []int{}
			for part in parts {
				if part.trim_space().len > 0 {
					nums << part.trim_space().int()
				}
			}
			if nums.len >= 2 {
				snap.ahead = nums[0]
				snap.behind = nums[1]
			}
		}
	}
	// Remote URL
	c6, o6, _ := git_run(git_bin, root, ['remote', 'get-url', 'origin'])
	if c6 == 0 {
		snap.remote_url = o6.trim_space()
	} else {
		c7, o7, _ := git_run(git_bin, root, ['remote'])
		if c7 == 0 {
			first_remote := o7.trim_space().split_into_lines()
			if first_remote.len > 0 && first_remote[0].trim_space().len > 0 {
				rname := first_remote[0].trim_space()
				c8, o8, _ := git_run(git_bin, root, ['remote', 'get-url', rname])
				if c8 == 0 {
					snap.remote_url = o8.trim_space()
				}
			}
		}
	}
	// Branches
	c9, o9, _ := git_run(git_bin, root, [
		'branch', '--all', '--no-color', '--format=%(HEAD)|%(refname)|%(refname:short)',
	])
	if c9 == 0 {
		for line in o9.split_into_lines() {
			if line.trim_space().len == 0 {
				continue
			}
			parts := line.split('|')
			if parts.len < 3 {
				continue
			}
			ref := parts[1].trim_space()
			short := parts[2].trim_space()
			if short.ends_with('/HEAD') || short == 'HEAD' {
				continue
			}
			is_remote := ref.starts_with('refs/remotes/')
			if !is_remote && !ref.starts_with('refs/heads/') {
				continue
			}
			snap.branches << domain.GitBranch{
				name:     short
				current:  parts[0].trim_space() == '*'
				remote:   is_remote
				upstream: if is_remote { parts[1].all_after('refs/remotes/') } else { '' }
			}
			if snap.branches.len >= 48 {
				break
			}
		}
	}
	// Working tree status
	c10, o10, _ := git_run(git_bin, root, ['status', '--porcelain=v1', '--untracked-files=normal'])
	if c10 == 0 {
		for line in o10.split_into_lines() {
			if line.len < 3 {
				continue
			}
			x := line[0]
			y := line[1]
			if x == 33 || y == 33 {
				continue
			}
			mut raw_path := line[2..].trim_left(' ')
			if raw_path.contains(' -> ') {
				raw_path = raw_path.all_after(' -> ')
			}
			rel := git_clean_path(raw_path)
			if rel.len == 0 {
				continue
			}
			label := status_label(x, y)
			if label == 'UNTRACKED' {
				snap.untracked++
			} else if label == 'CONFLICT' {
				snap.conflicted++
			} else {
				if x != 32 && x != 63 {
					snap.staged++
				}
				if y != 32 && y != 63 {
					snap.modified++
				}
			}
			if snap.status_entries.len < 140 {
				snap.status_entries << domain.GitStatusEntry{
					path:  rel
					code:  '${status_char(x)}${status_char(y)}'
					label: label
					index: x
					work:  y
				}
			}
		}
	}
	// Timeline
	c11, o11, _ := git_run(git_bin, root, [
		'log', '--all', '--date-order', '--max-count=32', '--shortstat',
		'--pretty=format:%H%x1f%h%x1f%an%x1f%ar%x1f%P%x1f%D%x1f%s%x1e',
	])
	if c11 == 0 && o11.len > 0 {
		mut commits := []domain.GitCommit{}
		for raw_line in o11.split_into_lines() {
			line := raw_line.trim_right('\x1e').trim_space()
			if line.len == 0 {
				continue
			}
			if line.contains('\x1f') {
				f := line.split('\x1f')
				if f.len >= 7 {
					mut parents := []string{}
					for pp in f[4].trim_space().split(' ') {
						if pp.trim_space().len > 0 {
							parents << pp.trim_space()
						}
					}
					commits << domain.GitCommit{
						hash:       f[0].trim_space()
						short_hash: f[1].trim_space()
						author:     f[2].trim_space()
						rel_time:   f[3].trim_space()
						parents:    parents
						refs:       parse_git_refs(f[5])
						subject:    f[6].trim_space()
					}
				}
				continue
			}
			if commits.len > 0 && (line.contains('changed') || line.contains('insertion') || line.contains('deletion')) {
				files, ins, dels := parse_shortstat(line)
				mut last := commits[commits.len - 1]
				last.files = files
				last.insertions = ins
				last.deletions = dels
				commits[commits.len - 1] = last
			}
		}
		assign_git_lanes(mut commits)
		snap.commits = commits
	}
	if snap.commits.len == 0 && snap.head_hash.len == 0 {
		snap.message = 'Repository has no commits yet — stage files and create the first commit.'
	}
	return snap
}

// load_git_commit_files returns the file-level diff summary for one commit.
pub fn load_git_commit_files(root string, hash string) []domain.GitCommitFile {
	git_bin := probe_git()
	if git_bin.len == 0 || root.len == 0 || hash.len == 0 {
		return []domain.GitCommitFile{}
	}
	mut out_files := []domain.GitCommitFile{}
	mut by_path := map[string]int{}
	c1, o1, _ := git_run(git_bin, root, ['show', '--format=', '--numstat', '--no-renames', hash])
	if c1 == 0 {
		for line in o1.split_into_lines() {
			parts := line.split('\t')
			if parts.len < 3 {
				continue
			}
			adds := if parts[0].trim_space() == '-' { -1 } else { parts[0].trim_space().int() }
			dels := if parts[1].trim_space() == '-' { -1 } else { parts[1].trim_space().int() }
			p := git_clean_path(parts[2])
			if p.len == 0 {
				continue
			}
			by_path[p] = out_files.len
			out_files << domain.GitCommitFile{
				path:      p
				status:    'M'
				additions: adds
				deletions: dels
			}
			if out_files.len >= 90 {
				break
			}
		}
	}
	c2, o2, _ := git_run(git_bin, root, ['show', '--format=', '--name-status', '--no-renames', hash])
	if c2 == 0 {
		for line in o2.split_into_lines() {
			parts := line.split('\t')
			if parts.len < 2 {
				continue
			}
			st := parts[0].trim_space()
			p := git_clean_path(parts[parts.len - 1])
			if p.len == 0 || st.len == 0 {
				continue
			}
			idx := by_path[p] or { -1 }
			if idx >= 0 {
				mut f := out_files[idx]
				f.status = st[0..1]
				out_files[idx] = f
			} else if out_files.len < 90 {
				by_path[p] = out_files.len
				out_files << domain.GitCommitFile{
					path:   p
					status: st[0..1]
				}
			}
		}
	}
	return out_files
}
