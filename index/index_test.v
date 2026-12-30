module index

import domain

fn test_sqlite_index_upsert_search_remove() {
	mut idx := open_sqlite_index(':memory:') or { panic('open sqlite failed: ${err}') }
	defer { idx.close() }

	idx.upsert(domain.Entry{
		provider_id: 'demo'
		path:        'E:/Assets/Textures/wall_albedo.png'
		name:        'wall_albedo.png'
		kind:        .file
		size:        12400000
		modified:    1700000000
		extension:   'png'
		tags:        ['pbr', 'cyberpunk']
	}) or { panic(err) }
	idx.upsert(domain.Entry{
		provider_id: 'demo'
		path:        'D:/Dev/ATLAS/main.v'
		name:        'main.v'
		kind:        .file
		size:        24800
		modified:    1700000100
		extension:   'v'
		tags:        ['source', 'entry']
	}) or { panic(err) }

	assert idx.entry_count() == 2

	hits := idx.search(domain.Query{ text: 'wall' })
	assert hits.len == 1
	assert hits[0].name == 'wall_albedo.png'

	tag_hits := idx.search(domain.Query{ text: 'cyberpunk' })
	assert tag_hits.len == 1

	idx.remove_path('D:/Dev/ATLAS/main.v') or { panic(err) }
	assert idx.entry_count() == 1
}
