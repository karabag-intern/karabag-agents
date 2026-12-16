---
name: video
description: "Erstellt KARABAG-Videos zum Anschauen (Produkterklärvideo, Schulungsclip, Social-Clip im Format 16:9, 9:16 oder 1:1, mit KARABAG-Stimme, Untertiteln und Musik) aus einer Idee, Notizen oder einem Dokument, dazu Anleitungen aus echter Web- und Desktop-Software als Video, Klick-Anleitung oder Schritt-PDF (Rundgang). Ergebnis ist eine einzige HTML-Datei, die abspielt, per Knopf ein MP4 erzeugt und sich mit HyperFrames bildgenau rendern lässt. Nutze diesen Skill immer, wenn ein Video, ein Clip, eine Animation oder eine Anleitung für Software im KARABAG-Design entstehen oder geändert werden soll, auch wenn der Nutzer nur „mach ein Video daraus“ oder „zeig, wie man in X Y macht“ sagt. Folien zum Vortragen sind der Skill praesentation."
argument-hint: "[Thema, Notizen, Dokument oder Programm]"
allowed-tools: Read, Write, Edit, Bash, mcp__*__agent_anleitung
---
# Vinci · video

Hole zuerst die Anleitung aus Karabag Flows: Werkzeug `agent_anleitung` mit agent „vinci“ und faehigkeit „video“. Folge ihr genau; sie gilt, als stünde sie hier. Weitere Dateien, auf die sie verweist (`references/…`), holst du mit demselben Werkzeug (datei).

Auf diesem Computer: `<Skill-Ordner>` ist der Ordner dieser SKILL.md; `<Agent-Ordner>` der Ordner zwei Ebenen darüber; `<Präsentation-Ordner>` ist `<Agent-Ordner>/skills/praesentation`. Setz sie in Befehlen so ein.

Fehlt das Werkzeug `agent_anleitung`, sag dem Nutzer in einer Zeile: In Claude unter Anpassungen → Konnektoren mit dem Firmenkonto bei Karabag Flows anmelden und eine neue Sitzung beginnen. Lehnt Karabag Flows ab, gib den Text wörtlich weiter.

Auftrag: $ARGUMENTS
