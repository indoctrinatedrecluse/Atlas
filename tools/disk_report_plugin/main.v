module main

import json2
import os
import strings

struct RpcParams {
	capability string
	action     string
	path       string
}

struct RpcRequest {
	id     int
	method string
	params RpcParams
}

struct TopEntry {
	name string
	size u64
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

fn format_bytes(n u64) string {
	if n >= 1024 * 1024 * 1024 {
		return '${f64(n) / (1024.0 * 1024.0 * 1024.0):.2f} GB'
	}
	if n >= 1024 * 1024 {
		return '${f64(n) / (1024.0 * 1024.0):.2f} MB'
	}
	if n >= 1024 {
		return '${f64(n) / 1024.0:.1f} KB'
	}
	return '${n} B'
}

fn reply(id int, ok bool, message string, output string, err string) {
	println('{"jsonrpc":"2.0","id":${id},"result":{"ok":${ok},"message":"${json_escape(message)}","output":"${json_escape(output)}"},"error":"${json_escape(err)}"}')
}

fn main() {
	line := os.get_line()
	req := json2.decode[RpcRequest](line) or {
		reply(0, false, 'invalid JSON-RPC request', '', 'invalid JSON-RPC request: ${err.msg()}')
		return
	}
	if req.method != 'invoke' || req.params.capability != 'report_export' {
		reply(req.id, false, 'unsupported capability', '', 'unsupported capability: ${req.params.capability}')
		return
	}
	target := req.params.path.trim_right('/\\')
	if target.len == 0 || !os.is_dir(target) {
		reply(req.id, false, 'target directory not found', '', 'target directory not found: ${req.params.path}')
		return
	}
	names := os.ls(target) or {
		reply(req.id, false, 'cannot read directory', '', 'cannot read directory: ${err.msg()}')
		return
	}
	mut dirs := 0
	mut files := 0
	mut total := u64(0)
	mut top := []TopEntry{}
	for name in names {
		full := os.join_path(target, name)
		if os.is_dir(full) {
			dirs++
			continue
		}
		if !os.is_file(full) {
			continue
		}
		files++
		sz := os.file_size(full)
		total += sz
		top << TopEntry{
			name: name
			size: sz
		}
	}
	top.sort(a.size > b.size)
	mut report := strings.Builder{}
	report.writeln('ATLAS Disk Report')
	report.writeln('Target: ${target}')
	report.writeln('Generator: disk_report_plugin v0.1.0 (out-of-process JSON-RPC)')
	report.writeln('')
	report.writeln('Files: ${files}')
	report.writeln('Directories: ${dirs}')
	report.writeln('Total size: ${format_bytes(total)} (${total} bytes)')
	report.writeln('')
	report.writeln('Top entries:')
	limit := if top.len < 10 { top.len } else { 10 }
	for i := 0; i < limit; i++ {
		report.writeln('  ${i + 1:2d}. ${top[i].name} - ${format_bytes(top[i].size)}')
	}
	reply(req.id, true, 'Disk report generated for ${os.file_name(target)} (${files} files, ${dirs} dirs).', report.str(), '')
}
