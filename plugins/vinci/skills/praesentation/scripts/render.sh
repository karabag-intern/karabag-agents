#!/usr/bin/env bash
# Checks or renders a finished presentation with HyperFrames (frame-exact MP4).
# Optional: without Node the file still exports MP4 in the browser (Video button).
# Usage: render.sh check <presentation.html>   lint, layout, contrast + contact sheet
#        render.sh video <presentation.html>   MP4 next to the file, same name
# Exit codes: 0 ok, 1 HyperFrames reported errors, 2 usage, 3 Node/npx or FFmpeg missing.
# KARABAG_PRESENT_DRY_RUN=1: all checks, then stops before HyperFrames.
set -euo pipefail
HF="hyperframes@0.8.152"
if [ "$#" -ne 2 ] || { [ "$1" != check ] && [ "$1" != video ]; }; then
  echo "Usage: $0 check|video <presentation.html>" >&2
  exit 2
fi
action="$1"; file="$2"
[ -f "$file" ] || { echo "File not found: $file" >&2; exit 2; }
grep -q '<!-- kp:tail' "$file" || { echo "'$file' is not a Vinci presentation." >&2; exit 2; }
if ! command -v npx >/dev/null 2>&1 || [ "$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)" -lt 22 ]; then
  echo "HyperFrames braucht Node 22 oder neuer. Ohne Node: Video über den Knopf „Video“ in der Datei erzeugen." >&2
  exit 3
fi
# HyperFrames probes and mixes media with FFmpeg.
if ! command -v ffmpeg >/dev/null 2>&1 || ! command -v ffprobe >/dev/null 2>&1; then
  echo "Bildgenaues Rendern braucht FFmpeg (ffmpeg und ffprobe). Ohne FFmpeg: Video über den Knopf „Video“ in der Datei erzeugen." >&2
  exit 3
fi
# Sandboxes without a Chrome download (e.g. the Claude chat) ship Playwright's
# headless shell; HyperFrames can use it directly.
if [ -z "${HYPERFRAMES_BROWSER_PATH:-}" ] && [ -d /opt/pw-browsers ]; then
  shell="$(find /opt/pw-browsers -type f -name headless_shell -print -quit 2>/dev/null)"
  [ -n "$shell" ] && export HYPERFRAMES_BROWSER_PATH="$shell"
fi
dir="$(cd "$(dirname "$file")" && pwd)"; name="$(basename "$file" .html)"
if [ -n "${KARABAG_PRESENT_DRY_RUN:-}" ]; then echo "Probelauf: $action $name, HyperFrames nicht gestartet."; exit 0; fi
work="$(mktemp -d "${TMPDIR:-/tmp}/vinci.XXXXXX")"
cp "$file" "$work/index.html"
node "$(cd "$(dirname "$0")" && pwd)/media.mjs" "$work/index.html"
cd "$work"
if [ "$action" = check ]; then
  npx -y "$HF" check || status=$?
  # Contact sheets: one picture per second from a quick draft render, 12 per sheet.
  npx -y "$HF" render -o "$work/preview.mp4" -f 30 -q draft >/dev/null 2>&1 \
    && ffmpeg -v error -i "$work/preview.mp4" -vf "fps=1,scale=640:-1,tile=4x3:padding=8:color=0x1d1819" "$work/kontakt-%02d.jpg" \
    && echo "Kontaktbögen (ein Bild je Sekunde, von links oben nach rechts unten):" && ls "$work"/kontakt-*.jpg
  exit "${status:-0}"
fi
npx -y "$HF" render -o "$dir/$name.mp4" -f 30 -q high
echo "Video: $dir/$name.mp4"
