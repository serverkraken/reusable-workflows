# 0001 · Konkurrierende Workflows

24.12.2026 · Accepted im Rahmen des Gesamtmandats für das Review zu f6cbc28.

## Kontext

Repositoryweite Sperren verdrängen wartende Cleanup-Aufträge. Helm-Dry-Runs haben andere Tests abgebrochen. Unterschiedliche Signaturverfahren prüfen getrennte Ziele und warten trotzdem aufeinander.

## Entscheidung

Schreibende Aufträge verwenden das effektive Ziel inklusive seiner Defaultwerte als Sperrschlüssel. Gemeinsame bewegliche Tags sind gemeinsam zu schützen. Tests, die publizieren, trennen ihre tatsächlichen Ziele je Lauf. Lesende Varianten unterscheiden sich nach Prüfauftrag, etwa über den Berichtsnamen. Das Ergebnis jedes erforderlichen Auftrags muss im Summary erscheinen.

## Alternativen und Folgen

Eine einzige Warteschlange pro Repo begrenzt die Parallelität und kann wartende Jobs verdrängen. Eine Run-ID allein lässt konkurrierende Schreibzugriffe zu. Deshalb gehören Zielwahl und Sperre zusammen. Versions- und Signaturtests müssen auch bei gleichzeitigen PRs dieselben Aussagen treffen.
