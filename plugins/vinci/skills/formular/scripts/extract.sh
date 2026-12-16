#!/usr/bin/env bash
# Extracts the editable content part from a finished KARABAG document, so it
# can be changed and assembled again (also onto the other letterhead).
# Usage: extract.sh <document.html> <content.html>
set -euo pipefail
if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <document.html> <content.html>" >&2
  exit 2
fi
doc="$1"; out="$2"
if ! grep -q '<!-- kf:tail' "$doc"; then
  echo "'$doc' is not a Vinci document (tail marker missing)." >&2
  exit 1
fi
# From the <body ...> line up to (not including) the tail marker.
awk '/<body[ >]/{on=1} /<!-- kf:tail/{exit} on' "$doc" > "$out"
grep -m1 -o 'data-letterhead="[^"]*"' "$doc" | sed 's/data-letterhead=/letterhead: /'
echo "$out"
