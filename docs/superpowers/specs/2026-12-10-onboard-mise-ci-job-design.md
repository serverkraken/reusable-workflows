# Onboarding: Job für `mise run ci` in Repos ohne Sprachprofil — Design

**Datum:** 2026-12-10
**Status:** entworfen, wartet auf Soennes Freigabe (zusammen mit dem PR)
**Auslöser:** `serverkraken/werft-api`, Fahrplanpunkt „Katalog erweitern“; in flow am
Knoten `privat/werft-api` als `notes/rueckfragen-an-soenne`.

## 1. Problem

`werft-api` ist in der Planungsphase und enthält nur Dokumente. Seine Prüfung ist
die mise-Dateitask `mise-tasks/ci` (Markdown-Lint, Link-Prüfung, Whitespace, bats).
Nach den Entwicklungsgrundsätzen (§3) läuft lokal und in der CI dieselbe Datei.

Das Onboarding erkennt für ein Repo ohne Sprachmarker das Profil `generic` und
meldet: „no lint/test atom for primary_language=generic; rendered ci.yml will fall
back to secscan only“. Die gerenderte `ci.yml` besteht dann allein aus `secscan`.
`mise run ci` läuft in der CI nicht, obwohl das Atom `mise-run.yml` existiert.

Der Ausweg wäre ein von Hand ergänzter Job in der gerenderten `ci.yml`. Das macht
den Adopter im Drift-Check `modified`, und der Sweep fasst ihn nicht mehr an. Genau
das soll der Katalog vermeiden.

## 2. Ziel

Ein Repo, dessen `ci.yml` sonst nur aus `secscan` bestünde und das eine mise-Task
`ci` hat, bekommt vom Onboarding einen Job, der `mise run ci` ausführt.

## 3. Nicht-Ziele

- Repos, deren Sprache ein Lint- oder Test-Atom hat (`go`, `python`, `rust`, `helm`,
  `flutter`), bekommen den Job nicht. Dort laufen `lint-*` und `test-*`;
  `mise run ci` würde dieselben Prüfungen ein zweites Mal ausführen.
- GitOps-Profile bekommen den Job nicht. Sie haben eigene Atome.
- Kein Opt-out über `.github/onboard.yml`. Die Bash-Engine lehnt Manifeste ab, ein
  Schalter gälte also nur für eine Engine. Wer den Job nicht will, hat keine
  mise-Task namens `ci`.
- Keine Änderung am Vertrag von `mise-run.yml`.
- Andere Task-Namen als `ci`, andere Dateinamen als `mise.toml` im Wurzelverzeichnis.

## 4. Entwurf

### 4.1 Signal `mise_ci`

Ein neues, repo-weites Profilfeld `mise_ci` (Boolean), nach dem Vorbild von `iac`
und `shell`. Es wird **nur emittiert, wenn es `true` ist**. So bleibt das Profil
jedes Adopters ohne das Signal byte-identisch, und kein Lock wird ungewollt `stale`.

`mise_ci` ist `true`, wenn alle vier Bedingungen gelten:

1. Im Wurzelverzeichnis liegt eine reguläre Datei `mise.toml`.
2. Es gibt eine mise-Task `ci`, erkannt auf einem der zwei Wege:
   - eine reguläre Datei `mise-tasks/ci` (genau dieser Name, ohne Endung), oder
   - in `mise.toml` eine Zeile, die auf den regulären Ausdruck `^\[tasks\.ci\]\s*$`
     oder `^\[tasks\."ci"\]\s*$` passt.
3. Das Profil ist kein GitOps-Profil.
4. Keine Komponente des Profils hat ein Lint- oder Test-Atom. Maßgeblich ist die
   Definition, die beide Engines schon für den Hinweis „no lint/test atom … will
   fall back to secscan only“ verwenden: Ein Atom haben `go`, `python`, `rust`,
   `helm` und `flutter`; alles andere hat keines. Neben `generic` zählt damit auch
   `node` als Sprache ohne Atom. Ein Profil ohne Komponenten erfüllt die Bedingung
   ebenfalls.

Die Erkennung ist bewusst grob und in beiden Engines Zeile für Zeile gleich: kein
TOML-Parser, nur Dateiexistenz und ein Zeilenmuster. `mise-tasks/ci.sh`,
`.mise.toml`, `mise/config.toml` und Tasks in eingebundenen Dateien zählen nicht.

Bekannte Grenzen des Zeilenmusters:

- Die Tabellenform `[tasks]` mit einer Zeile `ci = "…"` darunter wird nicht erkannt.
- Eine Kopfzeile mit Kommentar dahinter (`[tasks.ci] # …`) oder mit führendem
  Leerraum wird nicht erkannt.
- Steht `[tasks.ci]` allein auf einer Zeile innerhalb eines mehrzeiligen Strings,
  wird das Signal fälschlich gesetzt.

Wer in eine dieser Grenzen läuft, legt die Task als Datei `mise-tasks/ci` an.

Symlinks zählen nicht als reguläre Datei (wie bei den vorhandenen Signalen; siehe
`check-no-symlinks.sh` und die Symlink-Fixtures).

### 4.2 Gerenderter Job

Am Ende von `docs/adopter-templates/skeletons/ci.yml.tmpl`, nach dem Block `shell`,
außerhalb der Komponenten-Schleife:

```yaml
  mise-ci:
    uses: serverkraken/reusable-workflows/.github/workflows/mise-run.yml@<pin>
    permissions:
      contents: read
    with:
      tasks: '["ci"]'
```

Kein `secrets: inherit` (das Atom nimmt keine Secrets), keine weiteren Inputs: Die
Defaults des Atoms gelten (`fetch_depth: 0`, self-hosted Runner, 30 Minuten). Das
entspricht dem einzigen bestehenden Aufrufer (`straßenfuchs-map-station-generator`).

### 4.3 Wirkung auf bestehende Adopter

- Adopter ohne das Signal: Profil und gerenderte Dateien bleiben byte-identisch.
- Adopter mit dem Signal und sauberem Lock: Der Drift-Check meldet `stale-lock`,
  der Sweep öffnet einen Re-Onboarding-PR mit dem neuen Job.
- Adopter mit Status `modified` oder `behind+modified`: bleiben unangetastet.
  `werft-api` ist seit dem Setzen von `initial-version` `modified` und braucht ein
  von Hand ausgelöstes Re-Onboarding.
- `straßenfuchs-map-station-generator` hat ein Sprachprofil und bekommt den Job
  nicht (Bedingung 4).
- Die Blöcke für `iac` und `shell` in der Vorlage bleiben unverändert. Ein Adopter
  ohne das Signal bekommt Byte für Byte dieselbe `ci.yml` wie vorher, auch in der
  Kombination ohne Atom-Sprache mit `shell` oder `iac`. Die Fixture `generic-shell`
  sichert das ab.

Risiken im Betrieb:

- Ruft ein Adopter `mise-run.yml` mit der Task `ci` schon in einer eigenen
  Workflow-Datei auf, läuft `mise run ci` zweimal. Die Concurrency-Gruppe des Atoms
  hängt am Workflow-Namen und fängt das nicht ab.
- Der self-hosted Runner muss alles installieren können, was die `mise.toml` des
  Adopters verlangt.

## 5. Tests

- **Go:** `internal/app/detect/mise_ci_test.go` nach dem Vorbild von
  `iac_shell_test.go`, je ein Fall für: Dateitask, `[tasks.ci]`, `[tasks."ci"]`,
  `mise.toml` ohne Task `ci`, Task `ci` ohne `mise.toml`, `mise-tasks/ci.sh`,
  Sprachprofil mit mise-Task `ci`, GitOps-Profil mit mise-Task `ci`.
- **Bash:** dieselben Fälle in `tests/shell/onboard-detect.bats`.
- **Fixtures:** `tests/fixtures/onboard/mise-ci-file-task/` und
  `tests/fixtures/onboard/mise-ci-toml-task/`, je mit `expected/`.
  `check-engine-parity.sh` vergleicht darüber beide Engines.
  Dritte Fixture `tests/fixtures/onboard/mise-ci-with-shell/` (mise-Task `ci` und
  Shell-Skripte): `secscan`, `shellcheck` und `mise-ci`, vor `mise-ci` genau eine Leerzeile.
  Vierte Fixture `tests/fixtures/onboard/generic-shell/` (Shell-Skripte, keine `mise.toml`):
  `ci.yml` wie vor dieser Änderung.
- **Render:** Golden für `ci.yml` mit dem Job; die bestehenden Goldens bleiben
  unverändert. Das ist der Nachweis, dass Adopter ohne das Signal nichts merken.

## 6. Doku

- `docs/operations.md`, Abschnitt zum Onboarding („What it produces“) und der
  Abschnitt zu `mise-run`.
- `README.md`, Abschnitt Onboarding.

## 7. Offene Punkte für Soenne

1. **Zuschnitt:** Der Job erscheint nur, wenn keine Komponente ein Lint- oder
   Test-Atom hat. Das schließt `node`-Repos mit mise-Task `ci` ein, weil der Katalog
   für `node` kein Atom hat; die Umsetzung übernimmt hier die bestehende Definition
   der Engines, statt eine zweite einzuführen. Soll er später auch in
   Repos mit Sprachprofil erscheinen, braucht es eine Antwort auf die doppelten
   Läufe (etwa eine eigene Task `ci:extra`).
2. **Kein Opt-out:** siehe Nicht-Ziele.
3. **Versionssprung:** neue Fähigkeit des Onboardings ohne Vertragsänderung, also
   `feat:` und ein Minor-Release.
4. **Reihenfolge der Freigabe:** Diese Spec und die Umsetzung liegen im selben PR.
   Die Regeln dieses Repos sehen die Freigabe der Spec vor der Umsetzung vor; hier
   ist beides gebündelt, damit Soenne einmal entscheidet. Wird die Spec verworfen,
   ist die Umsetzung hinfällig.
