module ui_shell

import math
import ui
import app

// build_toast renders a crisp, auto-dismissing glowing notification chip
// floating in the bottom-right corner above the status bar.
pub fn build_toast(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	msg := text_trunc(state.toast_msg, 52)
	col := match state.toast_color {
		'green' { p.green }
		'yellow' { p.yellow }
		'magenta' { p.magenta }
		'red' { p.red }
		else { p.cyan }
	}
	tw := math.min(w - 32.0, math.max(190.0, f64(msg.len) * 6.8 + 38.0))
	th := 32.0
	tx := w - tw - 14.0
	ty := h - 30.0 - th - 10.0
	return ui.button_view('toast_chip', ui.rect(tx, ty, tw, th), box_glow(p.bg_panel, col, 6, 1.2, col, 0.35, p.effects), [
		ui.view('toast_bar', ui.rect(0, 0, 3, th), box_flat(col, 2), []ui.Element{}),
		ui.label('toast_txt', msg, ui.rect(12, 7, tw - 22, 18), ui.TextStyle{
			color:       col
			size:        9
			font_family: mono_font
			bold:        true
		}),
	])
}
