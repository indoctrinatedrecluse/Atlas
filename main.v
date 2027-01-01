@[has_globals]
module main

import os
import ui
import app
import fs
import ui_shell

const window_title = 'ATLAS — Next-Gen File Manager'

__global atlas_app = &app.AppState(unsafe { nil })
__global icon_applied = false
__global chrome_applied = false

fn build() ui.Element {
	return ui_shell.build_shell(atlas_app)
}

fn on_event(id string) {
	ui_shell.handle_event(mut atlas_app, id)
}

fn on_key_event(ev ui.KeyEvent) {
	ui_shell.handle_key_event(mut atlas_app, ev)
}

fn on_scroll(id string) {
	ui_shell.handle_scroll(mut atlas_app, id)
}

fn on_drop(ev ui.DropEvent) {
	if ev.paths.len > 0 {
		atlas_app.handle_external_drop(ev.paths)
		ui.refresh()
	}
}

fn on_mouse_button(button int, down bool, x f64, y f64) {
	ui_shell.handle_mouse_button(mut atlas_app, button, down, x, y)
}

fn on_pointer_move(x f64, y f64) {
	ui_shell.handle_pointer_move(mut atlas_app, x, y)
}

// asset_path resolves a bundled runtime asset from the cwd or the exe directory
// (installer shortcuts and Explorer context-menu launches don't share a working dir).
fn asset_path(name string) string {
	candidates := [
		os.join_path(os.getwd(), 'assets', name),
		os.join_path(os.dir(os.executable()), 'assets', name),
	]
	for c in candidates {
		if os.exists(c) {
			return c
		}
	}
	return os.join_path(os.getwd(), 'assets', name)
}

// schedule_tick polls live Win32 CPU/RAM telemetry and completed background queue jobs.
fn schedule_tick() {
	ui.after(1.5, fn () {
		if !icon_applied {
			ico := asset_path('atlas.ico')
			if fs.apply_window_icon(window_title, ico) {
				icon_applied = true
			}
		}
		if !chrome_applied {
			cur := asset_path('atlas_cursor.cur')
			if fs.apply_window_chrome(window_title, cur, 960, 640) {
				chrome_applied = true
			}
		}
		if atlas_app.tick() {
			ui.request_refresh()
		}
		if atlas_app.update_ready_quit {
			atlas_app.update_ready_quit = false
			atlas_app.engine.request_stop()
			if !atlas_app.engine.wait_for_worker(3000) {
				// Worker still mid-transfer: re-arm and retry on the next tick rather than corrupt it.
				atlas_app.status = 'Background transfer still running — waiting to exit safely...'
				atlas_app.update_ready_quit = true
				schedule_tick()
				return
			}
			atlas_app.persist_config()
			ui.after(0.45, fn () {
				exit(0)
			})
			return
		}
		schedule_tick()
	})
}

fn main() {
	mut first_arg := ''
	for arg in os.args[1..] {
		if !arg.starts_with('-') && arg.len > 0 {
			first_arg = arg
			break
		}
	}
	if '--demo' !in os.args {
		cfg := app.load_config(app.config_path())
		if cfg.single_instance && !fs.acquire_single_instance(first_arg) {
			exit(0)
		}
	}
	if '--demo' in os.args {
		atlas_app = app.new_demo_state()
	} else {
		atlas_app = app.new_local_state()
	}
	// Support Explorer "Open in ATLAS" (%1 / %V) and CLI folder/file arguments.
	if first_arg.len > 0 {
		atlas_app.open_external_path(first_arg)
	}
	if sheet := ui.parse_stylesheet(ui_shell.atlas_stylesheet()) {
		ui.set_global_stylesheet(sheet)
		ui.set_stylesheet_dark(true)
	}
	ui.on_key_event(on_key_event)
	ui.on_scroll(on_scroll)
	ui.on_drop(on_drop)
	ui.on_mouse_button(on_mouse_button)
	ui.on_pointer_move(on_pointer_move)
	// Try applying the live Win32 titlebar/taskbar icon immediately after window opens.
	ui.after(0.25, fn () {
		ico := asset_path('atlas.ico')
		if fs.apply_window_icon(window_title, ico) {
			icon_applied = true
		}
		cur := asset_path('atlas_cursor.cur')
		if fs.apply_window_chrome(window_title, cur, 960, 640) {
			chrome_applied = true
		}
		// Single background update-manifest check per app open.
		atlas_app.start_auto_update_check()
	})
	schedule_tick()
	ui.run_window(window_title, 1400, 860, build, on_event)
	// Normal window close: stop and drain the background worker before persisting state.
	atlas_app.engine.request_stop()
	atlas_app.engine.wait_for_worker(3000)
	atlas_app.persist_config()
}
