# Concurrency in den Katalog-Workflows

Die Gruppe gilt innerhalb des aufrufenden Repositorys. Für jedes neue Atom ist zuerst zu klären, welche Aufträge dasselbe Ziel ändern und ob ein neuer Auftrag einen wartenden ersetzen darf.

| Operation | Grenze |
|---|---|
| Paket | Effektiver Image-Prefix und Versions-Tag, mit demselben Fallback wie im Publish-Schritt |
| Helm | Zielregistry und Chart-Pfad, getrennt von Dry-Runs |
| Cleanup | Effektiver Paketname, einschließlich des Repository-Defaults |
| Mehrere Berichte | Workflow, Ref, Prüfpfad und eindeutiger `report_slug` pro Variante |
| State-Änderung | Tatsächlich gemeinsam genutzter State |

Ein geplanter Cleanup fasst den Bestand beim Start neu zusammen. Ein neuerer Auftrag für dasselbe Paket kann einen wartenden ersetzen. Bei drei verschiedenen Paketen müssen alle drei Aufträge laufen. Bei Veröffentlichungen, für die keine Version ausgelassen werden darf, reicht eine Gruppe mit `cancel-in-progress: false` allein nicht aus. Aufrufer müssen dafür sorgen, dass alle ausstehenden Versionen verarbeitet werden.

Tests mit Schreibzugriff verwenden getrennte Testziele oder eigene Versionen ohne gemeinsames bewegliches Tag. Prüfe bei negativen Tests auch den erwarteten Fehlergrund. Ein abgebrochener Lauf liefert keinen Nachweis.

Die Bats-Suite prüft die Gruppe und die Testdaten in `tests/shell/concurrency.bats`. Die Integration prüft beide Signaturmodi und eine echte Helm-Veröffentlichung. Das Nightly prüft die Fehlerursachen der beiden Helm-Dry-Runs.

## Überholte PR-Stände

Im PR gruppiert der aufrufende Prüfworkflow nach eigenem Namen und PR-Nummer. Die Commit-SHA und die Run-ID dürfen dabei den Schlüssel zwischen zwei Ständen desselben PRs nicht verändern. Separate Aufrufer wie `ci` und `ci-android` benötigen verschiedene Gruppen. Manuelle Läufe und Prüfungen auf main erhalten eigene Gruppen. Release-, Cleanup- und zustandsändernde Infrastruktur-Workflows bleiben außerhalb der abbrechbaren PR-Aufrufer.
