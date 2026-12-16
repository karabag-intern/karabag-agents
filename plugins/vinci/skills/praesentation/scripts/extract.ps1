# Extracts the editable content part from a finished KARABAG presentation, so
# it can be changed and assembled again (also onto a newer plugin version).
# Usage: powershell -ExecutionPolicy Bypass -File extract.ps1 <presentation.html> <content.html>
param(
  [Parameter(Mandatory = $true, Position = 0)][string]$Document,
  [Parameter(Mandatory = $true, Position = 1)][string]$Out
)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$text = [IO.File]::ReadAllText((Resolve-Path $Document).Path, $utf8)
$start = $text.IndexOf('<!-- kp:content -->')
$end = $text.IndexOf('<!-- kp:tail')
if ($start -lt 0 -or $end -lt 0) { [Console]::Error.WriteLine("'$Document' is not a Vinci presentation (marker missing)."); exit 1 }
$start = $text.IndexOf("`n", $start) + 1
if ([IO.Path]::IsPathRooted($Out)) { $outPath = $Out } else { $outPath = Join-Path (Get-Location).Path $Out }
# The music line is added by assemble, it is not content
$part = [regex]::Replace($text.Substring($start, $end - $start), '(?m)^<audio class="kp-music"[^\n]*\n', '')
[IO.File]::WriteAllText($outPath, $part, $utf8)
Write-Output $outPath
