module fs

import time
import domain

fn test_10k_directory_list_and_sort_speed() {
	mut mem := new_memory_fs()
	count := mem.seed_benchmark_10k('D:/Bench10K')
	assert count == 10000

	sw := time.new_stopwatch()
	entries := mem.list('D:/Bench10K') or { panic(err) }
	sorted := domain.sort_entries(entries, .size, .desc)
	elapsed_ms := sw.elapsed().milliseconds()

	assert entries.len == 10000
	assert sorted.len == 10000
	assert sorted[0].size >= sorted[9999].size
	// Generous sanity bound so CI/debug builds pass reliably while catching O(N^2) regressions.
	assert elapsed_ms < 2000
}
