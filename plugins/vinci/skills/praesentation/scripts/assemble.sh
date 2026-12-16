#!/usr/bin/env bash
# Checks the content against the building blocks and assembles a finished
# KARABAG presentation: head + content + tail.
# Usage: assemble.sh <content.html> <output.html>
# Exit codes: 0 ok, 1 content error (nothing written), 2 usage.
set -euo pipefail
assets="$(cd "$(dirname "$0")/../assets" && pwd)"
if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <content.html> <output.html>" >&2
  exit 2
fi
content="$1"; output="$2"
if [ ! -f "$content" ]; then
  echo "Content file not found: $content" >&2
  exit 1
fi

# ---- checks (layout problems are reported by the file itself in the browser)
flat="$(tr '\r\n\t' '   ' < "$content")"
errors=()
layouts='title section agenda statement quote bullets numbered list steps timeline compare table chart kpis stat checks chat prompt image screen tour video cta summary nextsteps close'
maintag="$(printf '%s' "$flat" | grep -o -m1 '<main[^>]*>' || true)"
case "$maintag" in *'class="deck"'*) ;; *) errors+=('Es fehlt <main class="deck" data-title="…">.') ;; esac
title="$(printf '%s' "$maintag" | sed -n 's/.*data-title="\([^"]*\)".*/\1/p')"
mode="$(printf '%s' "$maintag" | sed -n 's/.*data-mode="\([^"]*\)".*/\1/p')"
format="$(printf '%s' "$maintag" | sed -n 's/.*data-format="\([^"]*\)".*/\1/p')"
music="$(printf '%s' "$maintag" | sed -n 's/.*data-music="\([^"]*\)".*/\1/p')"
if [ -z "$title" ]; then
  errors+=('Es fehlt data-title an <main>: der Titel ist zugleich Dateiname und Name des Videos.')
else
  case "$title" in *[\\/:*?\"\<\>\|]*) errors+=("Der Titel \"$title\" enthält ein Zeichen, das Windows in Dateinamen nicht erlaubt (\\ / : * ? \" < > |).") ;; esac
  # macOS may hand over decomposed umlauts; compare in composed form.
  nfc() { if command -v iconv >/dev/null 2>&1 && iconv -f UTF-8-MAC -t UTF-8 </dev/null >/dev/null 2>&1; then printf '%s' "$1" | iconv -f UTF-8-MAC -t UTF-8; else printf '%s' "$1"; fi; }
  name="$(basename "$output")"; name="${name%.html}"
  if [ "$(nfc "$name")" != "$(nfc "$title")" ]; then
    errors+=("Der Dateiname muss dem Titel entsprechen: \"$title.html\" statt \"$name.html\".")
  fi
fi
case "$mode" in deck|film|'') ;; *) errors+=("data-mode \"$mode\" gibt es nicht. Erlaubt: deck (Präsentation), film (Video).") ;; esac
case "$format" in 16:9|'') w=1920; h=1080 ;; 9:16) w=1080; h=1920 ;; 1:1) w=1080; h=1080 ;; *) errors+=("data-format \"$format\" gibt es nicht. Erlaubt: 16:9, 9:16, 1:1."); w=1920; h=1080 ;; esac
case "$music" in ruhig|frisch|'') ;; *) errors+=("data-music \"$music\" gibt es nicht. Erlaubt: ruhig, frisch.") ;; esac
for tag in script style link iframe object embed canvas form button input svg; do
  if printf '%s' "$flat" | grep -qi "<$tag[ >/]"; then errors+=("<$tag> gehört nicht zum Baukasten."); fi
done
# Tours only as expanded by tour.mjs build
seq="$( { printf '%s' "$flat" | grep -o '<!-- /\{0,1\}kp:tour[^>]*-->' || true; } | sed -e 's|^<!-- /.*|C|' -e 's|^<!-- k.*|O|' | tr -d '\n')"
if [ -n "$seq" ] && ! printf '%s\n' "$seq" | grep -q -E '^(OC)+$'; then errors+=('Rundgang noch nicht eingesetzt: node tour.mjs build <Inhaltsdatei> ausführen.'); fi
# Audio and word timings only as written by voice.sh
while IFS= read -r a; do
  [ -z "$a" ] && continue
  printf '%s' "$a" | grep -q -E 'class="kp-voice".*src="data:audio/mpeg;base64,' || errors+=('<audio> nur so, wie voice.sh es schreibt (Sprecherstimme).')
done < <(printf '%s' "$flat" | grep -o '<audio [^>]\{0,250\}' || true)
while IFS= read -r t; do
  [ -z "$t" ] && continue
  [ "$t" = '<template class="kp-words">' ] || errors+=('<template> nur so, wie voice.sh es schreibt (Wortzeiten).')
done < <(printf '%s' "$flat" | grep -o '<template[^>]*>' || true)
if printf '%s' "$flat" | grep -q 'style="'; then errors+=('Keine style-Attribute: Gestaltung kommt aus dem Layout.'); fi
if printf '%s' "$flat" | grep -qi ' on[a-z]*="'; then errors+=('Keine Event-Attribute (onclick …).'); fi
# Videos: <video src="file.mp4"> in a slide "video", embedded below; MP4 with H.264 picture and AAC sound only.
dir="$(cd "$(dirname "$content")" && pwd)"
# mp4err <file>: why the file is not an MP4 with H.264 picture and AAC sound (empty if it is).
mp4err() {
  local f="$1" size off=0 len type moov=''
  size=$(wc -c < "$f" | tr -d ' ')
  while [ $((off + 8)) -le "$size" ]; do
    read -r len type < <(od -An -tu1 -j "$off" -N8 "$f" | tr -s ' \n' '  ' | awk '{printf "%d ", $1*16777216+$2*65536+$3*256+$4; for (i = 5; i <= 8; i++) printf "%c", $i}')
    [ "$off" -eq 0 ] && [ "$type" != ftyp ] && { echo 'keine MP4-Datei'; return; }
    if [ "$len" -eq 1 ]; then len=$(od -An -tu1 -j $((off + 8)) -N8 "$f" | tr -s ' \n' '  ' | awk '{v = 0; for (i = 1; i <= 8; i++) v = v * 256 + $i; printf "%d", v}')
    elif [ "$len" -eq 0 ]; then len=$((size - off)); fi
    [ "$len" -ge 8 ] || { echo 'beschädigte MP4-Datei'; return; }
    if [ "$type" = moov ]; then moov="$(head -c $((off + len)) "$f" | tail -c +$((off + 1)) | LC_ALL=C tr -c 'a-z0-9' ' ')"; break; fi
    off=$((off + len))
  done
  [ -n "$moov" ] || { echo 'MP4 ohne Inhaltsverzeichnis (moov)'; return; }
  case "$moov" in *avc1*|*avc3*) ;; *) echo 'Bild nicht in H.264'; return ;; esac
  case "$moov" in *soun*) case "$moov" in *mp4a*) ;; *) echo 'Ton nicht in AAC' ;; esac ;; esac
}
vtags=0
while IFS= read -r v; do
  [ -z "$v" ] && continue
  vtags=$((vtags + 1))
  case "$v" in '<video src="data:video/mp4;base64,'*) continue ;; esac
  src="$(printf '%s' "$v" | sed -n 's/^<video src="\([^"]*\)">$/\1/p')"
  if [ -z "$src" ]; then errors+=("<video> nur als <video src=\"Datei.mp4\"></video>, ohne weitere Angaben: ${v:0:80}"); continue; fi
  case "$src" in data:video/mp4\;base64,*) continue ;; esac
  case "$src" in /*) f="$src" ;; *) f="$dir/$src" ;; esac
  if [ ! -f "$f" ]; then errors+=("Video nicht gefunden: $src (Pfad relativ zur Inhaltsdatei)."); continue; fi
  why="$(mp4err "$f")"
  [ -z "$why" ] || errors+=("Video $src: $why. Erlaubt ist nur MP4 mit H.264-Bild und AAC-Ton, z. B. ein mit Vinci erzeugtes Video.")
done < <(printf '%s' "$flat" | grep -o '<video[ >][^>]*>' || true)
vslides="$( { printf '%s' "$flat" | grep -o '<section[^>]*data-layout="video"' || true; } | wc -l | tr -d ' ')"
[ "$vtags" -eq "$vslides" ] || errors+=("Jede Folie \"video\" hat genau ein <video>, und <video> gibt es nur dort ($vslides Folien, $vtags Videos).")
# Embedding works line by line: the tag stays on one line.
[ "$vtags" -eq "$( { LC_ALL=C grep -o '<video src="[^"]*">' "$content" || true; } | wc -l | tr -d ' ')" ] || errors+=('<video src="…"> in eine Zeile schreiben.')
while IFS= read -r img; do
  [ -z "$img" ] && continue
  printf '%s' "$img" | grep -q -E 'src="data:image/(png|jpe?g|webp);base64,' || errors+=("Bild ohne eingebettete Daten (src=\"data:image/…\"): ${img:0:80}")
done < <(printf '%s' "$flat" | grep -o '<img[^>]*>' || true)
count=0; used=(); lens=(); missing=0
while IFS= read -r section; do
  [ -z "$section" ] && continue
  count=$((count + 1))
  layout="$(printf '%s' "$section" | sed -n 's/.*data-layout="\([^"]*\)".*/\1/p')"
  case " $layouts " in
    *" $layout "*) [ -n "$layout" ] && used+=("$layout") || errors+=("Folie $count: es fehlt data-layout. Erlaubt: $layouts.") ;;
    *) errors+=("Folie $count: unbekanntes Layout \"$layout\". Erlaubt: $layouts.") ;;
  esac
  chart="$(printf '%s' "$section" | sed -n 's/.*data-chart="\([^"]*\)".*/\1/p')"
  case "$chart" in bar|line|donut|'') ;; *) errors+=("Folie $count: data-chart \"$chart\" gibt es nicht. Erlaubt: bar, line, donut.") ;; esac
  steps="$(printf '%s' "$section" | sed -n 's/.*data-steps="\([^"]*\)".*/\1/p')"
  case "$steps" in each|all|'') ;; *) errors+=("Folie $count: data-steps \"$steps\" gibt es nicht. Erlaubt: each, all.") ;; esac
  act="$(printf '%s' "$section" | sed -n 's/.*data-do="\([^"]*\)".*/\1/p')"
  case "$act" in click|type|show|end|'') ;; *) errors+=("Folie $count: data-do \"$act\" gibt es nicht. Erlaubt: click, type, show, end.") ;; esac
  len="$(printf '%s' "$section" | sed -n 's/.*data-length="\([^"]*\)".*/\1/p')"
  if [ -z "$len" ]; then missing=1
  elif printf '%s' "$len" | grep -q -E '^[0-9]+(\.[0-9]+)?$'; then lens+=("$len")
  else errors+=("Folie $count: data-length \"$len\" ist keine Zahl (Sekunden)."); fi
  hold="$(printf '%s' "$section" | sed -n 's/.*data-hold="\([^"]*\)".*/\1/p')"
  if [ -n "$hold" ] && ! printf '%s' "$hold" | grep -q -E '^[0-9]+(\.[0-9]+)?$'; then errors+=("Folie $count: data-hold \"$hold\" ist keine Zahl (Sekunden)."); fi
done < <(printf '%s' "$flat" | grep -o '<section[^>]*>' || true)
[ "$count" -gt 0 ] || errors+=('Keine Folien: jede Folie ist ein <section data-layout="…">.')
while IFS= read -r n; do
  [ -z "$n" ] && continue
  printf '%s' "$n" | grep -q -E '^data-count="[0-9]+"$' || errors+=("$n: nur ganze Zahlen ohne Punkt (z. B. data-count=\"1250\").")
done < <(printf '%s' "$flat" | grep -o 'data-count="[^"]*"' || true)

# A film whose scenes all have a length gets a fixed duration (and may carry music)
total=''
if [ "$mode" = film ] && [ "$count" -gt 0 ] && [ "$missing" -eq 0 ]; then
  total="$(printf '%s\n' "${lens[@]}" | awk '{s+=$1} END {printf "%g", int((s+0.4)*1000+0.5)/1000}')"
fi
if [ -n "$music" ]; then
  if [ -z "$total" ]; then errors+=('Musik braucht ein Video (data-mode="film") mit data-length an jeder Szene; voice.sh setzt sie automatisch.')
  elif awk -v t="$total" 'BEGIN {exit !(t > 88)}'; then errors+=("Mit Musik höchstens 88 Sekunden, das Video hat $total s."); fi
fi
if [ "${#errors[@]}" -gt 0 ]; then
  echo "Nicht zusammengebaut, der Inhalt hat ${#errors[@]} Fehler:" >&2
  printf '  - %s\n' "${errors[@]}" >&2
  exit 1
fi

# $(cat) drops trailing newlines, so assemble/extract round trips stay stable.
# Video files go in as base64 between the parts of the content around them.
body() {
  local pos=1 off src f LC_ALL=C
  while IFS=: read -r off src; do
    [ -z "$off" ] && continue
    src="${src#<video src=\"}"; src="${src%\">}"
    case "$src" in /*) f="$src" ;; *) f="$dir/$src" ;; esac
    # head stops reading early, tail reads to the end: no SIGPIPE under pipefail.
    head -c $((off + 12)) "$content" | tail -c +"$pos"
    printf 'data:video/mp4;base64,'
    base64 < "$f" | tr -d '\n'
    pos=$((off + 1 + 12 + ${#src}))
  done < <(LC_ALL=C grep -b -o '<video src="[^"]*">' "$content" | LC_ALL=C grep -v ':<video src="data:' || true)
  printf '%s\n' "$(tail -c +"$pos" "$content")"
}
root="data-width=\"$w\" data-height=\"$h\"${total:+ data-duration=\"$total\"}>"
{
  sed "s|data-width=\"1920\" data-height=\"1080\">|$root|" "$assets/head.html"
  body
  if [ -n "$music" ]; then
    fade="$(awk -v t="$total" 'BEGIN {printf "%g", int((t-1.5)*1000+0.5)/1000}')"
    vol=0.4; case "$flat" in *'class="kp-voice"'*) vol=0.16 ;; esac
    printf '%s' "<audio class=\"kp-music\" id=\"kp-music\" data-start=\"0\" data-duration=\"$total\" data-track-index=\"3\" data-volume=\"$vol\" data-automation='{\"version\":1,\"lanes\":[{\"target\":\"volume\",\"points\":[{\"t\":0,\"v\":0},{\"t\":1,\"v\":1},{\"t\":$fade,\"v\":1},{\"t\":$total,\"v\":0}]}]}' src=\"data:audio/mpeg;base64,"
    base64 < "$assets/music-$music.mp3" | tr -d '\n'
    printf '%s\n' '"></audio>'
  fi
  cat "$assets/tail.html"
} > "$output"
echo "OK: $output"
mb=$(( $(wc -c < "$output") / 1048576 ))
if [ "$mb" -gt 40 ]; then echo "Achtung: Die Datei ist $mb MB groß. Für Mail zu groß, über Teams oder OneDrive teilen geht; kleiner wird sie mit kürzeren Videos." >&2; fi
echo "Art: ${mode:-deck}, Format ${format:-16:9}, $count Folien${total:+, $total s}${music:+, Musik $music}: $(printf '%s\n' "${used[@]}" | paste -sd ',' - | sed 's/,/, /g')"
exit 0
