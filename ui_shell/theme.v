module ui_shell

import domain

pub const mono_font = 'Consolas'

// Palette captures ATLAS's visual system (§2.2):
// deep obsidian-graphite surfaces, luminous cyan nav, neon magenta media,
// high-visibility cyberpunk yellow active accents, plus accessible high-contrast mode.
pub struct Palette {
pub:
	bg_root       u32
	bg_surface    u32
	bg_surface_hi u32
	bg_panel      u32
	bg_panel_alt  u32
	bg_row_hover  u32
	bg_row_active u32
	border        u32
	border_soft   u32
	border_focus  u32
	ink           u32
	ink_muted     u32
	ink_dim       u32
	cyan          u32
	cyan_dim      u32
	magenta       u32
	magenta_dim   u32
	yellow        u32
	yellow_dim    u32
	green         u32
	red           u32
	amber         u32
	on_accent     u32
	effects       bool
}

pub fn make_palette(high_contrast bool, reduced_effects bool) Palette {
	return make_palette_accent(high_contrast, reduced_effects, 'yellow')
}

pub fn make_palette_accent(high_contrast bool, reduced_effects bool, accent_preset string) Palette {
	if high_contrast {
		return Palette{
			bg_root:       0x000000
			bg_surface:    0x0a0a0a
			bg_surface_hi: 0x121212
			bg_panel:      0x0f0f0f
			bg_panel_alt:  0x1a1a1a
			bg_row_hover:  0x242424
			bg_row_active: 0x2e2e00
			border:        0x8a8a8a
			border_soft:   0x4a4a4a
			border_focus:  0xffff00
			ink:           0xffffff
			ink_muted:     0xe2e8f0
			ink_dim:       0xa3a3a3
			cyan:          0x7dd3fc
			cyan_dim:      0x172554
			magenta:       0xf9a8d4
			magenta_dim:   0x4a044e
			yellow:        0xfef08a
			yellow_dim:    0x422006
			green:         0x86efac
			red:           0xfca5a5
			amber:         0xfcd34d
			on_accent:     0x000000
			effects:       false
		}
	}
	mut prim := u32(0xfacc15)
	mut prim_dim := u32(0x332807)
	mut row_act := u32(0x241f0b)
	match accent_preset {
		'cyan' {
			prim = 0x22d3ee
			prim_dim = 0x0c2c3c
			row_act = 0x0c2533
		}
		'red' {
			prim = 0xf43f5e
			prim_dim = 0x3b0d1b
			row_act = 0x2d0f1a
		}
		'green' {
			prim = 0x10b981
			prim_dim = 0x0a2e22
			row_act = 0x0b261d
		}
		else {}
	}
	return Palette{
		bg_root:       0x06090f
		bg_surface:    0x0b101a
		bg_surface_hi: 0x101726
		bg_panel:      0x0e1522
		bg_panel_alt:  0x151e30
		bg_row_hover:  0x1b263c
		bg_row_active: row_act
		border:        0x22324c
		border_soft:   0x172235
		border_focus:  prim
		ink:           0xeaf0f8
		ink_muted:     0x95a7c0
		ink_dim:       0x60738f
		cyan:          0x22d3ee
		cyan_dim:      0x0c2c3c
		magenta:       0xf472b6
		magenta_dim:   0x38122f
		yellow:        prim
		yellow_dim:    prim_dim
		green:         0x34d399
		red:           0xf87171
		amber:         0xfbbf24
		on_accent:     0x06090f
		effects:       !reduced_effects
	}
}

pub fn neon_graphite_palette(high_contrast bool) Palette {
	return make_palette(high_contrast, false)
}

pub fn (p Palette) entry_color(e domain.Entry) u32 {
	return match domain.asset_category(e) {
		'dir' { p.cyan }
		'media' { p.magenta }
		'link' { p.yellow }
		'archive' { p.amber }
		'code' { p.green }
		'binary' { 0x38bdf8 }
		'system' { 0x64748b }
		else { 0xa78bfa }
	}
}

pub fn (p Palette) badge_bg(e domain.Entry) u32 {
	return match domain.asset_category(e) {
		'dir' { p.cyan_dim }
		'media' { p.magenta_dim }
		'link' { p.yellow_dim }
		'archive' { 0x302108 }
		'code' { 0x0c2c22 }
		'binary' { 0x0c2640 }
		'system' { 0x161d29 }
		else { 0x221d38 }
	}
}

pub fn (p Palette) category_color(cat string) u32 {
	return match cat {
		'dir' { p.cyan }
		'media' { p.magenta }
		'link' { p.yellow }
		'archive' { p.amber }
		'code' { p.green }
		'binary' { 0x38bdf8 }
		'system' { 0x64748b }
		else { 0xa78bfa }
	}
}

// atlas_stylesheet supplies variable-driven styling for `-d ui_custom_rendering`.
pub fn atlas_stylesheet() string {
	return '
dark {
	@bg: #06090f;
	@surface: #0b101a;
	@panel: #0e1522;
	@ink: #eaf0f8;
	@muted: #95a7c0;
	@line: #22324c;
	@cyan: #22d3ee;
	@magenta: #f472b6;
	@yellow: #facc15;
}
Button {
	border-radius: 4px;
}
Button:hover {
	opacity: 0.9;
}
Label {
	color: @ink;
}
'
}
