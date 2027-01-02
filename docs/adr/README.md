# Architekturentscheidungen

| Nummer | Entscheidung | Status | Zweck |
|---|---|---|---|
| [0001](0001-konkurrierende-workflows.md) | Konkurrierende Workflows | Accepted | Schreibziele schützen und unabhängige Prüffälle ausführen |
| [0002](0002-pruefungen-und-freigabe.md) | Pflichtprüfungen und Veröffentlichung | Accepted | Bestehende Checks erhalten und Releases an das geprüfte Ergebnis binden |
| [0003](0003-auswahl-des-pruefumfangs.md) | Auswahl des Prüfumfangs | Accepted | Schwere PR-Prüfungen anhand belegter Eingaben auswählen |
| [0004](0004-wiederaufnahme-von-image-releases.md) | Wiederaufnahme von Image-Releases | Accepted | Geprüfte Kandidaten nach einem Scanfehler am selben Digest weiterprüfen |
| [0005](0005-optionaler-artefakttransport.md) | Optionaler Transport großer Arbeitsartefakte in Study | Accepted | Zwei Katalog-Aktionen mit GitHub als Standard und expliziter Wahl des internen Study-Speichers. |
| [0006](0006-werkzeugcache-fuer-arc.md) | Werkzeugcache für ARC | Accepted | Verifizierte Werkzeuge auf kurzlebigen ARC-Runnern zuerst vom HDD-Pool beziehen und bei Fehlen geprüft ergänzen. |
