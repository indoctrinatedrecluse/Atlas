module fs

import os

pub struct ImageMeta {
pub:
	format string
	width  int
	height int
	detail string
	exif   string
}

// read_image_meta parses PNG, GIF, BMP, and JPEG dimensions + lightweight EXIF tags
// (camera make/model, DateTimeOriginal) directly from file headers with zero deps.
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

	// JPEG: FF D8 ... scan APP1 (EXIF) + SOF0 (0xC0) / SOF2 (0xC2)
	if data[0] == 0xFF && data[1] == 0xD8 {
		mut i := 2
		mut exif_summary := ''
		for i + 9 < n {
			if data[i] != 0xFF {
				i++
				continue
			}
			marker := data[i + 1]
			if marker == 0xD9 || marker == 0xDA {
				break
			}
			seg_len := int(be_u16(data, i + 2))
			if seg_len < 2 {
				break
			}
			if marker == 0xE1 && i + 10 < n && i + 2 + seg_len <= n {
				// APP1 "Exif\0\0"
				if data[i + 4] == `E` && data[i + 5] == `x` && data[i + 6] == `i` && data[i + 7] == `f` {
					exif_summary = parse_jpeg_exif(data[i + 10..i + 2 + seg_len])
				}
			}
			if marker in [u8(0xC0), 0xC1, 0xC2] {
				h := int(be_u16(data, i + 5))
				w := int(be_u16(data, i + 7))
				mode := if marker == 0xC2 { 'Progressive' } else { 'Baseline' }
				return ImageMeta{
					format: 'JPEG'
					width:  w
					height: h
					detail: '${w} x ${h} · JPEG ${mode}'
					exif:   exif_summary
				}
			}
			i += 2 + seg_len
		}
	}
	return none
}

fn parse_jpeg_exif(tiff []u8) string {
	if tiff.len < 8 {
		return ''
	}
	little := tiff[0] == `I` && tiff[1] == `I`
	big := tiff[0] == `M` && tiff[1] == `M`
	if !little && !big {
		return ''
	}
	read_u16 := fn [little] (b []u8, o int) u16 {
		if o + 2 > b.len { return 0 }
		return if little { le_u16(b, o) } else { be_u16(b, o) }
	}
	read_u32 := fn [little] (b []u8, o int) u32 {
		if o + 4 > b.len { return 0 }
		return if little { le_u32(b, o) } else { be_u32(b, o) }
	}
	ifd0 := int(read_u32(tiff, 4))
	if ifd0 <= 0 || ifd0 + 2 > tiff.len {
		return ''
	}
	count := int(read_u16(tiff, ifd0))
	mut make := ''
	mut model := ''
	mut dt := ''
	for i := 0; i < count && i < 64; i++ {
		ent := ifd0 + 2 + i * 12
		if ent + 12 > tiff.len {
			break
		}
		tag := read_u16(tiff, ent)
		typ := read_u16(tiff, ent + 2)
		cnt := int(read_u32(tiff, ent + 4))
		if typ == 2 && cnt > 0 && cnt < 128 {
			off := if cnt <= 4 { ent + 8 } else { int(read_u32(tiff, ent + 8)) }
			if off >= 0 && off + cnt <= tiff.len {
				raw := tiff[off..off + cnt].bytestr().trim('\x00').trim_space()
				match tag {
					0x010F { make = raw }
					0x0110 { model = raw }
					0x0132 { dt = raw }
					else {}
				}
			}
		}
	}
	mut parts := []string{}
	if make.len > 0 || model.len > 0 {
		cam := '${make} ${model}'.trim_space()
		if cam.len > 0 { parts << 'CAM: ${cam}' }
	}
	if dt.len > 0 { parts << 'DATE: ${dt}' }
	return parts.join(' · ')
}

// read_av_meta queries optional ffprobe (hidden window, safe arg array) for audio/video metadata.
pub fn read_av_meta(path string) ?string {
	ffp := os.find_abs_path_of_executable('ffprobe') or { return none }
	mut p := os.new_process(ffp)
	p.create_no_window = true
	p.set_args([
		'-v', 'error',
		'-show_entries', 'format=duration,bit_rate:stream=codec_name,width,height,sample_rate',
		'-of', 'default=noprint_wrappers=1',
		path.replace('/', '\\'),
	])
	p.set_redirect_stdio()
	p.run()
	out := p.stdout_slurp().trim_space()
	p.wait()
	code := p.code
	p.close()
	if code != 0 || out.len == 0 {
		return none
	}
	mut lines := []string{}
	for l in out.split_into_lines() {
		t := l.trim_space()
		if t.len > 0 && lines.len < 8 {
			lines << t
		}
	}
	if lines.len == 0 {
		return none
	}
	return lines.join('\n')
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
