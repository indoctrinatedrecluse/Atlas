module index

#flag -DSQLITE_ENABLE_FTS5

import db.sqlite
import domain

// SQLiteIndex implements domain.IndexProvider using V's built-in db.sqlite
// with FTS5 full-text search when available (gracefully falling back to LIKE).
pub struct SQLiteIndex {
pub:
	db_path  string
	has_fts5 bool
mut:
	db sqlite.DB
}

pub fn open_sqlite_index(path string) !SQLiteIndex {
	mut db := sqlite.connect(path)!
	// High-throughput pragmas: WAL journaling, relaxed sync, in-memory temp store, 32 MB cache
	if path != ':memory:' {
		db.exec('PRAGMA journal_mode=WAL;') or {}
		db.exec('PRAGMA synchronous=NORMAL;') or {}
	}
	db.exec('PRAGMA temp_store=MEMORY;') or {}
	db.exec('PRAGMA cache_size=-32768;') or {}
	db.exec('CREATE TABLE IF NOT EXISTS entries (
		path TEXT PRIMARY KEY,
		provider_id TEXT NOT NULL,
		name TEXT NOT NULL,
		kind TEXT NOT NULL,
		size INTEGER NOT NULL,
		modified INTEGER NOT NULL,
		extension TEXT NOT NULL,
		tags TEXT NOT NULL
	);')!
	db.exec('CREATE TABLE IF NOT EXISTS saved_searches (
		name TEXT PRIMARY KEY,
		query TEXT NOT NULL
	);')!
	db.exec('CREATE TABLE IF NOT EXISTS entry_tags (
		path TEXT NOT NULL,
		tag TEXT NOT NULL,
		PRIMARY KEY (path, tag)
	);')!
	mut fts_ok := true
	db.exec("CREATE VIRTUAL TABLE IF NOT EXISTS entries_fts USING fts5(path UNINDEXED, name, extension, tags);") or {
		fts_ok = false
	}
	return SQLiteIndex{
		db_path:  path
		has_fts5: fts_ok
		db:       db
	}
}

pub fn (mut idx SQLiteIndex) close() {
	idx.db.close() or {}
}

pub fn (mut idx SQLiteIndex) upsert(entry domain.Entry) ! {
	kind_s := match entry.kind {
		.dir { 'dir' }
		.symlink { 'symlink' }
		.archive { 'archive' }
		.file { 'file' }
	}
	tags_s := entry.tags.join(' ')
	idx.db.exec_param_many('INSERT OR REPLACE INTO entries(path, provider_id, name, kind, size, modified, extension, tags) VALUES (?, ?, ?, ?, ?, ?, ?, ?);',
		[entry.path, entry.provider_id, entry.name, kind_s, entry.size.str(), entry.modified.str(),
		entry.extension, tags_s])!
	if idx.has_fts5 {
		idx.db.exec_param('DELETE FROM entries_fts WHERE path = ?;', entry.path) or {}
		idx.db.exec_param_many('INSERT INTO entries_fts(path, name, extension, tags) VALUES (?, ?, ?, ?);',
			[entry.path, entry.name, entry.extension, tags_s]) or {}
	}
}

// upsert_batch inserts or updates many entries inside a single SQLite transaction
// (50x-100x faster than autocommit-per-row!).
pub fn (mut idx SQLiteIndex) upsert_batch(entries []domain.Entry) !int {
	if entries.len == 0 {
		return 0
	}
	idx.db.exec('BEGIN TRANSACTION;')!
	mut count := 0
	for entry in entries {
		idx.upsert(entry) or {
			idx.db.exec('ROLLBACK;') or {}
			return error('index batch upsert failed for ${entry.path}: ${err.msg()}')
		}
		count++
	}
	idx.db.exec('COMMIT;') or {
		idx.db.exec('ROLLBACK;') or {}
		return err
	}
	return count
}

pub fn (mut idx SQLiteIndex) remove_path(path string) ! {
	idx.db.exec_param('DELETE FROM entries WHERE path = ?;', path)!
	if idx.has_fts5 {
		idx.db.exec_param('DELETE FROM entries_fts WHERE path = ?;', path) or {}
	}
}

pub fn (idx &SQLiteIndex) entry_count() int {
	return idx.db.q_int('SELECT COUNT(*) FROM entries;') or { 0 }
}

pub fn (mut idx SQLiteIndex) save_search(name string, query string) ! {
	idx.db.exec_param2('INSERT OR REPLACE INTO saved_searches(name, query) VALUES (?, ?);', name, query)!
}

pub fn (mut idx SQLiteIndex) delete_search(query string) ! {
	idx.db.exec_param('DELETE FROM saved_searches WHERE query = ?;', query)!
}

pub fn (idx &SQLiteIndex) list_saved_searches() []string {
	rows := idx.db.exec('SELECT query FROM saved_searches ORDER BY name;') or { return []string{} }
	return rows.map(it.vals[0])
}

pub fn (mut idx SQLiteIndex) save_tag(path string, tag string) ! {
	idx.db.exec_param2('INSERT OR IGNORE INTO entry_tags(path, tag) VALUES (?, ?);', path, tag)!
}

pub fn (idx &SQLiteIndex) load_all_tags() map[string][]string {
	mut out := map[string][]string{}
	rows := idx.db.exec('SELECT path, tag FROM entry_tags ORDER BY path, tag;') or { return out }
	for r in rows {
		mut list := out[r.vals[0]] or { []string{} }
		list << r.vals[1]
		out[r.vals[0]] = list
	}
	return out
}

pub fn (idx &SQLiteIndex) search(query domain.Query) []domain.Entry {
	q := query.text.trim_space()
	if q.len == 0 {
		return []domain.Entry{}
	}
	// Apply facet filters inside SQL before LIMIT so filtered searches never come up empty.
	mut extra_clauses := []string{}
	mut extra_params := []string{}
	if query.extensions.len > 0 {
		mut marks := []string{cap: query.extensions.len}
		for ext in query.extensions {
			marks << '?'
			extra_params << ext
		}
		extra_clauses << 'e.extension IN (${marks.join(', ')})'
	}
	if query.min_size > 0 {
		extra_clauses << 'e.size >= ?'
		extra_params << query.min_size.str()
	}
	if query.max_size > 0 {
		extra_clauses << 'e.size <= ?'
		extra_params << query.max_size.str()
	}
	if query.dirs_only {
		extra_clauses << "e.kind = 'dir'"
	}
	if query.files_only {
		extra_clauses << "e.kind != 'dir'"
	}
	extra_sql := if extra_clauses.len > 0 { ' AND ' + extra_clauses.join(' AND ') } else { '' }
	cols := 'e.path, e.provider_id, e.name, e.kind, e.size, e.modified, e.extension, e.tags'
	mut rows := []sqlite.Row{}
	if idx.has_fts5 {
		fts_q := sanitize_fts_query(q)
		if fts_q.len > 0 {
			mut params := [fts_q]
			params << extra_params
			rows = idx.db.exec_param_many('SELECT ${cols}
				FROM entries_fts f
				JOIN entries e ON e.path = f.path
				WHERE entries_fts MATCH ?${extra_sql}
				LIMIT 80;', params) or {
				[]sqlite.Row{}
			}
		}
	}
	if rows.len == 0 {
		like := '%${q}%'
		mut params := [like, like, like, like]
		params << extra_params
		rows = idx.db.exec_param_many('SELECT ${cols}
			FROM entries e
			WHERE (e.name LIKE ? OR e.extension LIKE ? OR e.tags LIKE ? OR e.path LIKE ?)${extra_sql}
			LIMIT 80;', params) or {
			return []domain.Entry{}
		}
	}
	mut out := []domain.Entry{cap: rows.len}
	for r in rows {
		kind := match r.vals[3] {
			'dir' { domain.EntryKind.dir }
			'symlink' { domain.EntryKind.symlink }
			'archive' { domain.EntryKind.archive }
			else { domain.EntryKind.file }
		}
		ext := r.vals[6]
		sz := r.vals[4].i64()
		tags := if r.vals[7].len > 0 { r.vals[7].split(' ') } else { []string{} }
		out << domain.Entry{
			path:        r.vals[0]
			provider_id: r.vals[1]
			name:        r.vals[2]
			kind:        kind
			size:        sz
			modified:    r.vals[5].i64()
			extension:   ext
			tags:        tags
		}
	}
	return out
}

// search_all_facets applies SQL WHERE filters BEFORE LIMIT so facet pills always find
// matching CODE/DOCS/MEDIA/ARCHIVE/large files even when the index holds thousands of entries.
pub fn (idx &SQLiteIndex) search_all_facets(query domain.Query) []domain.Entry {
	if query.text.trim_space().len > 0 {
		return idx.search(query)
	}
	mut clauses := []string{}
	mut params := []string{}
	if query.extensions.len > 0 {
		mut marks := []string{cap: query.extensions.len}
		for ext in query.extensions {
			marks << '?'
			params << ext
		}
		clauses << 'extension IN (${marks.join(', ')})'
	}
	if query.min_size > 0 {
		clauses << 'size >= ?'
		params << query.min_size.str()
	}
	if query.max_size > 0 {
		clauses << 'size <= ?'
		params << query.max_size.str()
	}
	if query.dirs_only {
		clauses << "kind = 'dir'"
	}
	if query.files_only {
		clauses << "kind != 'dir'"
	}
	where_sql := if clauses.len > 0 { 'WHERE ' + clauses.join(' AND ') } else { '' }
	sql := 'SELECT path, provider_id, name, kind, size, modified, extension, tags FROM entries ${where_sql} ORDER BY size DESC LIMIT 80;'
	rows := if params.len > 0 {
		idx.db.exec_param_many(sql, params) or { return []domain.Entry{} }
	} else {
		idx.db.exec(sql) or { return []domain.Entry{} }
	}
	mut out := []domain.Entry{cap: rows.len}
	for r in rows {
		kind := match r.vals[3] {
			'dir' { domain.EntryKind.dir }
			'symlink' { domain.EntryKind.symlink }
			'archive' { domain.EntryKind.archive }
			else { domain.EntryKind.file }
		}
		tags := if r.vals[7].len > 0 { r.vals[7].split(' ') } else { []string{} }
		out << domain.Entry{
			path:        r.vals[0]
			provider_id: r.vals[1]
			name:        r.vals[2]
			kind:        kind
			size:        r.vals[4].i64()
			modified:    r.vals[5].i64()
			extension:   r.vals[6]
			tags:        tags
		}
	}
	return out
}

fn sanitize_fts_query(raw string) string {
	cleaned := raw.replace('"', '').replace("'", '').replace('*', '').trim_space()
	parts := cleaned.split(' ').filter(it.len > 0)
	if parts.len == 0 {
		return ''
	}
	mut terms := []string{cap: parts.len}
	for p in parts {
		terms << '"${p}"*'
	}
	return terms.join(' ')
}
