module plugins

import json2
import os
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

// load_manifests reads validated JSON plugin manifests from dir.
// Plugins run out-of-process only — never dynamically loaded into ATLAS (§1.1, §6.1).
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
		out << domain.PluginManifest{
			id:           parsed.id
			name:         parsed.name
			version:      parsed.version
			api_version:  parsed.api_version
			enabled:      false
			description:  parsed.description
			permissions:  parsed.permissions
			capabilities: parsed.capabilities
			runtime:      if parsed.runtime.len > 0 { parsed.runtime } else { 'Out-of-process JSON-RPC' }
		}
	}
	return out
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
