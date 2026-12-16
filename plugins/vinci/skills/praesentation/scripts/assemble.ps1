# Checks the content against the building blocks and assembles a finished
# KARABAG presentation: head + content + tail.
# Usage: powershell -ExecutionPolicy Bypass -File assemble.ps1 <content.html> <output.html>
param(
  [Parameter(Mandatory = $true, Position = 0)][string]$Content,
  [Parameter(Mandatory = $true, Position = 1)][string]$Output
)
$ErrorActionPreference = 'Stop'
$assets = Join-Path $PSScriptRoot '..\assets'
if (-not (Test-Path $Content)) { [Console]::Error.WriteLine("Content file not found: $Content"); exit 1 }
$utf8 = New-Object System.Text.UTF8Encoding($false)
$body = [IO.File]::ReadAllText((Resolve-Path $Content).Path, $utf8)
$flat = $body -replace '[\r\n\t]', ' '

# ---- checks (layout problems are reported by the file itself in the browser)
$errors = New-Object System.Collections.Generic.List[string]
$layouts = @('title', 'section', 'agenda', 'statement', 'quote', 'bullets', 'numbered', 'list', 'steps', 'timeline', 'compare', 'table', 'chart', 'kpis', 'stat', 'checks', 'chat', 'prompt', 'image', 'screen', 'tour', 'video', 'cta', 'summary', 'nextsteps', 'close')
$mainTag = [regex]::Match($flat, '<main[^>]*>').Value
if ($mainTag -notmatch 'class="deck"') { $errors.Add('Es fehlt <main class="deck" data-title="…">.') }
$title = [regex]::Match($mainTag, 'data-title="([^"]*)"').Groups[1].Value
$mode = [regex]::Match($mainTag, 'data-mode="([^"]*)"').Groups[1].Value
$format = [regex]::Match($mainTag, 'data-format="([^"]*)"').Groups[1].Value
$music = [regex]::Match($mainTag, 'data-music="([^"]*)"').Groups[1].Value
$inv = [Globalization.CultureInfo]::InvariantCulture
if (-not $title) {
  $errors.Add('Es fehlt data-title an <main>: der Titel ist zugleich Dateiname und Name des Videos.')
} else {
  if ($title -match '[\\/:*?"<>|]') { $errors.Add("Der Titel `"$title`" enthält ein Zeichen, das Windows in Dateinamen nicht erlaubt (\ / : * ? `" < > |).") }
  $name = [IO.Path]::GetFileName($Output) -replace '\.html$', ''
  if ($name.Normalize() -cne $title.Normalize()) { $errors.Add("Der Dateiname muss dem Titel entsprechen: `"$title.html`" statt `"$name.html`".") }
}
$sizes = @{ '' = @(1920, 1080); '16:9' = @(1920, 1080); '9:16' = @(1080, 1920); '1:1' = @(1080, 1080) }
if (-not $sizes.ContainsKey($format)) { $errors.Add("data-format `"$format`" gibt es nicht. Erlaubt: 16:9, 9:16, 1:1."); $format = '' }
$w, $h = $sizes[$format]
if ($music -and $music -notin @('ruhig', 'frisch')) { $errors.Add("data-music `"$music`" gibt es nicht. Erlaubt: ruhig, frisch.") }
if ($mode -and $mode -notin @('deck', 'film')) { $errors.Add("data-mode `"$mode`" gibt es nicht. Erlaubt: deck (Präsentation), film (Video).") }
foreach ($tag in 'script','style','link','iframe','object','embed','canvas','form','button','input','svg') {
  if ($flat -match "(?i)<$tag[ >/]") { $errors.Add("<$tag> gehört nicht zum Baukasten.") }
}
# Tours only as expanded by tour.mjs build
$seq = (@([regex]::Matches($flat, '<!-- /?kp:tour[^>]*-->') | ForEach-Object { if ($_.Value.StartsWith('<!-- /')) { 'C' } else { 'O' } })) -join ''
if ($seq -cnotmatch '^(OC)*$') { $errors.Add('Rundgang noch nicht eingesetzt: node tour.mjs build <Inhaltsdatei> ausführen.') }
# Audio and word timings only as written by voice.sh
foreach ($m in [regex]::Matches($flat, '<audio [^>]{0,250}')) {
  if ($m.Value -notmatch 'class="kp-voice".*src="data:audio/mpeg;base64,') { $errors.Add('<audio> nur so, wie voice.sh es schreibt (Sprecherstimme).') }
}
foreach ($m in [regex]::Matches($flat, '<template[^>]*>')) {
  if ($m.Value -ne '<template class="kp-words">') { $errors.Add('<template> nur so, wie voice.sh es schreibt (Wortzeiten).') }
}
if ($flat -match 'style="') { $errors.Add('Keine style-Attribute: Gestaltung kommt aus dem Layout.') }
if ($flat -match '(?i) on[a-z]*="') { $errors.Add('Keine Event-Attribute (onclick …).') }
# Videos: <video src="file.mp4"> in a slide "video", embedded below; MP4 with H.264 picture and AAC sound only.
$dir = Split-Path (Resolve-Path $Content).Path -Parent
# Why the file is not an MP4 with H.264 picture and AAC sound (empty if it is).
function Get-Mp4Error([string]$File) {
  $fs = [IO.File]::OpenRead($File)
  try {
    $size = $fs.Length; $off = [long]0; $moov = $null; $b = New-Object byte[] 8
    $be = { param($a, $n) $v = [long]0; for ($i = 0; $i -lt $n; $i++) { $v = $v * 256 + $a[$i] }; $v }
    while ($off + 8 -le $size) {
      $fs.Position = $off; [void]$fs.Read($b, 0, 8)
      $len = & $be $b 4; $type = [Text.Encoding]::ASCII.GetString($b, 4, 4)
      if ($off -eq 0 -and $type -cne 'ftyp') { return 'keine MP4-Datei' }
      if ($len -eq 1) { [void]$fs.Read($b, 0, 8); $len = & $be $b 8 }
      elseif ($len -eq 0) { $len = $size - $off }
      if ($len -lt 8) { return 'beschädigte MP4-Datei' }
      if ($type -ceq 'moov') {
        $buf = New-Object byte[] ([Math]::Min($len, $size - $off)); $fs.Position = $off; [void]$fs.Read($buf, 0, $buf.Length)
        $moov = [Text.Encoding]::GetEncoding(28591).GetString($buf); break
      }
      $off += $len
    }
  } finally { $fs.Dispose() }
  if ($null -eq $moov) { return 'MP4 ohne Inhaltsverzeichnis (moov)' }
  if (-not ($moov.Contains('avc1') -or $moov.Contains('avc3'))) { return 'Bild nicht in H.264' }
  if ($moov.Contains('soun') -and -not $moov.Contains('mp4a')) { return 'Ton nicht in AAC' }
  return ''
}
$videoPath = { param($src) if ([IO.Path]::IsPathRooted($src)) { $src } else { Join-Path $dir $src } }
$vtags = 0
foreach ($m in [regex]::Matches($flat, '<video[ >][^>]*>')) {
  $vtags++
  if ($m.Value.StartsWith('<video src="data:video/mp4;base64,')) { continue }
  $vm = [regex]::Match($m.Value, '^<video src="([^"]*)">$')
  if (-not $vm.Success -or -not $vm.Groups[1].Value) { $errors.Add("<video> nur als <video src=`"Datei.mp4`"></video>, ohne weitere Angaben: $($m.Value.Substring(0, [Math]::Min(80, $m.Value.Length)))"); continue }
  $src = $vm.Groups[1].Value
  $f = & $videoPath $src
  if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { $errors.Add("Video nicht gefunden: $src (Pfad relativ zur Inhaltsdatei)."); continue }
  $why = Get-Mp4Error $f
  if ($why) { $errors.Add("Video ${src}: $why. Erlaubt ist nur MP4 mit H.264-Bild und AAC-Ton, z. B. ein mit Vinci erzeugtes Video.") }
}
$vslides = [regex]::Matches($flat, '<section[^>]*data-layout="video"').Count
if ($vtags -ne $vslides) { $errors.Add("Jede Folie `"video`" hat genau ein <video>, und <video> gibt es nur dort ($vslides Folien, $vtags Videos).") }
# Embedding works line by line in assemble.sh: the tag stays on one line.
if ($vtags -ne [regex]::Matches($body, '<video src="[^"\r\n]*">').Count) { $errors.Add('<video src="…"> in eine Zeile schreiben.') }
foreach ($m in [regex]::Matches($flat, '<img[^>]*>')) {
  if ($m.Value -notmatch 'src="data:image/(png|jpe?g|webp);base64,') {
    $errors.Add("Bild ohne eingebettete Daten (src=`"data:image/…`"): $($m.Value.Substring(0, [Math]::Min(80, $m.Value.Length)))")
  }
}
$count = 0
$used = New-Object System.Collections.Generic.List[string]
$lenSum = 0.0; $missing = $false
foreach ($m in [regex]::Matches($flat, '<section[^>]*>')) {
  $count++
  $layout = [regex]::Match($m.Value, 'data-layout="([^"]*)"').Groups[1].Value
  if (-not $layout) { $errors.Add("Folie ${count}: es fehlt data-layout. Erlaubt: $($layouts -join ' ').") }
  elseif ($layouts -cnotcontains $layout) { $errors.Add("Folie ${count}: unbekanntes Layout `"$layout`". Erlaubt: $($layouts -join ' ').") }
  else { $used.Add($layout) }
  $chart = [regex]::Match($m.Value, 'data-chart="([^"]*)"').Groups[1].Value
  if ($chart -and $chart -cnotin @('bar', 'line', 'donut')) { $errors.Add("Folie ${count}: data-chart `"$chart`" gibt es nicht. Erlaubt: bar, line, donut.") }
  $act = [regex]::Match($m.Value, 'data-do="([^"]*)"').Groups[1].Value
  if ($act -and $act -cnotin @('click', 'type', 'show', 'end')) { $errors.Add("Folie ${count}: data-do `"$act`" gibt es nicht. Erlaubt: click, type, show, end.") }
  $steps = [regex]::Match($m.Value, 'data-steps="([^"]*)"').Groups[1].Value
  if ($steps -and $steps -cnotin @('each', 'all')) { $errors.Add("Folie ${count}: data-steps `"$steps`" gibt es nicht. Erlaubt: each, all.") }
  $len = [regex]::Match($m.Value, 'data-length="([^"]*)"').Groups[1].Value
  if (-not $len) { $missing = $true }
  elseif ($len -match '^[0-9]+(\.[0-9]+)?$') { $lenSum += [double]::Parse($len, $inv) }
  else { $errors.Add("Folie ${count}: data-length `"$len`" ist keine Zahl (Sekunden).") }
  $hold = [regex]::Match($m.Value, 'data-hold="([^"]*)"').Groups[1].Value
  if ($hold -and $hold -notmatch '^[0-9]+(\.[0-9]+)?$') { $errors.Add("Folie ${count}: data-hold `"$hold`" ist keine Zahl (Sekunden).") }
}
if ($count -eq 0) { $errors.Add('Keine Folien: jede Folie ist ein <section data-layout="…">.') }
foreach ($m in [regex]::Matches($flat, 'data-count="[^"]*"')) {
  if ($m.Value -notmatch '^data-count="[0-9]+"$') { $errors.Add("$($m.Value): nur ganze Zahlen ohne Punkt (z. B. data-count=`"1250`").") }
}
# A film whose scenes all have a length gets a fixed duration (and may carry music)
$num = { param($x) ([math]::Round([double]$x, 3)).ToString($inv) }
$total = ''
if ($mode -eq 'film' -and $count -gt 0 -and -not $missing) { $total = & $num ($lenSum + 0.4) }
if ($music) {
  if (-not $total) { $errors.Add('Musik braucht ein Video (data-mode="film") mit data-length an jeder Szene; voice.sh setzt sie automatisch.') }
  elseif ([double]::Parse($total, $inv) -gt 88) { $errors.Add("Mit Musik höchstens 88 Sekunden, das Video hat $total s.") }
}
if ($errors.Count -gt 0) {
  [Console]::Error.WriteLine("Nicht zusammengebaut, der Inhalt hat $($errors.Count) Fehler:")
  foreach ($e in $errors) { [Console]::Error.WriteLine("  - $e") }
  exit 1
}

$headHtml = [IO.File]::ReadAllText((Join-Path $assets 'head.html'), $utf8)
$tailHtml = [IO.File]::ReadAllText((Join-Path $assets 'tail.html'), $utf8)
# Same bytes as assemble.sh: content without trailing whitespace, then one newline.
$root = "data-width=`"$w`" data-height=`"$h`"" + $(if ($total) { " data-duration=`"$total`"" } else { '' }) + '>'
$headHtml = $headHtml.Replace('data-width="1920" data-height="1080">', $root)
$musicTag = ''
if ($music) {
  $fade = & $num ([double]::Parse($total, $inv) - 1.5)
  $vol = if ($flat.Contains('class="kp-voice"')) { '0.16' } else { '0.4' }
  $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $assets "music-$music.mp3")))
  $musicTag = "<audio class=`"kp-music`" id=`"kp-music`" data-start=`"0`" data-duration=`"$total`" data-track-index=`"3`" data-volume=`"$vol`" data-automation='{`"version`":1,`"lanes`":[{`"target`":`"volume`",`"points`":[{`"t`":0,`"v`":0},{`"t`":1,`"v`":1},{`"t`":$fade,`"v`":1},{`"t`":$total,`"v`":0}]}]}' src=`"data:audio/mpeg;base64,$b64`"></audio>`n"
}
# Video files go in as base64 in place of their path.
$body = [regex]::Replace($body, '<video src="([^"]*)">', {
  param($m)
  if ($m.Groups[1].Value.StartsWith('data:')) { return $m.Value }
  '<video src="data:video/mp4;base64,' + [Convert]::ToBase64String([IO.File]::ReadAllBytes((& $videoPath $m.Groups[1].Value))) + '">'
})
$doc = $headHtml + ($body -replace '\s+$', '') + "`n" + $musicTag + $tailHtml
if ([IO.Path]::IsPathRooted($Output)) { $outPath = $Output } else { $outPath = Join-Path (Get-Location).Path $Output }
[IO.File]::WriteAllText($outPath, $doc, $utf8)
Write-Output "OK: $outPath"
$mb = [Math]::Floor((Get-Item -LiteralPath $outPath).Length / 1048576)
if ($mb -gt 40) { [Console]::Error.WriteLine("Achtung: Die Datei ist $mb MB groß. Für Mail zu groß, über Teams oder OneDrive teilen geht; kleiner wird sie mit kürzeren Videos.") }
Write-Output ("Art: $(if ($mode) { $mode } else { 'deck' }), Format $(if ($format) { $format } else { '16:9' }), $count Folien" + $(if ($total) { ", $total s" } else { '' }) + $(if ($music) { ", Musik $music" } else { '' }) + ": $($used -join ', ')")
exit 0
