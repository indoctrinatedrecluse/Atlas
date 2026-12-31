module ops

import crypto.md5
import crypto.sha1
import crypto.sha256
import crypto.sha512
import os

pub struct ChecksumSuite {
pub:
	path   string
	name   string
	md5    string
	sha1   string
	sha256 string
	sha512 string
}

// compute_checksums streams a file once and calculates MD5, SHA-1, SHA-256, and SHA-512.
pub fn compute_checksums(path string) !ChecksumSuite {
	if !os.is_file(path) {
		return error('not a regular file: ${path}')
	}
	mut f := os.open(path)!
	defer { f.close() }
	mut h_md5 := md5.new()
	mut h_sha1 := sha1.new()
	mut h_sha256 := sha256.new()
	mut h_sha512 := sha512.new()
	mut buf := []u8{len: 262144}
	for {
		n := f.read(mut buf) or { break }
		if n <= 0 {
			break
		}
		chunk := unsafe { buf[..n] }
		h_md5.write(chunk) or {}
		h_sha1.write(chunk) or {}
		h_sha256.write(chunk) or {}
		h_sha512.write(chunk) or {}
	}
	return ChecksumSuite{
		path:   path
		name:   os.file_name(path)
		md5:    h_md5.sum([]).hex()
		sha1:   h_sha1.sum([]).hex()
		sha256: h_sha256.sum([]).hex()
		sha512: h_sha512.sum([]).hex()
	}
}

// write_sha256_sidecar saves a standard `<file>.sha256` verification sidecar next to `path`.
pub fn write_sha256_sidecar(path string, hash string) !string {
	if hash.len != 64 {
		return error('invalid SHA-256 digest length')
	}
	out_path := '${path}.sha256'
	name := os.file_name(path)
	os.write_file(out_path, '${hash.to_lower()}  ${name}\n')!
	return out_path
}
