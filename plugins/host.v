module plugins

import json2
import os
import strings
import domain

pub struct RawManifest {
pub:
	id           string
	name         string
	version      string
	api_version  string
	description  string
	runtime      string
	permissions  []string
	capabilities []string
	entrypoint   string
}

pub struct PluginReply {
pub:
	ok      bool
	message string
	output  string
}

struct RpcPayload {
	ok      bool
	message string
	output  string
}

struct RpcEnvelope {
	id     int
	result RpcPayload
	error  string
}

fn json_escape(s string) string {
	mut out := strings.Builder{}
	for ch in s {
		match ch {
			`\\` { out.write_string('\\\\') }
			`"` { out.write_string('\\"') }
			`\n` { out.write_string('\\n') }
			`\r` { out.write_string('\\r') }
			`\t` { out.write_string('\\t') }
			else { out.write_rune(ch) }
		}
	}
	return out.str()
}

// load_manifests reads validated JSON plugin manifests from dir.
// Plugins run out-of-process only — never dynamically loaded into ATLAS (§1.1, §6.1).
// Manifests requesting permissions outside the allowlist are rejected, and each
// manifest's entrypoint is resolved next to the manifest so the UI can report
// whether the plugin is actually runnable.
pub fn load_manifests(dir string) []domain.PluginManifest {
	if !os.is_dir(dir) {
		return []domain.PluginManifest{}
	}
	names := os.ls(dir) or { return []domain.PluginManifest{} }
	mut out := []domain.PluginManifest{}
	for name in names {
		if !name.ends_with('.json') {
			continue
		}
		raw := os.read_file(os.join_path(dir, name)) or { continue }
		parsed := json2.decode[RawManifest](raw) or { continue }
		if parsed.id.len == 0 || parsed.name.len == 0 {
			continue
		}
		if validate_permissions(parsed.permissions).len > 0 {
			continue
		}
		ep := parsed.entrypoint.trim_space()
		if ep.len == 0 {
			continue
		}
		ep_path := if os.is_abs_path(ep) { ep } else { os.join_path(dir, ep) }
		out << domain.PluginManifest{
			id:              parsed.id
			name:            parsed.name
			version:         parsed.version
			api_version:     parsed.api_version
			enabled:         false
			description:     parsed.description
			permissions:     parsed.permissions
			capabilities:    parsed.capabilities
			runtime:         if parsed.runtime.len > 0 { parsed.runtime } else { 'Out-of-process JSON-RPC' }
			entrypoint:      ep
			entrypoint_path: ep_path.replace('\\', '/')
			available:       os.is_file(ep_path)
			builtin:         false
		}
	}
	return out
}

// default_manifest_dir finds plugins/manifests relative to the working dir or
// the executable so packaged/installed builds keep loading user manifests.
pub fn default_manifest_dir() string {
	mut candidates := ['plugins/manifests']
	exe := os.executable()
	if exe.len > 0 {
		exe_dir := os.dir(exe)
		candidates << os.join_path(exe_dir, 'plugins', 'manifests')
		candidates << os.join_path(exe_dir, '..', 'plugins', 'manifests')
	}
	for c in candidates {
		if os.is_dir(c) {
			return c
		}
	}
	return ''
}

pub fn load_installed_manifests() []domain.PluginManifest {
	dir := default_manifest_dir()
	if dir.len == 0 {
		return []domain.PluginManifest{}
	}
	return load_manifests(dir)
}

// validate_permissions checks every requested permission against ATLAS's allowlist.
pub fn validate_permissions(perms []string) []string {
	allowed := ['fs:read', 'ops:queue', 'ops:propose', 'cache:write', 'net:opt-in', 'process:rclone',
		'ui:command', 'metadata']
	mut rejected := []string{}
	for p in perms {
		if p !in allowed {
			rejected << p
		}
	}
	return rejected
}

// run_report_plugin launches an enabled out-of-process plugin via newline-delimited
// JSON-RPC over stdin/stdout and returns its report_export response.
pub fn run_report_plugin(pl domain.PluginManifest, target_path string) PluginReply {
	if !pl.available || pl.entrypoint_path.len == 0 {
		return PluginReply{
			ok:      false
			message: 'entrypoint "${pl.entrypoint}" is missing'
		}
	}
	mut proc := os.new_process(pl.entrypoint_path)
	proc.create_no_window = true
	proc.set_args([])
	proc.set_work_folder(os.dir(pl.entrypoint_path))
	proc.set_redirect_stdio()
	proc.run()
	req := '{"jsonrpc":"2.0","id":1,"method":"invoke","params":{"capability":"report_export","action":"disk_report","path":"${json_escape(target_path)}"}}\n'
	proc.stdin_write(req)
	proc.stdin_close()
	out := proc.stdout_slurp()
	err_out := proc.stderr_slurp()
	proc.wait()
	code := proc.code
	proc.close()
	lines := out.split_into_lines().map(it.trim_space()).filter(it.len > 0)
	if code != 0 && lines.len == 0 {
		msg := err_out.trim_space()
		return PluginReply{
			ok:      false
			message: 'plugin exited with code ${code}${if msg.len > 0 { ': ${msg}' } else { '' }}'
		}
	}
	if lines.len == 0 {
		return PluginReply{
			ok:      false
			message: 'plugin returned no response'
		}
	}
	env := json2.decode[RpcEnvelope](lines.last()) or {
		return PluginReply{
			ok:      false
			message: 'invalid JSON-RPC response: ${err.msg()}'
		}
	}
	if env.error.len > 0 {
		return PluginReply{
			ok:      false
			message: env.error
		}
	}
	return PluginReply{
		ok:      env.result.ok
		message: env.result.message
		output:  env.result.output
	}
}
