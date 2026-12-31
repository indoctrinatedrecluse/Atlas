module fs

import os

#include <windows.h>

// ── Win32 Registry (advapi32.dll) — zero subprocesses! ───────────────────

type RegFnOpenKeyExW = fn (hkey u64, subkey &u16, options u32, sam u32, out_key &u64) int
type RegFnQueryValueExW = fn (hkey u64, name &u16, reserved voidptr, typ &u32, data voidptr, data_len &u32) int
type RegFnCloseKey = fn (hkey u64) int

const hkey_current_user = u64(0x80000001)
const hkey_local_machine = u64(0x80000002)
const key_read_access = u32(0x00020019)
const reg_sz_type = u32(1)
const reg_expand_sz_type = u32(2)

// win_reg_query_sz reads a REG_SZ / REG_EXPAND_SZ value directly via advapi32.dll
// without spawning reg.exe (eliminates any startup console flash).
pub fn win_reg_query_sz(hive string, subkey string, value_name string) ?string {
	$if windows {
		adv := C.LoadLibraryA(c'advapi32.dll')
		if adv == unsafe { nil } {
			return none
		}
		p_open := C.GetProcAddress(adv, c'RegOpenKeyExW')
		p_query := C.GetProcAddress(adv, c'RegQueryValueExW')
		p_close := C.GetProcAddress(adv, c'RegCloseKey')
		if p_open == unsafe { nil } || p_query == unsafe { nil } || p_close == unsafe { nil } {
			return none
		}
		reg_open := unsafe { RegFnOpenKeyExW(p_open) }
		reg_query := unsafe { RegFnQueryValueExW(p_query) }
		reg_close := unsafe { RegFnCloseKey(p_close) }

		root := match hive.to_upper() {
			'HKCU', 'HKEY_CURRENT_USER' { hkey_current_user }
			'HKLM', 'HKEY_LOCAL_MACHINE' { hkey_local_machine }
			else { return none }
		}
		mut hk := u64(0)
		if reg_open(root, subkey.to_wide(), 0, key_read_access, &hk) != 0 {
			return none
		}
		defer {
			reg_close(hk)
		}
		mut typ := u32(0)
		mut buf_bytes := u32(4096)
		mut buf := []u16{len: 2048}
		if reg_query(hk, value_name.to_wide(), unsafe { nil }, &typ, voidptr(buf.data), &buf_bytes) != 0 {
			return none
		}
		if typ != reg_sz_type && typ != reg_expand_sz_type {
			return none
		}
		mut n_chars := int(buf_bytes / 2)
		if n_chars > buf.len {
			n_chars = buf.len
		}
		for n_chars > 0 && buf[n_chars - 1] == 0 {
			n_chars--
		}
		if n_chars <= 0 {
			return none
		}
		val := unsafe { string_from_wide2(&buf[0], n_chars) }.trim_space()
		if val.len == 0 {
			return none
		}
		return val
	}
	return none
}

// ── Win32 WinINet HTTPS (wininet.dll) — zero subprocesses! ───────────────

type NetFnInternetOpenW = fn (agent &u16, access_type u32, proxy &u16, bypass &u16, flags u32) voidptr
type NetFnInternetOpenUrlW = fn (hnet voidptr, url &u16, headers &u16, headers_len u32, flags u32, ctx u64) voidptr
type NetFnInternetReadFile = fn (hfile voidptr, buf voidptr, to_read u32, bytes_read &u32) int
type NetFnInternetCloseHandle = fn (h voidptr) int
type NetFnInternetSetOptionW = fn (h voidptr, opt u32, buf voidptr, buf_len u32) int
type NetFnHttpQueryInfoW = fn (hreq voidptr, info_level u32, buf voidptr, buf_len &u32, idx &u32) int

const inet_open_preconfig = u32(0)
const inet_opt_connect_timeout = u32(2)
const inet_opt_receive_timeout = u32(6)
const inet_flag_reload = u32(0x80000000)
const inet_flag_secure = u32(0x00800000)
const inet_flag_no_cache_write = u32(0x04000000)
const inet_flag_no_ui = u32(0x00000200)
const http_query_status_num = u32(0x20000013) // HTTP_QUERY_STATUS_CODE | HTTP_QUERY_FLAG_NUMBER

struct WinInetApi {
	open       NetFnInternetOpenW       = unsafe { nil }
	open_url   NetFnInternetOpenUrlW    = unsafe { nil }
	read_file  NetFnInternetReadFile    = unsafe { nil }
	close      NetFnInternetCloseHandle = unsafe { nil }
	set_opt    NetFnInternetSetOptionW  = unsafe { nil }
	query_info NetFnHttpQueryInfoW      = unsafe { nil }
}

fn load_wininet() !WinInetApi {
	$if windows {
		dll := C.LoadLibraryA(c'wininet.dll')
		if dll == unsafe { nil } {
			return error('failed to load wininet.dll')
		}
		p_open := C.GetProcAddress(dll, c'InternetOpenW')
		p_url := C.GetProcAddress(dll, c'InternetOpenUrlW')
		p_read := C.GetProcAddress(dll, c'InternetReadFile')
		p_close := C.GetProcAddress(dll, c'InternetCloseHandle')
		p_opt := C.GetProcAddress(dll, c'InternetSetOptionW')
		p_q := C.GetProcAddress(dll, c'HttpQueryInfoW')
		if p_open == unsafe { nil } || p_url == unsafe { nil } || p_read == unsafe { nil }
			|| p_close == unsafe { nil } || p_opt == unsafe { nil } || p_q == unsafe { nil } {
			return error('wininet.dll API unavailable')
		}
		return WinInetApi{
			open:       unsafe { NetFnInternetOpenW(p_open) }
			open_url:   unsafe { NetFnInternetOpenUrlW(p_url) }
			read_file:  unsafe { NetFnInternetReadFile(p_read) }
			close:      unsafe { NetFnInternetCloseHandle(p_close) }
			set_opt:    unsafe { NetFnInternetSetOptionW(p_opt) }
			query_info: unsafe { NetFnHttpQueryInfoW(p_q) }
		}
	}
	return error('wininet only available on Windows')
}

fn open_wininet_url(api WinInetApi, url string, timeout_ms u32) !(voidptr, voidptr) {
	agent := 'ATLAS-FileManager/1.0'.to_wide()
	hnet := api.open(agent, inet_open_preconfig, unsafe { nil }, unsafe { nil }, 0)
	if hnet == unsafe { nil } {
		return error('InternetOpenW failed')
	}
	mut to := timeout_ms
	api.set_opt(hnet, inet_opt_connect_timeout, voidptr(&to), 4)
	api.set_opt(hnet, inet_opt_receive_timeout, voidptr(&to), 4)

	mut flags := inet_flag_reload | inet_flag_no_cache_write | inet_flag_no_ui
	if url.to_lower().starts_with('https://') {
		flags |= inet_flag_secure
	}
	headers := 'Accept: application/vnd.github+json, application/json, */*\r\n'
	wheaders := headers.to_wide()
	hurl := api.open_url(hnet, url.to_wide(), wheaders, u32(headers.len), flags, 0)
	if hurl == unsafe { nil } {
		api.close(hnet)
		return error('InternetOpenUrlW failed (offline or unreachable)')
	}
	mut status := u32(0)
	mut slen := u32(4)
	mut sidx := u32(0)
	if api.query_info(hurl, http_query_status_num, voidptr(&status), &slen, &sidx) == 0 {
		api.close(hurl)
		api.close(hnet)
		return error('HTTP status query failed fetching ${url}')
	}
	if status >= 400 {
		api.close(hurl)
		api.close(hnet)
		return error('HTTP ${status} fetching ${url}')
	}
	return hnet, hurl
}

// win_http_get_string fetches an HTTPS URL directly via WinINet with zero child processes.
pub fn win_http_get_string(url string, max_bytes int, timeout_ms u32) !string {
	api := load_wininet()!
	hnet, hurl := open_wininet_url(api, url, timeout_ms)!
	defer {
		api.close(hurl)
		api.close(hnet)
	}
	limit := if max_bytes > 0 { max_bytes } else { 2 * 1024 * 1024 }
	mut out := []u8{cap: 4096}
	mut buf := []u8{len: 16384}
	for out.len < limit {
		mut got := u32(0)
		ok := api.read_file(hurl, voidptr(buf.data), u32(buf.len), &got)
		if ok == 0 || got == 0 {
			break
		}
		rem := limit - out.len
		take := if int(got) < rem { int(got) } else { rem }
		out << unsafe { buf[..take] }
	}
	return out.bytestr()
}

// win_http_download_file streams an HTTPS download straight to dest_path via WinINet
// (atomic temp file + rename, zero child processes, zero console flashes).
pub fn win_http_download_file(url string, dest_path string, timeout_ms u32) ! {
	api := load_wininet()!
	hnet, hurl := open_wininet_url(api, url, timeout_ms)!
	defer {
		api.close(hurl)
		api.close(hnet)
	}
	tmp_path := '${dest_path}.part'
	mut f := os.create(tmp_path)!
	mut buf := []u8{len: 65536}
	for {
		mut got := u32(0)
		ok := api.read_file(hurl, voidptr(buf.data), u32(buf.len), &got)
		if ok == 0 {
			f.close()
			os.rm(tmp_path) or {}
			return error('download interrupted')
		}
		if got == 0 {
			break
		}
		f.write(unsafe { buf[..int(got)] }) or {
			f.close()
			os.rm(tmp_path) or {}
			return err
		}
	}
	f.close()
	if !replace_file_atomic(tmp_path, dest_path) {
		os.rm(tmp_path) or {}
		return error('failed to move downloaded file into place')
	}
}
