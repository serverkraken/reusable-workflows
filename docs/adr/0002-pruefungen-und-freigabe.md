# 0002 · Pflichtprüfungen und Veröffentlichung

24.12.2026 · Accepted im Rahmen des Gesamtmandats für das Review zu f6cbc28.

## Kontext

Eine leere Vorgabe für Pflichtprüfungen hat manuell gesetzte Regeln als Drift klassifiziert. Die Veröffentlichung des Katalogs und die Validierung auf main laufen unabhängig. Ein verspäteter Fehler kann Tags nicht zurückhalten.

## Entscheidung

Die Vorgabe `null` lässt vorhandene Required Checks einschließlich ihrer App-Bindung unter Verwaltung des Repository-Owners. Aggregierende Checks bestätigen nur einen vollständig geprüften Umfang. Am Release-PR darf eine vollständige, geprüfte Liste reiner Metadatenänderungen die Auswahl schwerer Tests verkleinern. Unbekannte Änderungen durchlaufen den regulären Umfang.

Für eine Freigabe ist ein erfolgreicher vertrauenswürdiger Lauf zum tatsächlichen Commit erforderlich. Unveränderte Ergebnisse können für denselben Umfang wiederverwendet werden. Artefaktprüfungen erfolgen am erzeugten Digest. Blockierende Scans müssen vor dem Fortschreiben endgültiger Referenzen abgeschlossen sein. Änderungen der öffentlichen API bleiben abwärtskompatibel oder erfordern eine eigene Entscheidung.

## Alternativen und Folgen

Eine pauschale Ausnahme für Bot-PRs würde gemischte Änderungen übersehen. Eine zweite identische Vollsuite kostet Zeit und prüft möglicherweise einen anderen Stand. Die Bindung an Commit und Digest erfordert eine explizite Zuordnung und kann bei Fehlern eine Veröffentlichung verzögern.
