---
name: inspektion
description: "Bringt Computer und Ordner karabag-ai in Ordnung, in einem Durchgang: prüft, ob alles bereit ist (Programme, Agenten, Konnektoren, Automatik), richtet den Ordner ein oder zieht eine frühere Einrichtung oder Struktur um (mit Sicherung und einer einzigen Freigabe) und räumt auf. Nutze diesen Skill, wenn die Startmeldung „Nicht bereit“, „Inspektion fällig“ oder eine alte Struktur meldet, wenn ICH.md leer ist, wenn ein Umzug fortzusetzen ist, oder wenn der Nutzer fragt „Ist alles bereit?“ oder einrichten, umziehen, aufräumen oder eine alte Einrichtung übernehmen will."
allowed-tools: Read, Write, Edit, Bash, Glob, Grep, mcp__*__agent_anleitung
---
# Atlas · inspektion

Hole zuerst die Anleitung aus Karabag Flows: Werkzeug `agent_anleitung` mit agent „atlas“ und faehigkeit „inspektion“. Folge ihr genau; sie gilt, als stünde sie hier. Weitere Dateien, auf die sie verweist (`references/…`), holst du mit demselben Werkzeug (datei).

Auf diesem Computer: `<Skill-Ordner>` ist der Ordner dieser SKILL.md; `<Agent-Ordner>` der Ordner zwei Ebenen darüber. Setz sie in Befehlen so ein.

Fehlt das Werkzeug `agent_anleitung`, sag dem Nutzer in einer Zeile: In Claude unter Anpassungen → Konnektoren mit dem Firmenkonto bei Karabag Flows anmelden und eine neue Sitzung beginnen. Lehnt Karabag Flows ab, gib den Text wörtlich weiter.

Auftrag: $ARGUMENTS
