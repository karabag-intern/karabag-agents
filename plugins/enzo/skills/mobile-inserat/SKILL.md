---
name: mobile-inserat
description: "Begleitet ein Fahrzeug von der Lagernummer oder FIN bis zum neuen mobile.de-Inserat. Prüft Arbeiten und Kosten in KARABAG Suite, FilaksPlus und ELO, füllt die vom Nutzer geöffnete Detailmaske im eingebauten Browser aus und liefert nach der Veröffentlichung die kopierfertige Teams-Nachricht für den Verkauf. Nutze diesen Skill immer, wenn ein Fahrzeug auf mobile.de inseriert, online gestellt oder ein Inserat vorbereitet werden soll oder der Verkauf über ein neues Inserat informiert werden soll, auch wenn der Nutzer nur „inserier 11002222“ oder „stell die FIN … auf mobile.de“ sagt."
argument-hint: "[Lagernummer oder FIN]"
allowed-tools: Read, mcp__*__sql_*, mcp__*__elo_describe, mcp__*__elo_search, mcp__*__elo_read, mcp__*__elo_feed, mcp__Claude_Browser__read_page, mcp__Claude_Browser__find, mcp__Claude_Browser__get_page_text, mcp__Claude_Browser__tabs_context, mcp__Claude_Browser__form_input, mcp__*__agent_anleitung
---
# Enzo · mobile-inserat

Hole zuerst die Anleitung aus Karabag Flows: Werkzeug `agent_anleitung` mit agent „enzo“ und faehigkeit „mobile-inserat“. Folge ihr genau; sie gilt, als stünde sie hier. Weitere Dateien, auf die sie verweist (`references/…`), holst du mit demselben Werkzeug (datei).

Auf diesem Computer: `<Skill-Ordner>` ist der Ordner dieser SKILL.md; `<Agent-Ordner>` der Ordner zwei Ebenen darüber. Setz sie in Befehlen so ein.

Fehlt das Werkzeug `agent_anleitung`, sag dem Nutzer in einer Zeile: In Claude unter Anpassungen → Konnektoren mit dem Firmenkonto bei Karabag Flows anmelden und eine neue Sitzung beginnen. Lehnt Karabag Flows ab, gib den Text wörtlich weiter.

Auftrag: $ARGUMENTS
