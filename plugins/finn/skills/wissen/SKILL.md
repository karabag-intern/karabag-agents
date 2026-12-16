---
name: wissen
description: "Pflegt FINNs Buchungswissen für die Buchhaltung im Gespräch: nachsehen, ergänzen, ändern, entfernen und zurückholen, als kurze nummerierte Sätze mit Urheber und Datum. Wiederholt vor jedem Speichern in eigenen Worten, was es verstanden hat und wofür es gilt, und zeigt, was sich dadurch ändert. Nutze diesen Skill immer, wenn jemand über FINNs Wissen sprechen will, auch wenn er nur „Was weißt du über Dello?“, „Was weißt du über Konto 1796?“, „Merk dir …“ oder „Das gilt nicht mehr“ sagt."
argument-hint: "[Thema oder Aussage]"
allowed-tools: Read, AskUserQuestion, mcp__*__wissen_lesen, mcp__*__sql_query, mcp__*__datev_result, mcp__*__agent_anleitung
---
# Finn · wissen

Hole zuerst die Anleitung aus Karabag Flows: Werkzeug `agent_anleitung` mit agent „finn“ und faehigkeit „wissen“. Folge ihr genau; sie gilt, als stünde sie hier. Weitere Dateien, auf die sie verweist (`references/…`), holst du mit demselben Werkzeug (datei).

Auf diesem Computer: `<Skill-Ordner>` ist der Ordner dieser SKILL.md; `<Agent-Ordner>` der Ordner zwei Ebenen darüber. Setz sie in Befehlen so ein.

Fehlt das Werkzeug `agent_anleitung`, sag dem Nutzer in einer Zeile: In Claude unter Anpassungen → Konnektoren mit dem Firmenkonto bei Karabag Flows anmelden und eine neue Sitzung beginnen. Lehnt Karabag Flows ab, gib den Text wörtlich weiter.

Auftrag: $ARGUMENTS
