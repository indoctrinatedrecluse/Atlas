module fs

import time
import domain

// MemoryFS is a deterministic in-memory FileSystemProvider for UI development,
// unit tests, and large-directory stress tests (§11).
pub struct MemoryFS {
pub:
	provider_name string = 'memory'
mut:
	dirs     map[string]bool
	files    map[string][]u8
	meta     map[string]domain.Entry
	vols     []domain.Volume
}

pub fn new_memory_fs() &MemoryFS {
	return &MemoryFS{
		dirs:  map[string]bool{}
		files: map[string][]u8{}
		meta:  map[string]domain.Entry{}
		vols:  [
			domain.Volume{
				id:          'mem_c'
				label:       'System (C:)'
				mount_path:  'C:/'
				total_bytes: 1_000_000_000_000
				free_bytes:  720_000_000_000
				fs_type:     'NTFS'
			},
			domain.Volume{
				id:          'mem_d'
				label:       'Projects (D:)'
				mount_path:  'D:/'
				total_bytes: 2_000_000_000_000
				free_bytes:  1_240_000_000_000
				fs_type:     'NTFS'
			},
			domain.Volume{
				id:          'mem_e'
				label:       'Assets (E:)'
				mount_path:  'E:/'
				total_bytes: 4_000_000_000_000
				free_bytes:  1_860_000_000_000
				fs_type:     'ReFS'
			},
		]
	}
}

pub fn (m &MemoryFS) id() string {
	return m.provider_name
}

pub fn (m &MemoryFS) capabilities() domain.Capabilities {
	return domain.Capabilities{
		can_write:      true
		can_watch:      true
		can_trash:      true
		atomic_rename:  true
		case_sensitive: false
	}
}

pub fn (m &MemoryFS) volumes() []domain.Volume {
	return m.vols
}

fn norm(path string) string {
	clean := path.replace('\\', '/').trim_right('/')
	if clean.len == 2 && clean[1] == `:` {
		return '${clean}/'
	}
	if clean.len == 0 {
		return '/'
	}
	return clean
}

pub fn (m &MemoryFS) list(path string) ![]domain.Entry {
	root := norm(path)
	if !m.dirs[root] {
		return error('directory not found: ${root}')
	}
	prefix := if root.ends_with('/') { root } else { '${root}/' }
	mut seen := map[string]bool{}
	mut out := []domain.Entry{}
	for d, _ in m.dirs {
		if d == root || !d.starts_with(prefix) {
			continue
		}
		rest := d[prefix.len..]
		seg := rest.all_before('/')
		child_path := '${prefix}${seg}'
		if seen[child_path] {
			continue
		}
		seen[child_path] = true
		mut entry := m.meta[child_path] or {
			domain.Entry{
				provider_id: m.provider_name
				path:        child_path
				name:        seg
				kind:        .dir
				modified:    time.now().unix()
			}
		}
		out << entry
	}
	for fpath, entry in m.meta {
		if entry.kind == .dir || !fpath.starts_with(prefix) {
			continue
		}
		rest := fpath[prefix.len..]
		if rest.contains('/') {
			continue
		}
		if seen[fpath] {
			continue
		}
		seen[fpath] = true
		out << entry
	}
	return out
}

pub fn (m &MemoryFS) stat(path string) !domain.Entry {
	p := norm(path)
	if entry := m.meta[p] {
		return entry
	}
	if m.dirs[p] {
		return domain.Entry{
			provider_id: m.provider_name
			path:        p
			name:        if p.ends_with(':/') { p } else { p.all_after_last('/') }
			kind:        .dir
		}
	}
	return error('not found: ${p}')
}

pub fn (m &MemoryFS) exists(path string) bool {
	p := norm(path)
	return m.dirs[p] || p in m.meta
}

pub fn (m &MemoryFS) read_bytes(path string, max_bytes int) ![]u8 {
	p := norm(path)
	data := m.files[p] or { return error('file not found: ${p}') }
	if max_bytes > 0 && data.len > max_bytes {
		return data[..max_bytes].clone()
	}
	return data.clone()
}

pub fn (mut m MemoryFS) mkdir(path string) ! {
	p := norm(path)
	m.dirs[p] = true
	if p !in m.meta {
		name := if p.ends_with(':/') { p } else { p.all_after_last('/') }
		m.meta[p] = domain.Entry{
			provider_id: m.provider_name
			path:        p
			name:        name
			kind:        .dir
			modified:    time.now().unix()
			created:     time.now().unix()
		}
	}
}

pub fn (mut m MemoryFS) write_bytes(path string, data []u8) ! {
	p := norm(path)
	parent := domain.parent_path(p)
	m.mkdir(parent)!
	m.files[p] = data.clone()
	name := p.all_after_last('/')
	ext := domain.file_ext(name)
	kind := if domain.is_archive_ext(ext) { domain.EntryKind.archive } else { domain.EntryKind.file }
	now := time.now().unix()
	m.meta[p] = domain.Entry{
		provider_id: m.provider_name
		path:        p
		name:        name
		kind:        kind
		size:        i64(data.len)
		modified:    now
		created:     now
		extension:   ext
	}
}

// seed_file adds a synthetic entry with a realistic display size (without allocating GBs in RAM).
pub fn (mut m MemoryFS) seed_file(path string, content string, display_size i64, modified i64, tags []string) {
	p := norm(path)
	parent := domain.parent_path(p)
	m.mkdir(parent) or {}
	bytes := content.bytes()
	m.files[p] = bytes
	name := p.all_after_last('/')
	ext := domain.file_ext(name)
	kind := if domain.is_archive_ext(ext) { domain.EntryKind.archive } else { domain.EntryKind.file }
	sz := if display_size > 0 { display_size } else { i64(bytes.len) }
	m.meta[p] = domain.Entry{
		provider_id: m.provider_name
		path:        p
		name:        name
		kind:        kind
		size:        sz
		modified:    modified
		created:     modified - 86400 * 14
		extension:   ext
		tags:        tags
	}
}

pub fn (mut m MemoryFS) seed_dir(path string, display_size i64, item_count int, modified i64, tags []string) {
	p := norm(path)
	m.dirs[p] = true
	name := if p.ends_with(':/') { p } else { p.all_after_last('/') }
	m.meta[p] = domain.Entry{
		provider_id: m.provider_name
		path:        p
		name:        name
		kind:        .dir
		size:        display_size
		item_count:  item_count
		modified:    modified
		created:     modified - 86400 * 30
		tags:        tags
	}
}

pub fn (mut m MemoryFS) seed_symlink(path string, target string, modified i64) {
	p := norm(path)
	parent := domain.parent_path(p)
	m.mkdir(parent) or {}
	name := p.all_after_last('/')
	m.meta[p] = domain.Entry{
		provider_id: m.provider_name
		path:        p
		name:        name
		kind:        .symlink
		size:        0
		modified:    modified
		created:     modified
		target:      norm(target)
	}
}

pub fn (mut m MemoryFS) rename(old_path string, new_path string) ! {
	src := norm(old_path)
	dst := norm(new_path)
	if !m.exists(src) {
		return error('source not found: ${src}')
	}
	if m.dirs[src] {
		prefix := '${src}/'
		mut to_move := []string{}
		for d, _ in m.dirs {
			if d == src || d.starts_with(prefix) {
				to_move << d
			}
		}
		for d in to_move {
			nd := '${dst}${d[src.len..]}'
			m.dirs.delete(d)
			m.dirs[nd] = true
			if entry := m.meta[d] {
				m.meta.delete(d)
				m.meta[nd] = domain.Entry{
					...entry
					path: nd
					name: nd.all_after_last('/')
				}
			}
		}
		mut f_move := []string{}
		for fp, _ in m.files {
			if fp.starts_with(prefix) {
				f_move << fp
			}
		}
		for fp in f_move {
			nf := '${dst}${fp[src.len..]}'
			m.files[nf] = m.files[fp]
			m.files.delete(fp)
			if entry := m.meta[fp] {
				m.meta.delete(fp)
				m.meta[nf] = domain.Entry{
					...entry
					path: nf
					name: nf.all_after_last('/')
				}
			}
		}
		return
	}
	if data := m.files[src] {
		m.files[dst] = data
		m.files.delete(src)
	}
	entry := m.meta[src] or { return error('missing metadata: ${src}') }
	m.meta.delete(src)
	name := dst.all_after_last('/')
	m.meta[dst] = domain.Entry{
		...entry
		path:      dst
		name:      name
		extension: domain.file_ext(name)
	}
}

pub fn (mut m MemoryFS) remove(path string, recursive bool) ! {
	p := norm(path)
	if !m.exists(p) {
		return error('path not found: ${p}')
	}
	if m.dirs[p] {
		prefix := '${p}/'
		if !recursive {
			for d, _ in m.dirs {
				if d != p && d.starts_with(prefix) {
					return error('directory not empty: ${p}')
				}
			}
			for fp, _ in m.meta {
				if fp.starts_with(prefix) {
					return error('directory not empty: ${p}')
				}
			}
		}
		mut del_dirs := []string{}
		for d, _ in m.dirs {
			if d == p || d.starts_with(prefix) {
				del_dirs << d
			}
		}
		for d in del_dirs {
			m.dirs.delete(d)
			m.meta.delete(d)
		}
		mut del_files := []string{}
		for fp, _ in m.meta {
			if fp.starts_with(prefix) {
				del_files << fp
			}
		}
		for fp in del_files {
			m.files.delete(fp)
			m.meta.delete(fp)
		}
		return
	}
	m.files.delete(p)
	m.meta.delete(p)
}

pub fn (mut m MemoryFS) copy_file(src string, dst string) ! {
	s := norm(src)
	d := norm(dst)
	if !m.exists(s) {
		return error('source not found: ${s}')
	}
	if m.dirs[s] {
		return error('cannot copy directory via copy_file: ${s}')
	}
	data := m.files[s] or { []u8{} }
	m.write_bytes(d, data)!
	if src_entry := m.meta[s] {
		name := d.all_after_last('/')
		m.meta[d] = domain.Entry{
			...src_entry
			path:      d
			name:      name
			extension: domain.file_ext(name)
		}
	}
}

// seed_atlas_demo populates realistic ATLAS project + asset data inspired by the dossier mockups.
pub fn new_demo_memory_fs() &MemoryFS {
	mut m := new_memory_fs()
	base_ts := i64(1798550000) // Dec 2026

	m.seed_dir('C:/', 280_000_000_000, 12, base_ts, ['system'])
	m.seed_dir('C:/Program Files', 96_000_000_000, 84, base_ts - 86400, ['system'])
	m.seed_dir('C:/Windows', 38_000_000_000, 1420, base_ts - 172800, ['system'])
	m.seed_dir('C:/Tools', 4_200_000_000, 31, base_ts - 43200, ['code'])
	m.seed_dir('C:/Temp', 1_100_000_000, 19, base_ts - 3600, ['quick'])

	m.seed_dir('D:/', 760_000_000_000, 18, base_ts, ['projects'])
	m.seed_dir('D:/Games', 410_000_000_000, 14, base_ts - 86400 * 3, ['media'])
	m.seed_dir('D:/Archives', 82_000_000_000, 27, base_ts - 86400 * 7, ['archive'])
	m.seed_dir('D:/Docs', 6_400_000_000, 118, base_ts - 7200, ['docs'])
	m.seed_file('D:/README_DEMO.txt', 'This is MemoryFS demo mode. Click DEMO/LOCAL in the topbar to browse your real drives.', 1_024, base_ts - 600, ['docs'])

	m.seed_dir('E:/', 2_140_000_000_000, 24, base_ts, ['assets'])
	m.seed_dir('E:/Renders', 620_000_000_000, 412, base_ts - 2400, ['media'])
	m.seed_dir('E:/Audio', 180_000_000_000, 934, base_ts - 14400, ['media'])
	m.seed_dir('E:/Backups', 540_000_000_000, 12, base_ts - 86400 * 2, ['archive'])
	m.seed_dir('E:/Models3D', 310_000_000_000, 88, base_ts - 10800, ['media'])
	m.seed_dir('D:/Dev', 640_000_000_000, 6, base_ts, ['code'])
	m.seed_dir('D:/Dev/Projects', 420_000_000_000, 4, base_ts, ['code'])
	m.seed_dir('D:/Dev/Projects/ATLAS', 18_600_000_000, 4236, base_ts, ['project', 'atlas'])

	m.seed_dir('D:/Dev/Projects/ATLAS/domain', 240_000, 4, base_ts - 600, ['core'])
	m.seed_dir('D:/Dev/Projects/ATLAS/fs', 610_000, 3, base_ts - 900, ['core'])
	m.seed_dir('D:/Dev/Projects/ATLAS/ops', 480_000, 2, base_ts - 1200, ['core'])
	m.seed_dir('D:/Dev/Projects/ATLAS/ui_shell', 1_450_000, 5, base_ts - 300, ['ui'])
	m.seed_dir('D:/Dev/Projects/ATLAS/plugins', 4_800_000, 6, base_ts - 7200, ['ext'])
	m.seed_dir('D:/Dev/Projects/ATLAS/assets', 2_400_000_000, 48, base_ts - 86400, ['media'])
	m.seed_dir('D:/Dev/Projects/ATLAS/docs', 9_200_000, 3, base_ts - 1800, ['docs'])
	m.seed_dir('D:/Dev/Projects/ATLAS/build', 16_100_000_000, 114, base_ts - 150, ['build'])

	m.seed_file('D:/Dev/Projects/ATLAS/main.v', 'module main\n\nimport app\nimport ui_shell\n\nfn main() {\n\tprintln("ATLAS booting...")\n}\n', 24_800, base_ts - 120, ['v', 'entry'])
	m.seed_file('D:/Dev/Projects/ATLAS/v.mod', "Module {\n\tname: 'atlas'\n\tversion: '0.0.1'\n\tdependencies: ['ui']\n}\n", 3_100, base_ts - 2400, ['config'])
	m.seed_file('D:/Dev/Projects/ATLAS/README.md', '# ATLAS\n\nNext-generation cyberpunk-inspired dual-pane file manager in V + V UI.\n\n## Modes\n- Browser (dual-pane)\n- Spatial (treemap)\n- Graph (deterministic relationships)\n- Search\n- Operations\n- Plugins\n', 8_600, base_ts - 3600, ['docs'])
	m.seed_file('D:/Dev/Projects/ATLAS/atlas_config.toml', "[theme]\nname = 'neon_graphite'\nreduced_effects = false\n\n[ui]\ndensity = 'compact'\nshow_hidden = false\n", 2_200, base_ts - 4800, ['config'])
	m.seed_file('D:/Dev/Projects/ATLAS/atlas_backup_v1.zip', 'PK-DEMO-ARCHIVE', 48_500_000, base_ts - 172800, ['archive'])
	m.seed_file('D:/Dev/Projects/ATLAS/atlas_backup_v2.zip', 'PK-DEMO-ARCHIVE', 48_500_000, base_ts - 86400, ['archive'])
	m.seed_symlink('D:/Dev/Projects/ATLAS/textures_link', 'E:/Assets/Textures', base_ts - 5400)

	m.seed_dir('E:/Assets', 1_240_000_000_000, 128, base_ts - 3600, ['assets'])
	m.seed_dir('E:/Assets/Textures', 312_000_000, 12, base_ts - 1200, ['textures', 'pbr'])
	m.seed_file('E:/Assets/Textures/wall_albedo.png', '[PNG preview placeholder — 4096x4096 sRGB]', 12_400_000, base_ts - 2200, ['pbr'])
	m.seed_file('E:/Assets/Textures/wall_normal.png', '[PNG preview placeholder — 4096x4096 Linear]', 18_200_000, base_ts - 2100, ['pbr'])
	m.seed_file('E:/Assets/Textures/wall_roughness.png', '[PNG preview placeholder — 4096x4096 Grayscale]', 6_800_000, base_ts - 2000, ['pbr'])
	m.seed_file('E:/Assets/Textures/wall_spec.png', '[PNG preview placeholder — 4096x4096 Specular]', 8_400_000, base_ts - 1900, ['pbr'])
	m.seed_file('E:/Assets/Textures/neon_sign_02.png', '[PNG preview placeholder — 2048x1024 Emissive]', 6_100_000, base_ts - 4000, ['neon'])
	m.seed_file('E:/Assets/Textures/neon_sign_02_emissive.png', '[PNG preview placeholder — 2048x1024 HDR]', 5_900_000, base_ts - 3900, ['neon'])
	m.seed_file('E:/Assets/Textures/metal_panel_01.png', '[PNG preview placeholder — 2048x2048]', 4_800_000, base_ts - 8200, ['metal'])
	m.seed_file('E:/Assets/Textures/holo_grid_01.png', '[PNG preview placeholder — 1024x1024 Alpha]', 2_300_000, base_ts - 9000, ['ui'])
	m.seed_file('E:/Assets/Textures/atlas_bg.exr', '[EXR HDR image — 3840x2160 32-bit Float Linear]', 42_700_000, base_ts - 500, ['hero', 'hdr'])
	m.seed_file('E:/Assets/Textures/ui_frame.png', '[PNG preview placeholder — 1920x1080]', 1_600_000, base_ts - 6000, ['ui'])
	m.seed_file('E:/Assets/Textures/icons_sheet.png', '[PNG preview placeholder — 2048x2048 Atlas]', 5_400_000, base_ts - 7000, ['icons'])
	m.seed_file('E:/Assets/Textures/rain_backdrop.7z', '7Z-DEMO-ARCHIVE', 192_000_000, base_ts - 86400, ['archive'])

	m.seed_dir('C:/Users', 140_000_000_000, 3, base_ts, ['home'])
	m.seed_dir('C:/Users/RECLUSE', 140_000_000_000, 6, base_ts, ['home'])
	m.seed_dir('C:/Users/RECLUSE/Downloads', 18_400_000_000, 42, base_ts - 400, ['quick'])
	m.seed_file('C:/Users/RECLUSE/Downloads/v_windows_latest.zip', 'PK-DEMO', 38_200_000, base_ts - 500, ['toolchain'])
	m.seed_file('C:/Users/RECLUSE/Downloads/cyberpunk_sfx_pack.7z', '7Z-DEMO', 210_000_000, base_ts - 10800, ['audio'])
	m.seed_file('C:/Users/RECLUSE/Downloads/notes.md', '# Scratch Notes\n\n- Compare vlang/ui native vs -d ui_custom_rendering\n- Benchmark 10k row list\n', 1_240, base_ts - 600, ['notes'])

	return m
}

// seed_benchmark_10k populates 10,000 realistic synthetic entries in a single folder
// for Phase 0/1 virtualization & sorting stress testing (§4.1, §9).
pub fn (mut m MemoryFS) seed_benchmark_10k(dir string) int {
	root := norm(dir)
	m.seed_dir(root, 48_000_000_000, 10000, 1798550000, ['bench'])
	exts := ['v', 'png', 'exr', 'md', 'json', 'zip', 'toml', 'sql']
	for i := 0; i < 10000; i++ {
		ext := exts[i % exts.len]
		fname := '${root}/atlas_item_${i:05d}.${ext}'
		m.meta[fname] = domain.Entry{
			provider_id: m.provider_name
			path:        fname
			name:        'atlas_item_${i:05d}.${ext}'
			kind:        if ext == 'zip' { domain.EntryKind.archive } else { domain.EntryKind.file }
			size:        i64(1024 + (i * 193) % 50_000_000)
			modified:    1798550000 - i64(i * 17)
			created:     1798000000
			extension:   ext
			tags:        ['bench', ext]
		}
	}
	return 10000
}
