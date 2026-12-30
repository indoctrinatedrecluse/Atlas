module fs

#include <windows.h>

@[typedef]
struct C.MEMORYSTATUSEX {
	dwLength                u32
	dwMemoryLoad            u32
	ullTotalPhys            u64
	ullAvailPhys            u64
	ullTotalPageFile        u64
	ullAvailPageFile        u64
	ullTotalVirtual         u64
	ullAvailVirtual         u64
	ullAvailExtendedVirtual u64
}

@[typedef]
struct C.FILETIME {
	dwLowDateTime  u32
	dwHighDateTime u32
}

type FnGlobalMemoryStatusEx = fn (lpBuffer &C.MEMORYSTATUSEX) int
type FnGetSystemTimes = fn (lpIdleTime &C.FILETIME, lpKernelTime &C.FILETIME, lpUserTime &C.FILETIME) int

fn C.GetModuleHandleA(name &char) voidptr
fn C.GetProcAddress(handle voidptr, procname &u8) voidptr

pub struct SystemTelemetry {
pub mut:
	cpu_pct     int
	ram_pct     int
	ram_used_gb f64
	ram_tot_gb  f64
	cpu_history []int
	ram_history []int
	last_idle   u64
	last_kernel u64
	last_user   u64
	has_prev    bool
}

pub fn new_telemetry() SystemTelemetry {
	mut t := SystemTelemetry{
		cpu_history: []int{len: 12, init: 0}
		ram_history: []int{len: 12, init: 0}
	}
	t.sample()
	return t
}

fn filetime_u64(ft C.FILETIME) u64 {
	return (u64(ft.dwHighDateTime) << 32) | u64(ft.dwLowDateTime)
}

// sample reads live OS CPU and RAM stats on Windows via kernel32 GetProcAddress
// so builds stay clean under both bundled tcc and MSVC.
pub fn (mut t SystemTelemetry) sample() {
	$if windows {
		k32 := C.GetModuleHandleA(c'kernel32.dll')
		if k32 != unsafe { nil } {
			mem_ptr := C.GetProcAddress(k32, c'GlobalMemoryStatusEx')
			if mem_ptr != unsafe { nil } {
				mem_fn := unsafe { FnGlobalMemoryStatusEx(mem_ptr) }
				mut mem := C.MEMORYSTATUSEX{
					dwLength: u32(sizeof(C.MEMORYSTATUSEX))
				}
				if mem_fn(&mem) != 0 {
					t.ram_pct = int(mem.dwMemoryLoad)
					t.ram_tot_gb = f64(mem.ullTotalPhys) / (1024.0 * 1024.0 * 1024.0)
					t.ram_used_gb = f64(mem.ullTotalPhys - mem.ullAvailPhys) / (1024.0 * 1024.0 * 1024.0)
				}
			}
			cpu_ptr := C.GetProcAddress(k32, c'GetSystemTimes')
			if cpu_ptr != unsafe { nil } {
				cpu_fn := unsafe { FnGetSystemTimes(cpu_ptr) }
				mut idle_ft := C.FILETIME{}
				mut kern_ft := C.FILETIME{}
				mut user_ft := C.FILETIME{}
				if cpu_fn(&idle_ft, &kern_ft, &user_ft) != 0 {
					idle := filetime_u64(idle_ft)
					kern := filetime_u64(kern_ft)
					user := filetime_u64(user_ft)
					if t.has_prev {
						d_idle := if idle >= t.last_idle { idle - t.last_idle } else { u64(0) }
						d_kern := if kern >= t.last_kernel { kern - t.last_kernel } else { u64(0) }
						d_user := if user >= t.last_user { user - t.last_user } else { u64(0) }
						total := d_kern + d_user
						if total > 0 {
							busy := if total > d_idle { total - d_idle } else { u64(0) }
							t.cpu_pct = int((f64(busy) / f64(total)) * 100.0)
							if t.cpu_pct < 0 { t.cpu_pct = 0 }
							if t.cpu_pct > 100 { t.cpu_pct = 100 }
						}
					}
					t.last_idle = idle
					t.last_kernel = kern
					t.last_user = user
					t.has_prev = true
				}
			}
		}
	} $else {
		t.cpu_pct = 12
		t.ram_pct = 46
	}
	t.cpu_history << t.cpu_pct
	if t.cpu_history.len > 12 {
		t.cpu_history.delete(0)
	}
	t.ram_history << t.ram_pct
	if t.ram_history.len > 12 {
		t.ram_history.delete(0)
	}
}
