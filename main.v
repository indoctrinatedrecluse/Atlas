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
		atlas_app.open_external_path(ev.paths[0])
		ui.refresh()
	}
}

fn on_mouse_button(button int, down bool, x f64, y f64) {
	ui_shell.handle_mouse_button(mut atlas_app, button, down, x, y)
}

fn on_pointer_move(x f64, y f64) {
	ui_shell.handle_pointer_move(mut atlas_app, x, y)
}

// schedule_tick polls live Win32 CPU/RAM telemetry and completed background queue jobs.
fn schedule_tick() {
	ui.after(1.5, fn () {
		if !icon_applied {
			ico := os.join_path(os.getwd(), 'assets', 'atlas.ico')
			if fs.apply_window_icon(window_title, ico) {
				icon_applied = true
			}
		}
		if atlas_app.tick() {
			ui.request_refresh()
		}
		schedule_tick()
	})
}

fn main() {
	if '--demo' in os.args {
		atlas_app = app.new_demo_state()
	} else {
		atlas_app = app.new_local_state()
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
		ico := os.join_path(os.getwd(), 'assets', 'atlas.ico')
		if fs.apply_window_icon(window_title, ico) {
			icon_applied = true
		}
	})
	schedule_tick()
	ui.run_window(window_title, 1400, 860, build, on_event)
}
