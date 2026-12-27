# 0004 · Wiederaufnahme von Image-Releases

27.12.2026 · Accepted

## Kontext

Ein erneuter Build kann trotz unverändertem Git-Commit einen anderen
Digest ergeben. Bei buchregal baut die manuelle Wiederaufnahme API und
Frontends für die angeforderten Versionen erneut. Ein ausgefallener
Scanner allein rechtfertigt diesen Aufwand nicht. ADR 0002 bindet die
Freigabe an Commit, Prüfungen und Digest.

## Entscheidung

Ein lokales PR-Image bleibt auf seinen Build-Job beschränkt. Tests und
Scan verwenden dort dieselbe lokale Image-ID und Plattform. Ein
Release-Kandidat entsteht separat im vertrauenswürdigen Release-Lauf.
Vorhandene Quellprüfungen dürfen nur für denselben Commit und Umfang
aus einem erfolgreichen Push-Lauf des Default-Branches übernommen werden.

Der Release-Lauf hält pro Image die eindeutige Herkunft fest. Dazu zählen
Repository, Commit des aufgelösten Tags, Komponente, Version, Workflow samt
Katalog-SHA, Lauf und Versuch, Dockerfile, Kontext, Build-Ziel, relevante
öffentliche Build-Argumente, aufgelöste Basen und gewünschte Plattformen.
Geheimnisse bleiben außerhalb des Nachweises. Lässt sich eine relevante
Eingabe nicht belegen, entfällt die Wiederverwendung.

Eine Wiederaufnahme bezieht den Nachweis aus dem identifizierten
vertrauenswürdigen Lauf und prüft ihn gegen die Registry. Der Index muss
genau die erwarteten Laufzeitplattformen mit den belegten Digests enthalten.
Jede geforderte Stückliste gehört zum jeweiligen Plattform-Digest.
Geforderte Signaturen und Herkunftsnachweise müssen zur erwarteten
Identität und zum Artefakt passen. Freie Eingaben oder PR-Artefakte
genügen dafür nicht. Nach einem Scanfehler wird derselbe Kandidat nach
aktuellen Regeln auf allen geforderten Plattformen erneut geprüft.

Fehlt der unveröffentlichte Kandidat oder ist seine Herkunft unvollständig,
beginnt der Build mit allen Nachweisen neu. Ein widersprüchlicher Nachweis
sperrt die automatische Wiederaufnahme. Geänderte Eingaben für ein bereits
veröffentlichtes Image erfordern eine neue Version. Vor dem ersten
Schreibzugriff prüft die Promotion alle Komponenten und Tag-Konflikte.
Ein vorhandener Versionstag darf nur seinen bisherigen Digest bestätigen.
Nach dem Schreiben wird der Digest zurückgelesen. Nachgelagerte Tests des
veröffentlichten Images wie bei authentik-theme bleiben verbindlich.

## Alternativen und Folgen

Ein Wiederaufbau bei jedem Fehler ist einfach, kostet aber beide Builds
und erschwert den Vergleich. Allein der Versionsname würde einen
ausgetauschten Kandidaten übersehen. Der Nachweis erfordert zusätzliche
Prüfungen und eine begrenzte Aufbewahrung. Nach Ablauf ist ein neuer Build
nur für unveröffentlichte Versionen zulässig. Die Einführung beginnt
optional mit buchregal und einem zweiten Caller.
