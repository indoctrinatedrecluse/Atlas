module ui_shell

import math
import ui
import app

// build_toast renders a crisp, auto-dismissing glowing notification chip
// floating in the bottom-right corner above the status bar, with optional 1-click UNDO.
pub fn build_toast(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	msg := text_trunc(state.toast_msg, 46)
	col := match state.toast_color {
		'green' { p.green }
		'yellow' { p.yellow }
		'amber' { p.amber }
		'magenta' { p.magenta }
		'red' { p.red }
		else { p.cyan }
	}
	undo_w := if state.toast_undo { 52.0 } else { 0.0 }
	tw := math.min(w - 32.0, math.max(190.0, f64(msg.len) * 6.8 + 42.0 + undo_w))
	th := 32.0
	tx := w - tw - 14.0
	ty := h - 30.0 - th - 10.0
	mut kids := [
		ui.view('toast_bar', ui.rect(0, 0, 3, th), box_flat(col, 2), []ui.Element{}),
		ui.label('toast_txt', msg, ui.rect(12, 7, tw - 22 - undo_w, 18), ui.TextStyle{
			color:       col
			size:        9
			font_family: mono_font
			bold:        true
		}),
	]
	if state.toast_undo {
		kids << ui.button('toast_undo_btn', 'UNDO', ui.rect(tw - 54, 5, 46, 22), box_bordered(p.bg_root, p.yellow, 3, 1), ui.TextStyle{
			color:       p.yellow
			size:        8
			font_family: mono_font
			bold:        true
			align:       .center
		})
	}
	return ui.button_view('toast_chip', ui.rect(tx, ty, tw, th), box_glow(p.bg_panel, col, 6, 1.2, col, 0.35, p.effects), kids)
}
