module domain

fn test_format_bytes() {
	assert format_bytes(0) == '0 B'
	assert format_bytes(512) == '512 B'
	assert format_bytes(1024) == '1.00 KB'
	assert format_bytes(15 * 1024 * 1024) == '15.0 MB'
}

fn test_breadcrumbs_windows() {
	crumbs := breadcrumbs('D:/Dev/Projects/ATLAS')
	assert crumbs.len == 4
	assert crumbs[0].path == 'D:/'
	assert crumbs[1].path == 'D:/Dev'
	assert crumbs[3].label == 'ATLAS'
	assert crumbs[3].path == 'D:/Dev/Projects/ATLAS'
}

fn test_stem_pair_and_duplicate_size_graph() {
	entries := [
		Entry{ path: 'E:/Textures/wall_albedo.png', name: 'wall_albedo.png', kind: .file, size: 1000, extension: 'png' },
		Entry{ path: 'E:/Textures/wall_normal.png', name: 'wall_normal.png', kind: .file, size: 2000, extension: 'png' },
		Entry{ path: 'E:/Textures/copy_a.bin', name: 'copy_a.bin', kind: .file, size: 4096, extension: 'bin' },
		Entry{ path: 'E:/Textures/copy_b.bin', name: 'copy_b.bin', kind: .file, size: 4096, extension: 'bin' },
	]
	edges := build_graph_edges(entries)
	assert edges.len == 2
	assert edges[0].kind == .stem_pair
	assert edges[1].kind == .duplicate_size
}

fn test_sort_dirs_first() {
	entries := [
		Entry{ name: 'z_file.txt', kind: .file, size: 10 },
		Entry{ name: 'b_dir', kind: .dir, size: 0 },
		Entry{ name: 'a_file.txt', kind: .file, size: 50 },
		Entry{ name: 'a_dir', kind: .dir, size: 0 },
	]
	sorted := sort_entries(entries, .name, .asc)
	assert sorted[0].name == 'a_dir'
	assert sorted[1].name == 'b_dir'
	assert sorted[2].name == 'a_file.txt'
	assert sorted[3].name == 'z_file.txt'
}

fn test_sanitize_text_preview_binary() {
	assert sanitize_text_preview([u8(0x89), 0x50, 0x4e, 0x00, 0x0d], 100).starts_with('[binary content')
}
