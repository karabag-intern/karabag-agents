---
name: kontenabstimmung
description: "Stimmt die Abstimmungskonten 1360 Geldtransit, 1361 EC-Cash, 1796 Sonstiges Verrechnungskonto (TÜV), 3420 Bestand Fremdleistungen und bei CCF 15903 Verkaufshilfen mit der Buchhaltung ab. Vergleicht die Verkaufshilfen je Fahrzeug und Prämie mit dem Sales Bonus Tracker. Recherchiert offene Gruppen in FILAKS und ELO und zeigt, was ausgeziffert werden kann, was in Ordnung offen bleibt und was zu klären ist, mit Vermerk und Feedback-Text. Schreibt nichts nach DATEV, ELO oder FILAKS. Nutze diesen Skill immer, wenn eines dieser Konten abgestimmt, dort offene Posten erklärt oder ausgeziffert werden sollen, auch wenn der Nutzer nur „Konto 1796 abstimmen“, „was ist auf dem TÜV-Konto offen?“, „EC-Cash abstimmen“, „Geldtransit prüfen“, „Fremdleistungen abstimmen“ oder „was kann ich ausziffern?“ sagt. Nicht für Debitoren-, Kreditoren- oder Bankabstimmung."
argument-hint: "[1360 | 1361 | 1796 | 3420 | 15903 | alle]"
allowed-tools: Read, Write, AskUserQuestion, mcp__*__konto_abstimmen, mcp__*__sql_query, mcp__*__elo_search, mcp__*__elo_read, mcp__*__elo_feed, mcp__*__datev_result, mcp__*__wissen_lesen, mcp__*__agent_anleitung
---
# Finn · kontenabstimmung

Hole zuerst die Anleitung aus Karabag Flows: Werkzeug `agent_anleitung` mit agent „finn“ und faehigkeit „kontenabstimmung“. Folge ihr genau; sie gilt, als stünde sie hier. Weitere Dateien, auf die sie verweist (`references/…`), holst du mit demselben Werkzeug (datei).

Auf diesem Computer: `<Skill-Ordner>` ist der Ordner dieser SKILL.md; `<Agent-Ordner>` der Ordner zwei Ebenen darüber. Setz sie in Befehlen so ein.

Fehlt das Werkzeug `agent_anleitung`, sag dem Nutzer in einer Zeile: In Claude unter Anpassungen → Konnektoren mit dem Firmenkonto bei Karabag Flows anmelden und eine neue Sitzung beginnen. Lehnt Karabag Flows ab, gib den Text wörtlich weiter.

Auftrag: $ARGUMENTS
