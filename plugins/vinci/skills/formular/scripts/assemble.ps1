# Checks the content against the building blocks and assembles a finished
# KARABAG document: head + letterhead + content + tail. The letterhead is the
# file Karabag Flows hands out (tool vinci_briefkopf); it is inserted at the
# marker line of assets\head-<letterhead>.html.
# Usage: powershell -ExecutionPolicy Bypass -File assemble.ps1 <briefkopf-<letterhead>.html> <content.html> <output.html>
# Exit codes: 0 ok, 1 content or letterhead error (nothing written), 2 usage.
param(
  [Parameter(Mandatory = $true, Position = 0)][string]$Briefkopf,
  [Parameter(Mandatory = $true, Position = 1)][string]$Content,
  [Parameter(Mandatory = $true, Position = 2)][string]$Output
)
$ErrorActionPreference = 'Stop'
$assets = Join-Path $PSScriptRoot '..\assets'
$marker = "<!-- kf:letterhead -->`n"
$utf8 = New-Object System.Text.UTF8Encoding($false)
if (-not (Test-Path -LiteralPath $Briefkopf -PathType Leaf)) {
  [Console]::Error.WriteLine("Briefkopf-Datei nicht gefunden: $Briefkopf (mit dem Werkzeug vinci_briefkopf von Karabag Flows holen).")
  exit 1
}
# The letterhead file is one <script> element that names its letterhead.
$fragment = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Briefkopf).Path, $utf8)
$lm = [regex]::Match($fragment, '\A<script type="application/json" id="kf-letterhead" data-letterhead="([a-z0-9-]*)">[^\n]*</script>\n\z')
if (-not $lm.Success -or -not $lm.Groups[1].Value) {
  [Console]::Error.WriteLine("'$Briefkopf' ist kein Briefkopf von Vinci: die Datei mit dem Werkzeug vinci_briefkopf von Karabag Flows neu holen.")
  exit 1
}
$Letterhead = $lm.Groups[1].Value
$head = Join-Path $assets "head-$Letterhead.html"
$headText = if (Test-Path $head) { [IO.File]::ReadAllText($head, $utf8) } else { '' }
if (-not ($headText.StartsWith($marker) -or $headText.Contains("`n$marker"))) {
  $available = (Get-ChildItem $assets -Filter 'head-*.html' | ForEach-Object { $_.BaseName -replace '^head-', '' }) -join ' '
  [Console]::Error.WriteLine("Den Briefkopf '$Letterhead' kennt diese Fassung von Vinci nicht. Vorhanden: $available")
  exit 1
}
$body = [IO.File]::ReadAllText((Resolve-Path $Content).Path, $utf8)
$flat = $body -replace '[\r\n\t]', ' '

# ---- checks (the same rules the document shows as warnings in the browser)
$errors = New-Object System.Collections.Generic.List[string]
if ($flat -notmatch '<body') { $errors.Add('Es fehlt <body class="portrait|landscape">.') }
if ($flat -notmatch 'document-source') { $errors.Add('Es fehlt <div class="document-source">.') }
# Title and department: the title is also the file name and the PDF name.
$departments = @('Sales', 'After Sales', 'Administration', 'Finance', 'Marketing')
$bodyTag = [regex]::Match($flat, '<body[^>]*>').Value
$title = [regex]::Match($bodyTag, 'data-title="([^"]*)"').Groups[1].Value
$category = [regex]::Match($bodyTag, 'data-category="([^"]*)"').Groups[1].Value
$mode = [regex]::Match($bodyTag, 'data-pdf-mode="([^"]*)"').Groups[1].Value
$profile = [regex]::Match($bodyTag, 'data-field-profile="([^"]*)"').Groups[1].Value
$bookmarks = [regex]::Match($bodyTag, 'data-bookmarks="([^"]*)"').Groups[1].Value
if ($mode -and $mode -cnotin @('legacy','template')) { $errors.Add('data-pdf-mode muss legacy oder template sein.') }
if ($profile -and $profile -cnotin @('standard','compact')) { $errors.Add('data-field-profile muss standard oder compact sein.') }
if ($bookmarks -and $bookmarks -cnotin @('true','false')) { $errors.Add('data-bookmarks muss true oder false sein.') }
if ($profile -and $mode -cne 'template') { $errors.Add('data-field-profile braucht data-pdf-mode="template".') }
if ($flat.Contains('area-rest') -and $mode -cne 'template') { $errors.Add('area-rest braucht data-pdf-mode="template".') }

if (-not $title) {
  $errors.Add('Es fehlt data-title am <body>: der Titel ist zugleich Dateiname und Name des PDFs.')
} else {
  if ($title -match '[\\/:*?"<>|]') { $errors.Add("Der Titel `"$title`" enthält ein Zeichen, das Windows in Dateinamen nicht erlaubt (\ / : * ? `" < > |).") }
  $name = [IO.Path]::GetFileName($Output) -replace '\.html$', ''
  if ($name.Normalize() -cne $title.Normalize()) { $errors.Add("Der Dateiname muss dem Titel entsprechen: `"$title.html`" statt `"$name.html`".") }
}
if (-not $category) { $errors.Add("Es fehlt data-category am <body>: die Abteilung ($($departments -join ', '))." ) }
elseif ($departments -cnotcontains $category) { $errors.Add("data-category `"$category`" ist keine Abteilung. Erlaubt: $($departments -join ', ').") }
foreach ($tag in 'script','style','svg','iframe','object','embed','canvas','video','audio','form','button','link') {
  if ($flat -match "(?i)<$tag[ >/]") { $errors.Add("<$tag> gehört nicht zum Baukasten.") }
}
foreach ($m in [regex]::Matches($flat, '<img[^>]*>')) {
  if ($m.Value -notmatch 'src="data:image/(png|jpe?g);base64,|data-asset="[^"]+"') {
    $errors.Add("Bild ohne eingebettete PNG/JPG-Daten (src=`"data:image/…`") und ohne Briefkopf-Bild (data-asset=`"…`"): $($m.Value.Substring(0, [Math]::Min(80, $m.Value.Length)))")
  }
}
$allowedStyle = '^(width|min-width|max-width|text-align|vertical-align|white-space)$'
foreach ($m in [regex]::Matches($flat, 'style="([^"]*)"')) {
  $bad = $m.Groups[1].Value.Split(';') | ForEach-Object { ($_ -split ':')[0].Trim() } | Where-Object { $_ -and $_ -notmatch $allowedStyle }
  if ($bad) { $errors.Add("Nicht erlaubter Inline-Style: $($m.Value)") }
}
$labels = New-Object System.Collections.Generic.List[string]
$radios = New-Object System.Collections.Generic.List[string]
foreach ($m in [regex]::Matches($flat, '<(input|textarea|select)[^>]*>')) {
  $field = $m.Value
  $lm = [regex]::Match($field, 'data-label="([^"]*)"')
  if (-not $lm.Success -or -not $lm.Groups[1].Value) { $errors.Add("Feld ohne data-label: $field"); continue }
  $label = $lm.Groups[1].Value
  if ($label -match '[.\\]') { $errors.Add("Feldname mit Punkt: `"$label`" (Punkte sind in PDF-Feldnamen nicht erlaubt).") }
  if ($field -match 'type="checkbox"') {
    if ($field -notmatch 'class="[^"]*field-check') { $errors.Add("Ankreuzfeld `"$label`" braucht class=`"field-check`".") }
  } elseif ($field -match 'type="radio"') {
    if ($field -notmatch 'class="[^"]*field-radio') { $errors.Add("Optionsfeld `"$label`" braucht class=`"field-radio`".") }
    if ($field -notmatch 'value="[^"]') { $errors.Add("Optionsfeld der Gruppe `"$label`" braucht value=`"…`".") }
    if (-not $radios.Contains($label)) { $radios.Add($label) }
    continue
  } elseif ($field -match '^<select') {
    if ($field -notmatch 'class="([^"]* )?field ([^"]* )?field-select') { $errors.Add("Auswahlliste `"$label`" braucht class=`"field field-select`".") }
  } else {
    if ($field -notmatch 'class="([^"]* )?field( [^"]*)?"') { $errors.Add("Feld `"$label`" braucht class=`"field …`".") }
    if ($field -match 'field-comb' -and $field -notmatch 'maxlength="[1-9]') { $errors.Add("Kammfeld `"$label`" braucht maxlength=`"…`" (Anzahl der Kästchen).") }
  }
  $labels.Add($label)
}
# A radio group is one field, whatever the number of choices.
foreach ($r in $radios) { $labels.Add($r) }
if ($errors.Count -gt 0) {
  [Console]::Error.WriteLine("Nicht zusammengebaut, der Inhalt hat $($errors.Count) Fehler:")
  foreach ($e in $errors) { [Console]::Error.WriteLine("  - $e") }
  exit 1
}

# The letterhead replaces the marker line of the head.
$at = if ($headText.StartsWith($marker)) { 0 } else { $headText.IndexOf("`n$marker") + 1 }
$text = $headText.Substring(0, $at) + $fragment + $headText.Substring($at + $marker.Length) + $body.Trim() + "`n" + [IO.File]::ReadAllText((Join-Path $assets 'tail.html'), $utf8)
if ([IO.Path]::IsPathRooted($Output)) { $outPath = $Output } else { $outPath = Join-Path (Get-Location).Path $Output }
[IO.File]::WriteAllText($outPath, $text, $utf8)
Write-Output "OK: $outPath"
if ($labels.Count -gt 0) {
  Write-Output "Felder ($($labels.Count)): $(($labels | Select-Object -Unique) -join ', ')"
  $dups = $labels | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name }
  if ($dups) { Write-Output "Mehrfach verwendet (ein gemeinsamer Wert): $($dups -join ', ')" }
} else { Write-Output 'Felder: keine' }

# Height estimate for fixed form pages (.sheet), so an overflow is noticed
# even without a browser. Continuous text and landscape pages are not estimated.
. (Join-Path $PSScriptRoot 'estimate.ps1')
$estimate = Get-SheetEstimates $flat $Letterhead
if ($estimate.Count -gt 0) {
  Write-Output 'Seitenhöhe (Schätzung ohne Browser, Abweichung meist unter 5 mm):'
  foreach ($line in $estimate) {
    $page, $mm, $avail = $line.Split(' ') | ForEach-Object { [int]$_ }
    if ($mm -gt $avail + 5) { Write-Output "  Seite ${page}: ~$mm von $avail mm  ! passt sehr wahrscheinlich nicht: auf zwei Seiten verteilen oder kürzen" }
    elseif ($mm -gt $avail - 12) { Write-Output "  Seite ${page}: ~$mm von $avail mm  ~ knapp: im Browser prüfen, sonst dem Nutzer sagen" }
    else { Write-Output "  Seite ${page}: ~$mm von $avail mm" }
  }
}
exit 0
