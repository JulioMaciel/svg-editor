# Reads the session logs in _logs/ cheaply (agent-facing; SESSION_LOG.md "Workflow"). Never Read a whole log.
#
#   tools\log.ps1                         # newest session that has more than its [reset] line, in full
#   tools\log.ps1 -List                   # one row per session: lines, last @ time, exit (clean|none = crash/kill), errs
#   tools\log.ps1 -Back 1                 # the session before the newest meaningful one (-Back 2: two before ...)
#   tools\log.ps1 -Tail 60                # only its last 60 lines
#   tools\log.ps1 -Tag edit,undo          # only [edit] / [undo] lines, each under the @ / >> ctx lines that govern it
#   tools\log.ps1 -Errors                 # [err] [warn] [refused] [slow] [dbg:..], any "refused"/"FAILED", + [exit]

param(
	[switch]$List,
	[int]$Back = 0,
	[int]$Tail = 0,
	[string[]]$Tag = @(),
	[switch]$Errors,
	[string]$Dir = ""
)

$ErrorActionPreference = "Stop"
$Tag = @($Tag | ForEach-Object { $_ -split "," } | Where-Object { $_ })  # `-File` passes "a,b" as one string
if (-not $Dir) { $Dir = Join-Path (Split-Path -Parent $PSScriptRoot) "_logs" }
$files = @(Get-ChildItem -Path $Dir -Filter "session_*.log" -ErrorAction SilentlyContinue | Sort-Object Name)

function Read-Lines($f) { , @(Get-Content -LiteralPath $f.FullName -Encoding UTF8) }

if ($List) {
	foreach ($f in $files) {
		$l = Read-Lines $f
		$last = ($l | Where-Object { $_ -like "@ *" } | Select-Object -Last 1)
		$exit = if ($l | Where-Object { $_ -like "[[]exit] *" }) { "clean" } else { "none" }
		$errs = @($l | Where-Object { $_ -like "[[]err] *" }).Count
		"{0}  lines={1}  last={2}  exit={3}  errs={4}" -f $f.Name, $l.Count, $(if ($last) { $last.Substring(2) } else { "-" }), $exit, $errs
	}
	return
}

# A session with only its [reset] line says nothing; skip those.
$real = @($files | Where-Object { (Read-Lines $_).Count -gt 1 })
if ($real.Count -le $Back) { Write-Host "no session (found $($real.Count) with content)"; exit 1 }
$file = $real[$real.Count - 1 - $Back]
$lines = Read-Lines $file
Write-Host "== $($file.Name) ($($lines.Count) lines)"

if ($Errors) {
	$pattern = '^\[(err|warn|refused|slow|exit|dbg:[^\]]*)\]|refused|FAILED'
} elseif ($Tag.Count -gt 0) {
	$pattern = '^\[(' + (($Tag | ForEach-Object { [regex]::Escape($_) }) -join '|') + ')(\]|:|-)'
} else {
	$pattern = $null
}

if ($pattern) {
	# Print each match under the last @ and >> ctx lines that preceded it (only when they changed since the previous match).
	$at = ""; $ctx = ""; $shownAt = ""; $shownCtx = ""
	foreach ($l in $lines) {
		if ($l -like "@ *") { $at = $l; continue }
		if ($l -like ">> ctx*") { $ctx = $l; continue }
		if ($l -match $pattern) {
			if ($at -ne $shownAt) { $at; $shownAt = $at }
			if ($ctx -ne $shownCtx) { $ctx; $shownCtx = $ctx }
			$l
		}
	}
	return
}

if ($Tail -gt 0) { $lines | Select-Object -Last $Tail } else { $lines }
