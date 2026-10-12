# Runs the headless asset-generation CLI (tools/asset_gen.gd) and returns its exit code.
#
#   exit 0 -> command succeeded
#   exit 1 -> bad arguments, missing file/asset, or a failed write
#
# Usage:
#   tools\asset_gen.ps1 import _gen\viking_a.svg drafts/viking/a --tint body      # stores drafts/viking/a_svg
#   tools\asset_gen.ps1 render _gen\viking_a.svg _gen\viking_a.png --px-per-cell 32
#   tools\asset_gen.ps1 preview drafts/viking/a_svg _gen\viking_a_big.png --px-per-cell 256
#   tools\asset_gen.ps1 promote drafts/viking/b_svg creatures/viking_s --category creature --facing s
#   tools\asset_gen.ps1 list drafts/
#   tools\asset_gen.ps1 delete drafts/viking/a_svg drafts/viking/c_svg
#
# An SVG asset's store key ends with a hidden "_svg" (the Assets panel shows it without): import and
# promote append it to the key they are given, print the final key, and every other command takes that
# literal key.
#
# See .claude/docs/ASSET_GENERATION.md for the whole workflow, and the header of
# tools/asset_gen.gd for each command's own arguments.
#
# Runs tools/asset_gen.tscn as a SCENE (not `-s`), matching tests/run_tests.ps1 and the seed_*
# tools -- `--script` does not load the project's autoloads.

param(
	[Parameter(ValueFromRemainingArguments = $true)]
	[string[]]$Rest = @()
)

$ErrorActionPreference = "Stop"

$godot = if ($env:GODOT_BIN) { $env:GODOT_BIN } else {
	"C:\Users\User\Documents\Godot\exe\Godot_v4.7.1-stable_win64.exe"
}
if (-not (Test-Path $godot)) {
	Write-Error "Godot binary not found: $godot  (set `$env:GODOT_BIN to override)"
	exit 1
}
if ($Rest.Count -eq 0) {
	Write-Error "usage: tools\asset_gen.ps1 <import|render|preview|promote|delete|list|to-grid|build> [args]"
	exit 1
}

$projectRoot = Split-Path -Parent $PSScriptRoot
$scene = "res://tools/asset_gen.tscn"

# Invoked via Start-Process (not the `&` call operator): under this tool's non-interactive
# PowerShell, a bare `&` native-process call has silently no-op'ed -- see run_tests.ps1 /
# build_exe.ps1 for the same issue and fix.
# Everything after `--` reaches the tool via OS.get_cmdline_user_args().
# Empty arguments are dropped: Start-Process -ArgumentList rejects an array holding an empty string
# outright ("argument is null or empty"), so `list ""` would fail before Godot ever ran. Every
# command treats a missing argument and an empty one the same way, so dropping them changes nothing.
$godotArgs = @("--headless", "--path", $projectRoot, $scene, "--") + @($Rest | Where-Object { $_ -ne "" })
$stdoutLog = Join-Path $projectRoot "build\asset_gen_stdout.log"
$stderrLog = Join-Path $projectRoot "build\asset_gen_stderr.log"
New-Item -ItemType Directory -Force -Path (Join-Path $projectRoot "build") | Out-Null
$proc = Start-Process -FilePath $godot -ArgumentList $godotArgs -NoNewWindow -PassThru -Wait `
	-RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog
Get-Content $stdoutLog -ErrorAction SilentlyContinue | Write-Host
Get-Content $stderrLog -ErrorAction SilentlyContinue | Write-Host
exit $proc.ExitCode
