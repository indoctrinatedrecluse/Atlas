module plugins

fn test_load_sample_manifest_and_permissions() {
	manifests := load_manifests('plugins/manifests')
	assert manifests.len >= 1
	assert manifests[0].id == 'atlas.sample_disk_report'
	assert manifests[0].entrypoint == 'disk_report_plugin.exe'
	assert !manifests[0].builtin
	assert !manifests[0].enabled

	rejected := validate_permissions(manifests[0].permissions)
	assert rejected.len == 0

	bad := validate_permissions(['fs:read', 'kernel:exec'])
	assert bad.len == 1
	assert bad[0] == 'kernel:exec'
}
