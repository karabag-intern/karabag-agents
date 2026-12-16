---
name: eingangsrechnungen
description: "Bucht Eingangsrechnungen aus ELO als offenen Stapel nach DATEV, sichtbar im Gespräch mit der Buchhaltung. Trennt bereits gebuchte und gesendete Akten vor dem Lesen der Originale, beurteilt die ausgewählten offenen Belege und legt der Buchhaltung alle Fragen und eine gemeinsame Vorschau zur Freigabe vor. Nutze diesen Skill immer, wenn Eingangsrechnungen, Lieferantenrechnungen oder Gutschriften aus ELO gebucht oder kontiert werden sollen, auch wenn der Nutzer nur „buch die Rechnungen von Dello“ oder „was liegt in ELO zum Buchen?“ sagt."
argument-hint: "[alle | Lieferant | Rechnungsnummer]"
allowed-tools: Read, Agent, AskUserQuestion, mcp__*__sql_query, mcp__*__elo_read, mcp__*__elo_feed, mcp__*__elo_download, mcp__*__datev_result, mcp__*__wissen_lesen, mcp__*__konto_abstimmen, mcp__*__buchen_pruefen, mcp__*__agent_anleitung
---
# Finn · eingangsrechnungen

Hole zuerst die Anleitung aus Karabag Flows: Werkzeug `agent_anleitung` mit agent „finn“ und faehigkeit „eingangsrechnungen“. Folge ihr genau; sie gilt, als stünde sie hier. Weitere Dateien, auf die sie verweist (`references/…`), holst du mit demselben Werkzeug (datei).

Auf diesem Computer: `<Skill-Ordner>` ist der Ordner dieser SKILL.md; `<Agent-Ordner>` der Ordner zwei Ebenen darüber. Setz sie in Befehlen so ein.

Fehlt das Werkzeug `agent_anleitung`, sag dem Nutzer in einer Zeile: In Claude unter Anpassungen → Konnektoren mit dem Firmenkonto bei Karabag Flows anmelden und eine neue Sitzung beginnen. Lehnt Karabag Flows ab, gib den Text wörtlich weiter.

Auftrag: $ARGUMENTS
