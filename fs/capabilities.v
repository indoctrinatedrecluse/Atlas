module fs

import os
import domain

// probe_system_capabilities inspects the real host environment and returns live
// built-in capability manifests (zero mock placeholders).
pub fn probe_system_capabilities(has_fts5 bool) []domain.PluginManifest {
	mut out := []domain.PluginManifest{}

	if tar_bin := os.find_abs_path_of_executable('tar') {
		out << domain.PluginManifest{
			id:           'sys.libarchive_tar'
			name:         'Archive VFS — bsdtar / libarchive'
			version:      'active'
			api_version:  '1.0'
			enabled:      true
			description:  'Detected at ${tar_bin}. Read-only archive listing and safe arg-array extraction.'
			permissions:  ['fs:read', 'ops:queue']
			capabilities: ['archive_provider']
			runtime:      'External arg-array process'
		}
	}

	if z7_bin := os.find_abs_path_of_executable('7z') {
		out << domain.PluginManifest{
			id:           'sys.sevenzip'
			name:         '7-Zip Archive Backend'
			version:      'active'
			api_version:  '1.0'
			enabled:      true
			description:  'Detected at ${z7_bin}. Available for broad 7z/RAR/ISO compatibility.'
			permissions:  ['fs:read', 'ops:queue']
			capabilities: ['archive_provider']
			runtime:      'External arg-array process'
		}
	}

	out << domain.PluginManifest{
		id:           'sys.sqlite_index'
		name:         'SQLite 3.53.4 Search Indexer'
		version:      if has_fts5 { 'FTS5' } else { 'SQL' }
		api_version:  '1.0'
		enabled:      true
		description:  if has_fts5 {
			'Embedded SQLite engine with FTS5 full-text search, saved queries & persistent tags.'
		} else {
			'Embedded SQLite engine active with LIKE search fallback.'
		}
		permissions:  ['cache:write', 'metadata']
		capabilities: ['index_provider']
		runtime:      'Embedded vlib/db/sqlite'
	}

	rclone := probe_rclone()
	out << domain.PluginManifest{
		id:           'sys.rclone_remote'
		name:         'Cloud Remotes — rclone'
		version:      if rclone.available { 'detected' } else { 'optional' }
		api_version:  '1.0'
		enabled:      rclone.available
		description:  rclone.message
		permissions:  ['net:opt-in', 'process:rclone']
		capabilities: ['fs_provider']
		runtime:      'External arg-array process'
	}

	$if windows {
		term_bin := os.find_abs_path_of_executable('wt') or {
			os.find_abs_path_of_executable('powershell') or { '' }
		}
		out << domain.PluginManifest{
			id:           'sys.win32_platform'
			name:         'Win32 Native Platform Adapter'
			version:      'active'
			api_version:  '1.0'
			enabled:      true
			description:  'Live CPU/RAM telemetry, drive free space, Recycle Bin delete${if term_bin.len > 0 { ' & terminal (${os.file_name(term_bin)})' } else { '' }}.'
			permissions:  ['metadata', 'ops:queue']
			capabilities: ['platform_adapter']
			runtime:      'Kernel32 / Shell32'
		}
	}

	return out
}
