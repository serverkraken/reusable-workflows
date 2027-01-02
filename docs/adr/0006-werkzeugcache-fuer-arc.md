# 0006 · Werkzeugcache für ARC

02.01.2027 · Accepted · Freigabe durch Soenne am 02.01.2027. Ergänzt ADR 0005 und Study-ADR 0023.

## Kontext

Kurzlebige ARC-Pods starten mit leerem Arbeitsverzeichnis. Mehrere geschützte Läufe brauchen dieselben unveränderten Programme. Die Arbeitsartefakte aus ADR 0005 gehören zu genau einem Versuch und eignen sich dafür nicht.

## Entscheidung

Eine separate Katalogaktion bezieht fest gepinnte, öffentliche Werkzeugdateien für ARC. Jede unterstützte Installation fragt zuerst den Cache auf stor-2 nach dem erwarteten SHA-256 für Repo und Plattform. Nur bei einem echten Miss wird die unveränderlich vorgegebene HTTPS-Quelle aufgerufen und die Datei nach lokaler Prüfung in den Cache übernommen. Zugangsdaten ausschließlich an den fest konfigurierten internen Endpunkt senden. Auch bei einem Treffer vor jeder Verwendung gegen den unabhängig gepinnten Digest prüfen. Fehler in Identität, Transport oder Integrität blockieren die Prüfung. Niemals einen fehlerhaften Treffer ausführen. Gleichzeitige Erstbefüllungen überschreiben einander nicht.

Der erste reguläre Caller ist der geschützte Validate-Workflow von `serverkraken/actions-runner-image` auf dem produktiven Study-ARC-Set. Für alle drei Prüfungen einschließlich der Laufzeit und Paketabhängigkeiten von yamllint dieselbe Strategie anwenden. Alle Prüfungen bei jedem Lauf ausführen. Im Jobbericht je Datei Treffer oder Erstbezug, Bytes, Dauer und Fehlergrund ohne Zugangsdaten zeigen. Der Caller gewährt dem ARC-Job explizit `id-token: write`. Andere Jobs, öffentliche Verträge, GitHub-Nachweise und die Katalogaktionen aus ADR 0005 bleiben unverändert.

## Alternativen und Folgen

Ein unkontrolliert geteilter Build-Cache vermischt Vertrauensgrenzen. Ein Cache pro Laufversuch verliert die Wiederverwendung beim nächsten Start. Eingebettete Werkzeuge erhöhen Größe und Pflegeaufwand des Runners. Für veränderliche Inhalte wie Trivy-Datenbanken, Build-Layer, Compiler-Ausgaben oder private Quellen sind eigene Aktualitäts- und Herkunftsregeln erforderlich. Die erste Stufe beschränkt sich auf prüfbare Werkzeugdateien. Der Rollout erfolgt nach Negativtests und einem realen Kalt- und Warmlauf über einen regulären Katalog-Release.
