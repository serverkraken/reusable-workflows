# Onboarding: `mise-ci` neben Atomen, Atom-Freigabe und Werte aus dem Repo — Design

**Datum:** 2026-12-11
**Status:** entworfen, wartet auf Soennes Freigabe (zusammen mit dem PR)
**Auslöser:** `serverkraken/werft-api`, ADR 0025 „CI aus Katalog-Atomen, Zuschnitt der
Katalog-PRs“ (`werft-api/docs/adr/0025-ci-aus-katalog-atomen-zuschnitt-der-katalog-prs.md`,
angenommen 2026-12-11), dort „Katalog-PRs“ Punkt 1. ADR 0025 löst ADR 0023 ab, übernimmt
deren Grundsatz unverändert und folgt im Zuschnitt dieser Spec.
**Entscheidungen:** Soenne hat am 2026-12-11 alle zwölf Empfehlungen aus Abschnitt 8
übernommen; der Entwurf ist darauf festgelegt.

Vorgänger: [`2026-12-10-onboard-mise-ci-job-design.md`](2026-12-10-onboard-mise-ci-job-design.md)
(PR #490, `ca727b0`). Diese Spec hebt dessen Nicht-Ziele „kein Opt-out über
`.github/onboard.yml`“ und „andere Task-Namen als `ci`“ für Repos auf, die es
ausdrücklich verlangen.

Überarbeitet nach dem Fable-Review vom 2026-12-11 (vier Blocker: Sweep-Status,
Manifest ohne `components`, Trenner vor `mise-ci`, zweiter Versions-Pin). Die
Nachprüfung desselben Tages urteilt „freigabefähig“; ihre nicht blockierenden Hinweise
sind eingearbeitet (Legacy-Ausgabe `release_type=` in 4.8, Fixture mit `.sh` ohne
`lint-shell`-Freigabe in 6, Beleg zum Quoting-Gate in 4.7).

## 1. Problem

ADR 0025 von werft-api legt fest (Grundsatz übernommen aus ADR 0023): Stufe 2 läuft
in der CI über Katalog-Atome, aber ein Atom ersetzt eine Stufe erst, wenn es
mindestens so streng prüft wie lokal. Bis dahin läuft die Stufe im Job `mise-ci`, der
eine repo-eigene mise-Task aufruft. Der Onboarding-PR soll dabei außer `ci.yml` nur
das Lock und die Zeile `initial-version` in `release-please-config.json` ändern
(ADR 0025, „Re-Onboarding von `werft-api`“). Das Onboarding kann das heute aus fünf
Gründen nicht abbilden.

**a) `mise-ci` und Lint-/Test-Atome schließen sich aus.** `classify_mise_ci_signal`
setzt das Signal nur, wenn keine Komponente ein Atom hat
(`scripts/lib/onboard-detect-lib.sh:518-522`, Bedingung 4; Liste der Sprachen mit
Atom in `:33` und `:38`). Der Go-Zwilling prüft dasselbe über `hasAtomSet`
(`internal/app/detect/mise_ci.go:34-38`, `internal/app/detect/service.go:1759-1761`).

**b) Die Task ist fest `ci`.** Das Template rendert `tasks: '["ci"]'`
(`docs/adopter-templates/skeletons/ci.yml.tmpl:264`); erkannt wird nur die Task `ci`
(`onboard-detect-lib.sh:523-532`, `mise_ci.go:16`, `:45-50`).

**c) Werte kommen aus `vars.SK_*` oder aus Katalog-Defaults, nicht aus dem Repo.**
Stand heute für die Jobs, die werft-api betreffen:

| Wert | Gerendert als | Wirksam bei werft-api heute | Lokal in werft-api |
|---|---|---|---|
| Rust-Toolchain | `${{ vars.SK_RUST_TOOLCHAIN \|\| '' }}` (`ci.yml.tmpl:104`, `:111`) | leer → das Atom liest `rust-toolchain.toml` (`lint-rust.yml:23-27`, `:79-83`; `test-rust.yml:18-22`) | `rust-toolchain.toml:5`, `channel = "1.100.1"` |
| Clippy-Argumente | `${{ vars.SK_CLIPPY_ARGS \|\| '-D warnings' }}` (`ci.yml.tmpl:105`) | `-D warnings` | Gegenstand von Katalog-PR 2 |
| Abdeckungsschwelle | `${{ fromJSON(vars.SK_COVERAGE_THRESHOLD \|\| '80') }}` (`ci.yml.tmpl:112`) | `80` | noch keine (ADR 0025: „der Wert steht nach einer Messung im Plan“) |
| cargo-llvm-cov | `${{ vars.SK_CARGO_LLVM_COV_VERSION \|\| '0.9.1' }}` (`ci.yml.tmpl:113`) | `0.9.1` | nicht in `mise.toml` |
| shellcheck-Version | `${{ vars.SK_SHELLCHECK_VERSION \|\| '' }}` (`ci.yml.tmpl:256`) | leer → Composite-Pin `0.10.0` (`actions/install-shellcheck/action.yml:34`) | `0.12.0` (`werft-api/mise.toml:10`) |
| Shell-Pfade | aus dem Profil `shell.paths` (`ci.yml.tmpl:252-255`), erkannt nur über die Endung `.sh` (`onboard-detect-lib.sh:476-498`, Go `service.go:1605`) | `.claude/**/*.sh` | `mise-tasks/* .claude/hooks/*.sh` (`werft-api/mise-tasks/ci:13-14`) |
| Werkzeuge in `mise-ci` | `mise.toml` des Repos (`docs/operations.md:1300`) | aus dem Repo | — |

Weder in der Org noch in werft-api ist eine Actions-Variable gesetzt (`gh api
orgs/serverkraken/actions/variables` und `…/repos/serverkraken/werft-api/actions/variables`
liefern am 2026-12-11 je `total_count: 0`). Wirksam sind also die Template-Defaults.
Damit weicht shellcheck heute schon ab (0.10.0 gegen 0.12.0), und eine Org-Variable
könnte jederzeit jeden Wert am Repo vorbei ändern (`docs/operations.md:418`).

**d) Es gibt keine Freigabe.** Jede erkannte Sprache bekommt ihre Atome. Ein
Onboarding-Lauf rendert für werft-api heute (nachgestellt mit `sk-workflows preview`
gegen einen frischen Klon von `werft-api@dfa6215`):

- `secscan`, `lint-rust-core`, `test-rust-core`, `lint-rust-api`, `test-rust-api`,
  `shellcheck` mit `paths: .claude/**/*.sh`;
- kein `mise-ci`.

Es entstehen also nicht `lint-rust-root`/`test-rust-root`: `Cargo.toml` hat einen
`[workspace]` mit `members = ["core", "api"]` (`werft-api/Cargo.toml:15-16`), daraus
macht die Erkennung je Member eine Komponente (`service.go:755-756`, Bash
`onboard-detect-lib.sh:947-976`). Das Wurzel-Crate `werft-server` bekommt dabei
**keinen** Job.

**e) Ohne Manifest-`components` lässt sich die Form nicht halten.** Ein Manifest
ohne `components` lässt die Auto-Erkennung laufen; das Re-Onboarding schriebe
release-please auf zwei Pakete `core`/`api` um (Review-Befund). Mit
`components: [{path: ., …}]` ist die Komponentenliste maßgeblich
(`docs/operations.md:674-678`), und es gibt genau eine Wurzelkomponente. Nachgestellt
mit `sk-workflows preview` gegen eine Scratch-Kopie von werft-api, verglichen mit den
eingecheckten Dateien:

| Manifest | `release-please-config.json` | `ci.yml` |
|---|---|---|
| `path: .`, `language: generic` | `release-type: simple` bleibt | `secscan`, `shellcheck`, `mise-ci` — Rust-Atome nicht freigebbar, weil Atome an `primary_language` hängen (`ci.yml.tmpl:60-163`) |
| `path: .`, `language: rust` | kippt auf `release-type: rust` | `secscan`, `lint-rust-root`, `test-rust-root`, `shellcheck` |
| `path: .`, `language: rust`, dazu `--language-override simple` | `release-type: simple` bleibt | wie Zeile davor |

`release.yml`, `prerelease.yml`, `cleanup.yml` und `.release-please-manifest.json`
blieben in allen drei Fällen gleich. Die dritte Zeile ist kein dauerhafter Weg: Der
Override wirkt nur auf den einen Dispatch (`service.go:293-300`), der Drift-Check
rendert ohne ihn (kein `LanguageOverride` in `internal/app/drift/service.go`), und der
Sweep dispatcht mit `language: auto` (`.github/workflows/onboard-sweep.yml:226`,
`:244`). Ein Release-Typ-Feld hat das Manifest nicht (erlaubte Komponentenschlüssel
`internal/manifest/manifest.go:449`), obwohl die Warnung
`language_override_not_applied` genau dorthin verweist (`service.go:303-307`).

**Drift-Status von werft-api:** `modified`, nicht `stale-lock`.
`release-please-config.json` weicht seit `3da85a5` („Startversion erneut setzen“,
fügt `"initial-version": "0.1.0"` hinzu) vom Lock ab (Datei `5c052f2d…`, Lock
`cdfc621d…`; die Vorgänger-Spec nennt das schon, dort Zeile 104-105). Den Status
`modified` fasst der Sweep nicht an (`docs/operations.md:293-295`). Er öffnet für
werft-api keinen PR, auch nicht nach dem Einchecken eines Manifests; das
Re-Onboarding wird von Hand ausgelöst.

## 2. Ziel

Ein Repo kann im Adopter-Manifest `.github/onboard.yml` erklären,

1. welche mise-Task der Job `mise-ci` aufruft; dann rendert `onboard` `mise-ci`
   auch neben Lint- und Test-Atomen,
2. welche Lint- und Test-Atome `onboard` überhaupt rendern darf (Freigabeliste),
3. welche Abdeckungsschwelle und welche Shell-Pfade die gerenderten Atome bekommen,
4. welchen release-please-Typ eine Komponente hat, unabhängig von ihrer Sprache
   (Frage 10), damit ein Rust-Repo mit `simple` Rust-Atome freigeben kann, ohne dass
   sich release-please ändert.

Ein Repo ohne diese Angaben bekommt Byte für Byte dieselben Dateien wie vorher.

## 3. Nicht-Ziele

- Keine Änderung an einem Atom und an `docs/contracts.md`. Cargo-Argumente
  (`--workspace`, `--locked`, `--all-targets`, `cargo fmt --all`) sind Katalog-PR 2,
  neue Atome Katalog-PR 3.
- **Keine Versionsfelder im `ci`-Block** (Entscheidung nach Review-Befund 4). Ein
  Feld `shellcheck_version` oder `cargo_llvm_cov_version` wäre ein zweiter Pin neben
  `mise.toml`, den Renovate nicht pflegt: Weder Katalog noch werft-api haben einen
  Manager für `.github/onboard.yml`. Die CI prüfte nach dem nächsten Renovate-Bump
  mit einer anderen Version als lokal, was ADR 0025 ausschließt. Auch ein
  Renderzeit-Lesen aus `mise.toml` hilft nicht: Der Wert wäre in `ci.yml`
  eingebrannt und würde erst beim nächsten Re-Onboarding nachgezogen, für ein
  `modified`-Repo wie werft-api also nie selbsttätig. Die Atome bekommen die Version
  des Repos in Katalog-PR 2 (Frage 12; ADR 0025 hat das von PR 1 nach PR 2 verschoben);
  bis dahin gibt ein Repo `lint-shell` erst frei, wenn die Versionen übereinstimmen.
- Keine Freigabe für Nicht-Lint-/Test-Jobs: `secscan` (trivy-fs), `tofu-validate`,
  `helm-publish-dryrun-*`, die GitOps-Atome (`kube-validate`, `kube-lint`,
  `secret-scan`) und alle Jobs in `release.yml`/`prerelease.yml` bleiben, wie sie
  sind (Frage 3).
- Kein Manifest-Parser in der Bash-Engine. Sie lehnt Manifeste weiter laut ab
  (`scripts/onboard-detect.sh:38-44`, `docs/operations.md:1010-1035`).
- Keine Werte für Atome, die werft-api nach ADR 0025 nicht braucht
  (`golangci_lint_version`, `python_version`, `go_version`, `clippy_args`,
  Trivy-Werte).
- Kein Feld für die Rust-Toolchain (4.4, Frage 4).
- Kein TOML-Parser; `mise.toml` bleibt für den Katalog eine Datei mit Zeilenmustern.
- Kein Abgleich, ob ein freigegebenes Atom „so streng wie lokal“ prüft. Das ist
  Sache des Adopters (werft-api: `check-ci-stufen` und Review, ADR 0025 Konsequenzen).
- Keine Änderung der Auto-Erkennung von Cargo-Workspaces (Wurzel-Crate, Frage 8).

## 4. Entwurf

### 4.1 Ort: neuer Block `ci` im Adopter-Manifest

Es gibt im Katalog schon zwei Wege, Werte ins gerenderte Repo zu bringen:

- **Repo-Variablen `vars.SK_*`** wirken zur Laufzeit, liegen außerhalb der
  Versionskontrolle und werden von Org-Variablen geschichtet
  (`docs/operations.md:391-429`). Sie können weder einen Job weglassen noch einen
  Task-Namen tragen, und „aus dem Repo“ im Sinne von ADR 0025 (versioniert,
  reviewbar) sind sie nicht.
- **Das Adopter-Manifest `.github/onboard.yml`** wirkt zur Renderzeit, liegt im
  Repo, ist streng validiert (unbekannte Schlüssel sind Fehler,
  `docs/operations.md:800-801`, `internal/manifest/manifest.go:249`, `:550-560`) und
  steht als `inputs.manifest_sha256` im Lock (`docs/operations.md:1053-1059`). Es
  hat schon das Muster „Manifestwert schlägt `vars.SK_*`, ohne Manifestwert bleibt
  der Variablenausdruck unverändert“: `severity` je Image
  (`docs/operations.md:719-722`, `release.yml.tmpl:197-204`).

Diese Spec schließt an das Manifest an und führt keinen dritten Weg ein. Neuer
optionaler Top-Level-Schlüssel `ci` in Schema 1 (kein Schema-Sprung: das Fehlen des
Blocks bedeutet das alte Verhalten, genau wie bei `release` und `workflows`):

```yaml
schema: 1
ci:                                   # optional; fehlt → Verhalten wie heute
  atoms: [lint-go, test-go]           # Pflicht, sobald `ci` gesetzt ist (4.2, Frage 11)
  mise_task: ci-eigen                 # optional; Task für den Job mise-ci
  coverage_threshold: 85              # optional; alle gerenderten test-*-Atome
  shell_paths:                        # optional; ersetzt die erkannten Shell-Globs
    - "mise-tasks/*"
    - ".claude/hooks/*.sh"
```

Einträge in `shell_paths` werden in Doku und Beispielen immer gequotet: Ein Glob mit
führendem `*` (`*.sh`) wäre unquotiert in Blockform (`- *.sh`) für den YAML-Leser ein
Alias und wird abgelehnt (`internal/manifest/yaml.go:286-287`). In einer
Flow-Sequenz (`[*.sh]`) nimmt der Leser ihn dagegen als Skalar an (`scalar()`,
`yaml.go:312-341`, prüft keine Alias-Zeichen), ein Standard-YAML-Parser nicht; auch
deshalb gilt die Quote-Regel ohne Ausnahme.

### 4.2 Freigabeliste `ci.atoms`

Regel, in einem Satz: **Block `ci` fehlt → alle erkannten Lint-/Test-Atome wie heute;
Block `ci` vorhanden → nur die in `ci.atoms` gelisteten; `atoms: []` → keines.**

- `ci` ohne `atoms` ist ein Fehler (`ci.atoms is required when ci is set`). Wer den
  Block schreibt, entscheidet damit auch über die Freigabe; ein vergessener Schlüssel
  soll nicht still alle Atome freigeben (fail-open). Das folgt dem Grundsatz aus
  ADR 0025 („ein Atom wird nie eingebunden, wenn es schwächer prüft“); entschieden
  in Frage 11.
- Gültige Namen sind die Atomnamen aus `uses:`, nicht Job-IDs: `lint-go`, `test-go`,
  `lint-python`, `test-python`, `lint-rust`, `test-rust`, `lint-helm`,
  `lint-flutter`, `test-flutter`, `lint-shell`. Das passt zu ADR 0025, wo
  `check-ci-stufen` über den Atomnamen aus `uses:` abgleicht.
- Die Freigabe gilt repo-weit für alle Komponenten. `lint-rust` freigegeben heißt:
  jede Rust-Komponente bekommt `lint-rust-<suffix>`.
- Unbekannter Name, doppelter Name oder ein Nicht-Skalar: Fehler mit Zeilennummer
  (`.github/onboard.yml: line N: …`), wie die übrigen Manifestfehler.
- Die leere Liste ist im YAML-Leser darstellbar: `[]` ergibt eine leere Sequenz
  (`yaml.go:256-258`). Ein leeres Mapping wäre es nicht, Flow-Mappings lehnt der
  Leser ab (`yaml.go:284-285`); deshalb ist die Freigabe eine Liste.
- Ein Job, der nicht freigegeben ist, wird weggelassen, nicht auskommentiert.

### 4.3 Repo-eigene Task `ci.mise_task`

- **Fehlt `mise_task`:** Es gilt die Erkennung aus PR #490 (Task `ci`, vier
  Bedingungen) mit einer Änderung an Bedingung 4: Sie fragt nach Komponenten mit
  einem **gerenderten** Lint-/Test-Atom. Ohne `ci`-Block ist das dieselbe Menge wie
  heute; mit Block zählen nur freigegebene Atome. Sonst bekäme ein Rust-Repo mit
  `atoms: []` und Task `ci` nur `secscan`, also weniger als ohne Manifest.
- **Ist `mise_task` gesetzt:** `mise-ci` wird gerendert mit
  `tasks: '["<mise_task>"]'`. Bedingung 4 entfällt; Bedingung 3 (kein GitOps-Profil)
  bleibt. Bedingungen 1 und 2 werden zur Prüfung mit Warnung (4.8), nicht zur
  Voraussetzung.
- **Name:** frei wählbar, geprüft gegen das Muster, das `mise-run.yml` selbst
  erzwingt, `^[A-Za-z0-9:_][A-Za-z0-9:_-]*$` (`docs/operations.md:1302`). Der Katalog
  gibt keinen Namen vor; werft-api wählt ihn laut ADR 0025 im Plan (Frage 2).
- **Erkennung der Task** (nur für die Warnung, gleich grob wie bisher): reguläre
  Datei `mise-tasks/<name>`, bei `:` im Namen mit `/` als Trenner
  (`ci:eigen` → `mise-tasks/ci/eigen`), oder in `mise.toml` eine Kopfzeile
  `[tasks.<name>]` bzw. `[tasks."<name>"]` mit derselben Leerraumklasse wie heute
  (`internal/app/detect/ci_gate.go:42-54`). Ein Name mit `:` passt nur in der gequoteten Form.
- Der Job heißt weiter `mise-ci` und ruft genau eine Task.

### 4.4 Werte aus dem Repo

| Manifestfeld | Typ, Prüfung | Wirkt auf | Ohne Feld |
|---|---|---|---|
| `ci.coverage_threshold` | ganze Zahl 0–100 | `coverage_threshold` in jedem gerenderten `test-go`, `test-python`, `test-rust`, `test-flutter` | `${{ fromJSON(vars.SK_COVERAGE_THRESHOLD \|\| '80') }}` |
| `ci.shell_paths` | Liste, mindestens ein Eintrag; jeder Eintrag repo-relativ, Zeichensatz `^[A-Za-z0-9._/*-]+$`, kein führendes `/`, kein `..`-Segment | `paths` in `shellcheck`; ersetzt `shell.paths` im Profil, auch wenn keine `.sh`-Datei existiert | erkannte Globs (`classifyShell`) |

- **Vorrang:** Ein Manifestwert wird als Literal gerendert und schlägt damit
  `vars.SK_*`, Repo- wie Org-Ebene. Ohne Manifestwert bleibt der heutige Ausdruck
  Byte für Byte stehen. Das ist das Muster von `severity` (`release.yml.tmpl:197-204`).
- **Schwelle als Kopie:** Die Schwelle steht nach ADR 0025 auch in der lokalen
  Abbild-Stufe (`cargo llvm-cov` in `mise run ci`). Sie ist keine Werkzeugversion
  und wird von keinem Bot gehoben; den Gleichlauf prüft der Adopter (werft-api:
  `check-ci-stufen`), der Katalog nicht.
- **Zeichensatz der Shell-Pfade:** schließt `:` aus, damit kein Eintrag zur
  Git-Pathspec-Magie wird (`lint-shell` reicht die Globs an
  `git --glob-pathspecs ls-files … --` weiter, `lint-shell.yml:197-205`), und schließt
  Anführungszeichen und Leerraum aus, damit die Zeile im Block `paths: |-` sicher ist.
  Ein Glob ohne `.sh` wie `mise-tasks/*` ist zulässig; `lint-shell` sammelt alle
  getrackten Treffer.
- **Werkzeugversionen:** kein Feld (Nicht-Ziele, Frage 12).
- **Rust-Toolchain:** kein Feld. Bei leerem `SK_RUST_TOOLCHAIN` liest das Atom
  schon heute `rust-toolchain.toml` aus dem Repo (`lint-rust.yml:23-27`), und
  werft-api will bewusst keinen zweiten Pin (`werft-api/rust-toolchain.toml:1-3`).
  Restrisiko: Eine künftig gesetzte Org-Variable `SK_RUST_TOOLCHAIN` würde das Repo
  überstimmen (Frage 4).

### 4.5 Release-Typ je Komponente (Frage 10)

Kleinste Erweiterung, damit werft-api Rust-Atome freigeben kann und release-please
bei `simple` bleibt: ein optionales Komponentenfeld `release_type` im Manifest.

- Werte: `simple`, `go`, `python`, `rust`, `helm`, `node`, `dart`, also die Bildmenge
  von `releasePleaseType` (`service.go:1907-1916`). Anderes ist ein Fehler.
- Fehlt das Feld, gilt wie heute `releasePleaseType(primary_language)`.
- Gesetzt überschreibt es `Component.ReleasePleaseType` nach der Erkennung der
  Komponente. `primary_language` und damit die Atome bleiben unberührt.
- Ein Override aus dem Dispatch-Eingang `language` (`service.go:293-300`) schlägt das
  Feld weiterhin; das hält das Verhalten des Eingangs unverändert.
- Mit dem Feld wird die Warnung `language_override_not_applied` (`service.go:303-307`)
  erst wahr; ohne es verweist sie auf etwas, das es nicht gibt.
- Die Legacy-Ausgabe `release_type=` folgt derselben Reihenfolge (4.8).

Die Wirkung ist belegt: `language: rust` mit `--language-override simple` (1 e,
dritte Zeile) ergibt genau das Profil, das `language: rust`, `release_type: simple`
dauerhaft erzeugen soll.

### 4.6 Profil

Ein neuer Profilschlüssel `ci`, **nur emittiert, wenn das Manifest den Block hat**
(`omitempty`, wie `iac`, `shell`, `mise_ci`, `internal/domain/profile.go:18-20`).

```go
// internal/domain/profile.go
type Profile struct {
	// … unverändert …
	CI *CISpec `json:"ci,omitempty"`
}

// CISpec trägt den Manifest-Block `ci`. Atoms ist immer gesetzt, sobald der
// Block existiert (Pflichtfeld), und darf leer sein: `"atoms": []`.
type CISpec struct {
	Atoms             []string `json:"atoms"`
	MiseTask          string   `json:"mise_task,omitempty"`
	CoverageThreshold *int     `json:"coverage_threshold,omitempty"`
}
```

- `atoms` ohne `omitempty`: Der Schlüssel erscheint bei gesetztem Block immer, auch
  leer. `Atoms` wird mit `[]string{}` initialisiert, damit `null` nie vorkommt.
- `coverage_threshold` ist ein Zeiger, weil `0` ein gültiger Wert ist.
- `shell_paths` landet nicht in `ci`, sondern ersetzt `shell` (`ShellSignal.Paths`,
  `profile.go:89-94`). Der Shell-Block im Template liest dadurch weiter dieselbe Stelle.
- `release_type` landet im vorhandenen Feld `release_please_type` der Komponente
  (`profile.go:27`); kein neuer Profilschlüssel.
- `mise_ci` bleibt Boolean; der Task-Name steht in `ci.mise_task`.

### 4.7 Template `ci.yml.tmpl`

Am Kopf eine Hilfsvariable, die ohne Block leer bleibt:

```gotemplate
{{- $ci := dict -}}
{{- if index .profile "ci" }}{{ $ci = .profile.ci }}{{ end -}}
{{- $gated := has $ci "atoms" -}}
```

- **Freigabe:** Jeder Lint-/Test-Job bekommt eine eigene Bedingung
  `{{- if or (not $gated) (has $ci.atoms "lint-rust") }}` innerhalb des bestehenden
  Sprachzweigs (`ci.yml.tmpl:60-163`), ebenso der `shellcheck`-Block
  (`ci.yml.tmpl:243`). `lint-helm` hat zwei Zweige (`:122-151`); die Bedingung
  umschließt nur den `lint-helm`-Job, `helm-publish-dryrun` bleibt unberührt.
- **Trenner vor `mise-ci`:** `$sep` (`ci.yml.tmpl:17-22`) wird `"\n\n"`, sobald
  **irgendein** Job nach `secscan` gerendert wurde: ein Komponenten-Job (Lint, Test,
  Helm, GitOps), der iac- oder der shell-Block. Heute setzen nur iac und shell
  `$sep` (`:209`, `:243`). Weil bisher `mise-ci` nie neben einem Komponenten-Job
  stand, fiel das nicht auf; nachgestellt mit einem Rust-Profil plus `mise_ci` ohne
  `shell` steht `    secrets: inherit` direkt vor `  mise-ci:`, ohne Leerzeile.
  Belegt wird die Korrektur durch die Fixture `ci-gate-go-mise-task/` (Abschnitt 6) im
  Leerzeilentest `onboard-render.bats:285`. Ein Job, der wegen fehlender Freigabe
  entfällt, setzt `$sep` nicht.
- **Werte:** je Feld `{{ if has $ci "<feld>" }}<Literal>{{ else }}<heutiger
  Ausdruck>{{ end }}`; die Schwelle ungequotet als Zahl (`coverage_threshold` ist
  `type: number`), String-Literale über `strings.Quote` wie bei `default_branch`
  (`release.yml.tmpl:39`).
- **Quoting-Gate:** `check-template-scalar-quoting.py` überspringt in `main()` jede
  Zeile, deren Wert `` `${{ `` enthält (Zweig `` "`${{" in expr ``, `:131-134`; `:169`
  ist nur die Gegenprobe). Die einzeiligen `if`/`else`-Zweige oben enthalten den
  Variablenausdruck und bleiben damit ungeprüft; ein grünes Gate ist für sie kein
  Nachweis. Nachweis sind die Goldens aus Abschnitt 6.
- **mise-ci:** `tasks: '["{{ index $ci "mise_task" | default "ci" }}"]'` an
  `ci.yml.tmpl:264`. Ohne Block ergibt das wörtlich `'["ci"]'`. Der Name ist durch
  das Muster aus 4.3 frei von Quotes und Leerraum.
- **Kommentar am Kopf** (`ci.yml.tmpl:12-14`) um den Vorrang „Manifest vor `vars`“
  ergänzen.

gomplate 5.3.1 verhält sich laut Review wie entworfen: `has` auf einer Liste aus
dem Profil, `default "ci"`, `atoms: []` und Schwelle `0`.

### 4.8 Erkennung in Go und Bash

**Go** (einzige Engine, die Manifeste liest, `docs/operations.md:1010`):

- `internal/manifest/manifest.go`: `ci` in `allowKeys` (`:249`); neuer Typ `CI`
  im `Manifest` (`:18-24`); `decodeCI` mit `allowKeys(n, "atoms", "mise_task",
  "coverage_threshold", "shell_paths")`, `atoms` als Pflicht, Prüfungen aus 4.2 bis
  4.4. In `decodeComponent` `release_type` in die Schlüsselliste (`:449`) und die
  Prüfung aus 4.5. Atomliste, Release-Typen und Muster als Konstanten neben
  `languages` (`:208`).
- `internal/app/detect/service.go`: `release_type` in `componentsFromManifest`
  übernehmen; nach `manifest.Load` (`:113`) das Profil um `CI` ergänzen (im Block
  `if hasManifest`, `:237-257`); `shell_paths` überschreibt `profile.Shell` (`:234`).
- **Legacy-Ausgabe `release_type=`** (`service.go:340`, ausgegeben in
  `internal/adapters/cli/cli.go:358`): Sie leitet den Typ heute aus der Sprache ab
  und meldete bei `language: rust`, `release_type: simple` den Wert `rust`, während
  das Profil `simple` trägt — genau die Abweichung, die der Kommentar
  `service.go:269-292` für den Override beschreibt. Sie folgt deshalb derselben
  Reihenfolge wie das Profil: Dispatch-Override vor `release_type` der
  Wurzelkomponente im Manifest vor `releasePleaseType(Sprache)`. Verbraucht wird die
  Ausgabe in `onboard.yml` nicht; der Gleichlauf verhindert nur eine zweite Wahrheit.
- `internal/app/detect/mise_ci.go`: `classifyMiseCI` bekommt den `ci`-Block
  (`func classifyMiseCI(repo string, gitops *domain.GitOpsSignal,
  components []domain.Component, ci *manifest.CI) bool`). Ohne Block bleibt der Ablauf
  Zeile für Zeile wie heute.
- **Warnungen** (nach dem Vorbild `declared_file_missing`, `service.go:1268-1300`;
  Warnung statt Abbruch, weil ein Abbruch Drift und Sweep für das Repo auf `error`
  setzte):
  - `declared_task_missing`: `mise_task` gesetzt, aber `mise.toml` fehlt oder die
    Task ist nach 4.3 nicht zu finden. Der Job wird trotzdem gerendert und scheitert
    laut im ersten Lauf.
  - `ci_declared_unused`: ein freigegebenes Atom, für das keine Komponente die
    Sprache hat (bzw. für `lint-shell` kein Shell-Signal), oder ein Wert, der keinen
    gerenderten Job erreicht (`shell_paths` ohne `lint-shell`, `coverage_threshold`
    ohne Test-Atom).
    Ergänzung nach dem Branch-Review (2026-12-11): derselbe Code gilt für zwei
    weitere Fälle, in denen kein gerenderter Job den Wert erreicht. Erstens
    `mise_task` in einem GitOps-Profil, weil `mise-ci` dort nie gerendert wird
    (Bedingung 3). Zweitens ein gesetzter `ci`-Block, der weder ein Lint-/Test-Atom
    noch `mise-ci` übrig lässt, sodass die PR-CI nur aus `secscan` besteht. Beide
    Warnungen tragen den Pfad `.github/onboard.yml`.

**Bash:** keine Änderung an `classify_mise_ci_signal` und `emit_profile_json`. Ein
Repo mit `ci`-Block hat ein Manifest, und daran bricht die Bash-Engine vorher ab
(`scripts/onboard-detect.sh:38-44`). Das Template teilen sich beide Renderer; es muss
also ohne `ci`-Schlüssel auch unter `scripts/onboard-render.sh` dasselbe liefern wie
heute, was die bestehenden Goldens und das Paritäts-Gate abdecken.

### 4.9 Beispiel werft-api

Manifest für den ersten Schritt nach diesem PR (Task-Name vorläufig):

```yaml
schema: 1
components:
  - path: .
    language: rust
    release_type: simple        # neu (4.5)
ci:
  atoms: []                     # Rust-Atome erst nach Katalog-PR 2, lint-shell erst mit gleicher Version
  mise_task: ci-eigen
```

Erwartete `ci.yml`: `secscan` unverändert und `mise-ci` mit `tasks: '["ci-eigen"]'`,
also die heutige Datei bis auf den Task-Namen. `release.yml`, `prerelease.yml`,
`cleanup.yml` und `.release-please-manifest.json` bleiben gleich,
`release-please-config.json` bleibt `simple` mit einem Paket, und die Legacy-Ausgabe
meldet `release_type=simple`. `.claude/**/*.sh` steht weiter als Shell-Signal im
Profil; `shellcheck` entfällt, weil `lint-shell` nicht freigegeben ist, und vor
`mise-ci` steht genau eine Leerzeile (Trenner `"\n"`). Das Weglassen von `shellcheck`
bei vorhandener `.sh`-Datei und diesen Trenner belegt die Fixture `ci-gate-empty/`
(Abschnitt 6), `release_type: simple` die Fixture `ci-gate-rust-simple/`.

Belegt mit `sk-workflows preview` (Scratch-Kopie, `ca727b0`+1) ist der Teil, den es
heute schon gibt: `components: [{path: ., language: rust}]` mit
`--language-override simple` hält release-please bei `simple` mit einem Paket, rendert
`lint-rust-root`/`test-rust-root` statt der Member-Jobs und lässt die übrigen Dateien
unverändert (1 e). `release_type` und der `ci`-Block existieren noch nicht; ihr Anteil
am Beispiel ist Entwurf.

Nach Katalog-PR 2 wird daraus `atoms: [lint-rust, test-rust]` mit
`coverage_threshold`; `lint-rust-root`/`test-rust-root` decken dann mit `--workspace`
auch das Wurzel-Crate ab.

Eine Abweichung bleibt, die nicht aus diesem PR kommt: Das Re-Onboarding rendert
`release-please-config.json` ohne das von Hand gesetzte `"initial-version": "0.1.0"`
(1 e; der Katalog kennt das Feld nicht, kein Treffer in Templates und Code). Siehe
Frage 7; ADR 0025 legt die Reihenfolge des Re-Onboardings fest.

## 5. Kompatibilität

- **Adopter ohne Manifest:** Profil ohne `ci`-Schlüssel, alle neuen Template-Zweige
  fallen auf den heutigen Text zurück. Gerenderte Dateien byte-identisch, kein Lock
  wird `stale`. Nachweis: alle bestehenden `expected/`-Bäume unter
  `tests/fixtures/onboard/` bleiben unverändert. Die Trenner-Korrektur (4.7) ändert
  nur Ausgaben mit `mise-ci` neben einem Komponenten-Job, und die gibt es heute nicht.
- **Adopter mit Manifest ohne `ci`-Block und ohne `release_type`**
  (`go-root-multi-image`, `single-non-root`, `single-chart-app-version`,
  `arena-package` unter den Fixtures, dazu mailstack und wartung laut
  `docs/operations.md`): ebenso byte-identisch; ihre Manifeste ändern sich nicht.
- **Nebenwirkungen eines neuen Manifests** (gelten für jedes Repo, das für diesen PR
  zum ersten Mal ein Manifest anlegt, nicht nur für den `ci`-Block):
  - `components` ist maßgeblich; die Auto-Erkennung von Unterkomponenten entfällt
    (`docs/operations.md:674-678`).
  - Eine Helm-Komponente außerhalb der Wurzel bekommt die `charts_dir`-Form von
    `lint-helm` und `helm-publish-dryrun` (`ci.yml.tmpl:122`).
  - Die Warnung `subdir_dockerfiles_unassigned` entfällt (`service.go:265`).
  - Der Bash-Rollback (`use_go_cli: false`) ist nicht mehr möglich; Drift meldet dort
    `error` (`docs/operations.md:1026-1034`). Der Go-Pfad ist seit 2026-07-26 Standard
    (`:1012-1013`).

  Für werft-api treffen nur der erste und der letzte Punkt zu (kein Chart, kein
  Dockerfile); `release.yml`, `prerelease.yml` und `cleanup.yml` blieben im
  nachgestellten Lauf gleich.
- **Drift und Sweep:** Ein Adopter mit sauberem Lock, der den Block hinzufügt, wird
  `stale-lock` (Manifest-Prüfsumme, `docs/operations.md:1055-1059`), und der Sweep
  öffnet den Re-Onboarding-PR. **werft-api ist `modified`** (1 e) und wird vom Sweep
  nicht angefasst (`docs/operations.md:293-295`), weder heute noch nach dem Manifest.
  Sein Re-Onboarding wird von Hand ausgelöst (Frage 7).
- **Semver:** `feat(onboard): …`, Minor-Release (`AGENTS.md:22-24`). Kein
  Atom-Vertrag ändert sich, das Manifest bekommt optionale Schlüssel, und ohne sie
  ändert sich nichts. Kein `feat!`.

## 6. Tests

- **Go, Manifest** (`internal/manifest/manifest_test.go`): in
  `TestParseValidManifest` ein Manifest mit vollem `ci`-Block und `release_type`; in
  `TestParseManifestRejects` je ein Fall für: leerer Block, `ci` ohne `atoms`,
  unbekannter Unterschlüssel (auch `shellcheck_version`), unbekannter Atomname,
  doppelter Atomname, Atomliste als Skalar, `mise_task` mit Leerzeichen oder `"`,
  `coverage_threshold` 101, `-1` und `achtzig`, leere `shell_paths`, Pfad mit `..`,
  mit führendem `/`, mit `:`, unquotiertes `*.sh`, `release_type: maven`.
  Gültig: `atoms: []`, `coverage_threshold: 0`, `mise_task: ci:eigen`, gequotetes
  `"*.sh"`, `release_type: simple`.
- **Go, Erkennung** (`internal/app/detect/mise_ci_test.go`, Tabelle erweitern):
  Rust-Repo mit `mise_task` → `mise_ci` wahr; Rust-Repo mit Task `ci`, `atoms: []`,
  ohne `mise_task` → wahr; dasselbe mit `atoms: [lint-rust]` → falsch; GitOps mit
  `mise_task` → falsch; `mise_task` ohne Task → wahr plus `declared_task_missing`;
  `ci:eigen` als `mise-tasks/ci/eigen` und als `[tasks."ci:eigen"]` erkannt. Alle
  Fälle aus PR #490 bleiben unverändert grün.
- **Go, Profil** (`internal/app/detect/service_test.go`): ohne Block kein
  `ci`-Schlüssel im JSON; `atoms: []` erscheint als `"atoms": []`; `shell_paths`
  ersetzt `shell.paths`, auch ohne `.sh`-Datei; `release_type: simple` auf einer
  Rust-Komponente ergibt `release_please_type: simple` bei `primary_language: rust`;
  `ci_declared_unused` für `lint-go` in einem Rust-Repo und für `shell_paths` ohne
  `lint-shell`.
- **Go, Legacy-Ausgabe** (`internal/app/detect/service_test.go`): `language: rust`,
  `release_type: simple` an der Wurzel ergibt `Legacy.ReleaseType == "simple"`; mit
  Dispatch-Override `go` ergibt es `go`; ohne `release_type` bleibt es `rust`.
- **Fixtures mit `expected/`**, geprüft über `golden_check_preview`
  (`tests/shell/onboard-render.bats:197-252`), weil nur Go Manifeste liest:
  - `ci-gate-go-mise-task/`: Go-Repo ohne `.sh`-Datei, `mise.toml`,
    `mise-tasks/ci-eigen`, Manifest mit `mise_task: ci-eigen` und
    `atoms: [lint-go, test-go]` — erwartet `secscan`, `lint-go-root`, `test-go-root`,
    `mise-ci` mit `["ci-eigen"]`. Das ist der Titel-Fall „`mise-ci` neben einem
    Lint-/Test-Job“ und der Beleg für den Trenner; in den Leerzeilentest
    `onboard-render.bats:285` aufnehmen.
  - `ci-gate-rust-simple/`: Cargo-Workspace mit zwei Membern und Wurzel-`[package]`,
    `mise.toml`, `mise-tasks/ci-eigen`, `tools/hooks/x.sh`, Manifest mit
    `components: [{path: ., language: rust, release_type: simple}]`,
    `atoms: [lint-rust, test-rust, lint-shell]`, `mise_task: ci-eigen`,
    `coverage_threshold: 85`, `shell_paths: ["mise-tasks/*", "tools/hooks/*.sh"]`
    (nicht `.claude/…` wie bei werft-api: `.gitignore` des Katalogs schließt
    `.claude/` aus, die Fixture-Datei käme nie ins Repo; erkannt würde
    `tools/**/*.sh`, die Liste ersetzt das) — erwartet
    `lint-rust-root`, `test-rust-root` mit Schwelle `85` als Literal und
    `rust_toolchain`/`clippy_args`/`cargo_llvm_cov_version` unverändert als
    `vars`-Ausdruck, `shellcheck` mit beiden Pfaden und unverändertem
    `shellcheck_version`-Ausdruck, `mise-ci`; `release-please-config.json` mit
    `release-type: simple` und einem Paket.
  - `ci-gate-empty/`: Rust-Repo mit Task `ci`, einer Datei `scripts/x.sh` und
    `atoms: []` (ohne `mise_task`, ohne `components`) — erwartet `secscan` und
    `mise-ci` mit `["ci"]`, **kein** `shellcheck`, obwohl das Profil ein Shell-Signal
    trägt, und vor `mise-ci` genau eine Leerzeile (Trenner `"\n"`); in den
    Leerzeilentest `onboard-render.bats:285` aufnehmen. Das ist der Fall aus 4.9
    (`.sh` vorhanden, `lint-shell` nicht freigegeben).
- **Byte-Identität:** keine bestehende `expected/`-Datei ändert sich (der PR-Diff
  zeigt unter `tests/fixtures/onboard/*/expected/` nur die drei neuen Fixtures), und
  die Bash-Goldens unter `tests/shell/golden/ci/` bleiben gleich. Das
  ist der Nachweis aus 5.
- **Engine-Parität:** `tests/conventions/check-engine-parity.sh` braucht keine
  Änderung. Für die neuen Fixtures mit Manifest verlangt es, dass Bash laut absagt
  und Go ein Profil liefert (`:63-75`); das ersetzt einen eigenen bats-Test der
  Bash-Absage. Für alle Fixtures ohne Manifest vergleicht es weiter Profile und
  Renderer beider Engines (`:79-108`) und sichert damit das geänderte Template unter
  beiden Renderern.
- **Gates:** `check-rendered-goldens.sh` und `check-template-scalar-quoting.py`
  müssen die neuen Bäume und Zweige annehmen (zur Lücke des Quoting-Gates siehe
  4.7); `go vet`, golangci-lint, 90 % Abdeckung der Go-Pfade (`AGENTS.md`).
- **Self-CI:** Der Job `onboard-preview-manifest-golden` (`.github/workflows/self-ci.yml:891-918`)
  prüft nur `go-root-multi-image`. Die neuen Fixtures laufen über `shell-tests`
  (bats). Keine Erweiterung des Jobs nötig.

## 7. Doku

- `docs/operations.md`
  - § 11.2 Schema v1: Block `ci` und Komponentenfeld `release_type` im Beispiel und
    in „Semantics“ (Freigaberegel, `atoms` als Pflicht, Vorrang vor `vars.SK_*`,
    Warnungen, Quoting von `shell_paths`), Validierungsabsatz (`:823-836`) um die
    neuen Muster.
  - § 11.1 „When you need it“: Punkte „Lint-/Test-Atome nur auf Freigabe, eigene Task
    für `mise-ci`“ und „Release-Typ unabhängig von der Sprache“.
  - § 5.3 (`:115`) und § 13 „Vom Onboarding gerenderter Job `mise-ci`“
    (`:1266-1284`): Bedingung 4 bezieht sich auf gerenderte Atome; mit
    `ci.mise_task` erscheint der Job auch neben Atomen. Der Satz „Es gibt keinen
    Schalter in `.github/onboard.yml`“ (`:1275`) wird ersetzt.
  - „Per-Adopter Overrides via Repository Variables“ (`:391-429`): Hinweis, dass
    `ci.coverage_threshold` die Variable `SK_COVERAGE_THRESHOLD` überstimmt; dazu die
    Zeile `SK_SHELLCHECK_VERSION`, die in der Tabelle fehlt, obwohl das Template sie
    liest (`ci.yml.tmpl:256`).
- `README.md`, Abschnitt Onboarding: ein Satz zu Freigabe und eigener Task.
- `docs/contracts.md`: keine Änderung (kein Atom, keine Action ändert sich).
- Kommentar am Kopf von `ci.yml.tmpl` (`:12-14`).

## 8. Entscheidungen (vormals offene Fragen an Soenne)

Soenne hat am 2026-12-11 jede Empfehlung übernommen. Begründung und verworfene
Alternativen bleiben zur Nachvollziehbarkeit stehen; werft-api hält dieselben
Entscheidungen in ADR 0025 fest.

1. **Ort der Angaben.** **Entschieden (Soenne, 2026-12-11): Block `ci` im
   Adopter-Manifest.**
   - Vorteile: bestehender Mechanismus für Renderzeit-Werte, versioniert und
     reviewbar, strenge Validierung, im Lock über `manifest_sha256`, Vorbild
     `severity` für „Manifest vor `vars`“.
   - Nachteile: nur Go; ein Repo mit Manifest verliert den Bash-Rollback.
   - Alternativen: (a) Namenskonvention ohne Manifest (`mise-tasks/ci-eigen` erkannt)
     liefe in beiden Engines, deckt aber Freigabe und Werte nicht ab; (b) eigene Datei
     `.github/onboard-ci.yml` wäre ein dritter Mechanismus; (c) Werte aus
     `mise.toml [tools]` bräuchten einen TOML-Parser, und die Schwelle steht dort nicht.
2. **Name der repo-eigenen Task.** **Entschieden (Soenne, 2026-12-11): frei wählbar im
   Manifest, der Katalog prüft nur das Zeichenmuster.** Für werft-api ein Name **ohne** `:`, weil dort
   `mise-tasks/ci` eine Datei ist und eine Dateitask `ci:…` ein Verzeichnis
   `mise-tasks/ci/` bräuchte (Annahme über mise, nicht geprüft). Alternative: feste
   Konvention im Katalog; einfacher zu erkennen, aber ein Name für alle Repos ohne
   zweiten Bedarf.
3. **Umfang der Freigabe.** **Entschieden (Soenne, 2026-12-11): nur die zehn
   Lint-/Test-Atome aus 4.2, einschließlich `lint-shell`.** Alternative: auch
   `tofu-validate` und die GitOps-Atome; ein Begriff für alle Prüfjobs, aber ADR 0025
   braucht es nicht, und
   die GitOps-Atome sind die einzige Prüfung solcher Repos.
4. **Rust-Toolchain.** **Entschieden (Soenne, 2026-12-11): kein Feld;** das Atom liest
   `rust-toolchain.toml`, solange `SK_RUST_TOOLCHAIN` leer ist, und heute ist keine
   Variable gesetzt.
   Alternative: bei gesetztem `ci`-Block `rust_toolchain: ""` als Literal rendern;
   garantiert „aus dem Repo“, ist aber eine stille Sonderregel.
5. **Fehlende Task: Warnung oder Abbruch.** **Entschieden (Soenne, 2026-12-11):
   Warnung `declared_task_missing` und trotzdem rendern,** wie `declared_file_missing`
   beim e2e-Skript. Ein Abbruch setzte Drift und Sweep für das Repo auf `error`.
6. **Bedingung 4 auf gerenderte Atome beziehen** (4.3). **Entschieden (Soenne,
   2026-12-11): ja,** sonst
   bekommt ein Repo mit `atoms: []` und Task `ci` weniger CI als ohne Manifest. Ohne
   Manifest ändert sich nichts.
7. **Re-Onboarding von werft-api läuft von Hand; wann?** Der Sweep fasst werft-api
   nicht an (`modified`). **Entschieden (Soenne, 2026-12-11): nach dem Release dieses
   PRs, nachdem werft-api Manifest und repo-eigene Task eingecheckt hat und nachdem
   der offene Release-PR #2 (`release 0.1.0`) gemergt ist** (Reihenfolge in ADR 0025,
   „Re-Onboarding von `werft-api`“). `initial-version` wirkt nur auf das
   erste Release (Annahme über release-please, nicht geprüft; werft-api prüft sie laut
   ADR 0025 vor dem Re-Onboarding am Quellcode oder an einem Testlauf); danach ist sein Wegfall
   durch das Re-Onboarding folgenlos, und der Onboarding-PR ändert außer `ci.yml`
   nur diese eine Zeile. Alternative: vorher onboarden und `initial-version` im
   Onboarding-PR von Hand zurücksetzen; dann bleibt werft-api `modified`. Ob das Feld
   ein Katalog-Feature werden soll, ist ein eigenes Thema, nicht Teil dieser Spec.
8. **Wurzel-Crate im Cargo-Workspace.** Mit `components: [{path: ., language: rust}]`
   bekommt werft-api einen Wurzel-Job; zusammen mit `--workspace` aus Katalog-PR 2
   deckt er alle Crates ab. Offen ist nur, ob die Auto-Erkennung (ohne Manifest)
   das Wurzel-Crate bei `[workspace]` plus `[package]` ebenfalls erfassen soll
   (`service.go:755-756`). **Entschieden (Soenne, 2026-12-11): nicht in diesem PR;
   eigenes Issue, falls ein zweites Repo ohne Manifest betroffen ist.**
9. **Versionssprung und Freigabe.** **Entschieden (Soenne, 2026-12-11): `feat:` und
   Minor-Release. Spec und Umsetzung liegen wie bei PR #490 im selben PR.**
10. **Release-Typ unabhängig von der Sprache.** Mit dem heutigen Schema gibt es für
    werft-api nur `language: generic` (release-please bleibt `simple`, aber
    Rust-Atome sind nie freigebbar) oder `language: rust` (Atome freigebbar, aber
    release-please kippt auf `rust`, der Onboarding-PR ändert mehr als `ci.yml`).
    **Entschieden (Soenne, 2026-12-11): Komponentenfeld `release_type` (4.5).** Vorteil: kleinste Erweiterung,
    dauerhaft (Drift und Sweep rendern es mit), macht die bestehende Warnung
    `language_override_not_applied` wahr. Nachteil: ein Feld mehr neben der Sprache.
    Alternativen: (a) Dispatch-Eingang `language` — wirkt nur einmal, Drift und Sweep
    verwerfen ihn (1 e); (b) `ci.atoms` rendert Atome unabhängig von
    `primary_language`, also `lint-rust` auch an einer `generic`-Komponente —
    vermischt Freigabe und Erkennung.
11. **`ci`-Block ohne `atoms`.** **Entschieden (Soenne, 2026-12-11): Pflichtfeld
    (4.2),** damit der Block nicht still alle erkannten Atome freigibt (fail-open);
    ADR 0025: „ein Atom wird nie eingebunden, wenn es schwächer prüft“. Nachteil: Wer nur `mise_task` setzen
    will, muss die gewünschten Atome ausdrücklich auflisten. Alternative: fehlende
    Liste heißt „alle wie heute“; bequemer, aber fail-open.
12. **Wie bekommen die Atome die Werkzeugversion des Repos?** Der `ci`-Block trägt
    bewusst keine Versionen (Nicht-Ziele). **Entschieden (Soenne, 2026-12-11): in
    Katalog-PR 2, wo die Atome ohnehin geändert werden, `lint-shell` und `test-rust`
    einen optionalen Eingang geben, der das Werkzeug zur Laufzeit über die `mise.toml`
    des Repos installiert (wie `mise-run.yml` mit gepinntem mise).** ADR 0025 nimmt
    `lint-rust` in denselben Schritt auf. Dann gibt es genau einen Pin, den
    Renovate schon pflegt. Bis dahin gibt werft-api `lint-shell` nicht frei, und
    shellcheck bleibt in der repo-eigenen Task. Alternativen: (a) Versionsfeld im
    Manifest plus Renovate-customManager für `.github/onboard.yml` und Abgleich in
    `check-pins` beim Adopter — zwei Pins, die Synchronität hängt am Adopter;
    (b) Renderzeit-Lesen aus `mise.toml` per Zeilenmuster — eingebrannter Wert, der
    für ein `modified`-Repo nie nachgezogen wird.
