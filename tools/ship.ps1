# One-call pipeline for a finished change: parse check -> tests -> build EXE -> optional commit.
# Prints a handful of lines (agent-facing: every printed line is re-read on later turns).
#
#   tools\ship.ps1 -Filter topology           # iterate: parse check + suites matching "topology" only (no build, no commit)
#   tools\ship.ps1                            # parse check + WHOLE suite + build
#   tools\ship.ps1 -SkipBuild                 # same without the build (changes that cannot affect the app: *.md, tests/)
#   tools\ship.ps1 -Message "feat(x): y" -Add a.gd,b.gd -Trailer "Co-Authored-By: ..."   # + commit ONLY the -Add paths, on green
#
# exit 0 = everything requested was green; 1 = a step failed (its output is shown, nothing after it ran).

param(
	[string]$Filter = "",
	[switch]$SkipBuild,
	[string]$Message = "",
	[string[]]$Add = @(),
	[string]$Trailer = ""
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$godot = if ($env:GODOT_BIN) { $env:GODOT_BIN } else { "C:\Users\User\Documents\Godot\exe\Godot_v4.7.1-stable_win64.exe" }

if ($Message -and $Add.Count -eq 0) { Write-Host "ship: -Message needs -Add <paths> (never commits unrelated changes)"; exit 1 }

# 1. Parse check. Godot exits 0 even WITH script errors, so scan both streams.
New-Item -ItemType Directory -Force -Path "build" | Out-Null
$so = "build\parse_stdout.log"; $se = "build\parse_stderr.log"
$p = Start-Process -FilePath $godot -ArgumentList @("--headless", "--log-file", (Join-Path $root "build/godot_parse.log"), "--path", $root, "--editor", "--quit") `
	-NoNewWindow -PassThru -Wait -RedirectStandardOutput $so -RedirectStandardError $se
$bad = @(Get-Content $so, $se -ErrorAction SilentlyContinue | Where-Object { $_ -match 'SCRIPT ERROR|Parse Error|^ERROR:|Failed to load script' })
if ($p.ExitCode -ne 0 -or $bad.Count -gt 0) {
	Write-Host "PARSE FAILED (exit $($p.ExitCode), $($bad.Count) error lines)"
	$bad | Select-Object -First 40 | Write-Host
	exit 1
}
Write-Host "parse ok"

# 2. Tests (the runner is already terse: failures + summary).
if ($Filter) { & "$root\tests\run_tests.ps1" $Filter } else { & "$root\tests\run_tests.ps1" }
if ($LASTEXITCODE -ne 0) { Write-Host "TESTS FAILED"; exit 1 }
if ($Filter) { Write-Host "filtered run only: no build, no commit"; exit 0 }

# 3. Build.
if ($SkipBuild) { Write-Host "build skipped (-SkipBuild)" }
else {
	& "$root\build_exe.ps1"
	if ($LASTEXITCODE -ne 0) { Write-Host "BUILD FAILED"; exit 1 }
}

# 4. Commit only the paths asked for, on green.
if ($Message) {
	$full = if ($Trailer) { "$Message`n`n$Trailer" } else { $Message }
	git add -- $Add
	git commit -q -m $full
	if ($LASTEXITCODE -ne 0) { Write-Host "COMMIT FAILED"; exit 1 }
	Write-Host ("committed " + (git rev-parse --short HEAD))
}
exit 0
