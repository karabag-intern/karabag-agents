#!/usr/bin/env bash
# Checks the content against the building blocks and assembles a finished
# KARABAG document: head + letterhead + content + tail. The letterhead is the
# file Karabag Flows hands out (tool vinci_briefkopf); it is inserted at the
# marker line of assets/head-<letterhead>.html.
# Usage: assemble.sh <briefkopf-<letterhead>.html> <content.html> <output.html>
# Exit codes: 0 ok, 1 content or letterhead error (nothing written), 2 usage.
set -euo pipefail
assets="$(cd "$(dirname "$0")/../assets" && pwd)"
if [ "$#" -ne 3 ]; then
  echo "Usage: $0 <briefkopf-<letterhead>.html> <content.html> <output.html>" >&2
  exit 2
fi
briefkopf="$1"; content="$2"; output="$3"
marker='<!-- kf:letterhead -->'
if [ ! -f "$briefkopf" ]; then
  echo "Briefkopf-Datei nicht gefunden: $briefkopf (mit dem Werkzeug vinci_briefkopf von Karabag Flows holen)." >&2
  exit 1
fi
# The letterhead file is one <script> element that names its letterhead.
letterhead="$(head -c 200 "$briefkopf" | LC_ALL=C sed -n '1s/^<script type="application\/json" id="kf-letterhead" data-letterhead="\([a-z0-9-]*\)">.*/\1/p')"
case "$(tail -c 16 "$briefkopf")" in *'</script>') ;; *) letterhead='' ;; esac
if [ -z "$letterhead" ] || [ "$(wc -l < "$briefkopf" | tr -d ' ')" != 1 ]; then
  echo "'$briefkopf' ist kein Briefkopf von Vinci: die Datei mit dem Werkzeug vinci_briefkopf von Karabag Flows neu holen." >&2
  exit 1
fi
head="$assets/head-$letterhead.html"
if [ ! -f "$head" ] || ! grep -q -x -F "$marker" "$head"; then
  echo "Den Briefkopf '$letterhead' kennt diese Fassung von Vinci nicht. Vorhanden: $(ls "$assets" | sed -n 's/^head-\(.*\)\.html$/\1/p' | tr '\n' ' ')" >&2
  exit 1
fi
if [ ! -f "$content" ]; then
  echo "Content file not found: $content" >&2
  exit 1
fi

# ---- checks (the same rules the document shows as warnings in the browser)
flat="$(tr '\r\n\t' '   ' < "$content")"
errors=()
case "$flat" in *'<body'*) ;; *) errors+=('Es fehlt <body class="portrait|landscape">.') ;; esac
case "$flat" in *'document-source'*) ;; *) errors+=('Es fehlt <div class="document-source">.') ;; esac
# Title and department: the title is also the file name and the PDF name.
bodytag="$(printf '%s' "$flat" | grep -o -m1 '<body[^>]*>' || true)"
title="$(printf '%s' "$bodytag" | sed -n 's/.*data-title="\([^"]*\)".*/\1/p')"
category="$(printf '%s' "$bodytag" | sed -n 's/.*data-category="\([^"]*\)".*/\1/p')"
departments='Sales, After Sales, Administration, Finance, Marketing'
mode="$(printf '%s' "$bodytag" | sed -n 's/.*data-pdf-mode="\([^"]*\)".*/\1/p')"
profile="$(printf '%s' "$bodytag" | sed -n 's/.*data-field-profile="\([^"]*\)".*/\1/p')"
bookmarks="$(printf '%s' "$bodytag" | sed -n 's/.*data-bookmarks="\([^"]*\)".*/\1/p')"
case "$mode" in ''|legacy|template) ;; *) errors+=('data-pdf-mode muss legacy oder template sein.') ;; esac
case "$profile" in ''|standard|compact) ;; *) errors+=('data-field-profile muss standard oder compact sein.') ;; esac
case "$bookmarks" in ''|true|false) ;; *) errors+=('data-bookmarks muss true oder false sein.') ;; esac
if [ -n "$profile" ] && [ "$mode" != template ]; then errors+=('data-field-profile braucht data-pdf-mode="template".'); fi
if printf '%s' "$flat" | grep -q 'area-rest' && [ "$mode" != template ]; then errors+=('area-rest braucht data-pdf-mode="template".'); fi
if [ -z "$title" ]; then
  errors+=('Es fehlt data-title am <body>: der Titel ist zugleich Dateiname und Name des PDFs.')
else
  case "$title" in *[\\/:*?\"\<\>\|]*) errors+=("Der Titel \"$title\" enthält ein Zeichen, das Windows in Dateinamen nicht erlaubt (\\ / : * ? \" < > |).") ;; esac
  # macOS may hand over decomposed umlauts; compare in composed form.
  nfc() { if command -v iconv >/dev/null 2>&1 && iconv -f UTF-8-MAC -t UTF-8 </dev/null >/dev/null 2>&1; then printf '%s' "$1" | iconv -f UTF-8-MAC -t UTF-8; else printf '%s' "$1"; fi; }
  name="$(basename "$output")"; name="${name%.html}"
  if [ "$(nfc "$name")" != "$(nfc "$title")" ]; then
    errors+=("Der Dateiname muss dem Titel entsprechen: \"$title.html\" statt \"$name.html\".")
  fi
fi
case "$category" in
  Sales|'After Sales'|Administration|Finance|Marketing) ;;
  '') errors+=("Es fehlt data-category am <body>: die Abteilung ($departments).") ;;
  *) errors+=("data-category \"$category\" ist keine Abteilung. Erlaubt: $departments.") ;;
esac
for tag in script style svg iframe object embed canvas video audio form button link; do
  if printf '%s' "$flat" | grep -qi "<$tag[ >/]"; then errors+=("<$tag> gehört nicht zum Baukasten."); fi
done
while IFS= read -r img; do
  [ -z "$img" ] && continue
  printf '%s' "$img" | grep -q -E 'src="data:image/(png|jpe?g);base64,|data-asset="[^"]+"' || errors+=("Bild ohne eingebettete PNG/JPG-Daten (src=\"data:image/…\") und ohne Briefkopf-Bild (data-asset=\"…\"): ${img:0:80}")
done < <(printf '%s' "$flat" | grep -o '<img[^>]*>' || true)
while IFS= read -r style; do
  [ -z "$style" ] && continue
  bad="$(printf '%s' "$style" | sed 's/^style="//; s/"$//' | tr ';' '\n' | sed 's/:.*//; s/^ *//; s/ *$//' \
    | grep -v -E '^(width|min-width|max-width|text-align|vertical-align|white-space)?$' || true)"
  if [ -n "$bad" ]; then errors+=("Nicht erlaubter Inline-Style: $style"); fi
done < <(printf '%s' "$flat" | grep -o 'style="[^"]*"' || true)

labels=()
radios=()
while IFS= read -r input; do
  [ -z "$input" ] && continue
  label="$(printf '%s' "$input" | sed -n 's/.*data-label="\([^"]*\)".*/\1/p')"
  if [ -z "$label" ]; then errors+=("Feld ohne data-label: $input"); continue; fi
  case "$label" in *.*|*\\*) errors+=("Feldname mit Punkt: \"$label\" (Punkte sind in PDF-Feldnamen nicht erlaubt).") ;; esac
  if printf '%s' "$input" | grep -q 'type="checkbox"'; then
    printf '%s' "$input" | grep -q 'class="[^"]*field-check' || errors+=("Ankreuzfeld \"$label\" braucht class=\"field-check\".")
  elif printf '%s' "$input" | grep -q 'type="radio"'; then
    printf '%s' "$input" | grep -q 'class="[^"]*field-radio' || errors+=("Optionsfeld \"$label\" braucht class=\"field-radio\".")
    printf '%s' "$input" | grep -q 'value="[^"]' || errors+=("Optionsfeld der Gruppe \"$label\" braucht value=\"…\".")
    radios+=("$label")
    continue
  elif printf '%s' "$input" | grep -q '^<select'; then
    printf '%s' "$input" | grep -q -E 'class="([^"]* )?field ([^"]* )?field-select' || errors+=("Auswahlliste \"$label\" braucht class=\"field field-select\".")
  else
    printf '%s' "$input" | grep -q -E 'class="([^"]* )?field( [^"]*)?"' || errors+=("Feld \"$label\" braucht class=\"field …\".")
    if printf '%s' "$input" | grep -q 'field-comb'; then
      printf '%s' "$input" | grep -q 'maxlength="[1-9]' || errors+=("Kammfeld \"$label\" braucht maxlength=\"…\" (Anzahl der Kästchen).")
    fi
  fi
  labels+=("$label")
done < <(printf '%s' "$flat" | grep -o -E '<(input|textarea|select)[^>]*>' || true)
# A radio group is one field, whatever the number of choices.
while IFS= read -r r; do [ -n "$r" ] && labels+=("$r"); done < <(printf '%s\n' "${radios[@]+"${radios[@]}"}" | awk 'NF && !seen[$0]++')

if [ "${#errors[@]}" -gt 0 ]; then
  echo "Nicht zusammengebaut, der Inhalt hat ${#errors[@]} Fehler:" >&2
  printf '  - %s\n' "${errors[@]}" >&2
  exit 1
fi

# The letterhead replaces the marker line of the head.
# $(cat) drops trailing newlines, so assemble/extract round trips stay stable.
at="$(grep -n -x -F -m1 "$marker" "$head" | cut -d: -f1)"
{ head -n "$((at - 1))" "$head"; cat "$briefkopf"; tail -n "+$((at + 1))" "$head"; printf '%s\n' "$(cat "$content")"; cat "$assets/tail.html"; } > "$output"
echo "OK: $output"
if [ "${#labels[@]}" -gt 0 ]; then
  echo "Felder (${#labels[@]}): $(printf '%s\n' "${labels[@]}" | awk '!seen[$0]++' | paste -sd ',' - | sed 's/,/, /g')"
  dups="$(printf '%s\n' "${labels[@]}" | sort | uniq -d | paste -sd ',' - | sed 's/,/, /g')"
  if [ -n "$dups" ]; then echo "Mehrfach verwendet (ein gemeinsamer Wert): $dups"; fi
else
  echo "Felder: keine"
fi

# Height estimate for fixed form pages (.sheet), so an overflow is noticed
# even without a browser. Continuous text and landscape pages are not estimated.
estimate="$(LC_ALL=C awk -v letterhead="$letterhead" -f "$(dirname "$0")/estimate.awk" "$content")"
if [ -n "$estimate" ]; then
  echo "Seitenhöhe (Schätzung ohne Browser, Abweichung meist unter 5 mm):"
  while read -r page mm avail; do
    if [ "$mm" -gt $((avail + 5)) ]; then
      echo "  Seite $page: ~$mm von $avail mm  ! passt sehr wahrscheinlich nicht: auf zwei Seiten verteilen oder kürzen"
    elif [ "$mm" -gt $((avail - 12)) ]; then
      echo "  Seite $page: ~$mm von $avail mm  ~ knapp: im Browser prüfen, sonst dem Nutzer sagen"
    else
      echo "  Seite $page: ~$mm von $avail mm"
    fi
  done <<EOF_ESTIMATE
$estimate
EOF_ESTIMATE
fi
exit 0
