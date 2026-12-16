# Adds the KARABAG voice to a video content file: every <p class="say"> is
# spoken (fixed voice and model), embedded as audio with word timings, and each
# scene gets the length of its voice (data-length). The voice comes from Karabag
# Flows (tool vinci_stimme), never from a key on this computer: texts not yet in
# the cache are printed as JSON {"texte": [...]} (exit 4); the bundle Flows
# returns is passed back as the second argument and goes into the cache.
# Texts already spoken are cached and cost nothing again.
# Usage: powershell -ExecutionPolicy Bypass -File voice.ps1 <content.html> [<vinci-stimme.json>]   (updated in place)
# Exit codes: 0 ok, 1 content or bundle error, 2 usage, 3 voice not possible here,
#             4 texts to speak (stdout: {"texte": [...]}).
# KARABAG_PRESENT_DRY_RUN=1: only cached speech, stops (exit 3) instead of asking for texts.
param([Parameter(Mandatory = $true, Position = 0)][string]$Content, [Parameter(Position = 1)][string]$Bundle)
$ErrorActionPreference = 'Stop'
# The texts to speak leave as UTF-8: Windows PowerShell would print them in the console code page.
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$Voice = 'qIvYM790licxrEuzK2qI'   # Leander – moderne Image-Stimme (KARABAG voice)
$Model = 'eleven_v4_turbo'        # 0.5 credits per character
$MaxChars = 3000                  # per video, about three minutes of speech
$Intro = 0.4; $Lead = 0.3; $Tail = 0.9; $DefaultLen = 3.0
# Scenes whose motion takes time of its own never get shorter than this
$MinLen = @{ prompt = 7.5; screen = 6.5; tour = 4.5; chart = 5.5; kpis = 5.0; stat = 4.5; timeline = 5.5; numbered = 5.0; chat = 6.0; steps = 6.0; table = 5.0 }
$inv = [Globalization.CultureInfo]::InvariantCulture
$fmt = { param($x) ([math]::Round([double]$x, 3)).ToString($inv) }

if (-not (Test-Path $Content) -or ($Bundle -and -not (Test-Path $Bundle))) { [Console]::Error.WriteLine("Usage: voice.ps1 <content.html> [<vinci-stimme.json>]"); exit 2 }
$path = (Resolve-Path $Content).Path
$utf8 = New-Object System.Text.UTF8Encoding($false)
$doc = [IO.File]::ReadAllText($path, $utf8)
$main = [regex]::Match($doc, '<main[^>]*>').Value
if ($main -notmatch 'data-mode="film"') { [Console]::Error.WriteLine('Stimme gibt es nur für Videos: <main … data-mode="film">.'); exit 1 }

$secRe = [regex]::new('(<section\b[^>]*>)(.*?)(</section>)', 'Singleline')
$sections = @($secRe.Matches($doc))
$says = foreach ($m in $sections) {
  $p = [regex]::Match($m.Groups[2].Value, '<p class="say">(.*?)</p>', 'Singleline')
  if ($p.Success) { ([Net.WebUtility]::HtmlDecode(($p.Groups[1].Value -replace '<[^>]+>', '')) -replace '\s+', ' ').Trim() } else { '' }
}
$says = @($says)
$totalChars = ($says | ForEach-Object { $_.Length } | Measure-Object -Sum).Sum
if (-not ($says | Where-Object { $_ })) { [Console]::Error.WriteLine('Kein Sprechertext: <p class="say">…</p> in die Szenen schreiben.'); exit 1 }
if ($totalChars -gt $MaxChars) { [Console]::Error.WriteLine("Sprechertext hat $totalChars Zeichen, erlaubt sind $MaxChars. Kürzen."); exit 1 }

$base = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path $HOME '.cache' }
$cache = Join-Path $base 'karabag-present\voice'
New-Item -ItemType Directory -Force -Path $cache | Out-Null
function KeyOf([string]$sent) {
  $sha = [Security.Cryptography.SHA256]::Create()
  (-join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes("$Voice|$Model|$sent")) | ForEach-Object { $_.ToString('x2') })).Substring(0, 24)
}
function SpokenForm([string]$text) { $text -creplace '\bKARABAG\b', 'Karabag' }  # spoken as a word, not spelled

# The bundle from Flows: each item is checked against its own text before it enters the cache.
if ($Bundle) {
  try {
    $b = [IO.File]::ReadAllText((Resolve-Path $Bundle).Path, $utf8) | ConvertFrom-Json
    if ($b.voice -ne $Voice -or $b.model -ne $Model) { throw 'andere Stimme' }
    foreach ($it in $b.items) {
      if ($it.key -ne (KeyOf $it.text)) { throw 'Schlüssel passt nicht zum Text' }
      # What goes into the HTML: plain base64, a number, and word timings.
      if ($it.audio -isnot [string] -or $it.audio -notmatch '^[A-Za-z0-9+/=]+$' -or -not ($it.duration -is [double] -or $it.duration -is [int] -or $it.duration -is [long] -or $it.duration -is [decimal])) { throw 'Audio unlesbar' }
      $entry = [ordered]@{ audio = $it.audio; words = $it.words; duration = $it.duration }
      [IO.File]::WriteAllText((Join-Path $cache "$($it.key).json"), ($entry | ConvertTo-Json -Depth 5 -Compress), $utf8)
    }
  } catch { [Console]::Error.WriteLine("Die Stimme von Karabag Flows ist nicht lesbar ($($_.Exception.Message))."); exit 1 }
}

$script:missing = New-Object System.Collections.Generic.List[string]
function Speak([string]$text) {
  $sent = SpokenForm $text
  $file = Join-Path $cache "$(KeyOf $sent).json"
  if (Test-Path $file) {
    $c = [IO.File]::ReadAllText($file, $utf8) | ConvertFrom-Json
    foreach ($w in $c.words) { $w[0] = $w[0] -ireplace 'karabag', 'KARABAG' }
    return $c
  }
  $script:missing.Add($sent)
  return $null
}

$voices = @(foreach ($s in $says) { if ($s) { Speak $s } else { $null } })
if ($script:missing.Count) {
  if ($env:KARABAG_PRESENT_DRY_RUN) { [Console]::Error.WriteLine('Probelauf: Text nicht im Zwischenspeicher, keine Stimme angefragt.'); exit 3 }
  # With a bundle every text must be in it: a text changed on the way would be paid for again and again.
  if ($Bundle) { [Console]::Error.WriteLine('Die Texte wurden unterwegs verändert: Die Stimme von Karabag Flows passt nicht zu den Sätzen. vinci_stimme mit genau den Texten der JSON-Ausgabe aufrufen, unverändert.'); exit 1 }
  $texte = @($script:missing | Select-Object -Unique)
  [Console]::Out.WriteLine((ConvertTo-Json -InputObject @{ texte = $texte } -Compress))
  [Console]::Error.WriteLine("$($texte.Count) Sätze brauchen eine Stimme: Werkzeug vinci_stimme mit diesen Texten aufrufen, die Datei speichern und voice.ps1 mit ihr als zweitem Argument erneut starten.")
  exit 4
}
$sb = New-Object System.Text.StringBuilder
$pos = 0; $start = $Intro
for ($i = 0; $i -lt $sections.Count; $i++) {
  $m = $sections[$i]; $v = $voices[$i]
  $own = [regex]::Match($m.Groups[1].Value, 'data-length="([\d.]+)"')
  if ($v) {
    $need = [math]::Round($Lead + [double]$v.duration + $Tail, 1)
    $len = if ($own.Success) { [math]::Max($need, [double]::Parse($own.Groups[1].Value, $inv)) } else { $need }
  } elseif ($own.Success) { $len = [double]::Parse($own.Groups[1].Value, $inv) } else { $len = $DefaultLen }
  $layout = [regex]::Match($m.Groups[1].Value, 'data-layout="([^"]*)"').Groups[1].Value
  if ($MinLen.ContainsKey($layout)) { $len = [math]::Max($len, $MinLen[$layout]) }
  $open = $m.Groups[1].Value -replace '\s+data-length="[^"]*"', ''
  $open = $open.Substring(0, $open.Length - 1) + " data-length=`"$(& $fmt $len)`">"
  $body = $m.Groups[2].Value -replace '\s*<audio class="kp-voice"[^>]*></audio>', ''
  $body = [regex]::Replace($body, '\s*<template class="kp-words">.*?</template>', '', 'Singleline')
  if ($v) {
    $wordsJson = (ConvertTo-Json -InputObject @($v.words) -Depth 3 -Compress).Replace('<', '\u003c')
    $body = $body.TrimEnd() + "`n  <audio class=`"kp-voice`" id=`"kp-voice-$($i + 1)`" data-start=`"$(& $fmt ($start + $Lead))`" data-duration=`"$(& $fmt $v.duration)`" data-track-index=`"2`" data-volume=`"1`" src=`"data:audio/mpeg;base64,$($v.audio)`"></audio>`n  <template class=`"kp-words`">$wordsJson</template>`n"
  }
  [void]$sb.Append($doc.Substring($pos, $m.Index - $pos)).Append($open).Append($body).Append($m.Groups[3].Value)
  $pos = $m.Index + $m.Length; $start += $len
}
[void]$sb.Append($doc.Substring($pos))
[IO.File]::WriteAllText($path, $sb.ToString(), $utf8)
$spoken = @($voices | Where-Object { $_ }).Count
Write-Output "OK: $spoken Szenen gesprochen, Video $(& $fmt $start) s lang."
