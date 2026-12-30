module fs

import os

fn test_read_image_meta_and_zip_roundtrip() {
	// Test pure-V PNG header parser on ATLAS's real 256x256 icon!
	if os.exists('assets/atlas_icon.png') {
		meta := read_image_meta('assets/atlas_icon.png') or { panic('expected PNG metadata') }
		assert meta.format == 'PNG'
		assert meta.width == 256
		assert meta.height == 256
	}

	// Test real bsdtar zip creation + virtual folder browsing
	tmp_dir := os.join_path(os.temp_dir(), 'atlas_zip_test')
	os.rmdir_all(tmp_dir) or {}
	os.mkdir_all(os.join_path(tmp_dir, 'sub')) or { panic(err) }
	defer { os.rmdir_all(tmp_dir) or {} }

	os.write_file(os.join_path(tmp_dir, 'alpha.txt'), 'hello') or { panic(err) }
	os.write_file(os.join_path(tmp_dir, 'sub', 'beta.txt'), 'world') or { panic(err) }

	zip_path := os.join_path(tmp_dir, 'bundle.zip')
	create_zip_archive(tmp_dir, ['alpha.txt', 'sub'], zip_path) or { panic(err) }
	assert os.exists(zip_path)

	root_items := list_archive_dir(zip_path, '', 50) or { panic(err) }
	assert root_items.len == 2

	sub_items := list_archive_dir(zip_path, 'sub', 50) or { panic(err) }
	assert sub_items.len == 1
	assert sub_items[0].name == 'beta.txt'
}
