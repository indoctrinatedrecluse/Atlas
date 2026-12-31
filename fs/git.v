module fs

import os
import sync
import domain

// GitStat holds shortstat diff counts for one commit.
pub struct GitStat {
pub:
	files      int
	insertions int
	deletions  int
}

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
	p.create_no_window = true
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

// GitCoreParts gathers the concurrent metadata queries of one scan.
struct GitCoreParts {
mut:
	mu          sync.Mutex
	status_code int = -1
	status_raw  string
	log_code    int = -1
	log_raw     string
	branch_code int = -1
	branch_raw  string
	remote_code int = -1
	remote_raw  string
	head_code   int = -1
	head_raw    string
	repos       []string
}

fn parse_git_status(raw string, mut snap domain.GitSnapshot) {
	lines := raw.split_into_lines()
	mut start_idx := 0
	if lines.len > 0 && lines[0].starts_with('## ') {
		start_idx = 1
		hdr := lines[0][3..].trim_space()
		if hdr.starts_with('No commits yet on ') {
			snap.branch = hdr.all_after('No commits yet on ').trim_space()
		} else if hdr.starts_with('Initial commit on ') {
			snap.branch = hdr.all_after('Initial commit on ').trim_space()
		} else if hdr.starts_with('HEAD (no branch)') || hdr == 'HEAD' {
			snap.detached = true
		} else {
			mut head_part := hdr
			mut track_part := ''
			if head_part.contains(' [') {
				track_part = head_part.all_after(' [').trim_space()
				if track_part.ends_with(']') {
					track_part = track_part[..track_part.len - 1].trim_space()
				}
				head_part = head_part.all_before(' [').trim_space()
			}
			if head_part.contains('...') {
				snap.branch = head_part.all_before('...').trim_space()
				if track_part != 'gone' {
					snap.upstream = head_part.all_after('...').trim_space()
				}
			} else {
				snap.branch = head_part
			}
			for tok in track_part.split(',') {
				t := tok.trim_space()
				if t.starts_with('ahead ') {
					snap.ahead = t.all_after('ahead ').trim_space().int()
				} else if t.starts_with('behind ') {
					snap.behind = t.all_after('behind ').trim_space().int()
				}
			}
		}
	}
	for line in lines[start_idx..] {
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

fn parse_git_remotes(raw string) string {
	mut fallback := ''
	for line in raw.split_into_lines() {
		l := line.trim_space()
		if l.len == 0 {
			continue
		}
		parts := l.split('\t')
		if parts.len < 2 {
			continue
		}
		rest := parts[1].trim_space()
		if !rest.ends_with(' (fetch)') {
			continue
		}
		url := rest.all_before(' (fetch)').trim_space()
		if parts[0].trim_space() == 'origin' {
			return url
		}
		if fallback.len == 0 {
			fallback = url
		}
	}
	return fallback
}

fn parse_git_branches(raw string) []domain.GitBranch {
	mut branches := []domain.GitBranch{}
	for line in raw.split_into_lines() {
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
		branches << domain.GitBranch{
			name:     short
			current:  parts[0].trim_space() == '*'
			remote:   is_remote
			upstream: if is_remote { parts[1].all_after('refs/remotes/') } else { '' }
		}
		if branches.len >= 48 {
			break
		}
	}
	return branches
}

fn parse_git_commits(raw string) []domain.GitCommit {
	mut commits := []domain.GitCommit{}
	for raw_line in raw.split_into_lines() {
		line := raw_line.trim_right('\x1e').trim_space()
		if line.len == 0 || !line.contains('\x1f') {
			continue
		}
		f := line.split('\x1f')
		if f.len < 7 {
			continue
		}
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
	assign_git_lanes(mut commits)
	return commits
}

// scan_git_view builds a GitSnapshot from cheap concurrent metadata queries;
// diff shortstats are filled later page by page via load_git_commit_stats.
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
	mut pre_repos := []string{}
	if picked.len > 0 && os.exists('${picked}/.git') {
		root = picked
	} else {
		primary := find_git_root(base)
		if primary.len > 0 {
			root = primary
		} else {
			pre_repos = discover_repo_roots(base, '')
			if pre_repos.len > 0 {
				root = pre_repos[0]
			}
		}
	}
	if root.len == 0 {
		return domain.GitSnapshot{
			git_bin: git_bin
			repos:   pre_repos
			message: 'No git repository found at or above ${base}. Open a repo folder — or a parent folder with repos inside.'
		}
	}
	mut parts := &GitCoreParts{}
	mut wg := sync.new_waitgroup()
	if pre_repos.len == 0 {
		wg.go(fn [mut parts, base, root] () {
			repos := discover_repo_roots(base, root)
			parts.mu.lock()
			parts.repos = repos
			parts.mu.unlock()
		})
	}
	wg.go(fn [mut parts, git_bin, root] () {
		code, out, _ := git_run(git_bin, root, ['status', '--porcelain=v1', '--branch', '--untracked-files=normal'])
		parts.mu.lock()
		parts.status_code = code
		parts.status_raw = out
		parts.mu.unlock()
	})
	wg.go(fn [mut parts, git_bin, root] () {
		code, out, _ := git_run(git_bin, root, [
			'log', '--all', '--date-order', '--max-count=32',
			'--pretty=format:%H%x1f%h%x1f%an%x1f%ar%x1f%P%x1f%D%x1f%s%x1e',
		])
		parts.mu.lock()
		parts.log_code = code
		parts.log_raw = out
		parts.mu.unlock()
	})
	wg.go(fn [mut parts, git_bin, root] () {
		code, out, _ := git_run(git_bin, root, [
			'branch', '--all', '--no-color', '--format=%(HEAD)|%(refname)|%(refname:short)',
		])
		parts.mu.lock()
		parts.branch_code = code
		parts.branch_raw = out
		parts.mu.unlock()
	})
	wg.go(fn [mut parts, git_bin, root] () {
		code, out, _ := git_run(git_bin, root, ['remote', '-v'])
		parts.mu.lock()
		parts.remote_code = code
		parts.remote_raw = out
		parts.mu.unlock()
	})
	wg.go(fn [mut parts, git_bin, root] () {
		code, out, _ := git_run(git_bin, root, ['rev-parse', 'HEAD'])
		parts.mu.lock()
		parts.head_code = code
		parts.head_raw = out
		parts.mu.unlock()
	})
	wg.wait()
	repo_name := root.all_after_last('/')
	mut snap := domain.GitSnapshot{
		available: true
		git_bin:   git_bin
		repo_root: root
		repo_name: if repo_name.len > 0 { repo_name } else { root }
		repos:     if pre_repos.len > 0 { pre_repos } else { parts.repos }
	}
	if parts.head_code == 0 {
		snap.head_hash = parts.head_raw.trim_space()
	}
	if parts.status_code == 0 {
		parse_git_status(parts.status_raw, mut snap)
	}
	if snap.branch.len == 0 {
		if snap.detached {
			snap.branch = if snap.head_hash.len >= 7 { 'detached@${snap.head_hash[..7]}' } else { 'detached' }
		} else {
			snap.branch = 'unborn'
		}
	}
	if parts.remote_code == 0 {
		snap.remote_url = parse_git_remotes(parts.remote_raw)
	}
	if parts.branch_code == 0 {
		snap.branches = parse_git_branches(parts.branch_raw)
	}
	if parts.log_code == 0 && parts.log_raw.len > 0 {
		snap.commits = parse_git_commits(parts.log_raw)
	}
	if snap.commits.len == 0 && snap.head_hash.len == 0 {
		snap.message = 'Repository has no commits yet — stage files and create the first commit.'
	}
	return snap
}

// load_git_commit_stats_for_hashes fetches shortstat counts directly by commit hash
// so concurrent commits or rebases can never shift --skip offsets.
pub fn load_git_commit_stats_for_hashes(root string, hashes []string) map[string]GitStat {
	mut out := map[string]GitStat{}
	git_bin := probe_git()
	if git_bin.len == 0 || root.len == 0 || hashes.len == 0 {
		return out
	}
	mut args := ['show', '--no-patch', '--shortstat', '--pretty=format:%H%x1e']
	for h in hashes {
		if h.len >= 7 {
			args << h
		}
	}
	if args.len <= 4 {
		return out
	}
	code, raw, _ := git_run(git_bin, root, args)
	if code != 0 || raw.len == 0 {
		return out
	}
	return parse_git_stats_output(raw)
}

// load_git_commit_stats returns shortstat counts for commits [skip, skip+count) in the
// same timeline order as scan_git_view, so pages can be filled lazily.
pub fn load_git_commit_stats(root string, skip int, count int) map[string]GitStat {
	mut out := map[string]GitStat{}
	git_bin := probe_git()
	if git_bin.len == 0 || root.len == 0 || count <= 0 {
		return out
	}
	mut args := ['log', '--all', '--date-order', '--max-count=${count}', '--shortstat', '--pretty=format:%H%x1e']
	if skip > 0 {
		args << '--skip=${skip}'
	}
	code, raw, _ := git_run(git_bin, root, args)
	if code != 0 || raw.len == 0 {
		return out
	}
	return parse_git_stats_output(raw)
}

fn parse_git_stats_output(raw string) map[string]GitStat {
	mut out := map[string]GitStat{}
	mut cur_hash := ''
	for raw_line in raw.split_into_lines() {
		line := raw_line.trim_right('\x1e').trim_space()
		if line.len == 0 {
			continue
		}
		if line.contains('changed') || line.contains('insertion') || line.contains('deletion') {
			if cur_hash.len > 0 {
				files, ins, dels := parse_shortstat(line)
				out[cur_hash] = GitStat{
					files:      files
					insertions: ins
					deletions:  dels
				}
				cur_hash = ''
			}
			continue
		}
		if line.len == 40 {
			cur_hash = line
			if cur_hash !in out {
				out[cur_hash] = GitStat{}
			}
		}
	}
	return out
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

// load_git_file_diff returns the bounded unified diff for a working-tree file
// (unstaged first, falling back to staged HEAD diff). Uses create_no_window via git_run.
pub fn load_git_file_diff(root string, rel_path string) string {
	git_bin := probe_git()
	if git_bin.len == 0 || root.len == 0 || rel_path.len == 0 {
		return ''
	}
	mut code, mut out, _ := git_run(git_bin, root, ['diff', '--no-color', '--unified=3', '--', rel_path])
	if code != 0 || out.trim_space().len == 0 {
		code, out, _ = git_run(git_bin, root, ['diff', '--cached', '--no-color', '--unified=3', '--', rel_path])
	}
	if code != 0 || out.trim_space().len == 0 {
		return ''
	}
	if out.len > 8192 {
		return out[..8192] + '\n... (diff truncated at 8 KB)'
	}
	return out
}
