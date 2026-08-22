# Exports the project to a single Windows EXE (PCK embedded) for revision testing.
#
#   exit 0 -> export succeeded; build\svg-editor.exe is ready to run
#   exit 1 -> export failed (missing templates, parse error, etc.)
#
# Usage:
#   build_exe.ps1            # release build -> build\svg-editor.exe
#   build_exe.ps1 -Debug     # debug build (keeps console/stderr output)
#
# One-time prerequisite: install the 4.7.1.stable export templates via
# Godot -> Editor -> Manage Export Templates -> Download and Install.

param(
	[switch]$Debug
)

$ErrorActionPreference = "Stop"

$godot = if ($env:GODOT_BIN) { $env:GODOT_BIN } else {
	"C:\Users\User\Documents\Godot\exe\Godot_v4.7.1-stable_win64.exe"
}
if (-not (Test-Path $godot)) {
	Write-Error "Godot binary not found: $godot  (set `$env:GODOT_BIN to override)"
	exit 1
}

$projectRoot = $PSScriptRoot
# Preset name has no space -- deliberately, so it survives as a single argv
# token through this tool's native-process argument passing (a "Windows Desktop"
# preset name was intermittently split into two separate arguments, causing
# Godot to receive an invalid preset name and silently fail the export).
$preset = "Windows"
$out = Join-Path $projectRoot "build\svg-editor.exe"

New-Item -ItemType Directory -Force -Path (Join-Path $projectRoot "build") | Out-Null

$mode = if ($Debug) { "--export-debug" } else { "--export-release" }
$preBuild = Get-Date
$stdoutLog = Join-Path $projectRoot "build\export_stdout.log"
$stderrLog = Join-Path $projectRoot "build\export_stderr.log"

# Invoked via Start-Process (not the `&` call operator): under this tool's
# non-interactive PowerShell, a bare `&` native-process call inherits piped
# std handles and is unreliable here -- it has silently no-op'ed (zero output,
# $LASTEXITCODE unset, output file untouched) even though the same command via
# Start-Process with explicit file redirection runs and reports a real exit code.
$proc = Start-Process -FilePath $godot -ArgumentList @(
	"--headless", "--path", $projectRoot, $mode, $preset, $out
) -NoNewWindow -PassThru -Wait -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog
$code = $proc.ExitCode

$success = $code -eq 0 -and (Test-Path $out) -and
	((Get-Item $out).LastWriteTime -ge $preBuild) -and
	((Get-Item $out).Length -gt 10MB)

if ($success) {
	$sizeMB = [math]::Round((Get-Item $out).Length / 1MB, 1)
	Write-Host "Export OK -> $out ($sizeMB MB)"
	exit 0
} else {
	Write-Host "Export FAILED (exit $code) -- see $stderrLog"
	Get-Content $stderrLog -ErrorAction SilentlyContinue | Write-Host
	exit 1
}
