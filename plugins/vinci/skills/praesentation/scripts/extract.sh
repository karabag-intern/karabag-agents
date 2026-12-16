#!/usr/bin/env bash
# Extracts the editable content part from a finished KARABAG presentation, so
# it can be changed and assembled again (also onto a newer plugin version).
# Usage: extract.sh <presentation.html> <content.html>
set -euo pipefail
if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <presentation.html> <content.html>" >&2
  exit 2
fi
doc="$1"; out="$2"
if ! grep -q '<!-- kp:tail' "$doc"; then
  echo "'$doc' is not a Vinci presentation (tail marker missing)." >&2
  exit 1
fi
# Between the content marker and the tail marker; the music line is added by assemble.
awk '/<!-- kp:tail/{exit} on && !/^<audio class="kp-music"/; /<!-- kp:content -->/{on=1}' "$doc" > "$out"
echo "$out"
