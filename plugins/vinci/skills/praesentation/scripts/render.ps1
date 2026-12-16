# Checks or renders a finished presentation with HyperFrames (frame-exact MP4).
# Optional: without Node the file still exports MP4 in the browser (Video button).
# Usage: powershell -ExecutionPolicy Bypass -File render.ps1 check|video <presentation.html>
# Exit codes: 0 ok, 1 HyperFrames reported errors, 2 usage, 3 Node/npx or FFmpeg missing.
# KARABAG_PRESENT_DRY_RUN=1: all checks, then stops before HyperFrames.
param(
  [Parameter(Mandatory = $true, Position = 0)][ValidateSet('check', 'video')][string]$Action,
  [Parameter(Mandatory = $true, Position = 1)][string]$File
)
$ErrorActionPreference = 'Stop'
$hf = 'hyperframes@0.8.152'
if (-not (Test-Path $File)) { [Console]::Error.WriteLine("File not found: $File"); exit 2 }
$full = (Resolve-Path $File).Path
if (-not (Select-String -Path $full -Pattern '<!-- kp:tail' -Quiet)) { [Console]::Error.WriteLine("'$File' is not a Vinci presentation."); exit 2 }
$node = Get-Command node -ErrorAction SilentlyContinue
# No quotes in the argument: Windows PowerShell 5.1 strips inner quotes when calling programs.
$major = if ($node) { [int]((& node -p process.versions.node).Split('.')[0]) } else { 0 }
if (-not (Get-Command npx -ErrorAction SilentlyContinue) -or $major -lt 22) {
  [Console]::Error.WriteLine('HyperFrames braucht Node 22 oder neuer. Ohne Node: Video über den Knopf „Video“ in der Datei erzeugen.')
  exit 3
}
# HyperFrames probes and mixes media with FFmpeg.
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue) -or -not (Get-Command ffprobe -ErrorAction SilentlyContinue)) {
  [Console]::Error.WriteLine('Bildgenaues Rendern braucht FFmpeg (ffmpeg und ffprobe). Ohne FFmpeg: Video über den Knopf „Video“ in der Datei erzeugen.')
  exit 3
}
$dir = Split-Path $full -Parent
$name = [IO.Path]::GetFileNameWithoutExtension($full)
if ($env:KARABAG_PRESENT_DRY_RUN) { Write-Output "Probelauf: $Action $name, HyperFrames nicht gestartet."; exit 0 }
$work = Join-Path ([IO.Path]::GetTempPath()) ("vinci." + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $work | Out-Null
Copy-Item $full (Join-Path $work 'index.html')
& node (Join-Path $PSScriptRoot 'media.mjs') (Join-Path $work 'index.html')
Push-Location $work
try {
  if ($Action -eq 'check') {
    & npx -y $hf check
    $status = $LASTEXITCODE
    # Contact sheets: one picture per second from a quick draft render, 12 per sheet.
    & npx -y $hf render -o (Join-Path $work 'preview.mp4') -f 30 -q draft *> $null
    if ($LASTEXITCODE -eq 0) {
      & ffmpeg -v error -i (Join-Path $work 'preview.mp4') -vf 'fps=1,scale=640:-1,tile=4x3:padding=8:color=0x1d1819' (Join-Path $work 'kontakt-%02d.jpg')
      Write-Output 'Kontaktbögen (ein Bild je Sekunde, von links oben nach rechts unten):'
      Get-ChildItem -Path $work -Filter 'kontakt-*.jpg' | ForEach-Object { Write-Output $_.FullName }
    }
    exit $status
  }
  $target = Join-Path $dir "$name.mp4"
  & npx -y $hf render -o $target -f 30 -q high
  if ($LASTEXITCODE -ne 0) { exit 1 }
  Write-Output "Video: $target"
} finally { Pop-Location }
