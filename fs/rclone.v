module fs

import os

pub struct RcloneStatus {
pub:
	available bool
	bin_path  string
	remotes   []string
	message   string
}

// probe_rclone checks for an opt-in rclone binary using argument arrays only
// and never logs remote credentials (§4, §6).
pub fn probe_rclone() RcloneStatus {
	bin := os.find_abs_path_of_executable('rclone') or {
		return RcloneStatus{
			available: false
			message:   'rclone not installed (optional — install from rclone.org to browse cloud remotes).'
		}
	}
	mut proc := os.new_process(bin)
	proc.create_no_window = true
	proc.set_args(['listremotes'])
	proc.set_redirect_stdio()
	proc.run()
	out := proc.stdout_slurp()
	proc.wait()
	proc.close()
	if proc.code != 0 {
		return RcloneStatus{
			available: true
			bin_path:  bin
			message:   'rclone found, but listremotes returned code ${proc.code}.'
		}
	}
	remotes := out.split_into_lines().map(it.trim_space()).filter(it.len > 0)
	return RcloneStatus{
		available: true
		bin_path:  bin
		remotes:   remotes
		message:   if remotes.len > 0 { '${remotes.len} remote(s) configured.' } else { 'rclone ready (0 remotes configured).' }
	}
}
