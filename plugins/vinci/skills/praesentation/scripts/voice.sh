#!/usr/bin/env bash
# Adds the KARABAG voice to a video content file: every <p class="say"> is
# spoken (fixed voice and model), embedded as audio with word timings, and each
# scene gets the length of its voice (data-length). The voice comes from Karabag
# Flows (tool vinci_stimme), never from a key on this computer: texts not yet in
# the cache are printed as JSON {"texte": [...]} (exit 4); the bundle Flows
# returns is passed back as the second argument and goes into the cache.
# Texts already spoken are cached and cost nothing again.
# Usage: voice.sh <content.html> [<vinci-stimme.json>]   (the content file is updated in place)
# Exit codes: 0 ok, 1 content or bundle error, 2 usage, 3 voice not possible here,
#             4 texts to speak (stdout: {"texte": [...]}).
# KARABAG_PRESENT_DRY_RUN=1: only cached speech, stops (exit 3) instead of asking for texts.
set -euo pipefail
if [ "$#" -lt 1 ] || [ "$#" -gt 2 ] || [ ! -f "$1" ] || { [ "$#" -eq 2 ] && [ ! -f "$2" ]; }; then
  echo "Usage: $0 <content.html> [<vinci-stimme.json>]" >&2
  exit 2
fi
skill="$(cd "$(dirname "$0")/.." && pwd)"
if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 fehlt: Video ohne Stimme bauen (Untertitel kommen trotzdem)." >&2
  exit 3
fi
exec python3 - "$skill" "$@" <<'PY'
import hashlib, html, json, os, re, sys
# Windows pipes default to the ANSI code page, which cannot print „≈“ or every umlaut.
sys.stdout.reconfigure(encoding="utf-8"); sys.stderr.reconfigure(encoding="utf-8")

VOICE = "qIvYM790licxrEuzK2qI"   # Leander – moderne Image-Stimme (KARABAG voice)
MODEL = "eleven_v4_turbo"         # 0.5 credits per character
MAX_CHARS = 3000                  # per video, about three minutes of speech
INTRO, LEAD, TAIL, DEFAULT_LEN = 0.4, 0.3, 0.9, 3.0
# Scenes whose motion takes time of its own never get shorter than this
MIN_LEN = {"prompt": 7.5, "screen": 6.5, "tour": 4.5, "chart": 5.5, "kpis": 5.0, "stat": 4.5, "timeline": 5.5, "numbered": 5.0, "chat": 6.0, "steps": 6.0, "table": 5.0}
SAY_FIX = [(r"\bKARABAG\b", "Karabag")]  # spoken as a word, not spelled

skill, path = sys.argv[1], sys.argv[2]
bundle = sys.argv[3] if len(sys.argv) > 3 else None
doc = open(path, encoding="utf-8").read()
main = re.search(r"<main[^>]*>", doc)
if not main or 'data-mode="film"' not in main.group(0):
    sys.exit("Stimme gibt es nur für Videos: <main … data-mode=\"film\">.")

sec_re = re.compile(r"(<section\b[^>]*>)(.*?)(</section>)", re.S)
sections = list(sec_re.finditer(doc))
def say_of(body):
    m = re.search(r'<p class="say">(.*?)</p>', body, re.S)
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", "", m.group(1)))).strip() if m else ""
says = [say_of(m.group(2)) for m in sections]
total_chars = sum(len(s) for s in says)
if not any(says):
    sys.exit('Kein Sprechertext: <p class="say">…</p> in die Szenen schreiben.')
if total_chars > MAX_CHARS:
    sys.exit(f"Sprechertext hat {total_chars} Zeichen, erlaubt sind {MAX_CHARS}. Kürzen.")

cache = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.join(os.path.expanduser("~"), ".cache"), "karabag-present", "voice")
os.makedirs(cache, exist_ok=True)
key_of = lambda sent: hashlib.sha256(f"{VOICE}|{MODEL}|{sent}".encode()).hexdigest()[:24]
def spoken_form(text):
    for a, b in SAY_FIX: text = re.sub(a, b, text)
    return text

# The bundle from Flows: each item is checked against its own text before it enters the cache.
if bundle:
    try:
        b = json.load(open(bundle, encoding="utf-8"))
        if b.get("voice") != VOICE or b.get("model") != MODEL: raise ValueError("andere Stimme")
        for it in b["items"]:
            if it["key"] != key_of(it["text"]): raise ValueError("Schlüssel passt nicht zum Text")
            # What goes into the HTML: plain base64, a number, and word timings.
            if not re.fullmatch(r"[A-Za-z0-9+/=]+", it["audio"]) or not isinstance(it["duration"], (int, float)): raise ValueError("Audio unlesbar")
            json.dump({"audio": it["audio"], "words": it["words"], "duration": it["duration"]}, open(os.path.join(cache, it["key"] + ".json"), "w"))
    except (OSError, ValueError, KeyError, TypeError) as e:
        sys.exit(f"Die Stimme von Karabag Flows ist nicht lesbar ({e}).")

missing = []
def speak(text):
    f = os.path.join(cache, key_of(spoken_form(text)) + ".json")
    if os.path.isfile(f):
        out = json.load(open(f))
        for w in out["words"]: w[0] = re.sub(r"(?i)karabag", "KARABAG", w[0])
        return out
    missing.append(spoken_form(text))
    return None
voices = [speak(s) if s else None for s in says]
if missing:
    if os.environ.get("KARABAG_PRESENT_DRY_RUN"):
        print("Probelauf: Text nicht im Zwischenspeicher, keine Stimme angefragt.", file=sys.stderr); sys.exit(3)
    if bundle:
        # With a bundle every text must be in it: a text changed on the way would be paid for again and again.
        sys.exit("Die Texte wurden unterwegs verändert: Die Stimme von Karabag Flows passt nicht zu den Sätzen. vinci_stimme mit genau den Texten der JSON-Ausgabe aufrufen, unverändert.")
    print(json.dumps({"texte": list(dict.fromkeys(missing))}, ensure_ascii=False))
    print(f"{len(missing)} Sätze brauchen eine Stimme: Werkzeug vinci_stimme mit diesen Texten aufrufen, die Datei speichern und voice.sh mit ihr als zweitem Argument erneut starten.", file=sys.stderr)
    sys.exit(4)
lengths = []
for m, v in zip(sections, voices):
    own = re.search(r'data-length="([\d.]+)"', m.group(1))
    layout = (re.search(r'data-layout="([^"]*)"', m.group(1)) or [None, ""])[1]
    need = round(LEAD + v["duration"] + TAIL, 1) if v else (float(own.group(1)) if own else DEFAULT_LEN)
    need = max(need, MIN_LEN.get(layout, 0))
    lengths.append(max(need, float(own.group(1))) if own and v else need)

out, pos, start = [], 0, INTRO
for i, (m, v, ln) in enumerate(zip(sections, voices, lengths)):
    open_tag = re.sub(r'\s+data-length="[^"]*"', "", m.group(1))
    open_tag = open_tag[:-1] + f' data-length="{ln}">'
    body = re.sub(r'\s*<audio class="kp-voice"[^>]*></audio>', "", m.group(2))
    body = re.sub(r'\s*<template class="kp-words">.*?</template>', "", body, flags=re.S)
    if v:
        words = json.dumps(v["words"], ensure_ascii=False).replace("<", "\\u003c")  # never closes the template
        body = body.rstrip() + (
            f'\n  <audio class="kp-voice" id="kp-voice-{i + 1}" data-start="{round(start + LEAD, 3)}" data-duration="{v["duration"]}"'
            f' data-track-index="2" data-volume="1" src="data:audio/mpeg;base64,{v["audio"]}"></audio>'
            f'\n  <template class="kp-words">{words}</template>\n')
    out.append(doc[pos:m.start()] + open_tag + body + m.group(3))
    pos = m.end(); start += ln
out.append(doc[pos:])
open(path, "w", encoding="utf-8").write("".join(out))
spoken = sum(1 for v in voices if v)
print(f"OK: {spoken} Szenen gesprochen, Video {round(start, 1)} s lang.")
PY
