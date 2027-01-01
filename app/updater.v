module app

import json2
import os
import fs

pub const app_version = '1.3.4'

pub struct UpdateManifest {
pub:
	version         string
	tag             string
	setup_url       string
	setup_sha256    string
	portable_url    string
	portable_sha256 string
	release_notes   string
}

pub struct UpdateCheckResult {
pub:
	available      bool
	current_ver    string
	latest_ver     string
	installed_mode bool
	install_dir    string
	message        string
	manifest       UpdateManifest
}

// compare_semver returns -1 if a < b, 0 if equal, 1 if a > b.
pub fn compare_semver(a string, b string) int {
	pa := parse_ver_parts(a)
	pb := parse_ver_parts(b)
	for i := 0; i < 3; i++ {
		if pa[i] < pb[i] {
			return -1
		}
		if pa[i] > pb[i] {
			return 1
		}
	}
	return 0
}

fn parse_ver_parts(raw string) [3]int {
	clean := raw.trim_space().trim_left('vV').all_before('-')
	segs := clean.split('.')
	mut out := [3]int{}
	for i := 0; i < 3 && i < segs.len; i++ {
		out[i] = segs[i].int()
	}
	return out
}

pub fn parse_update_manifest(raw_json string) !UpdateManifest {
	clean := raw_json.trim_left('\ufeff').trim_space()
	return json2.decode[UpdateManifest](clean)
}

// verify_file_sha256 verifies downloaded binary/archive integrity before execution.
pub fn verify_file_sha256(file_path string, expected_hex string) !bool {
	want := expected_hex.trim_space().to_lower()
	if want.len != 64 {
		return error('invalid expected SHA-256 hash length (${want.len})')
	}
	got := fs.file_sha256(file_path)!
	return got.to_lower() == want
}

// detect_install_dir detects whether ATLAS was installed via the Inno Setup installer
// (looking for unins000.exe beside atlas.exe or HKCU/HKLM Software\ATLAS\InstallDir).
pub fn detect_install_dir() (bool, string) {
	exe_dir := os.dir(os.executable()).replace('\\', '/')
	if os.exists(os.join_path(exe_dir, 'unins000.exe')) {
		return true, exe_dir
	}
	$if windows {
		for hive in ['HKCU\\Software\\ATLAS', 'HKLM\\Software\\ATLAS'] {
			if out := query_reg_value(hive, 'InstallDir') {
				if out.len > 0 && os.is_dir(out) {
					return true, out.replace('\\', '/')
				}
			}
		}
	}
	return false, exe_dir
}

fn query_reg_value(key string, value_name string) ?string {
	$if windows {
		hive := key.all_before('\\')
		subkey := key.all_after('\\')
		return fs.win_reg_query_sz(hive, subkey, value_name)
	}
	return none
}

// check_for_update downloads version.json from GitHub Releases and compares semver.
pub fn check_for_update(repo_slug string) UpdateCheckResult {
	installed, install_dir := detect_install_dir()
	slug := repo_slug.trim_space()
	if slug.len == 0 || slug.contains('OWNER') {
		return UpdateCheckResult{
			available:      false
			current_ver:    app_version
			installed_mode: installed
			install_dir:    install_dir
			message:        'Set ATLAS_REPO env var (default: indoctrinatedrecluse/Atlas) to check GitHub releases.'
		}
	}
	url := 'https://github.com/${slug}/releases/latest/download/version.json'
	mut body := ''
	$if windows {
		body = fs.win_http_get_string(url, 256 * 1024, 10000) or {
			return UpdateCheckResult{
				available:      false
				current_ver:    app_version
				installed_mode: installed
				install_dir:    install_dir
				message:        'Unable to reach release manifest (${err.msg()}).'
			}
		}
	} $else {
		curl_bin := os.find_abs_path_of_executable('curl') or {
			return UpdateCheckResult{
				available:      false
				current_ver:    app_version
				installed_mode: installed
				install_dir:    install_dir
				message:        'curl not found on PATH.'
			}
		}
		mut p := os.new_process(curl_bin)
		p.create_no_window = true
		p.set_args(['-fsSL', '--max-time', '10', url])
		p.set_redirect_stdio()
		p.run()
		body = p.stdout_slurp()
		p.wait()
		p.close()
		if p.code != 0 || body.trim_space().len == 0 {
			return UpdateCheckResult{
				available:      false
				current_ver:    app_version
				installed_mode: installed
				install_dir:    install_dir
				message:        'Unable to reach release manifest (no published release yet or offline).'
			}
		}
	}
	if body.trim_space().len == 0 {
		return UpdateCheckResult{
			available:      false
			current_ver:    app_version
			installed_mode: installed
			install_dir:    install_dir
			message:        'Empty release manifest received.'
		}
	}
	mut manifest := parse_update_manifest(body) or {
		return UpdateCheckResult{
			available:      false
			current_ver:    app_version
			installed_mode: installed
			install_dir:    install_dir
			message:        'Invalid update manifest: ${err.msg()}'
		}
	}
	// If version.json only holds the old 1-line stub, fetch full Markdown notes from GitHub Releases API.
	if manifest.release_notes.trim_space().len == 0 || !manifest.release_notes.contains('\n') {
		if api_notes := fetch_release_notes_fallback(slug, manifest.tag) {
			manifest = UpdateManifest{
				...manifest
				release_notes: api_notes
			}
		}
	}
	newer := compare_semver(app_version, manifest.version) < 0
	return UpdateCheckResult{
		available:      newer
		current_ver:    app_version
		latest_ver:     manifest.version
		installed_mode: installed
		install_dir:    install_dir
		manifest:       manifest
		message:        if newer {
			'Update ${manifest.version} available (${if installed { 'setup -> ${install_dir}' } else { 'portable zip' }}).'
		} else {
			'Up to date (v${app_version}).'
		}
	}
}

// download_and_verify_update fetches the setup EXE (installed) or portable ZIP (portable)
// and verifies its SHA-256 checksum strictly before returning the local path.
pub fn download_and_verify_update(res UpdateCheckResult) !string {
	if !res.available {
		return error('no update available')
	}
	url := if res.installed_mode { res.manifest.setup_url } else { res.manifest.portable_url }
	want_sha := if res.installed_mode { res.manifest.setup_sha256 } else { res.manifest.portable_sha256 }
	if url.len == 0 || want_sha.len == 0 {
		return error('release manifest missing URL or SHA-256')
	}
	ext := if res.installed_mode { 'setup.exe' } else { 'portable.zip' }
	dest := os.join_path(os.temp_dir(), 'ATLAS-${res.manifest.version}-windows-x64-${ext}')
	$if windows {
		fs.win_http_download_file(url, dest, 60000)!
	} $else {
		curl_bin := os.find_abs_path_of_executable('curl') or {
			return error('curl not found on PATH')
		}
		mut p := os.new_process(curl_bin)
		p.create_no_window = true
		p.set_args(['-fsSL', '-o', dest, url])
		p.set_redirect_stdio()
		p.run()
		err_txt := p.stderr_slurp()
		p.wait()
		p.close()
		if p.code != 0 {
			return error('download failed: ${err_txt.trim_space()}')
		}
	}
	ok := verify_file_sha256(dest, want_sha)!
	if !ok {
		os.rm(dest) or {}
		return error('SHA-256 verification FAILED — downloaded file removed!')
	}
	return dest
}

struct GhReleaseBody {
	body string
}

fn fetch_release_notes_fallback(slug string, tag string) ?string {
	if slug.len == 0 || tag.len == 0 {
		return none
	}
	url := 'https://api.github.com/repos/${slug}/releases/tags/${tag}'
	mut body := ''
	$if windows {
		body = fs.win_http_get_string(url, 512 * 1024, 6000) or { return none }
	} $else {
		curl_bin := os.find_abs_path_of_executable('curl') or { return none }
		mut p := os.new_process(curl_bin)
		p.create_no_window = true
		p.set_args(['-fsSL', '--max-time', '6', '-H', 'Accept: application/vnd.github+json', url])
		p.set_redirect_stdio()
		p.run()
		body = p.stdout_slurp()
		p.wait()
		p.close()
		if p.code != 0 {
			return none
		}
	}
	if body.trim_space().len == 0 {
		return none
	}
	parsed := json2.decode[GhReleaseBody](body.trim_left('\ufeff')) or { return none }
	notes := parsed.body.trim_space()
	if notes.len == 0 {
		return none
	}
	return notes
}

// launch_silent_installer launches the verified Inno Setup updater targeting install_dir
// and asks Inno Setup to close running ATLAS processes cleanly and restart after install.
pub fn launch_silent_installer(setup_exe_path string, install_dir string) ! {
	if !os.exists(setup_exe_path) {
		return error('verified installer missing: ${setup_exe_path}')
	}
	spawn fn [setup_exe_path, install_dir] () {
		mut p := os.new_process(setup_exe_path)
		p.set_args(['/VERYSILENT', '/NORESTART', '/SUPPRESSMSGBOXES', '/CLOSEAPPLICATIONS',
			'/FORCECLOSEAPPLICATIONS', '/RESTARTAPPLICATIONS', '/DIR=${install_dir.replace('/', '\\')}'])
		p.run()
		p.wait()
		p.close()
	}()
}
