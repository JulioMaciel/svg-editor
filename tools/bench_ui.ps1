# Runs the whole-app frame bench (tools/bench_ui.gd) headlessly against a copy of the real store.
#   tools\bench_ui.ps1                        # default assets
#   tools\bench_ui.ps1 maga4_copy_grid human  # named assets
# Runs as a SCENE (not `-s`) since `--script` does not load the project's autoloads.

param(
	[Parameter(ValueFromRemainingArguments = $true)]
	[string[]]$Rest = @()
)

$godot = if ($env:GODOT_BIN) { $env:GODOT_BIN } else {
	"C:\Users\User\Documents\Godot\exe\Godot_v4.7.1-stable_win64.exe"
}
$projectRoot = Split-Path -Parent $PSScriptRoot
$godotArgs = @("--headless", "--path", $projectRoot, "res://tools/bench_ui.tscn", "--") + @($Rest | Where-Object { $_ -ne "" })
$stdoutLog = Join-Path $projectRoot "build\bench_ui_stdout.log"
$stderrLog = Join-Path $projectRoot "build\bench_ui_stderr.log"
New-Item -ItemType Directory -Force -Path (Join-Path $projectRoot "build") | Out-Null
$proc = Start-Process -FilePath $godot -ArgumentList $godotArgs -NoNewWindow -PassThru -Wait `
	-RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog
Get-Content $stdoutLog
$err = Get-Content $stderrLog | Where-Object { $_ -match "ERROR|SCRIPT" }
if ($err) { $err | Select-Object -First 20 }
exit $proc.ExitCode
