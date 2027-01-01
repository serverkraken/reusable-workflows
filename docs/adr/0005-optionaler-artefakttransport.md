# 0005 · Optionaler Transport großer Arbeitsartefakte in Study

01.01.2027 · Accepted. Ergänzt ADR 0001, 0002 und 0004. Freigabe durch Soenne am 01.01.2027.

## Kontext

Die ARC-Messung mit Flow und Gewusel benötigte für die Übergabe vollständiger OCI-Daten über GitHub 16:13 Minuten und über den HDD-Pool von stor-2 38 Sekunden. Die endgültigen Release-Nachweise und kleinen Berichte brauchen weiterhin die bestehende Zuordnung zu GitHub und der Registry.

## Entscheidung

Ein Paar Composite Actions `artifact-upload` und `artifact-download` übernimmt genau eine reguläre Datei je Aufruf. Öffentliche Schnittstelle mit optionalem `backend` aus `github` (Standard) und `study`, logischem Namen, Plattform, lokalem Pfad und SHA-256 als Ausgabe beim Upload bzw. verbindlicher Eingabe beim Download. Inhalte werden weder ausgeführt noch automatisch entpackt. Externe Actions und das Transportwerkzeug werden überprüfbar gepinnt. Eingaben, Ausgaben, Berechtigungen und Fehlermeldungen gehören in `docs/contracts.md` und die Vertragsprüfungen.

Der erste Caller ist der manuelle geschützte ARC-Lauf in `homelab-study`. Er ersetzt die temporäre Übergabe an laufende Pods durch Katalogaufrufe. Der Workflow wählt das Backend einmal für den ganzen Lauf. Die optionale Nutzung erfolgt nur in Jobs mit expliziter Freigabe und den dafür erforderlichen Berechtigungen. Das GitHub-Backend benötigt keine neue Berechtigung. Ein vorhandener Workflow erhält keine zusätzliche OIDC-Berechtigung als Nebeneffekt eines Katalogupdates. Bestehende öffentliche Verträge und Defaults bleiben kompatibel.

Die lokale Variante benötigt `id-token: write` und die Autorisierung gemäß Study-ADR 0022. Fester interner Endpunkt ohne freie URL-Eingabe, TLS mit überprüftem Servernamen, keine Weiterleitung von Tokens und keine festen Runner-Secrets. Die Objekte sind nach Repository, Commit, Workflow, Run, Versuch, Plattform und logischem Namen getrennt. Nur vollständige Daten mit passender Länge und über den unabhängigen Job-Output bestätigter Prüfsumme werden sichtbar. Der Empfänger verwendet ein neues Ziel und überschreibt keine vorhandene Datei. Ohne korrekte Autorisierung, bei einem falschen Digest oder bei Ausfall der gewählten Ablage scheitert die Übergabe. Das Job-Summary nennt Backend, Größe, Zeit und Fehlergrund ohne Zugangsdaten.

## Alternativen und Folgen

Eine globale Umleitung des GitHub-Artefaktdienstes würde kleine Berichte und Nachweise aus der GitHub-Oberfläche entfernen. Ein stiller Fallback könnte private Dateien an einen anderen Ort schreiben und Messungen verfälschen. Die bedingungslose Erweiterung bestehender Release-Atome würde Berechtigungen und Verfügbarkeitsanforderungen aller Caller verändern.

GitHub bleibt die Voreinstellung. Produktions-Adopter, Releases, SBOM, Trivy-Berichte, Signaturen, Provenienz und die Wiederaufnahme bleiben unverändert. Die Aktionen werden durch einen privaten echten Caller auf beiden Architekturen und zusätzliche Negativtests geprüft. Der Katalog veröffentlicht sie regulär über ein Minor-Release. Vor einer breiteren Nutzung werden Berechtigungen, Last, Verfügbarkeit und Rückbau separat bewertet.
