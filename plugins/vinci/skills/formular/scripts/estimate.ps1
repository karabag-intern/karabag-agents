# Height estimate per fixed form page (.sheet) without a browser.
# Same algorithm as estimate.awk and dev/vinci/formular/tools/estimate-reference.mjs;
# constants are measured block heights in mm, text length in UTF-8 bytes.
# Standalone: powershell -File estimate.ps1 <content.html> [letterhead]  -> "<page> <mm> <available mm>" per sheet
# In assemble.ps1: dot-sourced, Get-SheetEstimates returns the same lines.

function Get-Count([string]$s, [string]$n) {
  $c = 0; $i = 0
  while (($i = $s.IndexOf($n, $i, [StringComparison]::Ordinal)) -ge 0) { $c++; $i += $n.Length }
  return $c
}

function Get-Lines([int]$chars, [int]$cpl, [int]$breaks) {
  $l = [Math]::Ceiling($chars / $cpl); if ($l -lt 1) { $l = 1 }
  return $l + $breaks
}

function Get-SheetEstimate([string]$part, [string]$letterhead) {
  $utf8 = [Text.Encoding]::UTF8
  $letter = $part.StartsWith(' letter-sheet', [StringComparison]::Ordinal)
  $h = 0.0
  $panelRows = 0; $php = 0
  $pi = $part.IndexOf('class="price-panels"', [StringComparison]::Ordinal)
  if ($pi -ge 0) {
    $rest = $part.Substring($pi)
    $t1 = $rest.IndexOf('</table>', [StringComparison]::Ordinal)
    $t2 = if ($t1 -ge 0) { $rest.IndexOf('</table>', $t1 + 1, [StringComparison]::Ordinal) } else { -1 }
    $block = if ($t2 -ge 0) { $rest.Substring(0, $t2) } else { $rest }
    $panelRows = Get-Count $block '<tr'
    $php = Get-Count $block 'panel-head'
    $h += 11 + ($panelRows / 2) * 7.0 + 3.5
  }
  $dark = (Get-Count $part 'panel-head') - $php
  $sections = (Get-Count $part 'class="form-section"') + (Get-Count $part 'class="form-section ') - $php
  $h += ($sections - $dark) * (7.1 + 3.5) + $dark * (11 + 3.5)

  $areaH = @{ 2 = 12.5; 3 = 16.5; 5 = 25.5; 7 = 35.5; 12 = 65.5 }
  $areaRows = 0
  foreach ($k in 2, 3, 5, 7, 12) {
    $c = (Get-Count $part "area-$k`"") + (Get-Count $part "area-$k ")
    $areaRows += $c
    $h += $c * $areaH[$k]
  }

  $textRows = 0
  $segs = $part -split '<tr', 0, 'SimpleMatch'
  for ($i = 1; $i -lt $segs.Count; $i++) {
    $row = $segs[$i]
    $e = $row.IndexOf('</tr>', [StringComparison]::Ordinal); if ($e -ge 0) { $row = $row.Substring(0, $e) }
    if ($row.Contains('<textarea')) { continue }
    if ($row.Contains('<input type="text"') -or $row.Contains('<select')) { $textRows++ }
  }
  $plainRows = (Get-Count $part '<tr') - $areaRows - $textRows
  $h += $textRows * 7.0 + $plainRows * 6.5 - $panelRows * 6.75

  $tables = (Get-Count $part '<table') - $(if ($pi -ge 0) { 2 } else { 0 })
  $h += [Math]::Max(0, $tables - $sections) * 3.5
  $sigRows = Get-Count $part 'class="sig-row"'
  if ($part.Contains('form-signatures')) { $h += 14 + 11.3 + [Math]::Max(0, $sigRows - 1) * 25.3 }
  if ($part.Contains('letter-signoff')) { $h += 6 + 24.8 }

  $caps = $part -split 'class="caption"', 0, 'SimpleMatch'
  for ($i = 1; $i -lt $caps.Count; $i++) {
    $text = $caps[$i]
    $text = $text.Substring($text.IndexOf('>') + 1)
    $e = $text.IndexOf('</div>', [StringComparison]::Ordinal); if ($e -ge 0) { $text = $text.Substring(0, $e) }
    $text = $text -replace '<[^>]*>', ''
    $h += 13.2 + $(if ($utf8.GetByteCount($text) -gt 110) { 3.2 } else { 0 })
  }
  $h += (Get-Count $part '<h2') * 9.9 + (Get-Count $part '<h3') * 9.1
  if ($part.Contains('class="letter-head"')) { $h += 45 }

  foreach ($m in [regex]::Matches($part, '<p(?: class="([^"]*)")?[^>]*>(.*?)</p>')) {
    $cls = $m.Groups[1].Value
    $inner = $m.Groups[2].Value
    $breaks = Get-Count $inner '<br'
    $inner = $inner -replace '<input[^>]*>', ('x' * 25)
    $inner = $inner -replace '<[^>]*>', ''
    $inner = $inner -replace '&[a-z]+;', 'x'
    $inner = $inner.Trim(' ')
    $chars = $utf8.GetByteCount($inner)
    if ($cls.Contains('form-note')) { $h += (Get-Lines $chars 125 $breaks) * 4.76 + 3 }
    elseif ($cls.Contains('form-declaration')) { $h += (Get-Lines $chars 125 $breaks) * 4.92 + 5 }
    elseif ($cls.Contains('form-footnote')) { $h += (Get-Lines $chars 125 $breaks) * 3.97 + 2 }
    elseif ($cls.Contains('letter-subject')) { $h += (Get-Lines $chars 90 $breaks) * 5.8 + 8.5 }
    elseif ($cls.Contains('letter-enclosures')) { $h += 4.8 + 5 }
    elseif ($cls.Contains('letter-closing')) { continue }
    elseif ($cls.Contains('letter-gap')) { $h += (Get-Lines $chars 108 $breaks) * 5.29 + 12 }
    elseif ($letter) { $h += (Get-Lines $chars 108 $breaks) * 5.29 + 3.5 }
    else { $h += (Get-Lines $chars 125 $breaks) * 4.76 + 3 }
  }
  $h -= 3.5
  return @([int][Math]::Floor($h + 0.5), $(if ($letterhead -eq 'ccf-brief') { 216 } else { 211 }))
}

function Get-SheetEstimates([string]$flat, [string]$letterhead = 'ccf') {
  $parts = $flat -split '<div class="sheet', 0, 'SimpleMatch'
  $out = @()
  for ($s = 1; $s -lt $parts.Count; $s++) {
    $e = Get-SheetEstimate $parts[$s] $letterhead
    $out += "$s $($e[0]) $($e[1])"
  }
  return $out
}

if ($MyInvocation.InvocationName -ne '.' -and $args.Count -ge 1) {
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  $flat = [IO.File]::ReadAllText((Resolve-Path $args[0]).Path, $utf8NoBom) -replace '[\r\n\t]', ' '
  Get-SheetEstimates $flat $(if ($args.Count -ge 2) { $args[1] } else { 'ccf' })
}
