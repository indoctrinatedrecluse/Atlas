module app

import os
import fs

fn test_compare_semver() {
	assert compare_semver('0.1.0', '0.2.0') == -1
	assert compare_semver('v0.1.0', '0.1.0') == 0
	assert compare_semver('1.0.0', '0.9.9') == 1
	assert compare_semver('0.1.1', '0.1.10') == -1
}

fn test_parse_update_manifest() {
	raw := '{"version":"0.2.0","tag":"v0.2.0","setup_url":"https://example.com/setup.exe","setup_sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","portable_url":"https://example.com/portable.zip","portable_sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","release_notes":"Awesome update"}'
	m := parse_update_manifest(raw) or { panic(err) }
	assert m.version == '0.2.0'
	assert m.tag == 'v0.2.0'
	assert m.setup_sha256.len == 64
	assert m.portable_sha256.len == 64
}

fn test_verify_file_sha256_match_and_tampering() {
	tmp := os.join_path(os.temp_dir(), 'atlas_sha_test.txt')
	os.write_file(tmp, 'atlas-update-check') or { panic(err) }
	defer { os.rm(tmp) or {} }

	// Wrong hash must return false (reject tampered binary).
	ok_bad := verify_file_sha256(tmp, '0000000000000000000000000000000000000000000000000000000000000000') or { panic(err) }
	assert !ok_bad

	// Real SHA-256 hash must pass verification.
	real_hash := fs.file_sha256(tmp) or { panic(err) }
	ok_good := verify_file_sha256(tmp, real_hash) or { panic(err) }
	assert ok_good

	// Malformed hash length must error.
	verify_file_sha256(tmp, 'abc') or {
		assert err.msg().contains('length')
		return
	}
	assert false
}
