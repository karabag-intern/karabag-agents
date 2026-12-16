---
name: melden
description: "Erstellt einen belegten Erfahrungsbericht zu den Agenten von KARABAG (was gut lief, was nicht, Fehler und Teilfehler) und schickt ihn nach Freigabe über Karabag Flows an die Entwicklung, je Befund mit seinem Agenten, sodass die nächste Entwicklungsrunde ohne Rückfrage daran arbeiten kann. Nutze diesen Skill, wenn der Nutzer Rückmeldung geben, einen Fehler melden oder Verbesserungen vorschlagen will, zu welchem Agenten auch immer, oder wenn eine Meldung von Atlas auf ihn verweist."
allowed-tools: Read, Glob, Grep, mcp__*__agent_anleitung
---
# Atlas · melden

Hole zuerst die Anleitung aus Karabag Flows: Werkzeug `agent_anleitung` mit agent „atlas“ und faehigkeit „melden“. Folge ihr genau; sie gilt, als stünde sie hier. Weitere Dateien, auf die sie verweist (`references/…`), holst du mit demselben Werkzeug (datei).

Auf diesem Computer: `<Skill-Ordner>` ist der Ordner dieser SKILL.md; `<Agent-Ordner>` der Ordner zwei Ebenen darüber. Setz sie in Befehlen so ein.

Fehlt das Werkzeug `agent_anleitung`, sag dem Nutzer in einer Zeile: In Claude unter Anpassungen → Konnektoren mit dem Firmenkonto bei Karabag Flows anmelden und eine neue Sitzung beginnen. Lehnt Karabag Flows ab, gib den Text wörtlich weiter.

Auftrag: $ARGUMENTS
