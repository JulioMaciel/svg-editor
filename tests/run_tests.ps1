# Runs the in-repo test suite headlessly and returns its exit code.
#
#   exit 0 -> all tests passed
#   exit 1 -> one or more failures (or no tests found)
#
# Usage:
#   tests\run_tests.ps1                 # run every res://tests/**/*_test.gd suite
#   tests\run_tests.ps1 grid_snapper    # run only suites whose path contains "grid_snapper"
#   tests\run_tests.ps1 -Full           # also print every PASS line and all stderr (default: failures + summary only)
#
# Runs tests/test_main.tscn as a SCENE (not `-s`) so the project's autoloads (Settings)
# are live during tests. The runner script quits with the exit code itself.

param(
	[string]$Filter = "",
	[switch]$Full
)

$ErrorActionPreference = "Stop"

$godot = if ($env:GODOT_BIN) { $env:GODOT_BIN } else {
	"C:\Users\User\Documents\Godot\exe\Godot_v4.7.1-stable_win64.exe"
}
if (-not (Test-Path $godot)) {
	Write-Error "Godot binary not found: $godot  (set `$env:GODOT_BIN to override)"
	exit 1
}

$projectRoot = Split-Path -Parent $PSScriptRoot
$scene = "res://tests/test_main.tscn"

# Invoked via Start-Process (not the `&` call operator): under this tool's
# non-interactive PowerShell, a bare `&` native-process call has silently
# no-op'ed (zero output, $LASTEXITCODE unset) -- see build_exe.ps1 / CLAUDE.md
# for the same issue and fix. Start-Process with explicit redirection is reliable.
# --log-file keeps the headless runs' engine log OUT of user://logs: Godot keeps 5 files there, so test runs used to rotate
# the EXE's own godot.log (the only record of a native crash) away within minutes.
$godotArgs = @("--headless", "--log-file", (Join-Path $projectRoot "build/godot_test.log"), "--path", $projectRoot, $scene)
# Everything after `--` is forwarded to the runner via OS.get_cmdline_user_args().
if ($Filter) {
	$godotArgs += @("--", $Filter)
}
$stdoutLog = Join-Path $projectRoot "build\test_stdout.log"
$stderrLog = Join-Path $projectRoot "build\test_stderr.log"
New-Item -ItemType Directory -Force -Path (Join-Path $projectRoot "build") | Out-Null
$proc = Start-Process -FilePath $godot -ArgumentList $godotArgs -NoNewWindow -PassThru -Wait `
	-RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog
if ($Full) {
	Get-Content $stdoutLog -ErrorAction SilentlyContinue | Write-Host
	Get-Content $stderrLog -ErrorAction SilentlyContinue | Write-Host
	exit $proc.ExitCode
}

# Default output is terse (agent-facing: every printed line is re-read each later turn):
# no PASS lines, no engine leak lines. The full logs stay in build\*.log; -Full prints them.
Get-Content $stdoutLog -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch '^\s*PASS\s' -and $_ -notmatch 'RID allocations .* leaked at exit' -and $_.Trim() } | Write-Host
$errLines = @(Get-Content $stderrLog -ErrorAction SilentlyContinue)
$leaks = @($errLines | Where-Object { $_ -match 'RID allocations .* leaked at exit' }).Count
$other = @($errLines | Where-Object { $_ -notmatch 'RID allocations .* leaked at exit' })
if ($proc.ExitCode -ne 0) {
	# A failing run: show the (capped) stderr, it may hold the cause.
	$other | Select-Object -First 80 | Write-Host
	if ($other.Count -gt 80) { Write-Host "... $($other.Count - 80) more stderr lines" }
} else {
	Write-Host "stderr: $($other.Count) lines (expected negative-test noise), $leaks leak lines -> $stderrLog"
}
exit $proc.ExitCode
