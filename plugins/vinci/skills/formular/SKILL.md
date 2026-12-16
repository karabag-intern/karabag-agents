---
name: formular
description: "Erstellt KARABAG-Dokumente (Verträge, Vereinbarungen, Schreiben, Formulare, Übersichten) auf dem Briefkopf von CCF Centro Commerciale oder Hansa Automotive, entweder aus einem Referenzdokument (PDF, Word, Scan, Text) oder von Grund auf. Ergebnis ist eine einzige HTML-Datei, die sich in Edge oder jedem Browser öffnet und per Knopf ein ausfüllbares PDF erzeugt. Nutze diesen Skill immer, wenn eine Vorlage, ein Formular, ein Vertrag, ein Brief oder ein ausfüllbares PDF im KARABAG- oder Hansa-Design entstehen oder geändert werden soll, auch wenn der Nutzer nur „mach daraus eine Vorlage“ sagt."
argument-hint: "[ccf|hansa] [Referenzdokument oder Beschreibung]"
allowed-tools: Read, Write, Edit, Bash, mcp__*__agent_anleitung
---
# Vinci · formular

Hole zuerst die Anleitung aus Karabag Flows: Werkzeug `agent_anleitung` mit agent „vinci“ und faehigkeit „formular“. Folge ihr genau; sie gilt, als stünde sie hier. Weitere Dateien, auf die sie verweist (`references/…`), holst du mit demselben Werkzeug (datei).

Auf diesem Computer: `<Skill-Ordner>` ist der Ordner dieser SKILL.md; `<Agent-Ordner>` der Ordner zwei Ebenen darüber; `<Präsentation-Ordner>` ist `<Agent-Ordner>/skills/praesentation`. Setz sie in Befehlen so ein.

Fehlt das Werkzeug `agent_anleitung`, sag dem Nutzer in einer Zeile: In Claude unter Anpassungen → Konnektoren mit dem Firmenkonto bei Karabag Flows anmelden und eine neue Sitzung beginnen. Lehnt Karabag Flows ab, gib den Text wörtlich weiter.

Auftrag: $ARGUMENTS
