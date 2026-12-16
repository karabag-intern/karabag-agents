# Extracts the editable content part from a finished KARABAG document.
# Usage: powershell -ExecutionPolicy Bypass -File extract.ps1 <document.html> <content.html>
param(
  [Parameter(Mandatory = $true, Position = 0)][string]$Document,
  [Parameter(Mandatory = $true, Position = 1)][string]$Output
)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$text = [IO.File]::ReadAllText((Resolve-Path $Document).Path, $utf8)
$end = $text.IndexOf('<!-- kf:tail')
$start = [regex]::Match($text, '<body[ >]').Index
if ($end -lt 0 -or $start -le 0) { throw "'$Document' is not a Vinci document (tail marker missing)." }
if ([IO.Path]::IsPathRooted($Output)) { $outPath = $Output } else { $outPath = Join-Path (Get-Location).Path $Output }
[IO.File]::WriteAllText($outPath, $text.Substring($start, $end - $start), $utf8)
$lh = [regex]::Match($text, 'data-letterhead="([^"]*)"').Groups[1].Value
Write-Output "letterhead: $lh"
Write-Output $outPath
