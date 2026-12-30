module fs

import os

pub struct ImageMeta {
pub:
	format string
	width  int
	height int
	detail string
}

// read_image_meta parses PNG, GIF, BMP, and JPEG dimensions directly from file headers
// with zero external dependencies and bounded reads.
pub fn read_image_meta(path string) ?ImageMeta {
	mut f := os.open(path) or { return none }
	defer { f.close() }
	mut buf := []u8{len: 65536}
	n := f.read(mut buf) or { return none }
	if n < 24 {
		return none
	}
	data := buf[..n].clone()

	// PNG: 89 50 4E 47 0D 0A 1A 0A, IHDR width/height big-endian at bytes 16..23
	if data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47 {
		w := int(be_u32(data, 16))
		h := int(be_u32(data, 20))
		depth := if n > 24 { int(data[24]) } else { 8 }
		ctype := if n > 25 { int(data[25]) } else { 2 }
		ch := match ctype {
			0 { 'Grayscale' }
			2 { 'RGB' }
			3 { 'Indexed' }
			4 { 'Gray+A' }
			6 { 'RGBA' }
			else { 'Raw' }
		}
		return ImageMeta{ format: 'PNG', width: w, height: h, detail: '${w} x ${h} · PNG ${depth}-bit ${ch}' }
	}

	// GIF: GIF87a / GIF89a, little-endian width/height at 6..9
	if data[0] == `G` && data[1] == `I` && data[2] == `F` {
		w := int(le_u16(data, 6))
		h := int(le_u16(data, 8))
		return ImageMeta{ format: 'GIF', width: w, height: h, detail: '${w} x ${h} · GIF' }
	}

	// BMP: BM, little-endian width/height at 18..25
	if data[0] == `B` && data[1] == `M` && n >= 26 {
		w := int(le_u32(data, 18))
		mut h := int(le_u32(data, 22))
		if h < 0 { h = -h }
		bpp := if n >= 30 { int(le_u16(data, 28)) } else { 24 }
		return ImageMeta{ format: 'BMP', width: w, height: h, detail: '${w} x ${h} · BMP ${bpp}-bit' }
	}

	// JPEG: FF D8 ... scan SOF0 (0xC0) / SOF2 (0xC2)
	if data[0] == 0xFF && data[1] == 0xD8 {
		mut i := 2
		for i + 9 < n {
			if data[i] != 0xFF {
				i++
				continue
			}
			marker := data[i + 1]
			if marker == 0xD9 || marker == 0xDA {
				break
			}
			if marker in [u8(0xC0), 0xC1, 0xC2] {
				h := int(be_u16(data, i + 5))
				w := int(be_u16(data, i + 7))
				mode := if marker == 0xC2 { 'Progressive' } else { 'Baseline' }
				return ImageMeta{ format: 'JPEG', width: w, height: h, detail: '${w} x ${h} · JPEG ${mode}' }
			}
			seg_len := int(be_u16(data, i + 2))
			if seg_len < 2 {
				break
			}
			i += 2 + seg_len
		}
	}
	return none
}

fn be_u16(b []u8, o int) u16 {
	return (u16(b[o]) << 8) | u16(b[o + 1])
}

fn be_u32(b []u8, o int) u32 {
	return (u32(b[o]) << 24) | (u32(b[o + 1]) << 16) | (u32(b[o + 2]) << 8) | u32(b[o + 3])
}

fn le_u16(b []u8, o int) u16 {
	return u16(b[o]) | (u16(b[o + 1]) << 8)
}

fn le_u32(b []u8, o int) u32 {
	return u32(b[o]) | (u32(b[o + 1]) << 8) | (u32(b[o + 2]) << 16) | (u32(b[o + 3]) << 24)
}
