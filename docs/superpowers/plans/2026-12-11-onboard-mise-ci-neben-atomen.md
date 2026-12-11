# Onboarding: `mise-ci` neben Atomen, Atom-Freigabe und Werte aus dem Repo – Implementierungsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Freigegeben (Soenne, 2026-12-11; Fable-Review mit Nachprüfung: freigabefähig)

**Goal:** `onboard` liest aus dem Adopter-Manifest `.github/onboard.yml` einen optionalen Block `ci` (Freigabeliste `atoms` als Pflicht, `mise_task`, `coverage_threshold`, `shell_paths`) und das Komponentenfeld `release_type`. Damit rendert `ci.yml` nur freigegebene Lint-/Test-Atome, den Job `mise-ci` mit einer repo-eigenen Task auch neben Atomen und Werte aus dem Repo statt aus `vars.SK_*`. Ein Repo ohne diese Angaben bekommt Byte für Byte dieselben Dateien wie vorher.

**Architecture:** Nur die Go-Engine liest Manifeste. `internal/manifest` validiert den Block, `internal/app/detect` überträgt ihn ins Profil (`ci`, `shell`, `release_please_type`) und entscheidet `mise_ci`; `ci.yml.tmpl` liest den Profilschlüssel `ci` und fällt ohne ihn auf den heutigen Text zurück. Die Bash-Engine bleibt unverändert und lehnt Manifeste weiter ab; das Template teilen sich beide Renderer.

**Tech Stack:** Go (Modul des Katalogs), gomplate 5.3.1, bats, jq.

**Spec:** [`docs/superpowers/specs/2026-12-11-onboard-mise-ci-neben-atomen-design.md`](../specs/2026-12-11-onboard-mise-ci-neben-atomen-design.md) (Entscheidungen Soenne 2026-12-11, Abschnitt 8; Fable-Review mit Nachprüfung „freigabefähig“).

**Bezug:** werft-api ADR 0025 „CI aus Katalog-Atomen, Zuschnitt der Katalog-PRs“ (angenommen 2026-12-11, löst ADR 0023 ab), dort „Katalog-PRs“ Punkt 1. Katalog-PR 2 und 3 sind nicht Teil dieses Plans.

**Repo:** `/Users/msoent/SourceCode/serverkraken/reusable-workflows`, Worktree `.worktrees/feat-onboard-mise-ci-neben-atomen`, Branch `feat/onboard-mise-ci-neben-atomen`, Basis `origin/main` = `57fe58f` (`ca727b0` v5.0.1 plus Onboarding-Status).

---

## Hinweise

1. **Kein Plan zur Vorgänger-Spec im Repo.** Zu `2026-12-10-onboard-mise-ci-job-design.md` (PR #490) liegt unter `docs/superpowers/plans/` kein Plan. Die Form folgt deshalb `2026-12-05-osm-extract.md`.
2. **Fixture-Pfad `.claude/` ist ignoriert.** `.gitignore:5` schließt `.claude/` aus. Die Spec nennt für `ci-gate-rust-simple/` deshalb `tools/hooks/x.sh` statt `.claude/hooks/x.sh`. Keine Fixture-Datei unter `.claude/` anlegen, auch nicht mit `git add -f`.
3. **Signatur von `classifyMiseCI`.** Spec 4.8 skizziert `ci *manifest.CI`. Der Plan übergibt `*domain.CISpec`, also genau den Wert, den auch das Template sieht; so entscheiden Erkennung und Template aus derselben Quelle. Das Verhalten ist dasselbe.
4. **Coverage-Ausgangswerte** (lokal, `ca727b0`): `internal/manifest` 92,5 %, `internal/app/detect` 96,4 %, `internal/domain` 56,9 %. `domain` bekommt nur Typen ohne Anweisungen; sein Wert ändert sich nicht. Die Pflicht „≥ 90 %“ gilt für `manifest` und `detect`, und keiner der beiden darf unter seinen Ausgangswert fallen.
5. **Flow-Sequenzen und `*`.** Der YAML-Leser lehnt `- *.sh` (Blockform) als Alias ab, nimmt aber `[*.sh]` als Skalar an (`yaml.go:312-341`). Das ist kein Sicherheitsproblem (das Muster lässt nur `[A-Za-z0-9._/*-]` zu), aber die Doku quotet immer.

---

## Entwurf

### Neue und geänderte Bezeichner

| Ort | Bezeichner | Inhalt |
|---|---|---|
| `internal/manifest/manifest.go` | `Manifest.CI *CI`, `Component.ReleaseType string`, `releaseTypes` | `nil` bzw. leer = Angabe fehlt; `releaseTypes` neben `languages` |
| `internal/manifest/ci.go` (neu) | `type CI struct { Atoms []string; MiseTask string; CoverageThreshold *int; ShellPaths []string; Line int }`, `decodeCI`, `CIAtoms` (exportiert), `miseTaskPattern`, `shellPathPattern` | Block `ci`; `Atoms` ist nie `nil`, sobald der Block existiert. Eigene Datei, weil `manifest.go` schon 875 Zeilen hat |
| `internal/domain/profile.go` | `type CISpec struct`, `Profile.CI *CISpec` | JSON `ci`, `omitempty`; `atoms` ohne `omitempty` |
| `internal/app/detect/manifest_ci.go` (neu) | `manifestRootReleaseType`, `ciSpecFrom` | Legacy `release_type=`, Profil `ci`; nicht in `service.go` (2044 Zeilen) |
| `internal/app/detect/ci_gate.go` (neu) | `componentAtoms`, `renderedAtoms`, `hasMiseTask`, `miseTaskRe` | Abbild der Template-Freigabe; Task-Erkennung für beliebige Namen |
| `internal/app/detect/ci_warnings.go` (neu) | `ciWarnings` | `declared_task_missing`, `ci_declared_unused` |
| `internal/app/detect/mise_ci.go` | `classifyMiseCI(repo, gitops, components, ci *domain.CISpec)` | ohne Block Zeile für Zeile wie heute |
| `internal/app/detect/service.go` | nur Aufrufe | `ciSpecFrom`, `ciWarnings`, `classifyMiseCI`, Legacy-Zuweisung |

`CIAtoms` ist exportiert, weil `detect` sie in einem Test an `componentAtoms` bindet (Task 7). Die beiden Muster haben keinen Nutzer außerhalb des Pakets und bleiben klein geschrieben.

### Fehlermeldungen des Manifests (wörtlich; Tests prüfen Teilstrings)

| Fall | Meldung |
|---|---|
| `ci` ohne `atoms` | `line <ci>: ci.atoms is required when ci is set` |
| unbekannter Atomname | `line <n>: ci.atoms: unknown atom "<x>" (allowed: lint-go, test-go, …)` |
| doppelter Atomname | `line <n>: ci.atoms lists "<x>" twice` |
| `mise_task` gegen Muster | `line <n>: ci.mise_task must match ^[A-Za-z0-9:_][A-Za-z0-9:_-]*$, got "<x>"` |
| Schwelle außerhalb 0–100 | `line <n>: ci.coverage_threshold must be between 0 and 100, got <x>` |
| `shell_paths: []` | `line <n>: ci.shell_paths must not be empty when set` |
| Pfad mit führendem `/` oder `..`-Segment | `line <n>: ci.shell_paths entry must stay inside the repository, got "<x>"` |
| Pfad gegen Zeichensatz | `line <n>: ci.shell_paths entry must match ^[A-Za-z0-9._/*-]+$, got "<x>"` |
| `release_type` unbekannt | `line <n>: release_type must be one of [simple go python rust helm node dart], got "<x>"` |

Leerer Block, Nicht-Liste, unbekannter Unterschlüssel und unquotiertes `- *.sh` melden die vorhandenen Helfer (`key "ci" has no value`, `expected a list`, `unknown key "…"`, `anchors, aliases and tags are not supported`).

### Warnungen (Profil `warnings[]`)

| Code | Bedingung | `path` |
|---|---|---|
| `declared_task_missing` | `ci.mise_task` gesetzt und `hasMiseTask` falsch | `mise.toml`, wenn die Datei fehlt; sonst `mise-tasks/<name mit / statt :>` |
| `ci_declared_unused` | je freigegebenes Atom ohne passende Komponente (`lint-shell`: ohne Shell-Signal nach `shell_paths`); `shell_paths` ohne `lint-shell`; `coverage_threshold` ohne gerendertes `test-*` | `.github/onboard.yml` |

### Dateien

| Datei | Task |
|---|---|
| `internal/manifest/ci.go` (neu), `internal/manifest/manifest.go`, `internal/manifest/manifest_test.go` | 1, 2 |
| `internal/domain/profile.go`, `internal/domain/profile_test.go` (neu) | 3 |
| `docs/adopter-templates/skeletons/ci.yml.tmpl`, `tests/shell/onboard-render.bats` | 4, 9 |
| `internal/app/detect/manifest_ci.go` (neu), `internal/app/detect/service.go`, `internal/app/detect/service_test.go` | 5, 6, 7, 8 |
| `internal/app/detect/ci_gate.go`, `…/ci_gate_test.go`, `…/mise_ci.go`, `…/mise_ci_test.go` | 7 |
| `internal/app/detect/ci_warnings.go`, `…/ci_warnings_test.go` | 8 |
| `tests/fixtures/onboard/ci-gate-{go-mise-task,rust-simple,empty}/` | 9 |
| `docs/operations.md`, `README.md` | 10 |

Nicht angefasst: `scripts/` (Bash-Engine), `tests/conventions/check-engine-parity.sh`, `.github/workflows/`, `docs/contracts.md`, alle bestehenden `expected/`-Bäume und `tests/shell/golden/`.

---

## Global Constraints

- **Byte-Identität:** Kein bestehendes `tests/fixtures/onboard/*/expected/` und keine Datei unter `tests/shell/golden/` ändert sich. Nach jeder Task, die Template oder Detect berührt: `git -C <worktree> status --short tests/fixtures tests/shell/golden | grep -v ci-gate-` ist leer.
- **Bash-Engine unverändert:** keine Änderung unter `scripts/`. `classify_mise_ci_signal` und `emit_profile_json` bleiben, wie sie sind.
- **Ohne Block wie heute:** Jede neue Verzweigung in Go und Template hat einen Pfad „Block fehlt“, der den heutigen Code bzw. Text unverändert erreicht. `miseTaskRe("ci")` muss exakt das heutige `miseTaskCIRe` ergeben (Test in Task 7).
- **Tests mit Biss:** Jeder neue Test wird vor der Umsetzung rot gesehen (bei neuen Typen zählt der Kompilierfehler als rot). Go-Tests sind tabellengetrieben und unabhängig von der Reihenfolge (`go test -shuffle=on`). bats-Tests prüfen das Verhalten mit `grep` auf die gerenderte Datei, nicht nur über Goldens.
- **Gates aus `AGENTS.md`** gelten für jede Datei: actionlint, yamllint, Shell- und Python-Gates in `tests/conventions/`, bats, `go vet`, golangci-lint, Coverage (Hinweis 4). `.yamllint.yml:16-17` ignoriert `tests/fixtures/`; die Manifeste der neuen Fixtures prüft also nicht yamllint, sondern der Manifest-Parser beim Rendern der Goldens.
- **`UPDATE_GOLDEN` ist verboten**, außer in Task 9 Step 3 mit Filter auf die drei neuen Fixtures. Ein Golden-Test, der in Task 4 oder 7 rot wird, zeigt einen Fehler in der Umsetzung, kein veraltetes Golden.
- **`grep` statt `rg` in bats:** Der CI-Runner hat kein ripgrep (`onboard-render.bats:283`). Lokal in der Shell gilt dagegen `rg`/`fd` statt `grep`/`find` (Hook), nie `rg -rn`.
- **Arbeitsweise:** Alle Tasks laufen **nacheinander in einem Worktree** (`<worktree>` = `/Users/msoent/SourceCode/serverkraken/reusable-workflows/.worktrees/feat-onboard-mise-ci-neben-atomen`) auf dem Branch `feat/onboard-mise-ci-neben-atomen` (Entscheidung des Steuernden, 2026-12-11). Kein `wb repo start`, keine weiteren Worktrees. Die Wellen unten sagen nur, welche Tasks voneinander unabhängig sind.
- **Commits:** zuerst `git -C <worktree> add <alle Pfade aus „Files“ der Task>` (neue **und** geänderte Dateien, gezielt, nie `git add -A`), dann in **einem** Shell-Aufruf `cd <worktree> && wb repo commit <typ> -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" <Betreff ohne Präfix>`. Kein `-m` (gibt es nicht), kein `-a`. `wb` setzt daraus `typ(onboard): Betreff`. Vor dem Commit zeigt `git -C <worktree> diff --cached --stat` genau die Dateien der Task. Push nur mit `wb repo push` ohne Argumente.
- **Commit-Typen:** Conventional Commits mit deutschem Betreff, Scope `onboard` (wie `ca727b0`). `docs` für Spec, Plan und Doku, `feat` für Verhalten, `test` für reine Fixtures. Kein `feat!`: Das Manifest bekommt nur optionale Schlüssel, kein Atom-Vertrag ändert sich.
- **Release:** nie von Hand taggen, `CHANGELOG.md` nicht anfassen. Nach dem Merge öffnet release-please den Release-PR (erwartet 5.1.0); Warten und Mergen ausschließlich mit dem Skill `pr-waechter`, gemergt wird nur auf Soennes Wort.
- **Reviews:** Plan und Branch prüft ein starkes Modell in frischem Kontext. Weil ADR 0025 (werft-api) betroffen ist, ist das für den Branch Fable über `agent-job run "Review PR #<n>: …" --repo serverkraken/reusable-workflows --ref feat/onboard-mise-ci-neben-atomen --model fable --effort high --budget <Betrag>`. Der PR bleibt bis dahin Entwurf.

## Review Focus

1. **Byte-Identität bestehender Adopter:** Ein Profil ohne `ci` rendert jede bestehende Fixture und jedes Bash-Golden unverändert. → Tasks 4, 6, 7, 11; Nachweis `git status` auf `expected/` und `tests/shell/golden/`, `check-engine-parity.sh`.
2. **Fail-closed-Freigabe:** `ci` ohne `atoms` ist ein Fehler, `atoms: []` rendert kein Lint-/Test-Atom und kein `shellcheck`. → Task 1 (`ci without atoms`), Task 4 (`ci atoms [] drops lint, test and shellcheck`), Task 9 (`ci-gate-empty`).
3. **Trenner vor `mise-ci`:** genau eine Leerzeile, auch wenn ein Komponenten-Job davor steht. → Task 4 (`separator after a component job`), Task 9 (Leerzeilentest über alle `mise-ci`-Fixtures).
4. **Injection über Manifestwerte:** `mise_task` und `shell_paths` landen in `ci.yml`; nur die Muster aus Spec 4.3/4.4 kommen durch. → Task 1 (Fälle mit Leerzeichen, `"`, `:`, `..`, `/`).
5. **Release-Typ dauerhaft und konsistent:** `release_type: simple` an einer Rust-Komponente ergibt Profil `simple`, Legacy `release_type=simple`, die Atome bleiben Rust. → Task 5, Task 9 (`ci-gate-rust-simple`).

---

## PR-Schnitt und Reihenfolge

| PR | Branch | Inhalt | Commit-Typen | Release |
|---|---|---|---|---|
| 1 | `feat/onboard-mise-ci-neben-atomen` | Tasks 0–11 | `docs`, `feat`, `test` | minor (5.1.0) |

Ein PR wie bei #490: Spec und Umsetzung gehören zusammen (Spec, Frage 9).

Ausgeführt wird in der Reihenfolge 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, alles im selben Worktree. Die Wellen sind nur ein Hinweis, welche Tasks sich nicht berühren; sie laufen nicht parallel.

| Welle | Tasks | voneinander unabhängig? | braucht |
|---|---|---|---|
| A | 0 | – | – |
| B | 1, 3, 4, 10 | ja, getrennte Dateien | A |
| C | 2 | – | 1 (gleiche Datei) |
| D | 5 → 6 → 7 | nein, Paket `detect` | 2, 3 |
| E | 8, 9 | ja, getrennte Dateien | 8: 7 · 9: 4 und 7 |
| F | 11 | – | alle |

Modelle: haiku 10 (Tasks 0, 1, 2, 3, 5, 6, 8, 9, 10, 11), sonnet 2 (Tasks 4 und 7, Begründung dort), opus 0.

---

### Task 0: Spec und Plan committen

**Modell:** haiku

**Files:**
- Add: `docs/superpowers/specs/2026-12-11-onboard-mise-ci-neben-atomen-design.md` (liegt uncommittet im Worktree)
- Add: `docs/superpowers/plans/2026-12-11-onboard-mise-ci-neben-atomen.md` (diese Datei)

- [ ] **Step 1:** `git -C <worktree> status --short` zeigt genau diese zwei neuen Dateien.
- [ ] **Step 2:** `git -C <worktree> add docs/superpowers/specs/2026-12-11-onboard-mise-ci-neben-atomen-design.md docs/superpowers/plans/2026-12-11-onboard-mise-ci-neben-atomen.md`, dann `wb repo commit docs -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" Spec und Plan für mise-ci neben Atomen`.
- [ ] **Step 3:** Beide Dateien mit `flow_sync_file` am Knoten des Katalogs spiegeln (Typ `spec` bzw. `plan`). Ist flow-next nicht erreichbar: das sagen und über den Skill `flow-outbox-befuellen` ablegen.

---

### Task 1: Manifest – Block `ci` lesen und prüfen

**Modell:** haiku · Welle B

**Files:**
- Create: `internal/manifest/ci.go`
- Modify: `internal/manifest/manifest.go` (nur `allowKeys` in `decode`, Feld `CI`, Aufruf von `decodeCI`)
- Test: `internal/manifest/manifest_test.go`

**Interfaces:**
- Produces: `type CI`, `Manifest.CI`, exportiert `CIAtoms []string`; paketintern `decodeCI`, `miseTaskPattern`, `shellPathPattern` (Tabelle „Entwurf“).

- [ ] **Step 1: Tests schreiben.** In die Map von `TestParseManifestRejects` (`manifest_test.go:70`) diese Fälle aufnehmen (`…` steht für `schema: 1\nci:\n`):

| Name | `src` | erwarteter Teilstring |
|---|---|---|
| `ci empty block` | `schema: 1\nci:\n` | `line 2: key "ci" has no value` |
| `ci without atoms` | `…  mise_task: ci-eigen\n` | `line 2: ci.atoms is required when ci is set` |
| `ci unknown key` | `…  atoms: []\n  shellcheck_version: 0.12.0\n` | `line 4: unknown key "shellcheck_version"` |
| `ci unknown atom` | `…  atoms: [lint-node]\n` | `line 3: ci.atoms: unknown atom "lint-node"` |
| `ci duplicate atom` | `…  atoms: [lint-go, lint-go]\n` | `line 3: ci.atoms lists "lint-go" twice` |
| `ci atoms scalar` | `…  atoms: lint-go\n` | `line 3: expected a list` |
| `ci mise_task space` | `…  atoms: []\n  mise_task: 'ci eigen'\n` | `line 4: ci.mise_task must match` |
| `ci mise_task quote` | `…  atoms: []\n  mise_task: a"b\n` | `line 4: ci.mise_task must match` |
| `ci coverage 101` | `…  atoms: []\n  coverage_threshold: 101\n` | `line 4: ci.coverage_threshold must be between 0 and 100, got 101` |
| `ci coverage negative` | dasselbe mit `-1` | `line 4: ci.coverage_threshold must be between 0 and 100, got -1` |
| `ci coverage word` | dasselbe mit `achtzig` | `line 4: expected an integer, got "achtzig"` |
| `ci shell_paths empty` | `…  atoms: []\n  shell_paths: []\n` | `line 4: ci.shell_paths must not be empty when set` |
| `ci shell_path dotdot` | `…  atoms: []\n  shell_paths:\n    - "a/../../x"\n` | `line 5: ci.shell_paths entry must stay inside the repository` |
| `ci shell_path absolute` | dasselbe mit `"/etc/*.sh"` | `line 5: ci.shell_paths entry must stay inside the repository` |
| `ci shell_path colon` | dasselbe mit `":(glob)*.sh"` | `line 5: ci.shell_paths entry must match` |
| `ci shell_path unquoted star` | `…  atoms: []\n  shell_paths:\n    - *.sh\n` | `line 5: anchors, aliases and tags are not supported` |
| `ci atom empty string` | `…  atoms: [""]\n` | `line 3: expected a non-empty string` |
| `ci mise_task list` | `…  atoms: []\n  mise_task: [a]\n` | `line 4: expected a non-empty string` |
| `ci shell_paths scalar` | `…  atoms: []\n  shell_paths: "*.sh"\n` | `line 4: expected a list` |

**Schutztests:** `ci empty block` und `ci shell_path unquoted star` scheitern schon im YAML-Leser und sind vor der Umsetzung grün. Sie sichern, dass die Umsetzung diese Absagen nicht aufweicht; in Step 2 werden sie nicht als rot erwartet. Die drei letzten Zeilen decken die übrigen Fehlerzweige von `decodeCI` ab (Coverage ≥ 92,5 %).

Dazu `TestParseManifestCI` (neu, tabellengetrieben; je Zeile `Parse` ohne Fehler und Prüfung der Felder):

| Fall | `src` | erwartet |
|---|---|---|
| voller Block | `…  atoms: [lint-rust, test-rust, lint-shell]\n  mise_task: ci-eigen\n  coverage_threshold: 85\n  shell_paths:\n    - "mise-tasks/*"\n    - "tools/hooks/*.sh"\n` | `Atoms` = drei Namen in dieser Reihenfolge, `MiseTask` = `ci-eigen`, `*CoverageThreshold` = 85, `ShellPaths` = zwei Einträge, `CI.Line` = 2 |
| leere Freigabe | `…  atoms: []\n` | `CI != nil`, `Atoms != nil`, `len(Atoms) == 0`, `CoverageThreshold == nil`, `ShellPaths == nil` |
| Schwelle 0 | `…  atoms: []\n  coverage_threshold: 0\n` | `CoverageThreshold != nil && *CoverageThreshold == 0` |
| Task mit Doppelpunkt | `…  atoms: []\n  mise_task: ci:eigen\n` | `MiseTask` = `ci:eigen` |
| gequoteter Stern | `…  atoms: []\n  shell_paths:\n    - "*.sh"\n` | `ShellPaths` = `[*.sh]` |
| alle zehn Atome | `…  atoms: [lint-go, test-go, lint-python, test-python, lint-rust, test-rust, lint-helm, lint-flutter, test-flutter, lint-shell]\n` | `len(Atoms) == 10` |
| Block fehlt | `schema: 1\n` | `CI == nil` |

- [ ] **Step 2:** `cd <worktree> && go test ./internal/manifest/ -run 'TestParseManifestRejects|TestParseManifestCI'` → rot (`m.CI` undefiniert, Kompilierfehler).
- [ ] **Step 3: Umsetzen.**
  - In `manifest.go`: `ci` in `allowKeys` von `decode` (`:249`), Feld `CI *CI` in `Manifest` (`:18-24`), Aufruf `decodeCI` in `decode` nach `gitops`.
  - Neue Datei `internal/manifest/ci.go` mit Typ `CI` (deutscher Kommentar: Block optional, `Atoms` Pflicht und nie `nil`, Verweis auf Spec 4.1–4.4), `CIAtoms = []string{"lint-go", "test-go", "lint-python", "test-python", "lint-rust", "test-rust", "lint-helm", "lint-flutter", "test-flutter", "lint-shell"}`, den Konstanten `miseTaskPattern` = `^[A-Za-z0-9:_][A-Za-z0-9:_-]*$` (Kommentar: dasselbe Muster erzwingt `mise-run.yml`, `docs/operations.md:1302`) und `shellPathPattern` = `^[A-Za-z0-9._/*-]+$` (Kommentar: kein `:` wegen Git-Pathspec-Magie, `lint-shell.yml:197-205`; kein Quote und kein Leerraum wegen `paths: |-`), dazu `miseTaskRe`, `shellPathRe` und `decodeCI`.
  - `decodeCI(n *Node) (*CI, error)`: `allowKeys(n, "atoms", "mise_task", "coverage_threshold", "shell_paths")`; `atoms` fehlt → Meldung mit `n.Line`; `seqValue`, je Eintrag `stringValue`, Prüfung gegen `CIAtoms`, Duplikate über `map[string]bool`; `Atoms` mit `[]string{}` beginnen. `mise_task` über `optionalString` plus Muster. `coverage_threshold` über `intValue` plus Bereich. `shell_paths`: `seqValue`, leer → Fehler; je Eintrag zuerst führendes `/` oder ein Segment `..` (`strings.Split(p, "/")`) → „stay inside“, dann Zeichensatz → „must match“. Zeilen: `n.Map[key].Line` bzw. `item.Line`.
- [ ] **Step 4:** `go test ./internal/manifest/` grün, `go vet ./internal/manifest/`, `go test -cover ./internal/manifest/` ≥ 92,5 %.
- [ ] **Step 5:** `git -C <worktree> add internal/manifest/ci.go internal/manifest/manifest.go internal/manifest/manifest_test.go`, dann `wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" Block ci im Adopter-Manifest lesen und prüfen`.

---

### Task 2: Manifest – Komponentenfeld `release_type`

**Modell:** haiku · Welle C, nach Task 1 (gleiche Datei)

**Files:**
- Modify: `internal/manifest/manifest.go`
- Test: `internal/manifest/manifest_test.go`

- [ ] **Step 1: Tests schreiben.** In `TestParseManifestRejects`: `release_type maven` mit `schema: 1\ncomponents:\n  - path: .\n    release_type: maven\n` → `line 4: release_type must be one of`. Neuer Test `TestParseManifestReleaseType` (tabellengetrieben): Jeder der Werte `simple`, `go`, `python`, `rust`, `helm`, `node`, `dart` an `- path: .` mit `language: rust` wird angenommen und steht in `m.Components[0].ReleaseType`; ohne Feld ist `ReleaseType == ""`.
- [ ] **Step 2:** `go test ./internal/manifest/ -run 'TestParseManifestRejects|TestParseManifestReleaseType'` → rot.
- [ ] **Step 3: Umsetzen.** `releaseTypes = []string{"simple", "go", "python", "rust", "helm", "node", "dart"}` neben `languages`, Kommentar: „Bildmenge von `releasePleaseType` in `internal/app/detect/service.go:1907-1916`; wer eine ändert, ändert beide.“ `"release_type"` in die Schlüsselliste von `decodeComponent` (`:449`), Feld `ReleaseType string` in `Component`, Prüfung nach `language` mit `optionalString` und `contains`.
- [ ] **Step 4:** `go test ./internal/manifest/` grün, Coverage ≥ 92,5 %.
- [ ] **Step 5:** `git -C <worktree> add internal/manifest/manifest.go internal/manifest/manifest_test.go`, dann `wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" Komponentenfeld release_type im Manifest`.

---

### Task 3: Profil – Schlüssel `ci`

**Modell:** haiku · Welle B, unabhängig von Tasks 1, 4, 10

**Files:**
- Modify: `internal/domain/profile.go`
- Create: `internal/domain/profile_test.go`

- [ ] **Step 1: Tests schreiben** (`TestProfileCIJSON`, tabellengetrieben; `json.Marshal` eines `Profile`, Prüfung über `map[string]json.RawMessage`):

| Fall | Profil | erwartet |
|---|---|---|
| ohne Block | `Profile{}` | Schlüssel `ci` fehlt |
| leere Freigabe | `CI: &CISpec{Atoms: []string{}}` | `ci` ist genau `{"atoms":[]}` |
| Schwelle 0 und Task | `CI: &CISpec{Atoms: []string{"test-go"}, MiseTask: "ci-eigen", CoverageThreshold: &zero}` mit `zero := 0` im Test (einen `ptr`-Helfer gibt es in `internal/` nicht; keinen anlegen) | `{"atoms":["test-go"],"mise_task":"ci-eigen","coverage_threshold":0}` |

- [ ] **Step 2:** `go test ./internal/domain/ -run TestProfileCIJSON` → rot (Kompilierfehler `CISpec`).
- [ ] **Step 3: Umsetzen.** In `Profile` nach `MiseCI`: `CI *CISpec` mit Tag `json:"ci,omitempty"`. Typ wie Spec 4.6 (`Atoms []string` mit `json:"atoms"`, `MiseTask string` mit `json:"mise_task,omitempty"`, `CoverageThreshold *int` mit `json:"coverage_threshold,omitempty"`), Kommentar: nur emittiert, wenn das Manifest den Block hat; `Atoms` nie `nil`; Zeiger, weil 0 gültig ist; `shell_paths` lebt in `Shell`, `release_type` in `Component.ReleasePleaseType`.
- [ ] **Step 4:** `go test ./internal/domain/` grün, `go vet ./internal/domain/`.
- [ ] **Step 5:** `git -C <worktree> add internal/domain/profile.go internal/domain/profile_test.go`, dann `wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" Profilschlüssel ci`.

---

### Task 4: Template `ci.yml.tmpl` – Freigabe, Werte, `mise_task`, Trenner

**Modell:** sonnet · Welle B, unabhängig von Tasks 1, 3, 10. **Begründung für sonnet:** zehn bedingte Blöcke mit gomplate-Whitespace-Steuerung (`{{-`/`-}}`); ein falsch gesetzter Trimmer verschiebt die Ausgabe jedes bestehenden Adopters um eine Zeile, und das zeigen erst rund 40 Goldens.

**Files:**
- Modify: `docs/adopter-templates/skeletons/ci.yml.tmpl`
- Test: `tests/shell/onboard-render.bats` (neuer Abschnitt `# ---- ci-Block: Freigabe, Werte, mise_task (Spec 2026-12-11) ----` am Dateiende)

Die Tests rendern über `render_ci_for_profile` (`onboard-render.bats:394-403`) mit Hand-Profilen und brauchen keine Go-Erkennung. Basis ist das Rust-Profil aus `ci.yml renders lint+test jobs for a single rust component` (`:506-517`), ergänzt um die genannten Schlüssel.

- [ ] **Step 1: Tests schreiben** (je Zeile ein `@test`, Prüfung mit `grep` auf `$rendered`):

| Test | zusätzliche Profilschlüssel | erwartet |
|---|---|---|
| `ci atoms [] drops lint, test and shellcheck` | `"ci":{"atoms":[]}`, `"shell":{"paths":["scripts/**/*.sh"]}`, `"mise_ci":true` | kein `^  lint-rust-root:$`, kein `^  test-rust-root:$`, kein `^  shellcheck:$`; `tasks: '["ci"]'` vorhanden |
| `ci atoms gate each job separately` | `"ci":{"atoms":["lint-rust"]}` | `^  lint-rust-root:$` vorhanden, `^  test-rust-root:$` fehlt |
| `ci coverage_threshold renders a literal` | `"ci":{"atoms":["lint-rust","test-rust"],"coverage_threshold":85}` | `^      coverage_threshold: 85$`; kein `SK_COVERAGE_THRESHOLD`; die Zeilen `rust_toolchain: ${{ vars.SK_RUST_TOOLCHAIN \|\| '' }}` und `cargo_llvm_cov_version: ${{ vars.SK_CARGO_LLVM_COV_VERSION \|\| '0.9.1' }}` unverändert |
| `ci coverage_threshold 0 is kept` | dasselbe mit `0` | `^      coverage_threshold: 0$` |
| `ci mise_task names the task` | `"ci":{"atoms":[],"mise_task":"ci-eigen"}`, `"mise_ci":true` | `tasks: '["ci-eigen"]'` |
| `separator after a component job` | `"ci":{"atoms":["test-rust"],"mise_task":"ci-eigen"}`, `"mise_ci":true` | Zeile vor `^  mise-ci:$` leer, die Zeile davor `    secrets: inherit` |
| `separator without ci block, component plus mise_ci` | nur `"mise_ci":true` (heute nicht erreichbar, belegt die `$sep`-Korrektur) | wie oben |
| `ci lint-shell releases shellcheck` | `"ci":{"atoms":["lint-shell"]}`, `"shell":{"paths":["mise-tasks/*"]}` | `^  shellcheck:$` vorhanden, darunter `^        mise-tasks/\*$`; `shellcheck_version: ${{ vars.SK_SHELLCHECK_VERSION \|\| '' }}` unverändert |
| `ci gate keeps helm-publish-dryrun` | Helm-Komponente `path: charts/app`, `"manifest_sha256":"x"`, `"ci":{"atoms":[]}`, `"mise_ci":true` (Profil aus dem bestehenden Helm-Subdir-Test übernehmen) | kein `^  lint-helm-charts-app:$`, `^  helm-publish-dryrun-charts-app:$` vorhanden; Zeile vor `^  mise-ci:$` leer, die Zeile davor `    secrets: inherit` (belegt das `$sep` des ungegateten Jobs) |
| `no ci block renders mise-ci task ci` | kein `ci`, `"mise_ci":true`, Komponente `generic` | `tasks: '["ci"]'` (Schutztest) |

- [ ] **Step 2:** `bats -f 'ci atoms|ci coverage|ci mise_task|separator|ci lint-shell|ci gate|no ci block' tests/shell/onboard-render.bats` → alle Tests mit `ci`-Schlüssel und beide Trenner-Tests rot; der Schutztest ist schon grün.
- [ ] **Step 3: Umsetzen** (Spec 4.7):
  - Kopf nach `{{- $pin := .pin -}}`: `{{- $ci := dict -}}`, `{{- if index .profile "ci" }}{{ $ci = .profile.ci }}{{ end -}}`, `{{- $gated := has $ci "atoms" -}}`. Kopfkommentar (`:12-14`) ergänzen: „Manifestwerte (`ci.*` im Profil) werden als Literal gerendert und schlagen `vars.SK_*`; ohne Block bleibt der Ausdruck unverändert.“ Der Kommentar zu `$sep` (`:17-21`) nennt künftig „jeder Job nach secscan“.
  - Jeder Lint-/Test-Job im Sprachzweig bekommt eine eigene Klammer direkt unter dem Sprach-`if`: `{{- if or (not $gated) (has $ci.atoms "lint-go") }}{{ $sep = "\n\n" }}` … `    secrets: inherit` `{{- end }}`. Atomnamen: `lint-go`, `test-go`, `lint-python`, `test-python`, `lint-rust`, `test-rust`, `lint-helm` (in beiden Helm-Zweigen, nur der `lint-helm`-Job), `lint-flutter`, `test-flutter`. `helm-publish-dryrun-*` und die drei GitOps-Jobs (`kube-validate`, `kube-lint`, `secret-scan`) bleiben ungegatet, setzen aber ebenfalls den Trenner, und zwar als eigene Zeile `{{- $sep = "\n\n" }}` direkt vor der Zeile mit der Job-ID (der Trimmer links schluckt den vorigen Zeilenumbruch, die Zeile selbst gibt nichts aus).
  - Shell-Block (`:243`): `{{- if and (index .profile "shell") (or (not $gated) (has $ci.atoms "lint-shell")) }}{{ $sep = "\n\n" }}`.
  - Schwelle in `test-go`, `test-python`, `test-rust`, `test-flutter`: ``coverage_threshold: {{ if has $ci "coverage_threshold" }}{{ $ci.coverage_threshold }}{{ else }}{{`${{ fromJSON(vars.SK_COVERAGE_THRESHOLD || '80') }}`}}{{ end }}``.
  - `mise-ci` (`:264`): `tasks: '["{{ index $ci "mise_task" | default "ci" }}"]'`.
  - `$ci.atoms` nur hinter `or (not $gated)` bzw. `and` auswerten: gomplate meldet fehlende Map-Schlüssel als Fehler (`internal/adapters/gomplate/gomplate.go:28`), `and`/`or` werten kurzschließend aus.
- [ ] **Step 4: Prüfen** (ohne `UPDATE_GOLDEN`; ein rotes bestehendes Golden heißt: Template falsch).
  - `bats tests/shell/onboard-render.bats` vollständig grün (alle bestehenden Goldens unverändert).
  - `bats tests/shell/template-defaults.bats` grün.
  - `git -C <worktree> status --short tests/fixtures tests/shell/golden` leer.
  - `python3 tests/conventions/check-template-scalar-quoting.py`, `bash tests/conventions/check-rendered-goldens.sh`, `bash tests/conventions/check-engine-parity.sh` grün.
- [ ] **Step 5:** `git -C <worktree> add docs/adopter-templates/skeletons/ci.yml.tmpl tests/shell/onboard-render.bats`, dann `wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" Atom-Freigabe, Werte und mise_task im ci.yml-Template`.

---

### Task 5: Detect – `release_type` in Komponente und Legacy-Ausgabe

**Modell:** haiku · Welle D, nach Task 2

**Files:**
- Create: `internal/app/detect/manifest_ci.go`
- Modify: `internal/app/detect/service.go`
- Test: `internal/app/detect/service_test.go`

- [ ] **Step 1: Tests schreiben** (`TestReleaseTypeFromManifest`, tabellengetrieben; Repo über den Helfer `miseRepo` aus `mise_ci_test.go` mit `Cargo.toml` = `[package]\nname = "x"\nversion = "0.1.0"\n` und `.github/onboard.yml`; `Detect` mit `Request{RepoPath: repo, LanguageOverride: <ov>}`):

| Fall | Manifest-Komponenten | Override | `PrimaryLanguage` (Wurzel) | `ReleasePleaseType` | `Legacy.ReleaseType` |
|---|---|---|---|---|---|
| Feld setzt Typ | `path: .`, `language: rust`, `release_type: simple` | – | `rust` | `simple` | `simple` |
| Override schlägt Feld | dasselbe | `go` | `rust` | `go` | `go` |
| ohne Feld wie heute | `path: .`, `language: rust` | – | `rust` | `rust` | `rust` |
| nur Unterkomponente | Wurzel `language: rust` ohne Feld, dazu `path: sub`, `language: go`, `release_type: simple` (Datei `sub/go.mod`) | – | `rust` | Wurzel `rust`, `sub` `simple` | `rust` (nur die Wurzel zählt) |

- [ ] **Step 2:** `go test ./internal/app/detect/ -run TestReleaseTypeFromManifest` → rot.
- [ ] **Step 3: Umsetzen.**
  - `componentsFromManifest` (`service.go:535-546`): nach dem Literal `if mc.ReleaseType != "" { c.ReleasePleaseType = mc.ReleaseType }`, Kommentar: Spec 4.5, Sprache und Atome bleiben, nur release-please ändert sich. Der Override-Block (`:293-310`) läuft danach und schlägt das Feld weiterhin.
  - Neue Datei `internal/app/detect/manifest_ci.go` mit `manifestRootReleaseType(man *manifest.Manifest, manifestComponents bool) string` (gleiche Form wie `manifestRootLanguage`, `service.go:354-364`). In `Detect` vor dem `return`: `releaseType := releasePleaseType(legacyLanguage)`; ist `req.LanguageOverride` leer oder `auto` und `manifestRootReleaseType(...)` nicht leer, gilt dieser Wert. Kommentar mit Verweis auf `service.go:269-292` (dieselbe Abweichung wie beim Override; Hinweis der Nachprüfung zur Spec).
- [ ] **Step 4:** `go test ./internal/app/detect/` grün, Coverage ≥ 96,4 %.
- [ ] **Step 5:** `git -C <worktree> add internal/app/detect/manifest_ci.go internal/app/detect/service.go internal/app/detect/service_test.go`, dann `wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" release_type aus dem Manifest in Profil und Legacy-Ausgabe`.

---

### Task 6: Detect – Profil `ci` und `shell_paths`

**Modell:** haiku · Welle D, nach Tasks 1, 3 und 5

**Files:**
- Modify: `internal/app/detect/manifest_ci.go`, `internal/app/detect/service.go`
- Test: `internal/app/detect/service_test.go`

- [ ] **Step 1: Tests schreiben** (`TestCIBlockInProfile`; `json.Marshal(res.Profile)` in `map[string]json.RawMessage`; vor jedem Zugriff auf `res.Profile.Shell.Paths` mit `t.Fatal` prüfen, dass `res.Profile.Shell != nil`, damit „rot“ ein Testfehler ist und keine Panik):

| Fall | Repo | erwartet |
|---|---|---|
| ohne Manifest | nur `go.mod` | Schlüssel `ci` fehlt |
| Manifest ohne `ci` | `go.mod`, Manifest `schema: 1\ncomponents:\n  - path: .\n` | Schlüssel `ci` fehlt |
| leere Freigabe | `Cargo.toml`, Manifest `schema: 1\nci:\n  atoms: []\n` | `ci` = `{"atoms":[]}` |
| alle Werte | Manifest mit `atoms: [test-rust]`, `mise_task: ci-eigen`, `coverage_threshold: 85` | `ci` = `{"atoms":["test-rust"],"mise_task":"ci-eigen","coverage_threshold":85}` |
| `shell_paths` ohne `.sh` | `Cargo.toml`, Manifest mit `atoms: [lint-shell]`, `shell_paths: ["mise-tasks/*"]` | `res.Profile.Shell.Paths` = `[mise-tasks/*]` |
| `shell_paths` ersetzt Erkennung | zusätzlich `tools/hooks/x.sh`, `shell_paths: ["mise-tasks/*", "tools/hooks/*.sh"]` | `Shell.Paths` = genau diese zwei in dieser Reihenfolge (nicht `tools/**/*.sh`) |
| Erkennung ohne `shell_paths` | `tools/hooks/x.sh`, Manifest `atoms: []` | `Shell.Paths` = `[tools/**/*.sh]` |

- [ ] **Step 2:** `go test ./internal/app/detect/ -run TestCIBlockInProfile` → rot.
- [ ] **Step 3: Umsetzen.** Neue Funktion in `manifest_ci.go`: `ciSpecFrom(man *manifest.Manifest, hasManifest bool) *domain.CISpec` (`nil` ohne Manifest oder Block; kopiert `Atoms` mit `append([]string{}, …)`, `MiseTask`, `CoverageThreshold`). In `Detect` vor dem Profil-Literal `ciSpec := ciSpecFrom(man, hasManifest)`, im Literal `CI: ciSpec`. Nach dem Literal: `if ciSpec != nil && len(man.CI.ShellPaths) > 0 { profile.Shell = &domain.ShellSignal{Paths: append([]string{}, man.CI.ShellPaths...)} }`, Kommentar: Spec 4.4, ersetzt die Erkennung, auch ohne `.sh`-Datei. `classifyMiseCI` bleibt in dieser Task unverändert.
- [ ] **Step 4:** `go test ./internal/app/detect/` grün; `git -C <worktree> status --short tests/fixtures` leer.
- [ ] **Step 5:** `git -C <worktree> add internal/app/detect/manifest_ci.go internal/app/detect/service.go internal/app/detect/service_test.go`, dann `wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" ci-Block und shell_paths ins Profil übernehmen`.

---

### Task 7: Detect – `mise_ci` mit Freigabe und eigener Task

**Modell:** sonnet · Welle D, nach Task 6. **Begründung für sonnet:** `classifyMiseCI` hat einen Bash-Zwilling, und das Paritäts-Gate vergleicht jede Fixture ohne Manifest. Der Pfad ohne Block muss exakt gleich bleiben, und der Regex-Bau für beliebige Task-Namen muss für `ci` dasselbe Muster ergeben wie heute.

**Files:**
- Create: `internal/app/detect/ci_gate.go`, `internal/app/detect/ci_gate_test.go`
- Modify: `internal/app/detect/mise_ci.go`, `internal/app/detect/service.go` (nur der Aufruf `:235`)
- Test: `internal/app/detect/mise_ci_test.go`

**Interfaces:**
- `componentAtoms map[string][]string`: `go` → `lint-go`, `test-go`; `python` → `lint-python`, `test-python`; `rust` → `lint-rust`, `test-rust`; `helm` → `lint-helm`; `flutter` → `lint-flutter`, `test-flutter`. Kommentar: Abbild der Sprachzweige in `ci.yml.tmpl:60-163`; wer dort einen Zweig ändert, ändert hier.
- `renderedAtoms(lang string, ci *domain.CISpec) []string`: `ci == nil` → `componentAtoms[lang]`; sonst die Schnittmenge mit `ci.Atoms`.
- `miseTaskRe(name string) *regexp.Regexp`: Kopfzeilen `[tasks.<name>]` (nur wenn der Name kein `:` enthält) und `[tasks."<name>"]`, Name über `regexp.QuoteMeta`, Leerraumklasse `[ \t\v\f\r]*$`, Flag `(?m)`.
- `hasMiseTask(repo, name string) bool`: `mise.toml` ist reguläre Datei, dann reguläre Datei `mise-tasks/<name mit / statt :>` oder `miseTaskRe(name)` trifft `mise.toml`.

- [ ] **Step 1: Tests schreiben.**
  - `ci_gate_test.go`, `TestMiseTaskRe`: `miseTaskRe("ci").String()` ist gleich dem heutigen Muster `(?m)^(\[tasks\.ci\]|\[tasks\."ci"\])[ \t\v\f\r]*$` (vor dem Entfernen von `miseTaskCIRe` als Literal in den Test übernehmen); `miseTaskRe("ci:eigen")` trifft `[tasks."ci:eigen"]`, nicht `[tasks.ci:eigen]`; `miseTaskRe("ci-eigen")` trifft `[tasks.ci-eigen]` und `[tasks."ci-eigen"]`, nicht `[tasks.ci-eigenx]`; `miseTaskRe("a.b")` trifft nicht `[tasks.aXb]`.
  - `ci_gate_test.go`, `TestComponentAtomsMatchManifest`: Die Werte aller Einträge von `componentAtoms` plus `lint-shell`, sortiert, sind genau `manifest.CIAtoms`, sortiert. So kann keine der drei Atomlisten (Manifest, Erkennung, Template) still auseinanderlaufen; das Template bindet `ci.yml.tmpl:60-163` über die Goldens aus Task 9.
  - `ci_gate_test.go`, `TestRenderedAtoms`: `("rust", nil)` → beide; `("rust", {Atoms: []})` → leer; `("rust", {Atoms: [lint-rust, lint-go]})` → `[lint-rust]`; `("node", nil)` → leer; `("helm", {Atoms: [lint-helm]})` → `[lint-helm]`.
  - `ci_gate_test.go`, `TestHasMiseTask`: `ci:eigen` als Datei `mise-tasks/ci/eigen` → wahr; als `[tasks."ci:eigen"]` → wahr; ohne `mise.toml` → falsch; ein Symlink `mise-tasks/ci-eigen` → falsch (wie `isRegularFile`; Symlink zur Laufzeit im Temp-Verzeichnis anlegen, nie einchecken).
  - `mise_ci_test.go`, neue Tabelle `TestMiseCIWithCIBlock` (Manifest als `.github/onboard.yml` im `miseRepo`):

| Fall | Dateien | Manifest `ci` | `mise_ci` |
|---|---|---|---|
| eigene Task neben Rust-Atomen | `Cargo.toml`, `mise.toml`, `mise-tasks/ci-eigen` | `atoms: [lint-rust, test-rust]`, `mise_task: ci-eigen` | wahr |
| Task ci, leere Freigabe | `Cargo.toml`, `mise.toml` mit `[tasks.ci]` | `atoms: []` | wahr |
| Task ci, Atom freigegeben | dasselbe | `atoms: [lint-rust]` | falsch |
| Go, leere Freigabe | `go.mod`, `mise.toml` mit `[tasks.ci]` | `atoms: []` | wahr |
| Go, `test-go` freigegeben | dasselbe | `atoms: [test-go]` | falsch |
| GitOps mit eigener Task | Dateien `gitopsFiles` aus `TestMiseCISignal` | `atoms: []`, `mise_task: ci-eigen` | falsch |
| eigene Task fehlt | `Cargo.toml`, `mise.toml` ohne Task | `atoms: []`, `mise_task: ci-eigen` | wahr (Warnung in Task 8) |
| eigene Task ohne `mise.toml` | `Cargo.toml` | `atoms: []`, `mise_task: ci-eigen` | wahr |

  - `TestMiseCISignal` bleibt unverändert.
  - **Bestehende direkte Aufrufer:** `TestClassifyMiseCIComponentCombinations` ruft `classifyMiseCI` mit drei Argumenten auf, in `internal/app/detect/mise_ci_test.go:194` (`classifyMiseCI(repo, nil, tc.components)`) und `:199` (`classifyMiseCI(repo, &domain.GitOpsSignal{}, nil)`). Beide bekommen als viertes Argument `nil`: `classifyMiseCI(repo, nil, tc.components, nil)` und `classifyMiseCI(repo, &domain.GitOpsSignal{}, nil, nil)`. Fälle und Erwartungen bleiben. Vorher mit `rg -n 'classifyMiseCI\(' internal/` prüfen, dass es keine weiteren Aufrufer gibt (erwartet: `service.go:235`, `mise_ci.go`, `mise_ci_test.go:194`, `:199`).
- [ ] **Step 2:** `go test ./internal/app/detect/ -run 'TestMiseTaskRe|TestComponentAtomsMatchManifest|TestRenderedAtoms|TestHasMiseTask|TestMiseCIWithCIBlock'` → rot (Kompilierfehler: Bezeichner aus `ci_gate.go` fehlen, viertes Argument passt noch nicht zur Signatur).
- [ ] **Step 3: Umsetzen.**
  - `ci_gate.go` mit den vier Bezeichnern aus „Interfaces“; `miseTaskCIRe` in `mise_ci.go` durch `miseTaskRe("ci")` ersetzen und den Kommentar zum Bash-Zwilling mitnehmen.
  - `classifyMiseCI(repo string, gitops *domain.GitOpsSignal, components []domain.Component, ci *domain.CISpec) bool`: GitOps → falsch (wie heute, zuerst). `ci != nil && ci.MiseTask != ""` → wahr. Bedingung 4: `ci == nil` → heutige Schleife mit `hasAtomSet`, unverändert; sonst falsch, sobald `renderedAtoms(c.PrimaryLanguage, ci)` für eine Komponente nicht leer ist. Bedingungen 1 und 2: `hasMiseTask(repo, "ci")`. Doc-Kommentar um Spec 2026-12-11, 4.3 ergänzen.
  - Aufruf in `service.go:235`: `classifyMiseCI(req.RepoPath, gitops, components, ciSpec)`.
- [ ] **Step 4: Prüfen.** Zuerst, dass das Paket samt Tests kompiliert: `go vet ./internal/app/detect/` ohne Befund (scheitert an jedem vergessenen Aufrufer mit drei Argumenten). Dann `go test -shuffle=on ./internal/app/detect/` grün (ohne `UPDATE_GOLDEN` irgendwo); Coverage ≥ 96,4 %; `bash tests/conventions/check-engine-parity.sh` grün; `bats -f mise tests/shell/onboard-detect.bats` grün; `git -C <worktree> status --short tests/fixtures tests/shell/golden` leer.
- [ ] **Step 5:** `git -C <worktree> add internal/app/detect/ci_gate.go internal/app/detect/ci_gate_test.go internal/app/detect/mise_ci.go internal/app/detect/mise_ci_test.go internal/app/detect/service.go`, dann `wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" mise-ci mit eigener Task und Freigabe erkennen`.

---

### Task 8: Detect – Warnungen `declared_task_missing` und `ci_declared_unused`

**Modell:** haiku · Welle E, nach Task 7, unabhängig von Task 9

**Files:**
- Create: `internal/app/detect/ci_warnings.go`, `internal/app/detect/ci_warnings_test.go`
- Modify: `internal/app/detect/service.go` (eine Zeile im Warnungsblock `:260-267`)

- [ ] **Step 1: Tests schreiben** (`TestCIWarnings`; je Fall `Detect`, dann die Warnungen nach `Code` und `Path` prüfen):

| Fall | Repo und Manifest `ci` | erwartete Warnungen |
|---|---|---|
| Task fehlt in `mise.toml` | `Cargo.toml`, `mise.toml` ohne Task; `atoms: []`, `mise_task: ci-eigen` | `declared_task_missing`, Path `mise-tasks/ci-eigen`; `MiseCI` wahr |
| `mise.toml` fehlt | `Cargo.toml`; dasselbe Manifest | `declared_task_missing`, Path `mise.toml` |
| Task mit Doppelpunkt fehlt | `mise.toml` ohne Task; `mise_task: ci:eigen` | Path `mise-tasks/ci/eigen` |
| Task vorhanden | `mise-tasks/ci-eigen` | keine `declared_task_missing` |
| Atom ohne Sprache | `Cargo.toml`; `atoms: [lint-go]` | `ci_declared_unused`, Message nennt `lint-go` |
| `lint-shell` ohne Shell | `Cargo.toml`, keine `.sh`; `atoms: [lint-shell]` | `ci_declared_unused`, nennt `lint-shell` |
| `shell_paths` ohne `lint-shell` | `atoms: []`, `shell_paths: ["mise-tasks/*"]` | `ci_declared_unused`, nennt `shell_paths` |
| Schwelle ohne Test-Atom | `atoms: [lint-rust]`, `coverage_threshold: 85` | `ci_declared_unused`, nennt `coverage_threshold` |
| stimmig | Aufbau wie Fixture `ci-gate-rust-simple` (Task 9) | keine Warnung mit einem der zwei Codes |
| ohne Block | `Cargo.toml` | keine Warnung mit einem der zwei Codes |

- [ ] **Step 2:** `go test ./internal/app/detect/ -run TestCIWarnings` → rot.
- [ ] **Step 3: Umsetzen.** `ciWarnings(repo string, ci *domain.CISpec, components []domain.Component, shell *domain.ShellSignal, shellPathsSet bool) []domain.Warning` in `ci_warnings.go`, `nil` ohne Block; nutzt `hasMiseTask` und `renderedAtoms` aus Task 7. Meldungen englisch wie die übrigen Warnungen, mit dem Feldnamen und `manifest.FileName`; `declared_task_missing` sagt, dass der Job trotzdem gerendert wird und im ersten Lauf scheitert. Kommentar: Warnung statt Abbruch, weil ein Abbruch Drift und Sweep auf `error` setzte (Spec 4.8, Frage 5). In `Detect` nach `noReleaseEligibleWarnings` (`service.go:264`) wörtlich anhängen: `profile.Warnings = append(profile.Warnings, ciWarnings(req.RepoPath, ciSpec, profile.Components, profile.Shell, ciSpec != nil && len(man.CI.ShellPaths) > 0)...)`.
- [ ] **Step 4:** `go test -shuffle=on ./internal/app/detect/` grün, Coverage ≥ 96,4 %.
- [ ] **Step 5:** `git -C <worktree> add internal/app/detect/ci_warnings.go internal/app/detect/ci_warnings_test.go internal/app/detect/service.go`, dann `wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" Warnungen zu fehlender Task und ungenutzten ci-Angaben`.

---

### Task 9: Fixtures und Goldens

**Modell:** haiku · Welle E, nach Tasks 4 und 7, unabhängig von Task 8

**Files:**
- Create: `tests/fixtures/onboard/ci-gate-go-mise-task/` (Eingaben und `expected/`)
- Create: `tests/fixtures/onboard/ci-gate-rust-simple/` (Eingaben und `expected/`)
- Create: `tests/fixtures/onboard/ci-gate-empty/` (Eingaben und `expected/`)
- Modify: `tests/shell/onboard-render.bats`

Eingaben (Skripte mit `#!/usr/bin/env bash`, `set -euo pipefail`, einer `echo`-Zeile und Modus 0755; keine Datei unter `.claude/`, Hinweis 2):

| Fixture | Dateien | `.github/onboard.yml` |
|---|---|---|
| `ci-gate-go-mise-task` | `go.mod` (`module example.com/gate\n\ngo 1.22\n`), `mise.toml` (`[tools]\n`), `mise-tasks/ci-eigen` | `schema: 1`, `ci:` mit `atoms: [lint-go, test-go]` und `mise_task: ci-eigen` |
| `ci-gate-rust-simple` | `Cargo.toml` mit `[workspace]`, `members = ["core", "api"]` und Wurzel-`[package]` `name = "gate"`; `core/Cargo.toml`, `api/Cargo.toml` (je `[package]`); `mise.toml`; `mise-tasks/ci-eigen`; `tools/hooks/x.sh` | `components:` mit `- path: .`, `language: rust`, `release_type: simple`; `ci:` mit `atoms: [lint-rust, test-rust, lint-shell]`, `mise_task: ci-eigen`, `coverage_threshold: 85`, `shell_paths:` `- "mise-tasks/*"`, `- "tools/hooks/*.sh"` |
| `ci-gate-empty` | `Cargo.toml` (`[package]`), `mise.toml` (`[tasks.ci]\nrun = "true"\n`), `scripts/x.sh` | `schema: 1`, `ci:` mit `atoms: []` |

- [ ] **Step 1: Tests schreiben** in `onboard-render.bats` hinter `golden: mise-ci-with-shell`:
  - drei Golden-Tests `golden: ci-gate-<name> (…)` mit `golden_check_preview "<fixture>"`;
  - die Fixture-Liste des Leerzeilentests (`onboard-render.bats:283-293`) um `ci-gate-go-mise-task ci-gate-rust-simple ci-gate-empty` erweitern;
  - je Fixture ein Inhaltstest auf `expected/` mit `grep`/`jq` (Biss unabhängig von `UPDATE_GOLDEN`):

| Test | erwartet in `expected/` |
|---|---|
| `ci-gate-go-mise-task: Atome und eigene Task` | `ci.yml` hat `^  secscan:$`, `^  lint-go-root:$`, `^  test-go-root:$`, `^  mise-ci:$`, `tasks: '["ci-eigen"]'`; kein `shellcheck` |
| `ci-gate-rust-simple: Werte und Release-Typ` | `^  lint-rust-root:$`, `^  test-rust-root:$`, kein `lint-rust-core`/`lint-rust-api`; `^      coverage_threshold: 85$`; `SK_RUST_TOOLCHAIN`, `SK_CLIPPY_ARGS`, `SK_CARGO_LLVM_COV_VERSION`, `SK_SHELLCHECK_VERSION` vorhanden; unter `paths: \|-` genau `mise-tasks/*` und `tools/hooks/*.sh`; `tasks: '["ci-eigen"]'`; in `release-please-config.json` `jq '.packages \| length'` = 1 und `jq -r '.packages["."]["release-type"]'` = `simple` |
| `ci-gate-empty: kein Atom, kein shellcheck` | `^  secscan:$` und `^  mise-ci:$` mit `tasks: '["ci"]'`; kein `lint-rust-root`, kein `test-rust-root`, kein `^  shellcheck:$` |

- [ ] **Step 2:** `bats -f 'ci-gate' tests/shell/onboard-render.bats` → rot (kein `expected/`).
- [ ] **Step 3:** Fixtures anlegen. **Vor** dem Erzeugen der Goldens die Byte-Identität der bestehenden Bäume belegen: `bats -f 'golden:' tests/shell/onboard-render.bats` ist für jeden Golden-Test außer `ci-gate-*` grün, und `git -C <worktree> status --short tests/fixtures tests/shell/golden | grep -v ci-gate-` ist leer. Erst dann, als einzige erlaubte Stelle im Plan, `UPDATE_GOLDEN=1 bats -f 'golden: ci-gate' tests/shell/onboard-render.bats` (der Filter beschränkt das Schreiben auf die drei neuen `expected/`); danach dieselbe `git status`-Prüfung noch einmal. Die erzeugten `ci.yml` lesen und gegen Spec 6 abgleichen, bevor weitergemacht wird; weicht etwas ab, ist Task 4 oder 7 falsch, nicht das Golden.
- [ ] **Step 4: Prüfen.**
  - `bats tests/shell/onboard-render.bats` vollständig grün ohne `UPDATE_GOLDEN`.
  - `git -C <worktree> status --short tests/fixtures tests/shell/golden | grep -v ci-gate-` leer (Byte-Identität, Spec 5).
  - `bash tests/conventions/check-engine-parity.sh` meldet die drei neuen Fixtures als begründete Absage („does not support manifests“) und sonst keine Abweichung.
  - `bash tests/conventions/check-rendered-goldens.sh`, `bash tests/conventions/check-no-symlinks.sh` grün (yamllint sieht `tests/fixtures/` nicht, siehe Global Constraints).
  - `docker run --rm -v "$PWD:/repo" -w /repo rhysd/actionlint:latest tests/fixtures/onboard/ci-gate-*/expected/.github/workflows/*.yml` ohne Befund.
- [ ] **Step 5:** `git -C <worktree> add tests/fixtures/onboard/ci-gate-go-mise-task tests/fixtures/onboard/ci-gate-rust-simple tests/fixtures/onboard/ci-gate-empty tests/shell/onboard-render.bats` (danach `git -C <worktree> ls-files -s tests/fixtures/onboard/ci-gate-*/mise-tasks tests/fixtures/onboard/ci-gate-*/tools tests/fixtures/onboard/ci-gate-*/scripts` zeigt Modus `100755`), dann `wb repo commit test -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" Fixtures für Atom-Freigabe, eigene Task und Release-Typ`.

---

### Task 10: Doku

**Modell:** haiku · Welle B, unabhängig von Tasks 1, 3, 4

**Files:**
- Modify: `docs/operations.md`, `README.md`

- [ ] **Step 1: Prüfung zuerst** (Doku hat keinen roten Test; stattdessen ein Suchlauf, der vorher trifft und nachher nicht): `rg -n 'Es gibt keinen Schalter in' docs/operations.md` → Treffer (`:1275`); `rg -n 'SK_SHELLCHECK_VERSION' docs/operations.md` → kein Treffer.
- [ ] **Step 2: Schreiben** (Struktur wie Spec 7; Sprache je Abschnitt wie dort vorhanden):
  - § 11.1 „When you need it“ (`:584`): zwei Punkte „Lint-/Test-Atome nur auf Freigabe, eigene Task für `mise-ci`“ und „Release-Typ unabhängig von der Sprache“.
  - § 11.2 Schema v1 (`:615`): Block `ci` und `release_type` im Beispiel (Shell-Pfade gequotet); unter „Semantics“ die Freigaberegel in einem Satz (Spec 4.2), `atoms` als Pflicht, Vorrang vor `vars.SK_*`, die zwei Warnungen, Quoting von `shell_paths` (Spec 4.1, auch `[*.sh]`); Validierungsabsatz (`:823-836`) um die Muster für `mise_task` und `shell_paths` (die regulären Ausdrücke selbst, nicht die internen Bezeichner), Schwelle 0–100 und die Werte von `release_type`.
  - § 5.3 (`:115`) und § 13 (`:1266-1284`): Bedingung 4 bezieht sich auf gerenderte Atome; mit `ci.mise_task` erscheint `mise-ci` auch neben Atomen, Bedingungen 1 und 2 werden zur Warnung; der Satz „Es gibt keinen Schalter …“ wird durch einen Verweis auf § 11.2 ersetzt.
  - „Per-Adopter Overrides“ (`:391-429`): Satz, dass `ci.coverage_threshold` die Variable `SK_COVERAGE_THRESHOLD` überstimmt; Tabellenzeile `SK_SHELLCHECK_VERSION` | `shellcheck_version` | lint-shell | (install-shellcheck default) | string.
  - `README.md` § Onboarding (`:78`): ein Satz zu Freigabe und eigener Task mit Verweis auf `docs/operations.md` §11.
  - `docs/contracts.md` bleibt unverändert.
- [ ] **Step 3:** Die Suchläufe aus Step 1 umgekehrt; `for f in tests/conventions/*.py; do python3 "$f"; done` und `bash tests/conventions/check-repo-badges.sh` grün.
- [ ] **Step 4:** `git -C <worktree> add docs/operations.md README.md`, dann `wb repo commit docs -s onboard --trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" ci-Block, release_type und mise-ci neben Atomen beschreiben`.

---

### Task 11: Gesamtprüfung und Entwurfs-PR

**Modell:** haiku · Welle F, nach allen Tasks

- [ ] **Step 1: Alle lokalen Prüfungen aus `AGENTS.md` „Befehle (lokal)“** im Worktree, jede einzeln mit Ergebnis notieren:
  ```bash
  docker run --rm -v "$PWD:/repo" -w /repo rhysd/actionlint:latest
  pipx run yamllint .github/ actions/ tests/
  for f in tests/conventions/*.sh; do bash "$f"; done
  for f in tests/conventions/*.py; do python3 "$f"; done
  bats tests/shell/
  go vet ./... && go test -shuffle=on ./...
  ```
  Dazu `golangci-lint run ./...` (falls lokal installiert, sonst im PR-Lauf prüfen) und `go test -cover ./internal/manifest/ ./internal/app/detect/ ./internal/domain/` mit den Werten aus Hinweis 4 als Untergrenze.
- [ ] **Step 2: Byte-Identität:** `git -C <worktree> fetch origin`, dann `git -C <worktree> diff --stat origin/main...HEAD -- tests/fixtures tests/shell/golden` zeigt nur `tests/fixtures/onboard/ci-gate-*`. Gegen `origin/main...HEAD`, nicht gegen das lokale `main`: Das steht auf `ca727b0`, der Branch auf `57fe58f`.
- [ ] **Step 3:** Temporäre Dateien entfernen (`git -C <worktree> status --short` zeigt nichts Unerwartetes), dann `wb repo push`.
- [ ] **Step 4:** Entwurfs-PR mit `gh pr create --draft --base main --title "feat(onboard): mise-ci neben Atomen, Atom-Freigabe und Werte aus dem Manifest"`. Body: Ziel, Links auf Spec und Plan, Bezug werft-api ADR 0025, Nachweis Byte-Identität, Liste der Prüfungen aus Step 1 mit Ergebnis, offener Punkt Branch-Review durch Fable; letzte Zeile `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- [ ] **Step 5:** PR-Link an Soenne. Checks mit dem Skill `pr-waechter` abwarten, nicht mergen. Danach das Branch-Review (Global Constraints, „Reviews“).
