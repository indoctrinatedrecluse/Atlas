param(
  [string]$Version = "1.3.1",
  [string]$RepoSlug = ""
)

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root "dist"
$assets = Join-Path $root "assets"
$installerScript = Join-Path $root "installer\atlas.iss"
$vcvars = "C:\Program Files\Microsoft Visual Studio\18\Enterprise\VC\Auxiliary\Build\vcvars64.bat"

# Clean & recreate dist/
if (Test-Path $dist) { Remove-Item -Recurse -Force $dist }
New-Item -ItemType Directory -Force -Path $dist | Out-Null

Write-Host "=== 1. Compiling Windows icon & version resource (atlas.res) ===" -ForegroundColor Cyan
$haveVcvars = Test-Path $vcvars
if (Test-Path "$assets\atlas.rc") {
  if ($haveVcvars) {
    cmd /c "call `"$vcvars`" && rc.exe /nologo /fo `"$assets\atlas.res`" `"$assets\atlas.rc`""
    if ($LASTEXITCODE -ne 0) { throw "rc.exe failed!" }
  } elseif (Get-Command rc.exe -ErrorAction SilentlyContinue) {
    rc.exe /nologo /fo "$assets\atlas.res" "$assets\atlas.rc"
    if ($LASTEXITCODE -ne 0) { throw "rc.exe failed!" }
  }
}

Write-Host "=== 2. Running unit tests ===" -ForegroundColor Cyan
Push-Location $root
$vExe = if (Get-Command v -ErrorAction SilentlyContinue) { "v" } else { "C:\v\v.exe" }
& $vExe test .
if ($LASTEXITCODE -ne 0) { throw "Tests failed!" }

Write-Host "=== 3. Building release executables (v$Version) ===" -ForegroundColor Yellow
$haveRes = Test-Path "$assets\atlas.res"
$resFlag = if ($haveRes) { "-cflags `"$assets\atlas.res`" " } else { "" }
if ($haveVcvars) {
  cmd /c ("call `"$vcvars`" && `"$vExe`" -cc msvc -prod -d ui_custom_rendering " + $resFlag + "-o `"$dist\atlas.exe`" .")
  if ($LASTEXITCODE -ne 0) { throw "Custom MSVC build failed!" }

  cmd /c ("call `"$vcvars`" && `"$vExe`" -cc msvc -prod " + $resFlag + "-o `"$dist\atlas_native.exe`" .")
  if ($LASTEXITCODE -ne 0) { throw "Native MSVC build failed!" }
} else {
  # MSVC env already active (CI uses ilammy/msvc-dev-cmd) — cl/rc/link resolve from PATH.
  $resArgs = if ($haveRes) { @("-cflags", "$assets\atlas.res") } else { @() }
  & $vExe -cc msvc -prod -d ui_custom_rendering @resArgs -o "$dist\atlas.exe" .
  if ($LASTEXITCODE -ne 0) { throw "Custom MSVC build failed!" }

  & $vExe -cc msvc -prod @resArgs -o "$dist\atlas_native.exe" .
  if ($LASTEXITCODE -ne 0) { throw "Native MSVC build failed!" }
}

# Copy runtime assets next to binaries
$distAssets = Join-Path $dist "assets"
New-Item -ItemType Directory -Force -Path $distAssets | Out-Null
Copy-Item "$assets\cyber_bg.jpg" $distAssets -Force
Copy-Item "$assets\atlas_icon.png" $distAssets -Force
Copy-Item "$assets\atlas.ico" $distAssets -Force
Copy-Item "$assets\atlas_cursor.cur" $distAssets -Force

# Package sample out-of-process plugin (manifest + compiled JSON-RPC entrypoint)
$distPlugins = Join-Path $dist "plugins\manifests"
New-Item -ItemType Directory -Force -Path $distPlugins | Out-Null
Copy-Item (Join-Path $root "plugins\manifests\*.json") $distPlugins -Force
$pluginSrc = Join-Path $root "tools\disk_report_plugin"
if (Test-Path $pluginSrc) {
  & $vExe -cc msvc -prod -o (Join-Path $distPlugins "disk_report_plugin.exe") $pluginSrc
  if ($LASTEXITCODE -ne 0) { Write-Warning "Sample plugin build failed (optional)." }
}

@"
ATLAS Next-Generation File Manager — v$Version
==============================================
Built: $(Get-Date -Format "yyyy-MM-dd HH:mm")
Compiler: $(& $vExe version)

Binaries:
  atlas.exe         Custom gg/Sokol cyberpunk renderer (recommended)
  atlas_native.exe  Native Windows controls renderer
  assets\atlas.ico  Multi-resolution icon (16..256)

Launch on your real drives:
  .\atlas.exe
Launch in seeded demo sandbox:
  .\atlas.exe --demo
"@ | Out-File -Encoding utf8 (Join-Path $dist "RELEASE.txt")

Write-Host "=== 4. Packaging Portable ZIP ===" -ForegroundColor Cyan
$portableName = "ATLAS-$Version-windows-x64-portable.zip"
$portablePath = Join-Path $dist $portableName
$portableStage = Join-Path $dist "_portable_stage"
New-Item -ItemType Directory -Force -Path $portableStage | Out-Null
Copy-Item "$dist\atlas.exe", "$dist\atlas_native.exe", "$dist\RELEASE.txt" $portableStage -Force
Copy-Item $distAssets (Join-Path $portableStage "assets") -Recurse -Force
if (Test-Path (Join-Path $dist "plugins")) { Copy-Item (Join-Path $dist "plugins") (Join-Path $portableStage "plugins") -Recurse -Force }
Compress-Archive -Path "$portableStage\*" -DestinationPath $portablePath -Force
Remove-Item -Recurse -Force $portableStage

Write-Host "=== 5. Building Setup Installer (Inno Setup) ===" -ForegroundColor Cyan
$iscc = @("C:\Program Files (x86)\Inno Setup 6\ISCC.exe", "C:\Program Files\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) {
  $cmd = Get-Command iscc -ErrorAction SilentlyContinue
  if ($cmd) { $iscc = $cmd.Source }
}
$setupName = "ATLAS-$Version-windows-x64-setup.exe"
$setupPath = Join-Path $dist $setupName
if ($iscc -and (Test-Path $installerScript)) {
  $repoUrl = if ($RepoSlug) { "https://github.com/$RepoSlug" } else { "https://github.com/indoctrinatedrecluse/Atlas" }
  & $iscc "/DMyAppVersion=$Version" "/DMyAppURL=$repoUrl" "/DSourceDistDir=$dist" $installerScript
  if ($LASTEXITCODE -ne 0) { throw "Inno Setup build failed!" }
} else {
  Write-Warning "ISCC.exe (Inno Setup 6) not found — skipping setup.exe locally (built automatically in GitHub Actions release workflow)."
}

Write-Host "=== 6. Generating SHA256SUMS.txt & version.json ===" -ForegroundColor Cyan
$artifacts = @("atlas.exe", "atlas_native.exe", $portableName)
if (Test-Path $setupPath) { $artifacts += $setupName }

$hashMap = @{}
$lines = foreach ($name in $artifacts) {
  $h = (Get-FileHash (Join-Path $dist $name) -Algorithm SHA256).Hash.ToLower()
  $hashMap[$name] = $h
  "$h  $name"
}
$lines | Out-File -Encoding utf8 (Join-Path $dist "SHA256SUMS.txt")

$tag = "v$Version"
$baseUrl = if ($RepoSlug) { "https://github.com/$RepoSlug/releases/download/$tag" } else { "" }
$notes = "ATLAS $tag release — portable ZIP and Windows Setup installer."
$changelogPath = Join-Path $root "CHANGELOG.md"
if (Test-Path $changelogPath) {
  $esc = [regex]::Escape($Version)
  $clRaw = Get-Content $changelogPath -Raw
  $clPat = "(?s)## \[$esc\][^\r\n]*\r?\n(.*?)(?=\r?\n## \[|\r?\n\[Unreleased\]:|\z)"
  if ($clRaw -match $clPat) {
    $notes = $Matches[1].Trim()
  }
}
$manifest = [ordered]@{
  version         = $Version
  tag             = $tag
  setup_url       = if ($baseUrl -and (Test-Path $setupPath)) { "$baseUrl/$setupName" } else { "" }
  setup_sha256    = if ($hashMap.ContainsKey($setupName)) { $hashMap[$setupName] } else { "" }
  portable_url    = if ($baseUrl) { "$baseUrl/$portableName" } else { "" }
  portable_sha256 = $hashMap[$portableName]
  release_notes   = $notes
}
$manifest | ConvertTo-Json -Depth 3 | Out-File -Encoding utf8 (Join-Path $dist "version.json")

Pop-Location
Write-Host "Release artifacts ready in $dist" -ForegroundColor Green
Get-ChildItem $dist | Where-Object { -not $_.PSIsContainer } | Select-Object Name, Length | Format-Table -AutoSize
