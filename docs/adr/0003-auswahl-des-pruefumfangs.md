# 0003 · Auswahl des Prüfumfangs

27.12.2026 · Proposed

## Kontext

`image-check` baut ein einzelnes Image direkt. Für mehrere Images ordnet
`scripts/select-images.py` einen Pfad einem oder mehreren Zielen zu und
baut bei unbekannten Eingaben alle. `image-ci` kann außerdem für eng
begrenzte Release-Metadaten einen erfolgreichen Basislauf nachweisen.
`scripts/catalog-scope.py` prüft die Metadaten des Katalogs. Ein generelles
Überspringen von Markdown wäre falsch. Bei buchregal ist beispielsweise
`api/README.md` eine Build-Eingabe.

## Entscheidungsvorschlag

Ein optionales Profil mit Schema 1 ordnet jedem Ziel Eingaben, gemeinsame
Abhängigkeiten und ausdrücklich irrelevante Pfade zu. Bestehende `paths`
behalten ihre Bedeutung. Ein Eintrag ist ein exakter relativer Pfad oder
ein Verzeichnis mit abschließendem Schrägstrich. Eine produktive Eingabe
hat immer Vorrang vor einem Ausschluss. Unbekannte Pfade lösen den vollen
Umfang aus. Ohne Profil bleibt der bisherige direkte Einzelbau erhalten.

Die lokale Vorschau und ein zunächst rein beobachtender Modus nennen pro
Ziel die Entscheidung und den auslösenden Pfad oder Grund, dazu Basis,
Head, Profilversion und die tatsächlich ausgeführte Auswahl. Die Vorschau
erteilt keine Freigabe. Go- und Shell-Pfad erhalten dieselben Testfälle.

Eine spätere Reduktion gilt ausschließlich für teure Prüfungen an bereiten
PRs. Erforderlich sind das vertrauenswürdige Profil der Basis, ein
unverändertes Profil im PR, ein vollständiger Diff zur aktuellen Revision
einschließlich beider Namen bei Umbenennungen und ein erfolgreicher
Basislauf für denselben Umfang und Katalogstand. Neue oder geänderte
Workflows, Prüflogik und zentrale Vorlagen lösen alle Prüfungen aus.
Bei fehlender Evidenz gilt der volle Umfang. Bei einem technischen Fehler
des Auswahljobs bleibt die Freigabe gesperrt. Eine leere Auswahl benötigt
einen positiven Nachweis für jedes Ziel.

Die Katalog-Self-CI darf einzelne schwere Tests erst nach derselben
Gegenprobe auslassen. Dazu gehören die Abhängigkeiten über Atome, Actions,
Skripte und Fixtures. Entwürfe behalten die schnelle Stufe und lassen die
Vollfreigabe offen. Auf main und bei erzwungenem Vollumfang laufen alle
Prüfungen. ADR 0002 gilt weiter für Veröffentlichungen und ihre Digests.

## Alternativen und Folgen

Globale Pfadfilter können erforderliche Statusmeldungen unterdrücken.
Ein zusätzlicher Auswahljob für jedes Einzelimage kostet bei kleinen Builds
mehr Zeit als er einspart. Deshalb beginnt der Vergleich bei agent-job und
buchregal in den vorhandenen Jobs. Ein übersehenes Ziel sperrt die Aktivierung.
Jedes Repo lässt sich unabhängig wieder auf Vollumfang zurückstellen.
