module app

fn test_palette_filtering() {
	mut state := new_demo_state()
	all := palette_commands(state)
	assert all.len >= 18

	state.palette_query = 'rename'
	filtered := palette_commands(state)
	assert filtered.len >= 2
	assert filtered.any(it.id == 'cmd_rename')
	assert filtered.any(it.id == 'cmd_batch_rename')
}

fn test_multi_select_and_batch_rename() {
	mut state := new_demo_state()
	state.create_empty_file('a_tmp.txt')
	state.create_empty_file('b_tmp.txt')
	state.clear_selection()
	state.toggle_select_path('D:/Dev/Projects/ATLAS/a_tmp.txt')
	state.toggle_select_path('D:/Dev/Projects/ATLAS/b_tmp.txt')
	assert state.selected_count() == 2
	state.apply_batch_rename('shot_{n}')
	assert state.provider.exists('D:/Dev/Projects/ATLAS/shot_01.txt')
	assert state.provider.exists('D:/Dev/Projects/ATLAS/shot_02.txt')
	assert state.selected_count() == 0
}

fn test_new_folder_and_rename_modals() {
	mut state := new_demo_state()
	state.open_new_folder_modal()
	assert state.modal == .new_folder
	state.confirm_modal('shaders_lab')
	assert state.modal == .none
	assert state.provider.exists('D:/Dev/Projects/ATLAS/shaders_lab')

	state.select_by_path('D:/Dev/Projects/ATLAS/shaders_lab')
	state.open_rename_modal()
	assert state.modal == .rename
	state.confirm_modal('shaders_v2')
	assert state.provider.exists('D:/Dev/Projects/ATLAS/shaders_v2')
	assert !state.provider.exists('D:/Dev/Projects/ATLAS/shaders_lab')
}

fn test_tabs_grid_and_tag_filter() {
	mut state := new_demo_state()
	start_tabs := state.tabs.len
	state.new_tab()
	assert state.tabs.len == start_tabs + 1
	state.close_tab(state.tabs.len - 1)
	assert state.tabs.len == start_tabs
	state.switch_tab(0)

	assert state.left.view_mode == .grid
	state.toggle_view_mode(.left)
	assert state.left.view_mode == .list

	all_len := state.left.filtered.len
	state.set_tag_filter('dir')
	assert state.left.filtered.len > 0
	assert state.left.filtered.len < all_len
	state.set_tag_filter('dir') // toggle back off
	assert state.left.filtered.len == all_len
}

fn test_custom_tags_and_telemetry() {
	mut state := new_demo_state()
	entry := state.left.selected_entry() or { panic('expected entry') }
	state.open_add_tag_modal()
	state.confirm_modal('Hero')
	tags := state.entry_tags(entry)
	assert 'hero' in tags
	assert state.telemetry.cpu_history.len == 12
	assert state.telemetry.ram_history.len == 12
}

fn test_spatial_filter_and_escalate() {
	mut state := new_demo_state()
	state.set_mode(.spatial)
	root := state.active_pane_ref().path
	total := state.spatial_ranked_entries().len
	assert total > 0

	state.spatial_filter = 'readme'
	narrowed := state.spatial_ranked_entries()
	assert narrowed.len > 0 && narrowed.len < total

	// Escalate promotes query into recursive Search scoped to current Spatial folder.
	state.escalate_spatial_search()
	assert state.mode == .search
	assert state.spatial_filter == ''
	assert state.search_scope_root == root
	assert state.search_results.len > 0
	for hit in state.search_results {
		assert hit.path.starts_with(root)
	}

	// Clearing scope widens back to normal search.
	state.clear_search_scope()
	assert state.search_scope_root == ''

	// Leaving SPATIAL clears any active inline filter.
	state.set_mode(.spatial)
	state.spatial_filter = 'tmp'
	state.set_mode(.browser)
	assert state.spatial_filter == ''
}

fn test_spatial_default_and_shortcuts() {
	mut state := new_demo_state()
	assert state.mode == .spatial

	ranked := state.spatial_ranked_entries()
	assert ranked.len >= 3

	// Ctrl+A / invert respect Spatial's active inline filter.
	state.spatial_filter = 'readme'
	narrowed := state.spatial_ranked_entries()
	assert narrowed.len > 0 && narrowed.len < ranked.len
	state.select_all_active()
	assert state.selected_count() == narrowed.len
	state.invert_selection()
	assert state.selected_count() == 0

	// Clear filter and test arrow movement + page sync.
	state.spatial_filter = ''
	state.select_by_path(ranked[0].path)
	state.move_spatial_selection(2, 2)
	assert state.active_pane_ref().selected_path == ranked[2].path
	assert state.spatial_page == 1

	// Ctrl toggle and Shift range selection on Spatial tiles.
	state.clear_selection()
	state.click_spatial_tile(0, false, false)
	state.click_spatial_tile(2, true, false)
	assert state.selected_count() == 1
	assert state.is_path_selected(ranked[2].path)
	state.click_spatial_tile(0, false, true)
	assert state.selected_count() == 3

	// First arrow with nothing focused selects the first ranked item.
	state.clear_selection()
	state.active_pane = .left
	state.left.selected_path = ''
	state.move_spatial_selection(1, 2)
	assert state.active_pane_ref().selected_path == ranked[0].path

	// Selections hidden by the inline filter still drive operations and the header count.
	state.clear_selection()
	state.click_spatial_tile(0, true, false)
	assert state.active_selected_count() == 1
	state.spatial_filter = 'zzzz_no_match'
	assert state.spatial_ranked_entries().len == 0
	assert state.active_selected_entries().len == 1
	assert state.active_selected_entries()[0].path == ranked[0].path
	assert state.active_selected_count() == 1
	state.spatial_filter = ''

	// Selecting in Spatial keeps the active pane even when both panes show the same folder.
	state.navigate(.right, state.left.path, true)
	state.active_pane = .right
	rranked := state.spatial_ranked_entries()
	assert rranked.len == ranked.len
	assert state.select_path_in_active_pane(rranked[0].path)
	assert state.active_pane == .right
	assert state.active_pane_ref().selected_path == rranked[0].path
}
