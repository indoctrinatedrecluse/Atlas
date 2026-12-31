module ui_shell

import math
import ui
import app

// build_conflict_modal prompts the user on copy/move name collisions:
// SKIP, OVERWRITE, KEEP BOTH (with optional Apply to All for batch ops).
pub fn build_conflict_modal(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	backdrop := ui.view('modal_backdrop', ui.rect(0, 0, w, h), ui.BoxStyle{
		bg:      0x000000
		opacity: 0.65
	}, []ui.Element{})

	mw := math.min(500.0, w - 64.0)
	mh := 178.0
	mx := (w - mw) / 2.0
	my := (h - mh) / 2.0
	name := state.conflict_dst.all_after_last('/')
	rem := state.conflict_remaining.len
	sub := if rem > 0 {
		'${text_trunc(name, 42)} already exists (+${rem} more in batch).'
	} else {
		'${text_trunc(name, 48)} already exists in destination.'
	}
	bw := (mw - 48.0) / 3.0

	card := ui.view('conflict_card', ui.rect(mx, my, mw, mh), box_glow(p.bg_panel, p.amber, 8, 1.2, p.amber, 0.30, p.effects), [
		ui.label('cf_title', 'FILE CONFLICT · ${state.conflict_kind.to_upper()}', ui.rect(16, 14, mw - 76, 20), ui.TextStyle{
			color:       p.amber
			size:        12
			font_family: mono_font
			bold:        true
		}),
		ui.button('modal_close', 'ESC', ui.rect(mw - 58, 11, 42, 22), box_bordered(p.bg_panel_alt, p.border, 3, 1), ui.TextStyle{
			color:       p.ink_muted
			size:        9
			font_family: mono_font
			align:       .center
		}),
		ui.label('cf_body', sub, ui.rect(16, 44, mw - 32, 34), ui.TextStyle{
			color:  p.ink
			size:   10
			lines:  0
			valign: .top
		}),
		ui.button('cf_apply_all', if state.conflict_apply_all { '[x] APPLY TO ALL REMAINING' } else { '[ ] APPLY TO ALL REMAINING' }, ui.rect(16, 86, 220, 22), box_bordered(p.bg_surface, if state.conflict_apply_all { p.cyan } else { p.border_soft }, 4, 1), ui.TextStyle{
			color:       if state.conflict_apply_all { p.cyan } else { p.ink_muted }
			size:        8
			font_family: mono_font
			bold:        state.conflict_apply_all
			align:       .center
		}),
		ui.button('cf_skip', 'SKIP', ui.rect(16, 124, bw, 34), box_bordered(p.bg_panel_alt, p.border, 4, 1), ui.TextStyle{
			color:       p.ink_muted
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('cf_keep_both', 'KEEP BOTH', ui.rect(24 + bw, 124, bw, 34), box_bordered(p.cyan_dim, p.cyan, 4, 1), ui.TextStyle{
			color:       p.cyan
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		}),
		ui.button('cf_overwrite', 'OVERWRITE', ui.rect(32 + bw * 2, 124, bw, 34), box_flat(p.amber, 4), ui.TextStyle{
			color:       p.on_accent
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		}),
	])
	return ui.view('modal_layer', ui.rect(0, 0, w, h), box_flat_transparent(), [
		backdrop,
		card,
	])
}

// build_recent_dirs_modal renders ATLAS's Ctrl+P Recent Folders quick-jump list.
pub fn build_recent_dirs_modal(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	backdrop := ui.view('modal_backdrop', ui.rect(0, 0, w, h), ui.BoxStyle{
		bg:      0x000000
		opacity: 0.62
	}, []ui.Element{})

	mw := math.min(540.0, w - 64.0)
	max_show := math.min(state.recent_dirs.len, 12)
	mh := 66.0 + f64(math.max(1, max_show)) * 28.0
	mx := (w - mw) / 2.0
	my := math.max(56.0, (h - mh) * 0.25)

	mut kids := [
		ui.label('rec_title', 'RECENT FOLDERS  (Ctrl+P)', ui.rect(14, 12, mw - 76, 18), ui.TextStyle{
			color:       p.cyan
			size:        11
			font_family: mono_font
			bold:        true
		}),
		ui.button('modal_close', 'ESC', ui.rect(mw - 58, 9, 44, 22), box_bordered(p.bg_panel_alt, p.border, 3, 1), ui.TextStyle{
			color:       p.ink_muted
			size:        9
			font_family: mono_font
			align:       .center
		}),
	]
	mut y := 42.0
	if max_show == 0 {
		kids << ui.label('rec_empty', 'No visited folders recorded yet.', ui.rect(14, y + 4, mw - 28, 20), ui.TextStyle{
			color: p.ink_dim
			size:  10
			align: .center
		})
	} else {
		for i := 0; i < max_show; i++ {
			dir := state.recent_dirs[i]
			nm := dir.all_after_last('/')
			kids << ui.button_view('recent_dir_${i}', ui.rect(12, y, mw - 24, 24), box_bordered(p.bg_surface, p.border_soft, 4, 1), [
				ui.label('recl_${i}', text_trunc(if nm.len > 0 { nm } else { dir }, 18), ui.rect(8, 4, 130, 16), ui.TextStyle{
					color: p.yellow
					size:  9
					bold:  true
				}),
				ui.label('recp_${i}', text_trunc(dir, 48), ui.rect(144, 5, mw - 180, 14), ui.TextStyle{
					color:       p.ink_muted
					size:        8
					font_family: mono_font
				}),
			])
			y += 28.0
		}
	}
	return ui.view('modal_layer', ui.rect(0, 0, w, h), box_flat_transparent(), [
		backdrop,
		ui.view('recent_card', ui.rect(mx, my, mw, mh), box_glow(p.bg_panel, p.cyan, 8, 1.2, p.cyan, 0.30, p.effects), kids),
	])
}
