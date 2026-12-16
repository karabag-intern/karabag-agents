---
name: praesentation
description: "Erstellt animierte KARABAG-Präsentationen zum Vortragen (Vortrag, Schulung, Besprechung, Pitch) aus einer Idee, Notizen oder einem Dokument, auf Wunsch mit eingebettetem fertigem Video. Ergebnis ist eine einzige HTML-Datei, die in Edge oder jedem Browser mit Animation präsentiert und per Knopf PDF, Handout und MP4 erzeugt. Nutze diesen Skill immer, wenn Folien, eine Präsentation, ein Vortrag, eine Schulung oder ein Pitch im KARABAG-Design entstehen oder geändert werden sollen, auch wenn der Nutzer nur „mach daraus Folien“ sagt. Ein Film zum Anschauen ist der Skill video."
argument-hint: "[Thema, Notizen oder Dokument]"
allowed-tools: Read, Write, Edit, Bash, mcp__*__agent_anleitung
---
# Vinci · praesentation

Hole zuerst die Anleitung aus Karabag Flows: Werkzeug `agent_anleitung` mit agent „vinci“ und faehigkeit „praesentation“. Folge ihr genau; sie gilt, als stünde sie hier. Weitere Dateien, auf die sie verweist (`references/…`), holst du mit demselben Werkzeug (datei).

Auf diesem Computer: `<Skill-Ordner>` ist der Ordner dieser SKILL.md; `<Agent-Ordner>` der Ordner zwei Ebenen darüber; `<Präsentation-Ordner>` ist `<Agent-Ordner>/skills/praesentation`. Setz sie in Befehlen so ein.

Fehlt das Werkzeug `agent_anleitung`, sag dem Nutzer in einer Zeile: In Claude unter Anpassungen → Konnektoren mit dem Firmenkonto bei Karabag Flows anmelden und eine neue Sitzung beginnen. Lehnt Karabag Flows ab, gib den Text wörtlich weiter.

Auftrag: $ARGUMENTS
