module ui_shell

import math
import ui
import app

enum MdKind {
	h1
	h2
	h3
	bullet
	quote
	paragraph
	blank
}

struct MdLine {
	kind MdKind
	text string
}

fn strip_inline_md(raw string) string {
	return raw.replace('**', '').replace('__', '').replace('`', '').trim_space()
}

fn wrap_md_text(text string, max_chars int) []string {
	if max_chars <= 8 || text.len <= max_chars {
		return [text]
	}
	words := text.split(' ')
	mut lines := []string{}
	mut cur := ''
	for w in words {
		if w.len == 0 {
			continue
		}
		if cur.len == 0 {
			cur = w
		} else if cur.len + 1 + w.len <= max_chars {
			cur += ' ${w}'
		} else {
			lines << cur
			cur = w
		}
	}
	if cur.len > 0 {
		lines << cur
	}
	return lines
}

fn parse_markdown_lines(md string, max_chars int) []MdLine {
	mut out := []MdLine{}
	for raw in md.split_into_lines() {
		t := raw.trim_space()
		if t.len == 0 {
			if out.len > 0 && out.last().kind != .blank {
				out << MdLine{ kind: .blank }
			}
			continue
		}
		if t.starts_with('### ') {
			out << MdLine{ kind: .h3, text: strip_inline_md(t[4..]) }
		} else if t.starts_with('## ') {
			out << MdLine{ kind: .h2, text: strip_inline_md(t[3..]) }
		} else if t.starts_with('# ') {
			out << MdLine{ kind: .h1, text: strip_inline_md(t[2..]) }
		} else if t.starts_with('- ') || t.starts_with('* ') {
			wrapped := wrap_md_text(strip_inline_md(t[2..]), math.max(24, max_chars - 4))
			for i, wl in wrapped {
				out << MdLine{
					kind: if i == 0 { MdKind.bullet } else { MdKind.paragraph }
					text: if i == 0 { wl } else { '  ${wl}' }
				}
			}
		} else if t.starts_with('> ') {
			for wl in wrap_md_text(strip_inline_md(t[2..]), math.max(24, max_chars - 4)) {
				out << MdLine{ kind: .quote, text: wl }
			}
		} else {
			for wl in wrap_md_text(strip_inline_md(t), max_chars) {
				out << MdLine{ kind: .paragraph, text: wl }
			}
		}
	}
	return out
}

// build_updater_modal renders ATLAS's theme-consistent cyberpunk auto-updater dialog
// with parsed Markdown release notes and one-click SHA-256 verified install.
pub fn build_updater_modal(state &app.AppState, w f64, h f64, p Palette) ui.Element {
	backdrop := ui.view('modal_backdrop', ui.rect(0, 0, w, h), ui.BoxStyle{
		bg:      0x000000
		opacity: 0.68
	}, []ui.Element{})

	info := state.update_info
	avail := info.available
	accent := if avail { p.yellow } else { p.cyan }
	mw := math.min(620.0, w - 64.0)
	mh := math.min(460.0, h - 80.0)
	mx := (w - mw) / 2.0
	my := math.max(40.0, (h - mh) / 2.0)

	hdr_title := if avail {
		'UPDATE AVAILABLE · v${info.current_ver} -> v${info.latest_ver}'
	} else if info.latest_ver.len > 0 {
		'ATLAS IS UP TO DATE · v${info.current_ver}'
	} else {
		'ATLAS AUTO-UPDATER · v${app.app_version}'
	}

	mode_lbl := if info.installed_mode {
		'SETUP · ${text_trunc(info.install_dir, 36)}'
	} else {
		'PORTABLE ZIP'
	}

	mut kids := [
		ui.view('upd_top_bar', ui.rect(1, 1, mw - 2, 3), box_gradient(p.yellow, p.cyan, 0, 1, p.yellow, 0, p.effects), []ui.Element{}),
		ui.label('upd_title', hdr_title, ui.rect(16, 14, mw - 96, 20), ui.TextStyle{
			color:       accent
			size:        12
			font_family: mono_font
			bold:        true
		}),
		ui.button('modal_close', 'ESC', ui.rect(mw - 60, 11, 44, 22), box_bordered(p.bg_panel_alt, p.border, 3, 1), ui.TextStyle{
			color:       p.ink_muted
			size:        9
			font_family: mono_font
			align:       .center
		}),
		ui.view('upd_mode_pill', ui.rect(16, 38, math.min(mw - 32, 320.0), 20), box_bordered(p.bg_surface, if info.installed_mode { p.green } else { p.cyan }, 4, 1), [
			ui.label('upd_mode_lbl', mode_lbl, ui.rect(8, 3, math.min(mw - 48, 304.0), 14), ui.TextStyle{
				color:       if info.installed_mode { p.green } else { p.cyan }
				size:        8
				font_family: mono_font
				bold:        true
			}),
		]),
		ui.label('upd_sha_tag', 'SHA-256 VERIFIED', ui.rect(mw - 140, 41, 124, 14), ui.TextStyle{
			color:       p.ink_dim
			size:        8
			font_family: mono_font
			bold:        true
			align:       .right
		}),
		ui.label('upd_notes_hdr', 'RELEASE NOTES', ui.rect(16, 68, 200, 14), ui.TextStyle{
			color:       p.cyan
			size:        8
			font_family: mono_font
			bold:        true
		}),
	]

	// Scrollable Markdown Release Notes panel
	notes_y := 86.0
	notes_h := math.max(120.0, mh - 186.0)
	notes_w := mw - 32.0
	raw_notes := if info.manifest.release_notes.trim_space().len > 0 {
		info.manifest.release_notes
	} else if info.message.len > 0 {
		info.message
	} else {
		'No release notes published for this build yet.'
	}
	max_chars := math.max(40, int((notes_w - 34.0) / 6.0))
	md_lines := parse_markdown_lines(raw_notes, max_chars)

	mut md_els := []ui.Element{}
	mut ry := 8.0
	for i, ml in md_lines {
		match ml.kind {
			.blank {
				ry += 6.0
			}
			.h1, .h2 {
				ry += 4.0
				md_els << ui.label('upd_md_${i}', ml.text.to_upper(), ui.rect(10, ry, notes_w - 24, 18), ui.TextStyle{
					color:       p.yellow
					size:        10
					font_family: mono_font
					bold:        true
				})
				ry += 20.0
				md_els << ui.view('upd_md_d_${i}', ui.rect(10, ry - 2, notes_w - 28, 1), box_flat(p.border_soft, 0), []ui.Element{})
			}
			.h3 {
				ry += 4.0
				md_els << ui.label('upd_md_${i}', ml.text.to_upper(), ui.rect(10, ry, notes_w - 24, 16), ui.TextStyle{
					color:       p.cyan
					size:        9
					font_family: mono_font
					bold:        true
				})
				ry += 18.0
			}
			.bullet {
				md_els << ui.view('upd_md_b_${i}', ui.rect(12, ry + 6, 5, 5), box_flat(p.magenta, 2), []ui.Element{})
				md_els << ui.label('upd_md_${i}', ml.text, ui.rect(24, ry, notes_w - 36, 16), ui.TextStyle{
					color: p.ink
					size:  10
				})
				ry += 17.0
			}
			.quote {
				md_els << ui.view('upd_md_q_${i}', ui.rect(12, ry + 1, 2, 14), box_flat(p.cyan, 1), []ui.Element{})
				md_els << ui.label('upd_md_${i}', ml.text, ui.rect(20, ry, notes_w - 32, 16), ui.TextStyle{
					color: p.ink_muted
					size:  9
				})
				ry += 17.0
			}
			.paragraph {
				md_els << ui.label('upd_md_${i}', ml.text, ui.rect(24, ry, notes_w - 36, 16), ui.TextStyle{
					color: p.ink_muted
					size:  10
				})
				ry += 16.0
			}
		}
	}

	kids << ui.view('upd_notes_box', ui.rect(16, notes_y, notes_w, notes_h), box_bordered(p.bg_root, p.border_soft, 5, 1), [
		ui.scroll('upd_notes_scroll', ui.rect(2, 2, notes_w - 4, notes_h - 4), p.bg_root, md_els),
	])

	// Live progress / error strip
	status_y := notes_y + notes_h + 10.0
	status_txt := if state.update_error_msg.len > 0 {
		state.update_error_msg
	} else if state.update_progress_msg.len > 0 {
		state.update_progress_msg
	} else if avail {
		if info.installed_mode {
			'Clicking INSTALL & RESTART downloads, verifies SHA-256, closes ATLAS, and upgrades in place.'
		} else {
			'Clicking DOWNLOAD ZIP fetches the portable archive and verifies SHA-256 before revealing it.'
		}
	} else {
		info.message
	}
	status_col := if state.update_error_msg.len > 0 {
		p.red
	} else if state.update_installing {
		p.cyan
	} else if avail {
		p.green
	} else {
		p.ink_muted
	}
	kids << ui.view('upd_status_bar', ui.rect(16, status_y, notes_w, 30), box_bordered(p.bg_surface, if state.update_error_msg.len > 0 { p.red } else { p.border_soft }, 4, 1), [
		ui.label('upd_status_lbl', status_txt, ui.rect(10, 6, notes_w - 20, 18), ui.TextStyle{
			color:       status_col
			size:        9
			font_family: mono_font
		}),
	])

	// Footer actions
	btn_y := mh - 46.0
	kids << ui.button('update_recheck', 'RECHECK', ui.rect(16, btn_y, 82, 32), box_bordered(p.bg_panel_alt, p.border, 4, 1), ui.TextStyle{
		color:       p.ink_muted
		size:        9
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('update_open_release', 'GITHUB', ui.rect(104, btn_y, 82, 32), box_bordered(p.bg_panel_alt, p.cyan, 4, 1), ui.TextStyle{
		color:       p.cyan
		size:        9
		font_family: mono_font
		bold:        true
		align:       .center
	})
	kids << ui.button('modal_close_btn', if avail { 'LATER' } else { 'CLOSE' }, ui.rect(mw - 252, btn_y, 82, 32), box_bordered(p.bg_panel_alt, p.border, 4, 1), ui.TextStyle{
		color:       p.ink_muted
		size:        9
		font_family: mono_font
		bold:        true
		align:       .center
	})
	if avail {
		install_lbl := if state.update_installing {
			'INSTALLING...'
		} else if info.installed_mode {
			'INSTALL & RESTART'
		} else {
			'DOWNLOAD ZIP'
		}
		kids << ui.button('update_install_now', install_lbl, ui.rect(mw - 162, btn_y, 146, 32), box_glow(if state.update_installing { p.cyan_dim } else { p.yellow }, p.yellow, 4, 1, p.yellow, 0.30, p.effects && !state.update_installing), ui.TextStyle{
			color:       if state.update_installing { p.cyan } else { p.on_accent }
			size:        9
			font_family: mono_font
			bold:        true
			align:       .center
		})
	}

	return ui.view('modal_layer', ui.rect(0, 0, w, h), box_flat_transparent(), [
		backdrop,
		cyber_panel('updater_card', ui.rect(mx, my, mw, mh), accent, p.cyan, 0.94, p, kids),
	])
}
