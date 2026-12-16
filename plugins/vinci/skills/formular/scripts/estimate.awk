# Height estimate per fixed form page (.sheet) without a browser.
# Same algorithm as dev/vinci/formular/tools/estimate-reference.mjs and the
# PowerShell function in assemble.ps1; constants are measured block heights
# in mm. Run with LC_ALL=C (text length in UTF-8 bytes) and -v letterhead=<id>
# (216 mm usable on ccf-brief, else 211 mm).
# Output: one line per sheet: "<page> <estimated mm> <available mm>".

function cnt(s, n,    c, i) { c = 0; while ((i = index(s, n)) > 0) { c++; s = substr(s, i + length(n)) } return c }
function ceil(x) { return (x == int(x)) ? x : int(x) + 1 }
function max0(x) { return x > 0 ? x : 0 }
function lines(chars, cpl, breaks,    l) { l = ceil(chars / cpl); if (l < 1) l = 1; return l + breaks }

function estimate(part,    letter, h, pi, rest, t1, t2, block, panelRows, php, dark, sections, areaRows, k, c, n, segs, i, row, textRows, plainRows, tables, sigRows, caps, text, tag, cls, inner, breaks, chars, pe) {
  letter = (substr(part, 1, 13) == " letter-sheet")
  h = 0
  panelRows = 0; php = 0
  pi = index(part, "class=\"price-panels\"")
  if (pi > 0) {
    rest = substr(part, pi)
    t1 = index(rest, "</table>")
    t2 = t1 > 0 ? index(substr(rest, t1 + 1), "</table>") : 0
    block = t2 > 0 ? substr(rest, 1, t1 + t2 - 1) : rest
    panelRows = cnt(block, "<tr")
    php = cnt(block, "panel-head")
    h += 11 + (panelRows / 2) * 7.0 + 3.5
  }
  dark = cnt(part, "panel-head") - php
  sections = cnt(part, "class=\"form-section\"") + cnt(part, "class=\"form-section ") - php
  h += (sections - dark) * (7.1 + 3.5) + dark * (11 + 3.5)

  split("2 3 5 7 12", k, " ")
  areaRows = 0
  for (i = 1; i <= 5; i++) {
    c = cnt(part, "area-" k[i] "\"") + cnt(part, "area-" k[i] " ")
    areaRows += c
    h += c * (k[i] == 2 ? 12.5 : k[i] == 3 ? 16.5 : k[i] == 5 ? 25.5 : k[i] == 7 ? 35.5 : 65.5)
  }

  textRows = 0
  n = split(part, segs, "<tr")
  for (i = 2; i <= n; i++) {
    row = segs[i]
    c = index(row, "</tr>"); if (c > 0) row = substr(row, 1, c - 1)
    if (index(row, "<textarea") > 0) continue
    if (index(row, "<input type=\"text\"") > 0 || index(row, "<select") > 0) textRows++
  }
  plainRows = cnt(part, "<tr") - areaRows - textRows
  h += textRows * 7.0 + plainRows * 6.5 - panelRows * 6.75

  tables = cnt(part, "<table") - (pi > 0 ? 2 : 0)
  h += max0(tables - sections) * 3.5
  sigRows = cnt(part, "class=\"sig-row\"")
  if (index(part, "form-signatures") > 0) h += 14 + 11.3 + max0(sigRows - 1) * 25.3
  if (index(part, "letter-signoff") > 0) h += 6 + 24.8

  n = split(part, caps, "class=\"caption\"")
  for (i = 2; i <= n; i++) {
    text = caps[i]
    text = substr(text, index(text, ">") + 1)
    c = index(text, "</div>"); if (c > 0) text = substr(text, 1, c - 1)
    gsub(/<[^>]*>/, "", text)
    h += 13.2 + (length(text) > 110 ? 3.2 : 0)
  }
  h += cnt(part, "<h2") * 9.9 + cnt(part, "<h3") * 9.1
  if (index(part, "class=\"letter-head\"") > 0) h += 45

  rest = part
  while (match(rest, /<p[ >]/)) {
    rest = substr(rest, RSTART)
    c = index(rest, ">"); tag = substr(rest, 1, c)
    cls = ""
    if (match(tag, /^<p class="[^"]*"/)) cls = substr(tag, 11, RLENGTH - 11)
    rest = substr(rest, c + 1)
    pe = index(rest, "</p>"); if (pe == 0) break
    inner = substr(rest, 1, pe - 1)
    rest = substr(rest, pe + 4)
    breaks = cnt(inner, "<br")
    gsub(/<input[^>]*>/, "xxxxxxxxxxxxxxxxxxxxxxxxx", inner)
    gsub(/<[^>]*>/, "", inner)
    gsub(/&[a-z]+;/, "x", inner)
    gsub(/^[ ]+|[ ]+$/, "", inner)
    chars = length(inner)
    if (index(cls, "form-note")) h += lines(chars, 125, breaks) * 4.76 + 3
    else if (index(cls, "form-declaration")) h += lines(chars, 125, breaks) * 4.92 + 5
    else if (index(cls, "form-footnote")) h += lines(chars, 125, breaks) * 3.97 + 2
    else if (index(cls, "letter-subject")) h += lines(chars, 90, breaks) * 5.8 + 8.5
    else if (index(cls, "letter-enclosures")) h += 4.8 + 5
    else if (index(cls, "letter-closing")) continue
    else if (index(cls, "letter-gap")) h += lines(chars, 108, breaks) * 5.29 + 12
    else if (letter) h += lines(chars, 108, breaks) * 5.29 + 3.5
    else h += lines(chars, 125, breaks) * 4.76 + 3
  }
  h -= 3.5
  return int(h + 0.5) " " (letterhead == "ccf-brief" ? 216 : 211)
}

{ all = all $0 " " }
END {
  gsub(/[\r\t]/, " ", all)
  n = split(all, sheets, "<div class=\"sheet")
  for (s = 2; s <= n; s++) print (s - 1) " " estimate(sheets[s])
}
