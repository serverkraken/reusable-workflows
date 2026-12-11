# Atome: Cargo-Schalter, Toolchain aus `rust-toolchain.toml`, Werkzeuge aus `mise.toml` – Implementierungsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Freigegeben (Soenne, 2026-12-11; geprüft: Opus 5.5). Korrigiert nach dem Plan-Review vom 2026-12-11 (Urteil „nach Korrekturen“, Blocker B1–B4 eingearbeitet). Soennes Entscheidung zu B3: Output `failure_reason` an `test-rust` und `lint-shell` (Spec 4.8, Entscheidung 8).

**Ziel:** `lint-rust` und `test-rust` prüfen auf Wunsch so streng wie die lokale Stufe eines Adopters (`--workspace`, `--locked`, bei Clippy `--all-targets`). Beide installieren ausdrücklich die Toolchain aus `rust-toolchain.toml` und prüfen sie. `test-rust` (cargo-llvm-cov) und `lint-shell` (shellcheck, optional shfmt) holen ihre Werkzeuge auf Wunsch in der Version aus der `mise.toml` des Repos. `onboard` rendert diese Wünsche aus vier neuen Booleans im Manifest-Block `ci`. Ein Repo ohne die neuen Angaben bekommt Byte für Byte dieselben Dateien wie vorher.

**Architektur:** Die Schalter sind getypte Boolean-Eingänge, die im Skript über `env:` zu einem Bash-Array werden. Die Toolchain-Logik steht inline in beiden Rust-Atomen (sie checken den Katalog nicht aus) und wird mit `tests/shell/lib/extract-run-body.py` per bats getestet. Die Werkzeuge kommen über die neue Composite-Action `actions/setup-mise-tools` mit dem Skript `scripts/mise-tools.sh`. Nur die Go-Engine liest Manifeste: `internal/manifest` → `domain.CISpec` → `ci.yml.tmpl`. Die Bash-Engine bleibt unverändert.

**Tech Stack:** GitHub Actions (Reusable Workflows, Composite Actions), Bash, jq, bats, Go (Modul des Katalogs), gomplate 5.3.1, mise 2026.11.16 (Pin), `dtolnay/rust-toolchain@3c5f7ea`, `jdx/mise-action@90f833d` (v5.2.10).

**Spec:** [`docs/superpowers/specs/2026-12-11-atome-cargo-argumente-und-mise-werkzeuge-design.md`](../specs/2026-12-11-atome-cargo-argumente-und-mise-werkzeuge-design.md) (freigegeben von Soenne am 2026-12-11, geprüft von Opus 5.5; bindend sind auch die sieben Entscheidungen in Abschnitt 12).

**Bezug:**
- werft-api ADR 0025 „CI aus Katalog-Atomen, Zuschnitt der Katalog-PRs“ (`werft-api/docs/adr/0025-ci-aus-katalog-atomen-zuschnitt-der-katalog-prs.md`, angenommen 2026-12-11), dort „Katalog-PRs“ Punkt 2.
- Vorgänger: Spec [`2026-12-11-onboard-mise-ci-neben-atomen-design.md`](../specs/2026-12-11-onboard-mise-ci-neben-atomen-design.md) und Plan [`2026-12-11-onboard-mise-ci-neben-atomen.md`](2026-12-11-onboard-mise-ci-neben-atomen.md) (Katalog-PR 1, #492, veröffentlicht mit v5.1.0).
- Katalog-PR 3 (neue Atome) ist nicht Teil dieses Plans.

**Repo:** `/Users/msoent/SourceCode/serverkraken/reusable-workflows`, Worktree `.worktrees/feat-atome-cargo-argumente-und-mise-werkzeuge` (im Folgenden `<worktree>`), Branch `feat/atome-cargo-argumente-und-mise-werkzeuge`, Basis `e055ad9` (v5.1.0 plus Onboarding-Status), Spec committet als `d7e7902`.

---

## Hinweise

1. **Lokale Gesamtsuite.** Der Katalog hat weder `mise.toml` noch Taskfile; `mise run ci` und `task ci` gibt es hier nicht. Die vollständige lokale Suite ist der Block „Befehle (lokal)“ in `AGENTS.md` (actionlint, yamllint, Shell-Gates, Python-Gates, `bats tests/shell/`, `go vet` und `go test`). Er läuft genau zweimal: in Task 16 und in Task 19.
2. **Coverage-Ausgangswerte** (lokal gemessen an `d7e7902`): `internal/manifest` 93,3 %, `internal/app/detect` 96,7 %, `internal/domain` 56,9 %. `domain` bekommt nur Felder ohne Anweisungen. Für `manifest` und `detect` gilt: mindestens 90 % (`AGENTS.md`), und keiner der beiden fällt unter seinen Ausgangswert.
3. **Zeilenangaben der Spec** beziehen sich auf `e055ad9`. Abweichungen, die beim Lesen auffielen: Die Warnungen stehen in `internal/app/detect/ci_warnings.go:22-49` (die Signatur hat seit PR 1 den Parameter `miseCI`). `ciWarnings` wird in `service.go:272` aufgerufen, `ciSpecFrom` in `service.go:222`.
4. **Fixture-Pfad `.claude/` ist ignoriert** (`.gitignore:5`). Die Golden-Fixture nimmt `tools/hooks/*.sh` statt `.claude/hooks/*.sh` (wie PR 1, Hinweis 2).
5. **`grep` statt `rg` in bats:** Der CI-Runner hat kein ripgrep. In der lokalen Shell gilt `rg`/`fd` statt `grep`/`find`, nie `rg -rn`.
6. **Concurrency der Atome:** Die Gruppe von `lint-rust`/`test-rust` enthält `working_directory`, die von `lint-shell` die `paths`. Ein Workflow darf je Atom und Verzeichnis höchstens **zwei** Aufrufe haben (einer läuft, einer wartet; ein dritter verdrängte den wartenden). Die Paare in Task 13 halten das ein.

---

## Global Constraints

### Neue Eingänge und Secrets (exakt, Spec 4.1, 4.2, 4.5, 4.7, 4.8)

| Atom | Kind | Name | Typ | Required | Default | Wirkung |
|---|---|---|---|---|---|---|
| `lint-rust` | input | `workspace` | boolean | no | `false` | `cargo clippy --workspace` |
| `lint-rust` | input | `locked` | boolean | no | `false` | `cargo clippy --locked` |
| `lint-rust` | input | `all_targets` | boolean | no | `false` | `cargo clippy --all-targets` |
| `test-rust` | input | `workspace` | boolean | no | `false` | `cargo llvm-cov --workspace` |
| `test-rust` | input | `locked` | boolean | no | `false` | `cargo llvm-cov --locked` |
| `test-rust` | input | `tools_from_mise` | boolean | no | `false` | cargo-llvm-cov aus `mise.toml`, Aufruf `cargo-llvm-cov llvm-cov …` |
| `test-rust` | secret | `release_please_app_client_id` | — | no | — | nur bei `tools_from_mise: true` gebraucht |
| `test-rust` | secret | `release_please_app_private_key` | — | no | — | nur bei `tools_from_mise: true` gebraucht |
| `lint-shell` | input | `tools_from_mise` | boolean | no | `false` | shellcheck (und bei `shfmt: true` shfmt) aus `mise.toml` |
| `test-rust` | output | `failure_reason` | — | — | — | Why the job failed: `secrets_missing`, `unsupported_toolchain_file`, `toolchain_mismatch`, `tool_missing`, `tool_ambiguous`, `tool_source_outside_repo`, `tool_version_mismatch` or `rust_not_from_toolchain_file`. Empty when the job passed, failed on tests or coverage (or died before the checks ran). |
| `lint-shell` | output | `failure_reason` | — | — | — | Why the job failed: `tools_exclusive`, `tool_missing`, `tool_ambiguous`, `tool_source_outside_repo` or `tool_version_mismatch`. Empty when the job passed, failed on findings (or died before the checks ran). |

Diese Beschreibungen gelten wörtlich für `docs/contracts.md` (Form wie `:423`/`:443`) und für die `description` im Workflow.

**Werte von `failure_reason`** (Spec 4.8, Entscheidung 8; Muster `mise-run.yml:45-51`, `:79`):
- `test-rust`: `secrets_missing`, `unsupported_toolchain_file`, `toolchain_mismatch`, `tool_missing`, `tool_ambiguous`, `tool_source_outside_repo`, `tool_version_mismatch`, `rust_not_from_toolchain_file`.
- `lint-shell`: `tools_exclusive`, `tool_missing`, `tool_ambiguous`, `tool_source_outside_repo`, `tool_version_mismatch`.
- Rote Tests, zu niedrige Abdeckung und shellcheck-Funde lassen ihn leer.
- **Weg des Codes:** Die Prüfschritte des Atoms (`mise-secrets`, `mise-exclusive`, `toolchain-file`, `toolchain-check`) schreiben `failure_reason=<code>` direkt nach `$GITHUB_OUTPUT` (wie `mise-run`). Den Code aus der Composite-Action holt ein Atom-Schritt `id: mise-reason`, `if: always() && inputs.tools_from_mise`, aus `$RUNNER_TEMP/mise-tools.reason` (Klärung in Task 5, Step 0). Der Job-Output ist `${{ steps.mise-secrets.outputs.failure_reason || steps.mise-exclusive.outputs.failure_reason || steps.toolchain-file.outputs.failure_reason || steps.toolchain-check.outputs.failure_reason || steps.mise-reason.outputs.failure_reason }}` (je Atom nur die Schritte, die es hat).

- Clippy-Aufruf: `cargo clippy --no-deps [--workspace] [--all-targets] [--locked] -- $CLIPPY_ARGS`. `cargo fmt --check` bleibt **ohne** `--all` (Spec 4.1).
- Coverage-Aufruf: `cargo llvm-cov [--workspace] [--locked] --json --summary-only --output-path llvm-cov.json`, bei `tools_from_mise` `cargo-llvm-cov llvm-cov …` mit denselben Argumenten. Kein `all_targets` an `test-rust`, keine Doctests (Spec 4.2, 4.3).
- Die Schalter kommen über `env:` mit den Namen `SK_WORKSPACE`, `SK_LOCKED`, `SK_ALL_TARGETS`, `SK_TOOLS_FROM_MISE` ins Skript, nie per `${{ }}` in den Skripttext (Gate `check-run-interpolation.sh`). **Nicht** `CARGO_*`: cargo liest Umgebungsvariablen mit diesem Präfix als Konfiguration.
- `lint-shell`: Sind `tools_from_mise: true` und `shellcheck_version` nicht leer, bricht das Atom vor dem Token-Mint ab mit der Meldung `::error::shellcheck_version and tools_from_mise are mutually exclusive` und `failure_reason=tools_exclusive` (Spec 4.6).
- `test-rust`: Ist `tools_from_mise: true` und fehlt eines der zwei Secrets, bricht das Atom vor dem Mint ab mit `::error::tools_from_mise is set, but the secrets release_please_app_client_id and release_please_app_private_key are missing — pass them (secrets: inherit)` und `failure_reason=secrets_missing` (Muster `lint-go.yml:122`). `cargo_llvm_cov_version` wird dann nicht ausgewertet; die Summary sagt das.

### Toolchain-Datei (exakt, Spec 4.4)

- Schritt `toolchain-file` nur bei leerem `rust_toolchain`. Suche ab `working_directory` aufwärts bis einschließlich `$GITHUB_WORKSPACE`: je Verzeichnis zuerst `rust-toolchain.toml`, dann `rust-toolchain`.
- TOML: Im Abschnitt `[toolchain]` gelten nur die Zeile `channel = "…"` und eine **einzeilige** `components = [ … ]`. `profile` und `targets` werden ignoriert.
- Altform `rust-toolchain`: Beginnt die erste Zeile mit `[toolchain]`, wird die Datei als TOML gelesen. Sonst ist die erste Zeile, ohne Leerraum an den Rändern, der Kanalname.
- Fehler `unsupported_toolchain_file` (mit Pfad und, wo vorhanden, dem Wert; zusätzlich `failure_reason=unsupported_toolchain_file` nach `$GITHUB_OUTPUT`, ebenso `toolchain_mismatch` unten) bei mehrzeiligen `components`, bei `path = …`, bei fehlendem `channel` und bei einem Kanal gegen `^[A-Za-z0-9._-]+$` oder einer Komponente gegen `^[A-Za-z0-9_-]+$`.
- Ausgaben: `channel`, `components` (kommagetrennt, nackte Namen ohne Anführungszeichen und Klammern, z. B. `rustfmt,clippy`) und `source` (Pfad relativ zu `$GITHUB_WORKSPACE`).
- Installation: **ein** Schritt `dtolnay/rust-toolchain@3c5f7ea28cd621ae0bf5283f0e981fb97b8a7af9 # master` mit `toolchain: ${{ inputs.rust_toolchain || steps.toolchain-file.outputs.channel || 'stable' }}`. `components` sind die des Atoms (`rustfmt, clippy` bzw. `llvm-tools-preview`), bei nicht leerer Ausgabe gefolgt von `, <components aus der Datei>`. Der Pin `@29eef33` (stable) entfällt.
- Schritt `toolchain-check` nur bei Kanal aus der Datei. Er liest das zweite Feld `v` von `rustc --version` im `working_directory`. Ist der Kanal numerisch (`^[0-9]+\.[0-9]+(\.[0-9]+)?$`), muss `v == channel` gelten oder `v` mit `channel.` beginnen, sonst Fehler `toolchain_mismatch`. Andere Kanäle werden nur ausgegeben.
- Die Summary-Zeile lautet `**Toolchain:** <v> (<source>)`, ohne Datei `**Toolchain:** <v> (stable)` bzw. `(rust_toolchain input)`.

### Werkzeuge aus `mise.toml` (exakt, Spec 4.5, Entscheidung 7)

| Binary | Zulässige Schlüssel | Versionsprobe |
|---|---|---|
| `shellcheck` | `shellcheck`, `aqua:koalaman/shellcheck`, `github:koalaman/shellcheck` | `shellcheck --version`, Zeile `version:`, zweites Feld |
| `shfmt` | `shfmt`, `aqua:mvdan/sh`, `github:mvdan/sh` | `shfmt --version`, führendes `v` entfernt |
| `cargo-llvm-cov` | `aqua:taiki-e/cargo-llvm-cov`, `github:taiki-e/cargo-llvm-cov` | `cargo-llvm-cov llvm-cov --version`, zweites Feld |

Fehlercodes von `scripts/mise-tools.sh`. Jeder steht als `::error::<code>: <Text>` auf stderr, als `failure_reason=<code>` in `$GITHUB_OUTPUT` **und** als einzige Zeile in `$RUNNER_TEMP/mise-tools.reason` (für das Atom, siehe „Weg des Codes“), danach Exit 1:

| Code | Bedingung |
|---|---|
| `unknown_tool` | Binary nicht in der Tabelle (Annahme A11) |
| `tool_missing` | kein zulässiger Schlüssel in `mise ls --current --json`; der Text nennt die fehlende Zeile, z. B. `"aqua:taiki-e/cargo-llvm-cov" = "<version>"` unter `[tools]` in `mise.toml` |
| `tool_ambiguous` | mehr als ein zulässiger Schlüssel |
| `tool_source_outside_repo` | das physische Verzeichnis von `source.path` (`cd … && pwd -P`) liegt nicht unter dem physischen `$GITHUB_WORKSPACE` oder existiert nicht (Muster `scripts/osm-extract-plan.sh:75-76`; kein `realpath -m`, das gibt es auf macOS nicht) |
| `rust_not_from_toolchain_file` | nur mit `--check-rust-source`: Eintrag `rust` vorhanden, dessen `source.path` nicht auf `rust-toolchain.toml` oder `rust-toolchain` endet |
| `tool_version_mismatch` | die Versionsprobe meldet nicht die Version, die mise nach der Installation führt (Annahme A4) |

- mise-Pin: `MISE_VERSION: '2026.11.16'` mit Marker `# renovate: datasource=github-releases depName=jdx/mise` in `actions/setup-mise-tools/action.yml`, gleich wie `mise-run.yml:76-77`. Gleicher SHA von `jdx/mise-action` (`90f833d396d0cc3674b631d2d225e306476c303a # v5.2.10`). Ein bats-Test hält beides gleich (Entscheidung 6).
- Isolation wie `mise-run.yml:165-178` (`MISE_DATA_DIR`, `MISE_CACHE_DIR`, `MISE_STATE_DIR`, `XDG_{DATA,CACHE,STATE,CONFIG}_HOME` unter `$RUNNER_TEMP/mise`). Die Summary des Atoms entfernt `$RUNNER_TEMP/mise` als letzten Befehl.
- `MISE_GITHUB_TOKEN: ${{ github.token }}` nur im Install-Schritt der Composite-Action.
- Token für den Katalog-Checkout in `test-rust` und `lint-shell`: `permission-contents: read`. Beide Checkouts in `lint-shell` laufen mit `persist-credentials: false`. In `test-rust` gilt das ebenfalls für den Katalog-Checkout; der Adopter-Checkout bekommt `persist-credentials: ${{ !inputs.tools_from_mise }}` (Annahme A5).

### Manifest, Profil, Template (exakt, Spec 4.9)

- Manifest-Block `ci`, flache optionale Schlüssel, gelesen mit `optionalBool`: `tools_from_mise`, `cargo_workspace`, `cargo_locked`, `cargo_all_targets`. Fehlen und `false` bedeuten dasselbe. Ein Nicht-Boolean meldet `line <n>: expected true or false`.
- `domain.CISpec`: `ToolsFromMise`, `CargoWorkspace`, `CargoLocked`, `CargoAllTargets`, alle `bool` mit JSON-Tag `<schlüssel>,omitempty`.
- Template: `lint-rust-<suffix>` bekommt nach `clippy_args` je gesetztem Schalter eine Zeile, in der Reihenfolge `workspace: true`, `locked: true`, `all_targets: true`. `test-rust-<suffix>`: an der Stelle von `cargo_llvm_cov_version` steht bei `tools_from_mise` nichts, danach folgen `workspace: true`, `locked: true` und `tools_from_mise: true`. `shellcheck`: bei `tools_from_mise` steht `tools_from_mise: true` statt `shellcheck_version`.
- Warnungen: `ci_declared_unused` für `cargo_workspace`/`cargo_locked` ohne gerendertes `lint-rust` oder `test-rust`, für `cargo_all_targets` ohne gerendertes `lint-rust` und für `tools_from_mise` ohne gerendertes `test-rust` oder `lint-shell`. Dazu `declared_file_missing` mit Path `mise.toml` für `tools_from_mise` ohne reguläre Datei `mise.toml` an der Wurzel (Annahme A9).

### Arbeitsregeln

- **Byte-Identität:** Kein bestehendes `tests/fixtures/onboard/*/expected/` und nichts unter `tests/shell/golden/` ändert sich. Nach jeder Task, die Template oder Detect berührt: `git -C <worktree> status --short tests/fixtures/onboard tests/shell/golden | grep -v ci-gate-rust-strict` ist leer.
- **`UPDATE_GOLDEN` ist verboten**, außer in Task 11, Step 3, mit Filter auf `ci-gate-rust-strict`.
- **Bash-Engine unverändert:** keine Änderung an `scripts/onboard-*.sh` und `tests/conventions/check-engine-parity.sh`.
- **`mise-run.yml` unverändert** (Entscheidung 6).
- **Portables Bash:** Alles, was bats lokal ausführt (Skripte, extrahierte `run:`-Rümpfe), läuft auch unter macOS-bash und BSD-Werkzeugen: kein `grep -P`, kein `sed -r`, kein `realpath -m`, kein `readlink -f`; Pfade über `cd … && pwd -P`.
- **Tests mit Biss:** Jeder neue Test ist vor der Umsetzung rot (bei neuen Go-Typen zählt der Kompilierfehler). Go-Tests tabellengetrieben, `go test -shuffle=on`. bats-Tests prüfen Verhalten (Exit-Code, Ausgabe, aufgerufene Argumente), nicht Dateitext, außer wo die Prüfung genau der Dateitext ist (Pin-Gleichheit).
- **Vertrag und Doku im selben Commit** (`AGENTS.md`): Jede Task, die einen Eingang, ein Secret oder eine Composite-Action anlegt, ändert `docs/contracts.md` mit. `check-contracts.sh` und `check-contract-defaults.py` laufen in jeder solchen Task.
- **Actions per SHA gepinnt** mit Trailer `# vX.Y.Z` bzw. `# master`. Nur Pins, die es im Repo schon gibt (siehe oben); kein neuer Dritt-Pin.
- **Arbeitsweise:** Alle Tasks laufen nacheinander im einen Worktree auf dem einen Branch. Kein `wb repo start`, keine weiteren Worktrees. Die Wellen unten zeigen nur, was sich nicht berührt.
- **Commits:** erst `git -C <worktree> add <alle Pfade aus „Files“>` (gezielt, nie `-A`), `git -C <worktree> diff --cached --stat` zeigt genau diese Dateien. Dann in **einem** Aufruf `cd <worktree> && wb repo commit <typ> -s <scope> --trailer "Co-Authored-By: Claude <Modell> 5.5 <noreply@anthropic.com>" <Betreff>`. `<Modell>` ist das Modell, das die Task umsetzt (`Haiku`, `Sonnet`, `Opus`, `Fable`). Kein `-m`, kein `-a`. Push nur mit `cd <worktree> && wb repo push`.
- **Commit-Typen:** `feat` für neue Atom-Eingänge, Composite-Action, Manifest-Schlüssel, Template und Warnungen (Minor). `test` für reine Fixtures und Goldens. `ci` für Self-CI-, Nightly- und Paritäts-Workflows. `docs` für Plan und Doku. Kein `feat!`. Scopes: `atoms` (Workflows, Actions, Skripte), `onboard` (Go, Template), `self-ci`, `docs`.
- **Release:** nie von Hand taggen, `CHANGELOG.md` nicht anfassen. release-please öffnet nach dem Merge den Release-PR (erwartet 5.2.0). Den **mergt immer Soenne**.

## Review Focus

1. **Byte-Identität ohne neue Angaben:** Template ohne die vier Schlüssel unverändert, Default-Aufrufe der Atome gleich (`cargo clippy --no-deps -- …`, `cargo llvm-cov --json …`, Summary-Zeile `| cargo clippy |`). → Tasks 4, 5, 9, 11, 16.
2. **Einschleusung über die Toolchain-Datei:** Kanal und Komponenten landen bei dtolnay per `${{ }}` im `run:` eines Dritten. Nur die Muster aus den Global Constraints kommen durch. → Task 3 (Fälle mit `;`, Leerzeichen, `$`).
3. **Token-Umfang:** `permission-contents: read`, `persist-credentials: false`, Secrets in `test-rust` optional und nur bei `tools_from_mise` gebraucht, `MISE_GITHUB_TOKEN` nur im Install-Schritt. → Tasks 2, 5, 6.
4. **Ein Pin je Werkzeug:** kein Fallback auf den Katalog-Pin bei `tools_from_mise`, harte Fehler statt Warnung, Versionsprobe nach der Installation. → Tasks 1, 13.
5. **Biss der Schalter und Ablehnungen:** Jeder Schalter wird nachts von einer Fixture belegt, die nur mit ihm rot wird; das Gegenstück ohne Schalter muss grün sein. Jede Ablehnung muss mit dem richtigen `failure_reason` scheitern. → Tasks 5, 6, 13.
6. **Toolchain für alle Aufrufer:** Eine Datei-Toolchain wird jetzt ausdrücklich installiert und geprüft (Risiko 10.1). → Task 3 (Commit-Rumpf als Release-Notiz), Task 14 (self-hosted).

---

## Dateien

| Datei | Task |
|---|---|
| `scripts/mise-tools.sh` (neu), `tests/shell/mise-tools.bats` (neu) | 1 |
| `actions/setup-mise-tools/action.yml` (neu), `tests/shell/mise-version-pin.bats` (neu), `docs/contracts.md` | 2 |
| `.github/workflows/lint-rust.yml`, `.github/workflows/test-rust.yml`, `tests/shell/rust-toolchain-file.bats` (neu), `docs/contracts.md` | 3 |
| `.github/workflows/lint-rust.yml`, `tests/shell/rust-cargo-args.bats` (neu), `docs/contracts.md` | 4 |
| `.github/workflows/test-rust.yml`, `tests/shell/rust-cargo-args.bats`, `docs/contracts.md`, `README.md` (Pin-Zähler) | 5 |
| `.github/workflows/lint-shell.yml`, `tests/shell/lint-shell-mise.bats` (neu), `docs/contracts.md` | 6 |
| `internal/manifest/ci.go`, `internal/manifest/manifest_test.go` | 7 |
| `internal/domain/profile.go`, `internal/domain/profile_test.go`, `internal/app/detect/manifest_ci.go`, `internal/app/detect/service_test.go` | 8 |
| `docs/adopter-templates/skeletons/ci.yml.tmpl`, `tests/shell/onboard-render.bats` | 9 |
| `internal/app/detect/ci_warnings.go`, `internal/app/detect/ci_warnings_test.go` | 10 |
| `tests/fixtures/onboard/ci-gate-rust-strict/` (neu), `tests/shell/onboard-render.bats` | 11 |
| `tests/fixtures/lint-test/rust-workspace/` (neu), `tests/fixtures/shell-mise/` (neu), `.github/workflows/self-ci.yml` | 12 |
| `tests/fixtures/lint-test/rust-{member-clippy,test-clippy,member-test-fail,stale-lock,mise-missing}/` (neu), `.github/workflows/failure-paths-nightly.yml` | 13 |
| `.github/workflows/nightly-runner-parity.yml` | 14 |
| `docs/operations.md`, `README.md` | 15 |

Nicht angefasst: `.github/workflows/mise-run.yml`, `scripts/onboard-*.sh`, `tests/conventions/*`, `actions/install-shellcheck/`, alle bestehenden `expected/`-Bäume, `tests/shell/golden/`, `CHANGELOG.md`.

---

## PR-Schnitt und Reihenfolge

| PR | Branch | Inhalt | Commit-Typen | Release |
|---|---|---|---|---|
| 2 (Katalog) | `feat/atome-cargo-argumente-und-mise-werkzeuge` | Spec (schon committet), Tasks 0–20 | `docs`, `feat`, `test`, `ci` | minor (5.2.0) |

Ausgeführt wird in der Reihenfolge 0 bis 20. Wellen sind nur ein Hinweis auf Unabhängigkeit:

| Welle | Tasks | unabhängig? | braucht |
|---|---|---|---|
| A | 0 | – | – |
| B | 1, 3, 7 | ja, getrennte Dateien | A |
| C | 2 · 4 · 8 | ja | 2: 1 · 4: 3 · 8: 7 |
| D | 5 → 6 · 9 → 10 | 5/6 unabhängig von 9/10 | 5: 2, 3, 4 (wegen `rust-cargo-args.bats`) · 6: 2, 5 (Weg von `failure_reason`) · 9, 10: 8 |
| E | 11 · 12 | ja | 11: 9, 10 · 12: 4, 5, 6 |
| F | 13 · 14 | ja | 13: 12 · 14: 12 |
| G | 15 → 16 → 17 → 18 → 19 → 20 | nein | alle |

Modelle: haiku 14 (Tasks 0, 2, 4, 7, 8, 10, 11, 12, 13, 14, 15, 16, 19, 20), sonnet 6 (Tasks 1, 3, 5, 6, 9, 18, Begründung je Task), fable 1 (Task 17), opus 0.

---

### Task 0: Plan committen und spiegeln

**Modell:** haiku · Welle A

**Files:**
- Add: `docs/superpowers/plans/2026-12-11-atome-cargo-argumente-und-mise-werkzeuge.md` (diese Datei)
- Modify: `docs/superpowers/specs/2026-12-11-atome-cargo-argumente-und-mise-werkzeuge-design.md` (Ergänzung Output `failure_reason`, Entscheidung 8)

- [x] **Step 1:** `git -C <worktree> status --short` zeigt genau den Plan als neu und die Spec als geändert.
- [x] **Step 2:** `git -C <worktree> add docs/superpowers/plans/2026-12-11-atome-cargo-argumente-und-mise-werkzeuge.md docs/superpowers/specs/2026-12-11-atome-cargo-argumente-und-mise-werkzeuge-design.md`, dann `cd <worktree> && wb repo commit docs -s docs --trailer "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>" Plan und Output failure_reason für Cargo-Schalter und Werkzeuge aus mise.toml`.
- [x] **Step 3:** Spec und Plan mit `flow_sync_file` am Knoten des Katalogs spiegeln (Typ `spec` bzw. `plan`, `cwd` = `<worktree>`). Ist flow-next nicht erreichbar: das melden und über den Skill `flow-outbox-befuellen` ablegen.

---

### Task 1: Skript `scripts/mise-tools.sh`

**Modell:** sonnet · Welle B. **Begründung:** sicherheitsrelevant. Das Skript entscheidet, welcher Pfad vorn in `PATH` landet, prüft, ob eine Quelle im Checkout liegt, und liest Ausgaben von mise mit jq. Dazu kommt ein Stub für `mise` mit mehreren Unterbefehlen, dessen Fehler sonst grüne Tests ohne Biss ergeben.

**Files:**
- Create: `scripts/mise-tools.sh` (Modus 0755)
- Create: `tests/shell/mise-tools.bats`

**Schnittstelle:**
- Aufruf: `mise-tools.sh [--check-rust-source] <binary>...`, Arbeitsverzeichnis = `working_directory` des Adopters.
- Umgebung: `GITHUB_WORKSPACE` (Wurzel des Checkouts), `GITHUB_PATH`, `GITHUB_OUTPUT`, optional `MISE_GITHUB_TOKEN` (wird nur durchgereicht).
- Ablauf: Argumente prüfen (`unknown_tool`), `mise trust --all`, dann `mise ls --current --json` (einmal, Ergebnis in Variable). Je Binary werden die zulässigen Schlüssel als Treffer gezählt (`jq 'has($k)'`), danach folgen `tool_missing`, `tool_ambiguous` und `tool_source_outside_repo`. Mit `--check-rust-source` kommt die Rust-Prüfung dazu. **Erst wenn alle Binaries aufgelöst sind**, wird installiert: je Schlüssel `mise install <key>`. Danach liest ein zweites `mise ls --current --json` die Soll-Version `.[key][0].version` (Annahme A4). `dirname "$(mise which <binary>)"` geht als Zeile nach `$GITHUB_PATH` und für die Probe vorn in das lokale `PATH`. Die Versionsprobe folgt der Tabelle, bei Abweichung `tool_version_mismatch`.
- Ausgabe in `$GITHUB_OUTPUT`: `summary=<binary> <version> (mise.toml: <key>)`, mehrere mit `, ` verbunden; im Fehlerfall `failure_reason=<code>`. Im Fehlerfall zusätzlich `printf '%s\n' "<code>" > "$RUNNER_TEMP/mise-tools.reason"` (das Atom liest die Datei, Global Constraints „Weg des Codes“); bei Erfolg wird eine vorhandene Datei entfernt.
- Kopfkommentar: Zweck, Verweis auf Spec 4.5 und Entscheidungen 4 und 7, warum kein Fallback auf den Katalog-Pin, warum der Kurzname `cargo-llvm-cov` fehlt (nicht in der mise-Registry). `set -euo pipefail`, Tabelle als `declare -A`.

- [ ] **Step 1: Tests schreiben.** `tests/shell/mise-tools.bats`. In `setup` entsteht `$WORK` mit `ws/` (als `GITHUB_WORKSPACE`), `tmp/` (als `RUNNER_TEMP`), `fremd/mise.toml` (Quelle außerhalb), `ws/mise.toml` (leer, nur damit der Pfad existiert), `bin/mise` als Stub und leere Dateien für `GITHUB_PATH` und `GITHUB_OUTPUT`. Der Stub protokolliert jeden Aufruf nach `$WORK/mise.log`:
  - `trust` gibt Exit 0.
  - `ls --current --json` gibt `$MISE_LS_JSON` aus (Testvariable, mit `jq -n` gebaut). Ist zusätzlich `$MISE_LS_JSON_AFTER` gesetzt, liefert der zweite Aufruf diesen Wert.
  - `install <key>` legt unter `$WORK/inst/<binary>/` ein Fake-Binary an, das die Version aus `$FAKE_VERSION` im Format der Tabelle meldet (`version: X` für shellcheck, `vX` für shfmt, `cargo-llvm-cov X` für `cargo-llvm-cov llvm-cov --version`).
  - `which <binary>` gibt `$WORK/inst/<binary>/<binary>` aus.

  Der Helfer `ls_entry <key> <version> <path> [<type>]` baut ein Objekt `{<key>: [{version, requested_version, installed: false, source: {type, path}}]}`. Fälle (je ein `@test`):

| Test | Aufruf und Daten | erwartet |
|---|---|---|
| `ein Treffer installiert und setzt PATH` | `cargo-llvm-cov`, Schlüssel `aqua:taiki-e/cargo-llvm-cov` 0.9.1 aus `ws/mise.toml`, `FAKE_VERSION=0.9.1` | Exit 0; `mise.log` enthält `install aqua:taiki-e/cargo-llvm-cov`; `GITHUB_PATH` enthält `$WORK/inst/cargo-llvm-cov`; `GITHUB_OUTPUT` enthält `summary=cargo-llvm-cov 0.9.1 (mise.toml: aqua:taiki-e/cargo-llvm-cov)` |
| `kein Treffer: tool_missing nennt die Zeile` | `cargo-llvm-cov`, JSON `{}` | Exit 1; Ausgabe enthält `tool_missing` und `"aqua:taiki-e/cargo-llvm-cov" = `; `mise.log` ohne `install` |
| `zwei Treffer: tool_ambiguous` | `shellcheck`, Schlüssel `shellcheck` und `aqua:koalaman/shellcheck` | Exit 1, `tool_ambiguous`, kein `install` |
| `Quelle außerhalb des Checkouts` | `shellcheck`, `source.path` = `$WORK/fremd/mise.toml` | Exit 1, `tool_source_outside_repo` |
| `Quelle mit .. hinaus` | `source.path` = `$WORK/ws/../fremd/mise.toml` | Exit 1, `tool_source_outside_repo` |
| `Versionsprobe weicht ab` | Treffer 0.12.0, `FAKE_VERSION=0.10.0` | Exit 1, `tool_version_mismatch`, `GITHUB_PATH` bleibt leer |
| `shfmt meldet v3.15.0 bei 3.15.0` | `shfmt`, Schlüssel `aqua:mvdan/sh` 3.15.0, `FAKE_VERSION=3.15.0` (Fake gibt `v3.15.0` aus) | Exit 0 |
| `rust aus mise.toml mit --check-rust-source` | `--check-rust-source cargo-llvm-cov`, dazu Eintrag `rust` mit `source.path` = `$WORK/ws/mise.toml` | Exit 1, `rust_not_from_toolchain_file`, kein `install` |
| `rust aus mise.toml ohne Schalter` | dasselbe ohne `--check-rust-source` | Exit 0 |
| `rust aus rust-toolchain.toml mit Schalter` | `rust` mit `source.path` = `$WORK/ws/rust-toolchain.toml`, Typ `idiomatic-version-file` | Exit 0 |
| `rust fehlt mit Schalter` | kein Eintrag `rust` | Exit 0 (Annahme A7) |
| `unbekanntes Binary` | `node` | Exit 1, `unknown_tool`, `mise.log` ohne `ls` |
| `zwei Binaries, erstes fehlt` | `shellcheck shfmt`, nur shfmt vorhanden | Exit 1, `tool_missing` für shellcheck, kein `install` (erst auflösen, dann installieren) |
| `Soll-Version nach der Installation` | Treffer mit `version` `0.12` vor und `0.12.0` nach der Installation (`MISE_LS_JSON_AFTER`), `FAKE_VERSION=0.12.0` | Exit 0 |
| `failure_reason im Output und in der Datei` | wie `kein Treffer` | `GITHUB_OUTPUT` enthält `failure_reason=tool_missing`; `$RUNNER_TEMP/mise-tools.reason` enthält genau `tool_missing` |
| `Erfolg räumt alte Grund-Datei weg` | `mise-tools.reason` vorab mit `tool_missing` anlegen, dann wie `ein Treffer` | Exit 0, Datei fehlt |
| `Quelle per Symlink hinaus` | `ws/link` als Symlink auf `$WORK/fremd` zur Laufzeit, `source.path` = `$WORK/ws/link/mise.toml` | Exit 1, `tool_source_outside_repo` |

- [ ] **Step 2:** `cd <worktree> && bats tests/shell/mise-tools.bats` → rot (Skript fehlt).
- [ ] **Step 3: Umsetzen** nach „Schnittstelle“. Pfadvergleich nach dem Muster `scripts/osm-extract-plan.sh:75-76`: `ws_real="$(cd "$GITHUB_WORKSPACE" && pwd -P)"`, `src_dir="$(cd "$(dirname "$path")" 2>/dev/null && pwd -P)" || fail tool_source_outside_repo …`, gültig nur `[[ "$src_dir" == "$ws_real" || "$src_dir" == "$ws_real"/* ]]`. Die Tests „Quelle außerhalb“ und „Quelle mit .. hinaus“ legen `$WORK/fremd/mise.toml` an. Kein `realpath -m` (fehlt auf macOS), kein `eval`, kein `${{ }}`, Schlüssel nur als jq-Argument (`--arg`).
- [ ] **Step 4:** `bats tests/shell/mise-tools.bats` grün. `shellcheck -x -S style scripts/mise-tools.sh` ohne Fund. `bash tests/conventions/check-no-symlinks.sh` grün.
- [ ] **Step 5:** `git -C <worktree> add scripts/mise-tools.sh tests/shell/mise-tools.bats` (danach `git -C <worktree> ls-files -s scripts/mise-tools.sh` → `100755`), dann `cd <worktree> && wb repo commit feat -s atoms --trailer "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>" Skript löst Werkzeuge aus mise.toml auf und prüft die Version`.

---

### Task 2: Composite-Action `actions/setup-mise-tools`

**Modell:** haiku · Welle C, nach Task 1

**Files:**
- Create: `actions/setup-mise-tools/action.yml`
- Create: `tests/shell/mise-version-pin.bats`
- Modify: `docs/contracts.md` (Abschnitt „Composite Actions“, nach `actions/install-shellcheck`)

**Schnittstelle der Action:**
- Inputs: `tools` (required, durch Leerzeichen getrennte Binaries), `working_directory` (default `'.'`), `check_rust_source` (default `'false'`).
- Outputs: `summary` und `failure_reason` (aus dem Install-Schritt).
- Schritte:
  1. `Isolate mise state`: wörtlich die sieben Zeilen aus `mise-run.yml:165-178` nach `$GITHUB_ENV`, dazu `MISE_VERSION`. Die Version steht in `env:` des Schritts als `MISE_VERSION: '2026.11.16'` direkt unter `# renovate: datasource=github-releases depName=jdx/mise`; der Schritt schreibt `echo "MISE_VERSION=${MISE_VERSION}" >> "$GITHUB_ENV"`.
  2. `Setup mise`: `jdx/mise-action@90f833d396d0cc3674b631d2d225e306476c303a # v5.2.10` mit `version: ${{ env.MISE_VERSION }}`, `install: false`, `cache: false`, `env: false`, `export_path: false` und dem Kommentar zum Cache aus `mise-run.yml:180-183`.
  3. `Resolve and install tools` (`id: install`): `working-directory: ${{ inputs.working_directory }}`, `env:` mit `TOOLS`, `CHECK_RUST_SOURCE` und `MISE_GITHUB_TOKEN: ${{ github.token }}` samt dem ehrlichen Kommentar aus `mise-run.yml:196-200`. `run:` setzt `args=()`, fügt bei `CHECK_RUST_SOURCE == true` `--check-rust-source` hinzu, `read -ra tools <<<"$TOOLS"` und ruft `bash "$GITHUB_ACTION_PATH/../../scripts/mise-tools.sh" "${args[@]}" "${tools[@]}"`.
- Kopfkommentar: Zweck, Verweis auf Spec 4.5, dass das **Atom** am Ende `$RUNNER_TEMP/mise` und `$RUNNER_TEMP/mise-tools.reason` entfernt (Composite-Actions haben keinen Post-Schritt), dass `mise-run.yml` bewusst nicht diese Action nutzt (Entscheidung 6). Außerdem: `Isolate mise state` schreibt `MISE_*` und `XDG_*` nach `$GITHUB_ENV`, also sehen auch spätere Schritte des Jobs (in `test-rust` die Adopter-Tests) diese Werte; das ist unschädlich, weil es nur Verzeichnisse unter `$RUNNER_TEMP` sind. Und: Den Fehlergrund liest das Atom aus `$RUNNER_TEMP/mise-tools.reason`, weil nicht belegt ist, dass Outputs einer gescheiterten Composite-Action ankommen.

- [ ] **Step 1: Tests schreiben.** `tests/shell/mise-version-pin.bats` mit drei `@test`s; Werte per `grep`/`sed` aus den Dateien gelesen:
  - `MISE_VERSION ist in mise-run und setup-mise-tools gleich`: Wert nach `MISE_VERSION:` in `.github/workflows/mise-run.yml` und in `actions/setup-mise-tools/action.yml`, beide nicht leer und gleich.
  - `jdx/mise-action hat in beiden denselben SHA`: die 40 Hex nach `jdx/mise-action@` in beiden Dateien gleich.
  - `Renovate-Marker steht direkt über MISE_VERSION`: in der Action ist die Zeile vor `MISE_VERSION:` der Marker mit `depName=jdx/mise`.
- [ ] **Step 2:** `bats tests/shell/mise-version-pin.bats` → rot (Datei fehlt).
- [ ] **Step 3: Umsetzen** nach „Schnittstelle“. In `docs/contracts.md` einen Abschnitt `### \`actions/setup-mise-tools\`` in der Tabellenform der Nachbarn (`install-shellcheck`), mit den drei Inputs samt Defaults, den zwei Outputs und einem Satz zum Zweck. Die Tabelle der Binaries steht in `docs/operations.md` (Task 15).
- [ ] **Step 4:** `bats tests/shell/mise-version-pin.bats` grün. Dazu grün: `bash tests/conventions/check-contracts.sh`, `python3 tests/conventions/check-contract-defaults.py`, `python3 tests/conventions/check-renovate-markers.py`, `bash tests/conventions/check-run-interpolation.sh` und `pipx run yamllint actions/`.
- [ ] **Step 5:** `git -C <worktree> add actions/setup-mise-tools/action.yml tests/shell/mise-version-pin.bats docs/contracts.md`, dann `cd <worktree> && wb repo commit feat -s atoms --trailer "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>" Composite-Action setup-mise-tools mit demselben mise-Pin wie mise-run`.

---

### Task 3: Toolchain aus `rust-toolchain.toml` in beiden Rust-Atomen

**Modell:** sonnet · Welle B. **Begründung:** Die Änderung gilt für **alle** Aufrufer ohne neuen Eingang. Kanal und Komponenten aus der Adopter-Datei landen bei dtolnay per `${{ }}` im `run:` eines Dritten, also ist die Mustersperre die einzige Schranke gegen Shell-Einschleusung. Außerdem müssen zwei Workflows denselben Rumpf tragen.

**Files:**
- Modify: `.github/workflows/lint-rust.yml`, `.github/workflows/test-rust.yml`
- Create: `tests/shell/rust-toolchain-file.bats`
- Modify: `docs/contracts.md` (`rust_toolchain` in `lint-rust.yml` und `test-rust.yml`)

**Schritte in beiden Atomen** (nach `actions/checkout`, ersetzt die zwei `dtolnay`-Schritte):
1. `Read rust-toolchain file` mit `id: toolchain-file`, `if: inputs.rust_toolchain == ''`, `env:` `WD: ${{ inputs.working_directory }}`; Regeln aus den Global Constraints. Kommentar: Begründung der Mustersperre (dtolnay `for c in ${components//,/ }`, `${{ }}` im fremden `run:`), Verweis auf Spec 4.4.
2. `Install Rust toolchain`: der eine dtolnay-Schritt (Global Constraints). `components` als Ausdruck: `${{ steps.toolchain-file.outputs.components != '' && format('rustfmt, clippy, {0}', steps.toolchain-file.outputs.components) || 'rustfmt, clippy' }}`; in `test-rust` mit `llvm-tools-preview`.
3. `Check toolchain` mit `id: toolchain-check`, `if: inputs.rust_toolchain == '' && steps.toolchain-file.outputs.channel != ''`, `working-directory: ${{ inputs.working_directory }}`, `env:` `CHANNEL`, `SOURCE`. Schreibt `version=<v>` nach `$GITHUB_OUTPUT`, bei numerischem Kanal mit Abweichung `::error::toolchain_mismatch: rustc reports <v>, but <source> pins <channel> — a RUSTUP_TOOLCHAIN on the runner or an ignored file` und Exit 1.
4. Summary: neue Zeile `**Toolchain:** …` nach `**Working dir:**`. Quelle ist `steps.toolchain-file.outputs.source`, sonst `rust_toolchain input` bzw. `stable`. Die Version stammt aus `steps.toolchain-check.outputs.version`; ohne Prüfschritt liest die Summary selbst `rustc --version 2>/dev/null | awk '{print $2}'` im `working_directory` (mit `|| echo unknown`).

Beide Schritte schreiben im Fehlerfall `failure_reason=<code>` nach `$GITHUB_OUTPUT` (in `test-rust` geht er in den Job-Output; `lint-rust` hat keinen, der Wert bleibt dort ungenutzt). Die Rümpfe laufen in bats unter macOS-bash: nur POSIX-`sed`/`grep -E`/`awk`, kein `grep -P`, kein `sed -r`, kein GNU-only (Global Constraints, „Portables Bash“). Die Rümpfe von `toolchain-file` und `toolchain-check` sind in beiden Atomen **byte-gleich**. Die Beschreibung von `rust_toolchain` in `test-rust.yml:19` und in `docs/contracts.md` lautet in beiden Atomen gleich: `rustup toolchain. Empty → the channel from rust-toolchain.toml (or rust-toolchain) is installed and checked, else stable. Set, it only takes effect without a toolchain file.`

- [ ] **Step 1: Tests schreiben.** `tests/shell/rust-toolchain-file.bats`. `setup` zieht beide Rümpfe mit `python3 tests/shell/lib/extract-run-body.py .github/workflows/lint-rust.yml toolchain-file` (und `toolchain-check`) nach `$WORK` und legt `ws/` als `GITHUB_WORKSPACE` an. Der Helfer `read_file <wd>` läuft mit `cd ws/<wd>`, `WD=<wd>`, `GITHUB_OUTPUT=$WORK/out`. Für `toolchain-check` gibt es einen Stub `rustc`, der `rustc $RUSTC_V (20ddd0171 2026-11-25)` ausgibt. Fälle:

| Test | Datei(en) | erwartet |
|---|---|---|
| `Rümpfe in lint-rust und test-rust gleich` | – | `diff` der je zwei extrahierten Rümpfe leer |
| `channel und einzeilige components` | `ws/rust-toolchain.toml`: `[toolchain]\nchannel = "1.100.1"\ncomponents = ["rustfmt", "clippy", "llvm-tools-preview"]\nprofile = "minimal"\n` | Exit 0; `out` hat `channel=1.100.1`, `components=rustfmt,clippy,llvm-tools-preview`, `source=rust-toolchain.toml` |
| `ohne components` | nur `channel = "stable"` | `components=` leer |
| `Altform als Kanalname` | `ws/rust-toolchain`: `1.99.0\n` | `channel=1.99.0`, `source=rust-toolchain` |
| `Altform als TOML` | `ws/rust-toolchain`: `[toolchain]\nchannel = "nightly-2026-11-01"\n` | `channel=nightly-2026-11-01` |
| `Datei eine Ebene höher` | Datei in `ws/`, Aufruf mit `WD=crates/api` | `source=rust-toolchain.toml` |
| `keine Datei bis zur Wurzel` | keine; auch keine über `ws/` (in `$WORK` eine Datei als Falle anlegen) | Exit 0, `channel=` leer |
| `mehrzeilige components` | `components = [\n  "rustfmt",\n]` | Exit 1, `unsupported_toolchain_file`; `out` enthält `failure_reason=unsupported_toolchain_file` |
| `path statt channel` | `path = "/opt/rust"` | Exit 1, `unsupported_toolchain_file` |
| `kein channel` | nur `components = ["rustfmt"]` | Exit 1, `unsupported_toolchain_file` |
| `Komponente mit Leerzeichen` | `components = ["rust fmt"]` | Exit 1, Ausgabe nennt `rust fmt` |
| `Komponente mit Semikolon` | `components = ["rustfmt;id"]` | Exit 1, `unsupported_toolchain_file` |
| `Kanal mit Dollar` | `channel = "$(id)"` | Exit 1, `unsupported_toolchain_file`; `out` ohne `channel=` |
| `beide Dateien in einem Verzeichnis` | `rust-toolchain.toml` und `rust-toolchain` in `ws/` | Exit 1, `unsupported_toolchain_file` (Annahme A6) |
| `check: 1.100 passt auf 1.100.1` | `CHANNEL=1.100`, `RUSTC_V=1.100.1` | Exit 0, `version=1.100.1` |
| `check: 1.10 passt nicht auf 1.100.1` | `CHANNEL=1.10` | Exit 1, `toolchain_mismatch`; `out` enthält `failure_reason=toolchain_mismatch` |
| `check: exakt` | `CHANNEL=1.100.1`, `RUSTC_V=1.100.1` | Exit 0 |
| `check: stable wird nur ausgegeben` | `CHANNEL=stable`, `RUSTC_V=1.101.0` | Exit 0, Ausgabe enthält `1.101.0` |

- [ ] **Step 2:** `bats tests/shell/rust-toolchain-file.bats` → rot (`step with id: toolchain-file not found`).
- [ ] **Step 3: Umsetzen** wie oben, beide Atome und `docs/contracts.md`.
- [ ] **Step 4:** `bats tests/shell/rust-toolchain-file.bats` grün. Dazu grün: `docker run --rm -v "$PWD:/repo" -w /repo rhysd/actionlint:latest .github/workflows/lint-rust.yml .github/workflows/test-rust.yml`, `bash tests/conventions/check-run-interpolation.sh`, `bash tests/conventions/check-step-summary.sh`, `bash tests/conventions/check-contracts.sh` und `python3 tests/conventions/check-contract-defaults.py`. `rg -n '29eef336' .github/workflows/lint-rust.yml .github/workflows/test-rust.yml` → kein Treffer.
- [ ] **Step 5:** `git -C <worktree> add .github/workflows/lint-rust.yml .github/workflows/test-rust.yml tests/shell/rust-toolchain-file.bats docs/contracts.md`, dann in einem Aufruf `cd <worktree> && wb repo commit feat -s atoms --trailer "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>" --body "Release-Notiz: Mit rust-toolchain.toml und leerem rust_toolchain installieren lint-rust und test-rust jetzt ausdrücklich den Kanal aus der Datei und prüfen ihn gegen rustc --version. Wer bisher still stable statt der Datei-Toolchain bekam, sieht nun deren Ergebnis; eine nicht lesbare Datei bricht mit unsupported_toolchain_file ab." Rust-Atome installieren und prüfen die Toolchain aus rust-toolchain.toml`.

---

### Task 4: `lint-rust` – Schalter `workspace`, `locked`, `all_targets`

**Modell:** haiku · Welle C, nach Task 3 (gleiche Datei)

**Files:**
- Modify: `.github/workflows/lint-rust.yml`, `docs/contracts.md`
- Create: `tests/shell/rust-cargo-args.bats`

- [ ] **Step 1: Tests schreiben.** `tests/shell/rust-cargo-args.bats`: `setup` zieht den Rumpf von `id: clippy` aus `lint-rust.yml` und legt einen Stub `cargo` an, der `"$@"` zeilenweise nach `$WORK/argv` schreibt. Der Helfer `clippy` ruft den Rumpf mit `SK_WORKSPACE`, `SK_LOCKED`, `SK_ALL_TARGETS` (Default `false`), `CLIPPY_ARGS='-D warnings'` und `GITHUB_OUTPUT=$WORK/out` auf. Fälle:

| Test | Schalter | erwartete Argumente (eine Zeile, mit Leerzeichen verbunden) | `out` |
|---|---|---|---|
| `clippy: Default unverändert` | keine | `clippy --no-deps -- -D warnings` | `command=cargo clippy` |
| `clippy: alle drei` | alle `true` | `clippy --no-deps --workspace --all-targets --locked -- -D warnings` | `command=cargo clippy --workspace --all-targets --locked` |
| `clippy: nur locked` | `SK_LOCKED=true` | `clippy --no-deps --locked -- -D warnings` | `command=cargo clippy --locked` |
| `clippy: CLIPPY_ARGS bleibt Argument, kein Code` | `CLIPPY_ARGS='-D warnings || true #'` | letzte Argumente `-D`, `warnings`, `||`, `true`, `#` als einzelne Zeilen | – |

- [ ] **Step 2:** `bats tests/shell/rust-cargo-args.bats` → rot (`out` ohne `command=`, Argumente ohne Schalter).
- [ ] **Step 3: Umsetzen.**
  - Drei Inputs nach `clippy_args` (Global Constraints, Beschreibungen englisch, z. B. `'Pass --workspace to cargo clippy (all workspace members).'`).
  - Schritt `clippy`: `env:` um `SK_WORKSPACE: ${{ inputs.workspace }}`, `SK_LOCKED: ${{ inputs.locked }}`, `SK_ALL_TARGETS: ${{ inputs.all_targets }}`. Rumpf: `set -euo pipefail`, `flags=()`, je `true` anhängen in der Reihenfolge `--workspace`, `--all-targets`, `--locked`, dann `echo "command=cargo clippy${flags[*]:+ ${flags[*]}}" >> "$GITHUB_OUTPUT"` und `cargo clippy --no-deps "${flags[@]}" -- $CLIPPY_ARGS` (bestehenden `# shellcheck disable=SC2086` behalten). Kommentar: warum `--no-deps` bleibt (Spec 4.1) und warum `SK_*` statt `CARGO_*`.
  - Summary: `env:` `CLIPPY_CMD: ${{ steps.clippy.outputs.command || 'cargo clippy' }}`, Tabellenzeile `| ${CLIPPY_CMD} | … |` statt `| cargo clippy | … |`.
  - `docs/contracts.md`: drei Zeilen in `lint-rust.yml`.
- [ ] **Step 4:** `bats tests/shell/rust-cargo-args.bats tests/shell/rust-toolchain-file.bats` grün. Dazu actionlint auf `lint-rust.yml`, `check-run-interpolation.sh`, `check-step-summary.sh`, `check-contracts.sh` und `check-contract-defaults.py`.
- [ ] **Step 5:** `git -C <worktree> add .github/workflows/lint-rust.yml tests/shell/rust-cargo-args.bats docs/contracts.md`, dann `cd <worktree> && wb repo commit feat -s atoms --trailer "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>" lint-rust mit Schaltern workspace, locked und all_targets`.

---

### Task 5: `test-rust` – `workspace`, `locked`, `tools_from_mise`, optionale Secrets

**Modell:** sonnet · Welle D, nach Tasks 2, 3, 4. **Begründung:** sicherheitsrelevant und verzweigt. Token-Mint und Katalog-Checkout laufen nur unter einer Bedingung, die Secrets sind optional, Credentials dürfen nicht im Workspace liegen, und dabei läuft Adopter-Code im Job. Die bedingten Schritte müssen den Pfad ohne `tools_from_mise` unverändert lassen.

**Files:**
- Modify: `.github/workflows/test-rust.yml`, `tests/shell/rust-cargo-args.bats`, `docs/contracts.md`, `README.md`
  (`README.md`: Zahl im Absatz „Ein Pin friert die Workflow-Datei ein …“, `:164`, von 25 auf 26)

- [ ] **Step 0: Klären, wie `failure_reason` aus der Composite-Action ankommt.** `rg -n 'failure_reason' .github/workflows actions` zeigt den Stand von `d7e7902`: Alle Atome mit dem Output (`mise-run`, `npm-publish`, `crowdsec-test`, `python-wheel`) setzen ihn aus eigenen `run:`-Schritten per `$GITHUB_OUTPUT` und führen ihn in `jobs.<job>.outputs` mit `||` zusammen (`mise-run.yml:79`). Keines übernimmt ihn aus einer Composite-Action; dass deren Outputs bei einem Fehlschlag ankommen, ist im Katalog nicht belegt. Deshalb gilt der Weg aus den Global Constraints („Weg des Codes“): Das Skript schreibt `$RUNNER_TEMP/mise-tools.reason`, und der Atom-Schritt `mise-reason` (`if: always() && inputs.tools_from_mise`) liest ihn mit `if [[ -f "$RUNNER_TEMP/mise-tools.reason" ]]; then echo "failure_reason=$(cat "$RUNNER_TEMP/mise-tools.reason")" >> "$GITHUB_OUTPUT"; fi` (Exit 0 ohne Datei; kein `[[ … ]] &&`, das endete ohne Datei mit Exit 1). Findet sich bis zur Umsetzung doch ein Beleg im Katalog, folgt die Task diesem und vermerkt das im Commit-Rumpf.
- [ ] **Step 1: Tests schreiben** (Fortsetzung von `rust-cargo-args.bats`). Der Rumpf von `id: coverage` aus `test-rust.yml` läuft mit Stubs `cargo` und `cargo-llvm-cov`. Beide schreiben ihr Programm und `"$@"` nach `$WORK/argv` und legen eine `llvm-cov.json` mit `totals.lines.percent = 100` an. `THRESHOLD=0`. Der Rumpf von `id: mise-secrets` läuft mit `SK_TOOLS_FROM_MISE`, `CLIENT_ID`, `PRIVATE_KEY`. Fälle:

| Test | Eingaben | erwartet |
|---|---|---|
| `llvm-cov: Default unverändert` | keine | Programm `cargo`, Argumente `llvm-cov --json --summary-only --output-path llvm-cov.json` |
| `llvm-cov: workspace und locked` | beide `true` | `llvm-cov --workspace --locked --json --summary-only --output-path llvm-cov.json` |
| `llvm-cov: tools_from_mise ruft das Programm direkt` | `SK_TOOLS_FROM_MISE=true` | Programm `cargo-llvm-cov`, Argumente beginnen mit `llvm-cov`; `cargo` nicht aufgerufen |
| `Secrets fehlen bei tools_from_mise` | `true`, `CLIENT_ID=` | Exit 1, Meldung aus den Global Constraints; `out` enthält `failure_reason=secrets_missing` |
| `Secrets egal ohne tools_from_mise` | `false`, beide leer | Exit 0 |
| `Secrets vorhanden` | `true`, beide gesetzt | Exit 0 |
| `mise-reason übernimmt den Code` | Rumpf von `id: mise-reason`, `$RUNNER_TEMP/mise-tools.reason` mit `tool_missing` | `out` enthält `failure_reason=tool_missing` |
| `mise-reason ohne Datei` | keine Datei | Exit 0, `out` ohne `failure_reason` |
| `Job-Output fasst alle Gründe zusammen` | Strukturtest mit `grep` auf `test-rust.yml` | die Zeile `failure_reason:` unter `jobs.test.outputs` nennt `steps.mise-secrets`, `steps.toolchain-file`, `steps.toolchain-check` und `steps.mise-reason` |

- [ ] **Step 2:** `bats tests/shell/rust-cargo-args.bats` → rot (neue Fälle).
- [ ] **Step 3: Umsetzen.**
  - Inputs `workspace`, `locked`, `tools_from_mise` (Typen und Defaults aus den Global Constraints) und `secrets:` mit den zwei optionalen Secrets (Beschreibung `'…; only needed with tools_from_mise.'`, Muster `lint-go.yml:56-62`).
  - Adopter-Checkout: `with: persist-credentials: ${{ !inputs.tools_from_mise }}` mit Kommentar (Annahme A5).
  - Nach `Validate coverage_threshold`, alle mit `if: inputs.tools_from_mise`: `Check mise secrets` (`id: mise-secrets`, Rumpf prüft zusätzlich selbst `SK_TOOLS_FROM_MISE == true`, damit der bats-Fall „ohne“ greift), `Mint catalog-scoped App token` (wie `test-bats.yml:246-254`, mit `permission-contents: read`), `Resolve catalog ref` (wörtlich wie `lint-shell.yml:144-155`, samt `# renovate-marker: catalog-major-ref`) und `Checkout catalog` (`path: .catalog`, `persist-credentials: false`).
  - Nach Toolchain und `rust-cache`: `Install cargo-llvm-cov from mise.toml` (`id: mise-tools`, `if: inputs.tools_from_mise`, `uses: ./.catalog/actions/setup-mise-tools`, `tools: cargo-llvm-cov`, `working_directory: ${{ inputs.working_directory }}`, `check_rust_source: 'true'`). Der Schritt `taiki-e/install-action` bekommt `if: ${{ !inputs.tools_from_mise }}`.
  - `coverage`: `env:` um `SK_WORKSPACE`, `SK_LOCKED`, `SK_TOOLS_FROM_MISE`. Rumpf: `flags=()` (Reihenfolge `--workspace`, `--locked`); `if [[ "$SK_TOOLS_FROM_MISE" == "true" ]]; then cmd=(cargo-llvm-cov llvm-cov); else cmd=(cargo llvm-cov); fi`; Aufruf `"${cmd[@]}" "${flags[@]}" --json --summary-only --output-path llvm-cov.json || rc=$?`. Kommentar: warum nicht `cargo llvm-cov` (cargo stellt `~/.cargo/bin` vor `PATH`, Spec 4.5).
  - `mise-secrets` schreibt im Fehlerfall `failure_reason=secrets_missing`. Direkt nach `mise-tools` folgt `Collect mise failure reason` (`id: mise-reason`, `if: always() && inputs.tools_from_mise`, Rumpf aus Step 0).
  - Output `failure_reason` auf Workflow-Ebene (`on.workflow_call.outputs.failure_reason` mit `description` aus den Global Constraints und `value: ${{ jobs.test.outputs.failure_reason }}`, Muster `mise-run.yml:45-51`) und `jobs.test.outputs.failure_reason` als `||`-Kette über `mise-secrets`, `toolchain-file`, `toolchain-check` und `mise-reason`.
  - Summary: `**Tool:**` zeigt bei `tools_from_mise` `${{ steps.mise-tools.outputs.summary }}` (über `env:`), sonst wie heute `cargo-llvm-cov`. Bei `tools_from_mise` folgt die Zeile `**Note:** cargo_llvm_cov_version is ignored — the version comes from mise.toml`. Letzter Befehl: `rm -rf "${RUNNER_TEMP}/mise" "${RUNNER_TEMP}/mise-tools.reason"`.
  - `docs/contracts.md`: drei Input-Zeilen, zwei Secret-Zeilen (Required `no`) und die Output-Zeile `failure_reason` in `test-rust.yml`.
  - `README.md:164`: Zahl der Atome mit Katalog-Checkout am schwebenden Major von 25 auf 26 (B1 des Reviews; `test-rust` trägt jetzt den Marker `catalog-major-ref`).
- [ ] **Step 4:** `bats tests/shell/rust-cargo-args.bats tests/shell/rust-toolchain-file.bats` grün. Dazu actionlint auf `test-rust.yml`, `check-run-interpolation.sh`, `check-step-summary.sh`, `check-contracts.sh`, `check-contract-defaults.py`, `python3 tests/conventions/check-reusable-permissions.py`, `python3 tests/conventions/check-ref-fork-guard.py` und `python3 tests/conventions/check-renovate-markers.py`. `python3 tests/conventions/check-pin-scope-doc.py` meldet `OK: 26`.
- [ ] **Step 5:** `git -C <worktree> add .github/workflows/test-rust.yml tests/shell/rust-cargo-args.bats docs/contracts.md README.md`, dann `cd <worktree> && wb repo commit feat -s atoms --trailer "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>" test-rust mit workspace, locked und cargo-llvm-cov aus mise.toml`.

---

### Task 6: `lint-shell` – Token nur lesend, `tools_from_mise`

**Modell:** sonnet · Welle D, nach Tasks 2 und 5 (nach Task 5, damit `failure_reason` dem dort geklärten Weg folgt). **Begründung:** wie Task 5. Der Task ändert Mint und `persist-credentials` und lässt erstmals Adopter-Code (`mise.toml`) neben dem Katalog-Token laufen.

**Files:**
- Modify: `.github/workflows/lint-shell.yml`, `docs/contracts.md`
- Create: `tests/shell/lint-shell-mise.bats`

- [ ] **Step 1: Tests schreiben.** `tests/shell/lint-shell-mise.bats` zieht den Rumpf von `id: mise-exclusive` aus `lint-shell.yml`:

| Test | `SK_TOOLS_FROM_MISE` / `SHELLCHECK_VERSION` | erwartet |
|---|---|---|
| `beides gesetzt bricht ab` | `true` / `0.10.0` | Exit 1, `shellcheck_version and tools_from_mise are mutually exclusive`; `out` enthält `failure_reason=tools_exclusive` |
| `nur tools_from_mise` | `true` / leer | Exit 0, `out` ohne `failure_reason` |
| `nur shellcheck_version` | `false` / `0.10.0` | Exit 0 |

  Dazu der Rumpf von `id: mise-reason` mit denselben zwei Fällen wie in Task 5 (Datei vorhanden bzw. fehlt). Außerdem Strukturtests mit `grep` auf `lint-shell.yml`:
  - Der Schritt `Mint catalog-scoped App token` hat die Zeile `permission-contents: read`.
  - `persist-credentials: false` steht genau zweimal in der Datei (`grep -c`).
  - Der Schritt `mise-exclusive` steht vor `id: catalog-token` und hat kein `if:`.
  - Die Zeile `failure_reason:` unter `jobs.lint.outputs` nennt `steps.mise-exclusive` und `steps.mise-reason`.
- [ ] **Step 2:** `bats tests/shell/lint-shell-mise.bats` → rot.
- [ ] **Step 3: Umsetzen.**
  - Input `tools_from_mise` nach `shfmt` (Global Constraints). Den Stability-Kommentar am Kopf (`:4-8`) um den Input `tools_from_mise` und den Output `failure_reason` ergänzen.
  - Direkt nach dem `runs_on`-Wächter: `Reject shellcheck_version with tools_from_mise` (`id: mise-exclusive`, ohne `if:`, `env:` `SK_TOOLS_FROM_MISE`, `SHELLCHECK_VERSION`; im Fehlerfall `failure_reason=tools_exclusive`).
  - Nach `mise-tools`: `Collect mise failure reason` (`id: mise-reason`, `if: always() && inputs.tools_from_mise`, Rumpf wie in Task 5).
  - Output `failure_reason` in `on.workflow_call.outputs` (`description` aus den Global Constraints, `value: ${{ jobs.lint.outputs.failure_reason }}`, neben `findings_count` und `file_count`) und `jobs.lint.outputs.failure_reason: ${{ steps.mise-exclusive.outputs.failure_reason || steps.mise-reason.outputs.failure_reason }}`.
  - Adopter-Checkout (`:135`) und Katalog-Checkout (`:156-162`) bekommen `persist-credentials: false`. Der Mint (`:136-143`) bekommt `permission-contents: read`. Kommentar wie `test-bats.yml:235-246`, ergänzt um: Mit `tools_from_mise` läuft Code aus der `mise.toml` des Adopters im Job (Spec 4.6, Risiko 10.2).
  - `Install shellcheck` bekommt `if: ${{ !inputs.tools_from_mise }}`. Neu dazu `Install shellcheck from mise.toml` (`id: mise-tools`, `if: inputs.tools_from_mise`, `uses: ./.catalog/actions/setup-mise-tools`, `tools: ${{ inputs.shfmt && 'shellcheck shfmt' || 'shellcheck' }}`, `working_directory: '.'`).
  - Summary: Bei `tools_from_mise` lautet die Zeile `**Tool:** ${MISE_SUMMARY}` statt `**Tool:** shellcheck ${sc_version}`. Letzter Befehl `rm -rf "${RUNNER_TEMP}/mise" "${RUNNER_TEMP}/mise-tools.reason"`. Die Schritte nach der Summary brauchen shellcheck nicht (`jq` auf `shellcheck.sarif`).
  - `docs/contracts.md`: Input-Zeile `tools_from_mise` und Output-Zeile `failure_reason` in `lint-shell.yml`.
- [ ] **Step 4:** `bats tests/shell/lint-shell-mise.bats tests/shell/shellcheck-run.bats` grün. Dazu actionlint auf `lint-shell.yml`, `check-run-interpolation.sh`, `check-step-summary.sh`, `check-contracts.sh`, `check-contract-defaults.py`, `check-reusable-permissions.py` und `check-runs-on-guard.py`.
- [ ] **Step 5:** `git -C <worktree> add .github/workflows/lint-shell.yml tests/shell/lint-shell-mise.bats docs/contracts.md`, dann `cd <worktree> && wb repo commit feat -s atoms --trailer "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>" lint-shell mit shellcheck aus mise.toml und nur lesendem Katalog-Token`.

---

### Task 7: Manifest – vier Schalter im Block `ci`

**Modell:** haiku · Welle B

**Files:**
- Modify: `internal/manifest/ci.go`
- Test: `internal/manifest/manifest_test.go`

- [ ] **Step 1: Tests schreiben.** In `TestParseManifestRejects` (`…` = `schema: 1\nci:\n  atoms: []\n`):

| Name | `src` | erwarteter Teilstring |
|---|---|---|
| `ci tools_from_mise word` | `…  tools_from_mise: ja\n` | `line 4: expected true or false` |
| `ci cargo_locked number` | `…  cargo_locked: 1\n` | `line 4: expected true or false` |
| `ci cargo_workspace list` | `…  cargo_workspace: []\n` | `line 4: expected true or false` |
| `ci cargo_args unknown` | `…  cargo_args: --workspace\n` | `line 4: unknown key "cargo_args"` |

  In `TestParseManifestCI` neue Zeilen:

| Fall | `src` | erwartet |
|---|---|---|
| alle vier `true` | `…  tools_from_mise: true\n  cargo_workspace: true\n  cargo_locked: true\n  cargo_all_targets: true\n` | alle vier Felder `true` |
| alle vier `false` | dasselbe mit `false` | alle vier `false` |
| fehlen | `…` | alle vier `false` |

Gequotete `"true"` gelten wie bei allen Bool-Schlüsseln als `true` (`boolValue`); `boolValue` wird nicht geändert.

- [ ] **Step 2:** `cd <worktree> && go test ./internal/manifest/ -run 'TestParseManifestRejects|TestParseManifestCI'` → rot (Felder undefiniert).
- [ ] **Step 3: Umsetzen.** `CI` bekommt `ToolsFromMise`, `CargoWorkspace`, `CargoLocked`, `CargoAllTargets bool` mit deutschem Kommentar (Spec 4.9: gelten repo-weit für alle Rust-Komponenten; `false` und Fehlen gleich). Die vier Namen kommen in `allowKeys` von `decodeCI` (`ci.go:50`), danach je `optionalBool(n, "<schlüssel>")`.
- [ ] **Step 4:** `go test -shuffle=on ./internal/manifest/` grün, `go vet ./internal/manifest/`, `go test -cover ./internal/manifest/` ≥ 93,3 %.
- [ ] **Step 5:** `git -C <worktree> add internal/manifest/ci.go internal/manifest/manifest_test.go`, dann `cd <worktree> && wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>" Cargo-Schalter und tools_from_mise im Manifest-Block ci`.

---

### Task 8: Profil – Felder in `CISpec`

**Modell:** haiku · Welle C, nach Task 7

**Files:**
- Modify: `internal/domain/profile.go`, `internal/app/detect/manifest_ci.go`
- Test: `internal/domain/profile_test.go`, `internal/app/detect/service_test.go`

- [ ] **Step 1: Tests schreiben.**
  - `TestProfileCIJSON` (`profile_test.go`) bekommt zwei Zeilen. Erstens: `CISpec{Atoms: []string{}}` ergibt genau `{"atoms":[]}`, ohne neue Schlüssel. Zweitens: `CISpec{Atoms: []string{"test-rust"}, ToolsFromMise: true, CargoWorkspace: true, CargoLocked: true, CargoAllTargets: true}` ergibt `{"atoms":["test-rust"],"tools_from_mise":true,"cargo_workspace":true,"cargo_locked":true,"cargo_all_targets":true}`.
  - `TestCIBlockInProfile` (`service_test.go`): Eine Zeile „Schalter“ mit `Cargo.toml` und Manifest `atoms: [lint-rust]`, `cargo_locked: true` ergibt `ci` = `{"atoms":["lint-rust"],"cargo_locked":true}`. Die bestehenden Zeilen bleiben unverändert und belegen, dass ohne Schalter kein neuer Schlüssel erscheint.
- [ ] **Step 2:** `go test ./internal/domain/ ./internal/app/detect/ -run 'TestProfileCIJSON|TestCIBlockInProfile'` → rot.
- [ ] **Step 3: Umsetzen.** Vier Felder in `CISpec` mit Tags `json:"tools_from_mise,omitempty"`, `json:"cargo_workspace,omitempty"`, `json:"cargo_locked,omitempty"` und `json:"cargo_all_targets,omitempty"`. Kommentar: `omitempty`, damit Profile ohne Schalter byte-gleich bleiben; das Template fragt mit `has`. `ciSpecFrom` kopiert die vier Werte.
- [ ] **Step 4:** `go test -shuffle=on ./internal/domain/ ./internal/app/detect/` grün; Coverage `detect` ≥ 96,7 %; `bash tests/conventions/check-engine-parity.sh` grün; `git -C <worktree> status --short tests/fixtures tests/shell/golden` leer.
- [ ] **Step 5:** `git -C <worktree> add internal/domain/profile.go internal/domain/profile_test.go internal/app/detect/manifest_ci.go internal/app/detect/service_test.go`, dann `cd <worktree> && wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>" Cargo-Schalter und tools_from_mise im Profilschlüssel ci`.

---

### Task 9: Template `ci.yml.tmpl`

**Modell:** sonnet · Welle D, nach Task 8. **Begründung:** wie in PR 1, Task 4. Bedingte Zeilen mit gomplate-Trimmern (`{{-`) mitten in bestehenden Jobs; ein falscher Trimmer verschiebt die Ausgabe jedes Rust- und Shell-Adopters, und das zeigen erst die Goldens.

**Files:**
- Modify: `docs/adopter-templates/skeletons/ci.yml.tmpl`
- Test: `tests/shell/onboard-render.bats` (neuer Abschnitt am Dateiende `# ---- ci-Block: Cargo-Schalter und tools_from_mise (Spec 2026-12-11, PR 2) ----`)

Die Tests rendern über `render_ci_for_profile` (`onboard-render.bats:455`) mit dem Rust-Profil der PR-1-Tests (`ci coverage_threshold renders a literal`), ergänzt um die genannten Schlüssel. Job-Blöcke werden mit `sed -n '/^  lint-rust-root:$/,/^    secrets: inherit$/p'` ausgeschnitten und dann mit `grep` geprüft.

- [ ] **Step 1: Tests schreiben:**

| Test | zusätzliche Profilschlüssel | erwartet |
|---|---|---|
| `ci cargo switches render on lint-rust` | `"ci":{"atoms":["lint-rust","test-rust"],"cargo_workspace":true,"cargo_locked":true,"cargo_all_targets":true}` | im Block `lint-rust-root` die Zeilen `      workspace: true`, `      locked: true` und `      all_targets: true` in dieser Reihenfolge direkt nach `clippy_args`, danach `    secrets: inherit` |
| `ci cargo switches render on test-rust` | dasselbe | im Block `test-rust-root` `workspace: true` und `locked: true`, kein `all_targets`; `cargo_llvm_cov_version` noch vorhanden |
| `ci tools_from_mise replaces cargo_llvm_cov_version` | `"ci":{"atoms":["test-rust"],"tools_from_mise":true}` | Block `test-rust-root` hat `tools_from_mise: true` und kein `cargo_llvm_cov_version` |
| `ci tools_from_mise replaces shellcheck_version` | `"ci":{"atoms":["lint-shell"],"tools_from_mise":true}`, `"shell":{"paths":["mise-tasks/*"]}` | Block `shellcheck` hat `tools_from_mise: true` und kein `shellcheck_version` |
| `ci only cargo_locked` | `"ci":{"atoms":["lint-rust"],"cargo_locked":true}` | Block `lint-rust-root` hat `locked: true`, weder `workspace:` noch `all_targets:` |
| `ci block without switches renders as before` | `"ci":{"atoms":["lint-rust","test-rust"]}` | Ausgabe gleich der eines Renders mit `ci.atoms` derselben Liste aus einem Lauf vor der Änderung: Prüfung, dass `workspace:`, `locked:`, `all_targets:` und `tools_from_mise:` fehlen und `cargo_llvm_cov_version` vorhanden ist (Schutztest, schon grün) |

- [ ] **Step 2:** `bats -f 'ci cargo|ci tools_from_mise|ci only cargo_locked|ci block without switches' tests/shell/onboard-render.bats` → die fünf ersten rot, der Schutztest grün.
- [ ] **Step 3: Umsetzen** (Global Constraints, Template):
  - `lint-rust` (`:116-123`): nach der Zeile `clippy_args` je `{{- if has $ci "cargo_workspace" }}` + Zeilenumbruch + `      workspace: true` + `{{- end }}`, ebenso `cargo_locked` → `locked: true` und `cargo_all_targets` → `all_targets: true`.
  - `test-rust` (`:124-133`): Die Zeile `cargo_llvm_cov_version` steht in `{{- if not (has $ci "tools_from_mise") }}` … `{{- end }}`. Danach folgen `workspace`, `locked` und `{{- if has $ci "tools_from_mise" }}` → `      tools_from_mise: true`.
  - `shellcheck` (`:284`): `{{- if has $ci "tools_from_mise" }}` + `      tools_from_mise: true` + `{{- else }}` + die heutige `shellcheck_version`-Zeile + `{{- end }}`.
  - Kopfkommentar (`:12-16`) ergänzen: Die Schalter `ci.cargo_*` und `ci.tools_from_mise` erscheinen nur, wenn sie `true` sind (Profil `omitempty`).
- [ ] **Step 4: Prüfen** (ohne `UPDATE_GOLDEN`; ein rotes bestehendes Golden heißt, das Template ist falsch):
  - `bats tests/shell/onboard-render.bats` und `bats tests/shell/template-defaults.bats` vollständig grün.
  - `git -C <worktree> status --short tests/fixtures tests/shell/golden` leer.
  - `python3 tests/conventions/check-template-scalar-quoting.py`, `bash tests/conventions/check-rendered-goldens.sh` und `bash tests/conventions/check-engine-parity.sh` grün.
- [ ] **Step 5:** `git -C <worktree> add docs/adopter-templates/skeletons/ci.yml.tmpl tests/shell/onboard-render.bats`, dann `cd <worktree> && wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>" Cargo-Schalter und tools_from_mise im ci.yml-Template`.

---

### Task 10: Detect – Warnungen zu den neuen Schaltern

**Modell:** haiku · Welle D, nach Task 8

**Files:**
- Modify: `internal/app/detect/ci_warnings.go`
- Test: `internal/app/detect/ci_warnings_test.go`

- [ ] **Step 1: Tests schreiben** (`TestCIWarnings`, neue Zeilen; je Fall `Detect`, dann Warnungen nach `Code`, `Path` und Teilstring der `Message`). Zuerst den Filter `ciWarningsOf` (`ci_warnings_test.go:20-28`) um `declared_file_missing` mit `Path == "mise.toml"` erweitern; sonst sähen die Fälle mit diesem Code nichts. Die bestehenden Fälle bleiben grün, weil keine ihrer Fixtures eine solche Warnung erzeugt (prüfen mit `go test ./internal/app/detect/ -run TestCIWarnings` direkt nach der Filteränderung):

| Fall | Repo und Manifest `ci` | erwartete Warnungen |
|---|---|---|
| `cargo_locked ohne Rust-Atom` | `go.mod`; `atoms: [lint-go]`, `cargo_locked: true` | `ci_declared_unused`, nennt `cargo_locked` |
| `cargo_workspace ohne Rust-Atom` | `Cargo.toml`; `atoms: []`, `cargo_workspace: true` | `ci_declared_unused`, nennt `cargo_workspace` |
| `cargo_all_targets nur mit test-rust` | `Cargo.toml`; `atoms: [test-rust]`, `cargo_all_targets: true` | `ci_declared_unused`, nennt `cargo_all_targets` |
| `cargo_all_targets mit lint-rust` | `Cargo.toml`; `atoms: [lint-rust]`, `cargo_all_targets: true` | keine Warnung zu `cargo_all_targets` |
| `tools_from_mise ohne Verbraucher` | `Cargo.toml`, `mise.toml`; `atoms: [lint-rust]`, `tools_from_mise: true` | `ci_declared_unused`, nennt `tools_from_mise` |
| `tools_from_mise ohne mise.toml` | `Cargo.toml`; `atoms: [test-rust]`, `tools_from_mise: true` | `declared_file_missing`, Path `mise.toml`, Message nennt `tools_from_mise` |
| `mise.toml als Symlink` | Symlink `mise.toml` zur Laufzeit im Temp-Verzeichnis (nie einchecken); sonst wie oben | `declared_file_missing` |
| `stimmig` | `Cargo.toml`, `mise.toml`, `tools/hooks/x.sh`; Aufbau wie `ci-gate-rust-strict` (Task 11) | keine Warnung mit `ci_declared_unused` oder `declared_file_missing` |

- [ ] **Step 2:** `go test ./internal/app/detect/ -run TestCIWarnings` → rot.
- [ ] **Step 3: Umsetzen.** In `ciWarnings` nach der Schleife über `ci.Atoms`, mit `rendered` aus `renderedAtomSet`:
  - `rust := rendered["lint-rust"] || rendered["test-rust"]`. `cargo_workspace` und `cargo_locked` ohne `rust` ergeben je eine Warnung. `cargo_all_targets` ohne `rendered["lint-rust"]` ergibt eine Warnung mit dem Hinweis, dass `test-rust` keinen solchen Schalter hat (Spec 4.2).
  - `tools_from_mise` ohne `rendered["test-rust"] || rendered["lint-shell"]` ergibt `ci_declared_unused`. `tools_from_mise` und `!isRegularFile(filepath.Join(repo, "mise.toml"))` ergeben `domain.Warning{Code: "declared_file_missing", Path: "mise.toml", Message: …}`. Die Meldung sagt, dass gerendert wird und das Atom im ersten Lauf mit `tool_missing` scheitert. Kommentar: `onboard` liest `mise.toml` nicht (kein TOML-Parser), das Atom prüft zur Laufzeit (Spec 4.9).
  - Meldungen englisch, mit Feldname und `manifest.FileName`, in der Form der vorhandenen.
- [ ] **Step 4:** `go test -shuffle=on ./internal/app/detect/` grün, Coverage ≥ 96,7 %, `go vet ./internal/app/detect/`.
- [ ] **Step 5:** `git -C <worktree> add internal/app/detect/ci_warnings.go internal/app/detect/ci_warnings_test.go`, dann `cd <worktree> && wb repo commit feat -s onboard --trailer "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>" Warnungen zu ungenutzten Cargo-Schaltern und fehlender mise.toml`.

---

### Task 11: Golden-Fixture `ci-gate-rust-strict`

**Modell:** haiku · Welle E, nach Tasks 9 und 10

**Files:**
- Create: `tests/fixtures/onboard/ci-gate-rust-strict/` (Eingaben und `expected/`)
- Modify: `tests/shell/onboard-render.bats`

Eingaben (Skripte mit `#!/usr/bin/env bash`, `set -euo pipefail`, einer `echo`-Zeile, Modus 0755):

| Datei | Inhalt |
|---|---|
| `Cargo.toml` | `[package]` `name = "strict"`, `version = "0.1.0"`, `edition = "2021"`; `[workspace]` `members = ["core"]` |
| `core/Cargo.toml` | `[package]` `name = "core"`, `version = "0.1.0"`, `edition = "2021"` |
| `mise.toml` | `[tools]\n"aqua:taiki-e/cargo-llvm-cov" = "0.9.1"\n` |
| `mise-tasks/ci-repo` | Skript |
| `tools/hooks/x.sh` | Skript |
| `.github/onboard.yml` | Beispiel aus Spec 4.10 mit `coverage_threshold: 80` und `shell_paths: ["mise-tasks/*", "tools/hooks/*.sh"]` statt `.claude/hooks/*.sh` (Hinweis 4) |

- [ ] **Step 1: Tests schreiben** in `onboard-render.bats` hinter den `ci-gate-*`-Tests aus PR 1:
  - `@test "golden: ci-gate-rust-strict (Cargo-Schalter, tools_from_mise)"` mit `golden_check_preview "ci-gate-rust-strict"`.
  - Die Fixture-Liste des Leerzeilentests (`:348`) um `ci-gate-rust-strict` erweitern.
  - Inhaltstest `ci-gate-rust-strict: Schalter und Werkzeuge` auf `expected/.github/workflows/ci.yml` (Blöcke per `sed`, Prüfung per `grep`): `secscan` vorhanden. `lint-rust-root` hat `workspace: true`, `locked: true`, `all_targets: true` sowie `SK_RUST_TOOLCHAIN` und `SK_CLIPPY_ARGS`. `test-rust-root` hat `coverage_threshold: 80`, `workspace: true`, `locked: true`, `tools_from_mise: true`, aber kein `cargo_llvm_cov_version` und kein `all_targets`. `shellcheck` hat beide Pfade unter `paths: |-` und `tools_from_mise: true`, aber kein `shellcheck_version`. `mise-ci` hat `tasks: '["ci-repo"]'`. Kein `lint-rust-core`.
- [ ] **Step 2:** `bats -f 'ci-gate-rust-strict' tests/shell/onboard-render.bats` → rot (kein `expected/`).
- [ ] **Step 3:** Eingaben anlegen. **Vorher** belegen: `bats -f 'golden:' tests/shell/onboard-render.bats` ist für jeden Golden-Test außer `ci-gate-rust-strict` grün, und `git -C <worktree> status --short tests/fixtures/onboard tests/shell/golden | grep -v ci-gate-rust-strict` ist leer. Dann, als einzige erlaubte Stelle, `UPDATE_GOLDEN=1 bats -f 'golden: ci-gate-rust-strict' tests/shell/onboard-render.bats`, danach dieselbe `git status`-Prüfung. Die erzeugte `ci.yml` lesen und mit Spec 4.10 abgleichen; weicht sie ab, ist Task 9 falsch, nicht das Golden. `expected/` enthält auch die Warnungen der Vorschau; keine `ci_declared_unused` oder `declared_file_missing` darf darin stehen.
- [ ] **Step 4: Prüfen.** `bats tests/shell/onboard-render.bats` vollständig grün ohne `UPDATE_GOLDEN`. `bash tests/conventions/check-engine-parity.sh` meldet die neue Fixture als begründete Absage („does not support manifests“) und sonst nichts. Grün sind auch `bash tests/conventions/check-rendered-goldens.sh`, `bash tests/conventions/check-no-symlinks.sh` und `docker run --rm -v "$PWD:/repo" -w /repo rhysd/actionlint:latest tests/fixtures/onboard/ci-gate-rust-strict/expected/.github/workflows/*.yml`.
- [ ] **Step 5:** `git -C <worktree> add tests/fixtures/onboard/ci-gate-rust-strict tests/shell/onboard-render.bats` (danach zeigt `git -C <worktree> ls-files -s tests/fixtures/onboard/ci-gate-rust-strict/mise-tasks tests/fixtures/onboard/ci-gate-rust-strict/tools` Modus `100755`), dann `cd <worktree> && wb repo commit test -s onboard --trailer "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>" Golden für Cargo-Schalter und tools_from_mise`.

---

### Task 12: Self-CI – Happy-Pfade auf dem PR

**Modell:** haiku · Welle E, nach Tasks 4, 5, 6

**Files:**
- Create: `tests/fixtures/lint-test/rust-workspace/` und `tests/fixtures/shell-mise/`
- Modify: `.github/workflows/self-ci.yml`

Fixture `rust-workspace`:

| Datei | Inhalt |
|---|---|
| `Cargo.toml` | `[package]` `name = "rust-workspace"`, `version = "0.1.0"`, `edition = "2021"`, `publish = false`, `[lib] path = "src/lib.rs"`; `[workspace]` `members = ["member"]` |
| `src/lib.rs` | eine Funktion `pub fn add(a: i32, b: i32) -> i32` mit `#[cfg(test)]`-Test |
| `member/Cargo.toml`, `member/src/lib.rs` | `name = "member"`, eine Funktion mit Test, clippy- und rustfmt-sauber |
| `Cargo.lock` | erzeugt mit `cd tests/fixtures/lint-test/rust-workspace && cargo generate-lockfile` (keine Abhängigkeiten) |
| `rust-toolchain.toml` | `[toolchain]\nchannel = "1.90.0"\ncomponents = ["rustfmt", "clippy"]\n` (feste, nicht aktuelle Version, Annahme A12) |
| `mise.toml` | `[tools]\n"aqua:taiki-e/cargo-llvm-cov" = "0.9.1"\n` |

Fixture `shell-mise`: `mise.toml` mit `[tools]\n"aqua:koalaman/shellcheck" = "0.12.0"\n` und `scripts/ok.sh` (shellcheck-sauber, 0755).

- [ ] **Step 1: Prüfung zuerst** (Workflows haben keinen lokalen roten Test): `bash tests/conventions/check-summary-coverage.sh` ist vor der Änderung grün. Nach Step 2 **ohne** die `needs:`-Einträge muss es rot sein; das zeigt, dass die neuen Jobs erfasst werden. Erst dann die Einträge setzen.
- [ ] **Step 2: Umsetzen** in `self-ci.yml`:
  - `lint-rust-workspace-happy` nach `lint-rust-happy`: `uses: ./.github/workflows/lint-rust.yml`, `secrets: inherit`, `runs_on: '["ubuntu-latest"]'`, `working_directory: tests/fixtures/lint-test/rust-workspace`, `workspace: true`, `locked: true`, `all_targets: true`. Kommentar: Die Fixture pinnt eine nicht aktuelle Toolchain, der Prüfschritt scheitert also, wenn stable benutzt würde.
  - `test-rust-mise-happy` nach `test-rust-happy`: dieselbe Fixture, `workspace: true`, `locked: true`, `tools_from_mise: true`, `coverage_threshold: 80`, `secrets: inherit`.
  - `setup-mise-tools-shellcheck`: ein direkter Job (`runs-on: ubuntu-latest`, `timeout-minutes: 10`, `permissions: contents: read`). Schritte: Checkout, dann `uses: ./actions/setup-mise-tools` mit `tools: shellcheck` und `working_directory: tests/fixtures/shell-mise`. Danach ein Prüfschritt: `command -v shellcheck` liegt unter `$RUNNER_TEMP/mise`, und `shellcheck --version` meldet die Version aus `tests/fixtures/shell-mise/mise.toml` (per `sed` gelesen, nicht fest im Workflow). Zuletzt `rm -rf "$RUNNER_TEMP/mise"` mit `if: always()`. Kommentar: Ersatz für `lint-shell-mise-happy` (Annahme A2).
  - Alle drei in `summary.needs`.
- [ ] **Step 3: Prüfen.** Lokal `cd tests/fixtures/lint-test/rust-workspace && cargo fmt --check && cargo clippy --workspace --all-targets --locked -- -D warnings && cargo test --workspace --locked` (läuft mit der lokalen Toolchain; mise oder rustup installiert dabei 1.90.0 nach). Danach `git -C <worktree> status --short` (keine `target/` und kein geändertes `Cargo.lock`; `target/` vor dem Commit löschen). Grün sein müssen actionlint auf `self-ci.yml`, `pipx run yamllint .github/ tests/`, `bash tests/conventions/check-summary-coverage.sh`, `python3 tests/conventions/check-reusable-permissions.py` und `bash tests/conventions/check-no-symlinks.sh`. Der echte Beleg ist der PR-Lauf (Task 16).
- [ ] **Step 4:** `git -C <worktree> add tests/fixtures/lint-test/rust-workspace tests/fixtures/shell-mise .github/workflows/self-ci.yml`, dann `cd <worktree> && wb repo commit ci -s self-ci --trailer "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>" Happy-Pfade für Cargo-Schalter, Datei-Toolchain und mise-Werkzeuge`.

---

### Task 13: Fehlerpfade nachts – jeder Schalter mit Biss

**Modell:** haiku · Welle F, nach Task 12

**Files:**
- Create: `tests/fixtures/lint-test/rust-member-clippy/`, `rust-test-clippy/`, `rust-member-test-fail/`, `rust-stale-lock/`, `rust-mise-missing/`
- Modify: `.github/workflows/failure-paths-nightly.yml`

Fixtures (je `edition = "2021"`, `publish = false`, ohne Toolchain-Datei, `cargo fmt --check` sauber, `Cargo.lock` eingecheckt). Fixtures mit Member schreiben ausdrücklich `[workspace]` mit `members = ["member"]` in die Wurzel-`Cargo.toml` und legen `member/Cargo.toml` und `member/src/lib.rs` an:

| Fixture | Aufbau | rot nur mit |
|---|---|---|
| `rust-member-clippy` | Wurzel-Lib sauber; Member `member` mit `fn f() -> i32 { return 1; }` (`clippy::needless_return`) | `lint-rust` `workspace: true` |
| `rust-test-clippy` | eine Lib; der Fund steht nur in `#[cfg(test)] mod tests` (`needless_return` in einer Hilfsfunktion des Tests) | `lint-rust` `all_targets: true` |
| `rust-member-test-fail` | Wurzel-Lib mit grünem Test; Member mit `assert_eq!(1, 2)` | `test-rust` `workspace: true` |
| `rust-stale-lock` | `Cargo.toml` mit `version = "0.2.0"`, `Cargo.lock` mit `0.1.0` (Lock passt nicht zum Manifest) | `lint-rust` und `test-rust` `locked: true` |
| `rust-mise-missing` | Kopie von `rust-happy` plus `mise.toml` mit `[tools]\n` ohne Einträge | `test-rust` `tools_from_mise: true` (`tool_missing`) |

Jobs, alle mit `runs_on: '["ubuntu-latest"]'` (Annahme A8). Bei `test-rust` gilt `coverage_threshold: 0`, damit nur der Schalter entscheidet:

| Job | Atom, Fixture, Eingaben | erwartet |
|---|---|---|
| `test-lint-rust-member-on` / `-off` | `lint-rust`, `rust-member-clippy`, `workspace: true` / ohne | `failure` / `success` |
| `test-lint-rust-alltargets-on` / `-off` | `lint-rust`, `rust-test-clippy`, `all_targets: true` / ohne | `failure` / `success` |
| `test-lint-rust-locked-on` / `-off` | `lint-rust`, `rust-stale-lock`, `locked: true` / ohne | `failure` / `success` |
| `test-test-rust-member-on` / `-off` | `test-rust`, `rust-member-test-fail`, `workspace: true` / ohne | `failure` / `success` |
| `test-test-rust-locked-on` / `-off` | `test-rust`, `rust-stale-lock`, `locked: true` / ohne | `failure` / `success` |
| `test-test-rust-mise-missing` | `test-rust`, `rust-mise-missing`, `tools_from_mise: true`, `secrets: inherit` | `failure`, `failure_reason` = `tool_missing` |
| `test-lint-shell-mise-exclusive` | `lint-shell`, `paths: tests/fixtures/shell-clean/scripts/*.sh`, `tools_from_mise: true`, `shellcheck_version: '0.10.0'`, `sarif: false`, `secrets: inherit` | `failure`, `failure_reason` = `tools_exclusive` |
| `test-lint-shell-mise-missing` | `lint-shell`, dieselben `paths`, `tools_from_mise: true` **ohne** `shellcheck_version`, `sarif: false`, `secrets: inherit`; an der Katalog-Wurzel liegt keine `mise.toml` | `failure`, `failure_reason` = `tool_missing` |

Warum das Biss hat: `test-lint-shell-mise-exclusive` wäre ohne die Exklusivprüfung ebenfalls rot, aber mit `tool_missing`. Nur `tools_exclusive` belegt die Prüfung. `test-lint-shell-mise-missing` belegt die Verdrahtung von `setup-mise-tools` in `lint-shell`: `if:` der Install-Schritte, `uses: ./.catalog/actions/setup-mise-tools`, Katalog-Checkout mit Lesetoken und den Weg des Grundes bis in den Job-Output. Damit schließt er die Lücke aus Annahme A2. Beide `lint-shell`-Jobs teilen sich `paths`; das sind genau zwei Aufrufe (Hinweis 6).

- [ ] **Step 1: Prüfung zuerst:** Lokal je Fixture das Paar mit und ohne Schalter mit cargo nachstellen und notieren, dass genau die erwartete Seite scheitert. Beispiel: `cargo clippy --no-deps -- -D warnings` grün, `cargo clippy --no-deps --workspace -- -D warnings` rot. Für `rust-stale-lock`: `cargo metadata --locked` rot, `cargo metadata` grün. Danach `git checkout -- Cargo.lock` und `target/` löschen. Eine Fixture, die ohne Schalter rot oder mit Schalter grün ist, wird korrigiert, bevor es weitergeht.
- [ ] **Step 2: Umsetzen.** Jobs wie in der Tabelle, nach dem Muster `test-lint-rust-fail` (`:191-211`). Dazu zwei Assert-Jobs nach dem Muster von `assert-mise-run-rejections` (`:685-735`):
  - `assert-rust-switch-bite` (nur `result`, `lint-rust` hat keinen Output): Für jedes Paar muss `-on` `failure` und `-off` `success` sein. Die Meldung nennt bei `-off != success` „Fixture ist auch ohne Schalter rot, der Schalter ist unbewiesen“. Für die `test-rust`-Paare muss `failure_reason` bei `-on` zusätzlich **leer** sein: Ein roter Test oder ein veraltetes Lock ist keine Ablehnung, also hat ein Grund dort eine andere Ursache.
  - `assert-tools-from-mise-rejections` mit der Funktion `check name result reason want_reason` wörtlich nach `:705-715`: `mise-missing` (test-rust) → `tool_missing`, `lint-shell-mise-exclusive` → `tools_exclusive`, `lint-shell-mise-missing` → `tool_missing`. Die Meldung bei falschem Grund lautet wie dort: „der Job ist an etwas anderem gescheitert als an der beabsichtigten Prüfung“.
  - Beide Asserts in `report-regressions.needs`.
- [ ] **Step 3: Prüfen.** actionlint auf `failure-paths-nightly.yml`, `pipx run yamllint .github/ tests/`, `python3 tests/conventions/check-reusable-permissions.py` und `bash tests/conventions/check-no-symlinks.sh`. Concurrency (Hinweis 6): je Atom und Fixture höchstens zwei Aufrufe; per `rg -n 'working_directory: tests/fixtures/lint-test/rust-' .github/workflows/failure-paths-nightly.yml` zählen. Nach dem Push startet Task 16 den Workflow einmal von Hand: `gh workflow run failure-paths-nightly.yml --ref feat/atome-cargo-argumente-und-mise-werkzeuge`.
- [ ] **Step 4:** `git -C <worktree> add tests/fixtures/lint-test/rust-member-clippy tests/fixtures/lint-test/rust-test-clippy tests/fixtures/lint-test/rust-member-test-fail tests/fixtures/lint-test/rust-stale-lock tests/fixtures/lint-test/rust-mise-missing .github/workflows/failure-paths-nightly.yml`, dann `cd <worktree> && wb repo commit ci -s self-ci --trailer "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>" Fehlerpfade belegen jeden Cargo-Schalter und tools_from_mise`.

---

### Task 14: Runner-Parität auf dem self-hosted Pool

**Modell:** haiku · Welle F, nach Task 12

**Files:**
- Modify: `.github/workflows/nightly-runner-parity.yml`

- [ ] **Step 1: Prüfung zuerst:** `rg -n 'needs: \[' .github/workflows/nightly-runner-parity.yml` zeigt die heutige Liste von `assert-parity` (`:63`).
- [ ] **Step 2: Umsetzen** nach dem Muster `selfhosted-mise-run`, **ohne** `runs_on` (Standard-Pool der Atome):
  - `selfhosted-lint-rust-toolchain-file`: `lint-rust`, `working_directory: tests/fixtures/lint-test/rust-workspace`, alle drei Schalter.
  - `selfhosted-test-rust-mise`: `test-rust`, dieselbe Fixture, `workspace: true`, `locked: true`, `tools_from_mise: true`, `coverage_threshold: 80`, `secrets: inherit`.
  - Kommentar: Nur auf dem Pool ist `$HOME` nicht beschreibbar; rustup-Version, `RUSTUP_TOOLCHAIN` und Auto-Install sind dort unbekannt (Spec 1.3, 11).
  - `assert-parity.needs` um beide Jobs erweitern. Der Assert-Schritt bekommt `LINT_RUST_RESULT` und `TEST_RUST_RESULT` in `env:` und prüft je `success` mit eigener `::error::`-Zeile.
- [ ] **Step 3: Prüfen.** actionlint auf `nightly-runner-parity.yml`, `python3 tests/conventions/check-reusable-permissions.py` (die Workflow-Rechte decken `contents: read` ab) und `bash tests/conventions/check-step-summary.sh`.
- [ ] **Step 4:** `git -C <worktree> add .github/workflows/nightly-runner-parity.yml`, dann `cd <worktree> && wb repo commit ci -s self-ci --trailer "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>" Runner-Parität für Datei-Toolchain und mise-Werkzeuge`.

---

### Task 15: Doku

**Modell:** haiku · Welle G

**Files:**
- Modify: `docs/operations.md`, `README.md`

- [ ] **Step 1: Prüfung zuerst** (Doku hat keinen roten Test; stattdessen Suchläufe, die vorher nicht treffen und nachher schon): `rg -n 'tools_from_mise|cargo_workspace|setup-mise-tools' docs/operations.md README.md` → kein Treffer.
- [ ] **Step 2: Schreiben** (Sprache je Abschnitt wie dort vorhanden):
  - § 11.2 Schema v1 (`:624`): die vier Schlüssel im Beispiel (nach `shell_paths`, je mit Kommentar). Unter „Semantics“: Wirkung je Schlüssel, repo-weit für alle Rust-Komponenten, `tools_from_mise` ersetzt `cargo_llvm_cov_version`/`shellcheck_version` im gerenderten `ci.yml`, die neuen Warnungen (`ci_declared_unused`, `declared_file_missing`). Im Validierungsabsatz: Boolean-Pflicht.
  - § 8 Lint and test atoms (`:371`): die Schalter von `lint-rust`/`test-rust`; die Toolchain aus `rust-toolchain.toml` wird installiert und geprüft (lesbare Formen, `unsupported_toolchain_file`, `toolchain_mismatch`); keine Doctests in `test-rust` (Spec 4.3); `cargo fmt` ohne `--all` (Spec 4.1). Dazu ein Unterabschnitt „Werkzeuge aus `mise.toml`“ mit der Binary-Tabelle und allen Fehlercodes aus den Global Constraints.
  - „Per-Adopter Overrides“ (`:391-429`): `SK_SHELLCHECK_VERSION` und `SK_CARGO_LLVM_COV_VERSION` wirken nicht, sobald `ci.tools_from_mise` gesetzt ist; `SK_RUST_TOOLCHAIN` wirkt nur ohne Toolchain-Datei (Risiko 10.6).
  - § 6.2 (`:151`): Die Zählung in `:169` („**18 Atome** deklarieren den Key. Davon minten 16“) wird auf 19 und 17 gesetzt. `test-rust` ist neuer, optionaler Verbraucher des App-Keys (nur bei `tools_from_mise`). Die Tokens in `lint-shell` und `test-rust` tragen nur `contents: read`, und beide Checkouts in `lint-shell` laufen mit `persist-credentials: false`.
  - `README.md`, Atom-Tabelle: ein Satz zu `tools_from_mise` an `test-rust`/`lint-shell` mit Verweis auf `docs/operations.md` § 8.
- [ ] **Step 3:** Die Suchläufe aus Step 1 treffen jetzt. `for f in tests/conventions/*.py; do python3 "$f"; done` und `bash tests/conventions/check-repo-badges.sh` grün.
- [ ] **Step 4:** `git -C <worktree> add docs/operations.md README.md`, dann `cd <worktree> && wb repo commit docs -s docs --trailer "Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>" Cargo-Schalter, Datei-Toolchain und Werkzeuge aus mise.toml beschreiben`.

---

### Task 16: Gesamtlauf und Entwurfs-PR

**Modell:** haiku · Welle G, nach allen Tasks

- [ ] **Step 1: Lokale Gesamtsuite** (Hinweis 1) im Worktree, jede Zeile einzeln, Ergebnis notieren:
  ```bash
  cd <worktree>
  docker run --rm -v "$PWD:/repo" -w /repo rhysd/actionlint:latest
  pipx run yamllint .github/ actions/ tests/
  for f in tests/conventions/*.sh; do bash "$f"; done
  for f in tests/conventions/*.py; do python3 "$f"; done
  bats tests/shell/
  go vet ./... && go test -shuffle=on ./...
  ```
  Dazu `golangci-lint run ./...` (falls lokal installiert, sonst im PR-Lauf) und `go test -cover ./internal/manifest/ ./internal/app/detect/` mit den Untergrenzen aus Hinweis 2.
- [ ] **Step 2: Byte-Identität:** `git -C <worktree> fetch origin`, dann zeigt `git -C <worktree> diff --stat origin/main...HEAD -- tests/fixtures/onboard tests/shell/golden` nur `tests/fixtures/onboard/ci-gate-rust-strict/`.
- [ ] **Step 3:** Temporäre Dateien entfernen (`target/` in den Fixtures, Stubs). `git -C <worktree> status --short` ist leer, dann `cd <worktree> && wb repo push`.
- [ ] **Step 4:** Entwurfs-PR: `cd <worktree> && gh pr create --draft --base main --title "feat(atoms): Cargo-Schalter, Toolchain aus rust-toolchain.toml und Werkzeuge aus mise.toml"`. Der Body enthält: Ziel, Links auf Spec und Plan, Bezug werft-api ADR 0025 (Katalog-PR 2), die Release-Notiz aus Task 3, den Nachweis der Byte-Identität, die Prüfungen aus Step 1 mit Ergebnis, die Annahmen A2 und A5 als ausdrückliche Review-Punkte, die zwei Abweichungen vom Spec-Wortlaut (A4: Soll-Version nach der Installation statt aus Schritt 3; A6: beide Toolchain-Dateien in einem Verzeichnis werden abgelehnt statt „erst `.toml`, dann `rust-toolchain`“), den neuen Output `failure_reason` (Spec-Entscheidung 8) und als offenen Punkt das Branch-Review durch Fable. Letzte Zeile: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- [ ] **Step 5:** `gh workflow run failure-paths-nightly.yml --ref feat/atome-cargo-argumente-und-mise-werkzeuge` und `gh workflow run nightly-runner-parity.yml --ref feat/atome-cargo-argumente-und-mise-werkzeuge` einmal von Hand starten. Die PR-Checks wartet `~/.claude/scripts/pr-waechter <pr>` ab (ohne `--merge`). Die zwei manuellen Läufe beobachtet `gh run watch`. Ergebnisse und PR-Link an Soenne.

---

### Task 17: Branch-Review in frischem Kontext

**Modell:** fable · nach Task 16. **Begründung:** ADR 0025 (werft-api) ist betroffen, dazu sicherheitskritische Teile (Token, Einschleusung in eine Dritt-Action). Das Review läuft **lokal** als Subagent mit `model: fable`, weil agent-job derzeit kein Budget hat (ausdrückliche Ausnahme von der Serverkraken-Regel).

- [ ] **Step 1:** Subagent (`subagent_type: general-purpose`, `model: fable`) mit diesem Auftrag starten: PR-Nummer, Branch, Pfade von Spec und Plan, Bezug ADR 0025, die Review-Focus-Liste dieses Plans, die Annahmen A1–A16 und die Bitte, jede Annahme gegen die Spec zu prüfen. Ergebnis als Liste nach Schwere (Blocker, sollte, kann), je mit Datei und Zeile. Kein Code ändern.
- [ ] **Step 2:** Den Befund an Soenne geben. Blocker und „sollte“ gehen in Task 18; „kann“ entscheidet Soenne.

---

### Task 18: Fix-Welle

**Modell:** sonnet. **Begründung:** Der Inhalt ist erst nach dem Review bekannt. Betrifft ein Befund Token, Einschleusung oder eine Spec-Abweichung, nimmt die Welle opus.

- [ ] **Step 1:** Je Befund zuerst einen Test, der den Fehler zeigt (rot), dann den Fix, dann den gezielten Test (grün). Gezielte Prüfbefehle aus der Task, die die Datei zuerst geändert hat.
- [ ] **Step 2:** Je zusammengehörigem Befund ein Commit, Typ `fix` für Verhalten und `docs`/`test` sonst, Scope wie die ursprüngliche Task. Beispiel: `cd <worktree> && wb repo commit fix -s atoms --trailer "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>" <Betreff>`.
- [ ] **Step 3:** `cd <worktree> && wb repo push`. Ändert ein Fix die Spec-Auslegung, wird die Spec im selben PR angepasst und neu gespiegelt (`flow_sync_file`).

---

### Task 19: Gesamtlauf und PR bereit

**Modell:** haiku · nach Task 18

- [ ] **Step 1:** Die Gesamtsuite aus Task 16, Step 1, und die Prüfung der Byte-Identität aus Task 16, Step 2, noch einmal.
- [ ] **Step 2:** Bei Änderungen an Workflows in Task 18 die zwei manuellen Läufe aus Task 16, Step 5, wiederholen.
- [ ] **Step 3:** `cd <worktree> && gh pr ready <pr>`, dann `~/.claude/scripts/pr-waechter <pr>` (ohne `--merge`) bis grün. Body um das Review-Ergebnis und die Fix-Commits ergänzen.

---

### Task 20: Merge und Release

**Modell:** haiku

- [ ] **Step 1: HALTEPUNKT – Merge: Soenne gibt frei.** Claude fragt Soenne mit PR-Link und dem Ergebnis von Task 19 und wartet auf das ausdrückliche Wort.
- [ ] **Step 2:** Nach der Freigabe: `cd <worktree> && ~/.claude/scripts/pr-waechter --merge <pr>`.
- [ ] **Step 3:** release-please öffnet den Release-PR (erwartet 5.2.0). Diesen **mergt immer Soenne**. Claude meldet nur den Link und wartet bei Bedarf mit `~/.claude/scripts/pr-waechter <release-pr>` (ohne `--merge`) auf grüne Checks.
- [ ] **Step 4:** `flow_set_active_context` am Katalog-Knoten (Stand, offene Punkte, nächster Schritt: werft-api). Den Worktree erst nach dem Release mit `wb` aufräumen.

---

## Annahmen des Plans

- **A1 – Toolchain-Logik inline.** `lint-rust` und `test-rust` checken den Katalog nicht aus (Spec 1.2), und `lint-rust` bekommt keine Secrets. Der Schritt `toolchain-file` (Spec 4.4) steht deshalb als `run:`-Block in beiden Atomen. bats testet ihn über das vorhandene `tests/shell/lib/extract-run-body.py` (Muster `package-plan-steps.bats`), und ein Test hält beide Rümpfe gleich. Ein Skript unter `scripts/` hätte in `lint-rust` einen Katalog-Checkout und damit Secrets verlangt.
- **A2 – `lint-shell` mit `tools_from_mise` nur an der Repo-Wurzel.** `lint-shell` hat kein `working_directory`; die Composite-Action liest `mise.toml` also an der Wurzel. Im Katalog liegt dort keine `mise.toml`, und eine dort angelegte würde auch die Fixtures von `mise-run` beeinflussen. Ein Self-CI-Job `lint-shell-mise-happy` (Spec 6) ist im Katalog darum nicht machbar. Ersatz: Der direkte Job `setup-mise-tools-shellcheck` (Task 12) prüft den Baustein mit shellcheck. Die Verdrahtung in `lint-shell` belegt der Nachtpfad `test-lint-shell-mise-missing` (Task 13): Er erwartet über `failure_reason` genau `tool_missing` und durchläuft dafür Katalog-Checkout, Composite-Action und Grund-Übernahme. Einen grünen Lauf mit shellcheck aus `mise.toml` gibt es erst in werft-api. Bleibt so (Entscheidung des Steuernden, 2026-12-11).
- **A3 – Output `failure_reason` nur an `test-rust` und `lint-shell`** (Spec-Entscheidung 8). `lint-rust` bekommt keinen; seine Fehlerpfade belegen den Biss über Paare mit und ohne Schalter. Der Weg des Codes aus der Composite-Action führt über `$RUNNER_TEMP/mise-tools.reason`, weil im Katalog nicht belegt ist, dass Outputs einer gescheiterten Composite-Action ankommen (Task 5, Step 0).
- **A4 – Soll-Version nach der Installation.** Vor `mise install` kann `version` in `mise ls --json` eine unaufgelöste Angabe sein (z. B. `0.12`). Deshalb liest das Skript die Soll-Version aus einem zweiten `mise ls --current --json` nach der Installation (Spec 4.5, Schritt 5 sagt „Version aus Schritt 3“).
- **A5 – `test-rust`-Adopter-Checkout `persist-credentials: ${{ !inputs.tools_from_mise }}`.** Spec 4.7 verlangt `false` im Abschnitt zu `tools_from_mise`; ohne den Schalter bleibt das Verhalten wie heute (Spec 5, handgeschriebene Aufrufer). In `lint-shell` gilt `false` immer (Spec 4.6, ausdrücklich unabhängig).
- **A6 – Beide Toolchain-Dateien in einem Verzeichnis** ergeben `unsupported_toolchain_file`, statt rustups Vorrang nachzubilden.
- **A7 – Kein `rust` in `mise ls`** ist mit `--check-rust-source` grün. Die Prüfung schlägt nur an, wenn mise `rust` aus einer anderen Quelle meldet (Spec 4.4).
- **A8 – Neue Fehlerpfade auf `ubuntu-latest`** wie die `mise-run`-Fehlerpfade. Der self-hosted Pool ist knapp, Task 14 deckt ihn ab.
- **A9 – Warnungscode `declared_file_missing`** (existiert, `service.go:1300`) mit Path `mise.toml` für „`declared_file_missing`-artig“ in Spec 4.9.
- **A10 – Umgebungsnamen `SK_*`** statt `CARGO_*` für die Schalter (cargo liest `CARGO_*`).
- **A11 – Fehlercode `unknown_tool`** für ein Binary außerhalb der Tabelle (Spec nennt den Fall nicht; Eingabe kommt nur aus Katalog-Workflows).
- **A12 – Fixture-Toolchain `1.90.0`**: fest, existiert sicher, deutlich unter stable, Cargo.lock v4 lesbar. Gilt für `rust-workspace` (Self-CI und Runner-Parität).
- **A13 – Format von `cargo-llvm-cov llvm-cov --version`** ist `cargo-llvm-cov X.Y.Z`. Belegt erst der Self-CI-Lauf `test-rust-mise-happy`.
- **A14 – Lokale Gesamtsuite** ist der Befehlsblock in `AGENTS.md` (Hinweis 1).
- **A15 – Fable-Review lokal** als Subagent (Task 17), weil agent-job kein Budget hat.
- **A16 – Reihenfolge im `test-rust`-Template:** `working_directory`, `rust_toolchain`, `coverage_threshold`, [`cargo_llvm_cov_version`], `workspace`, `locked`, `tools_from_mise`. So bleibt die Zeile `cargo_llvm_cov_version` ohne Schalter an ihrer Stelle (Byte-Identität); Spec 4.10 nennt dieselbe Reihenfolge der neuen Zeilen.

## Nicht lokal prüfbar (belegt erst der PR- bzw. Nachtlauf)

- Verhalten von mise 2026.11.16 (Pin) bei `mise ls --current --json`, `mise which` und `mise install <key>`; lokal ist 2026.12.5 (Spec 10.7).
- aqua-Pakete und Attestation-Prüfung für `taiki-e/cargo-llvm-cov` und `koalaman/shellcheck` auf `ubuntu-latest` und dem Pool (Spec 11).
- rustup-Version, `RUSTUP_TOOLCHAIN` und Auto-Install auf beiden Runner-Arten (Task 14).
- Ob dtolnay@3c5f7ea mit Komponenten aus der Datei und doppelten Namen auf dem Pool sauber endet (lokal mit rustup geprüft, Spec 4.4).

---

## Folgearbeit in werft-api (nicht Teil dieses Plans)

Reihenfolge nach dem Release (erwartet v5.2.0), alles in einem werft-api-Plan (Spec 8):

1. **`mise.toml`:** `"aqua:taiki-e/cargo-llvm-cov" = "<Version>"` ergänzen (`mise ls-remote aqua:taiki-e/cargo-llvm-cov`). Die lokale Stufe ruft es als `cargo-llvm-cov llvm-cov` auf, damit kein Homebrew- oder `~/.cargo/bin`-Binary greift.
2. **Manifest `.github/onboard.yml`:** `atoms: [lint-rust, test-rust]`. Dazu kommt `lint-shell`, sobald `-x`-Funde lokal angeglichen sind (Risiko 10.4). Weiter `tools_from_mise: true`, `cargo_workspace: true`, `cargo_locked: true`, `cargo_all_targets: true`, `coverage_threshold` nach Messung und `shell_paths` wie Spec 4.10.
3. **`mise-tasks/ci`:** Stufen `lint-rust`, `test-rust` und `lint-shell` nach `run_stage`, so streng wie die Atome.
4. **`mise-tasks/ci-repo`:** `shellcheck` und `cargo test --workspace --locked` fallen weg; `cargo test --doc --workspace --locked` bleibt für Doctests (prüfen, dass es mit der Binary-Wurzel fehlerfrei läuft). `rustfmt`/`clippy` in `mise-tasks/check` bleiben für Stufe 1.
5. **`check-ci-stufen`:** Stub-Bedingung für `cargo` und `has_call`-Prüfungen für `shellcheck`/`cargo test` an die neue `ci-repo` anpassen. Der Abgleich „Atom hat Stufe“ verlangt dann `== lint-rust`, `== test-rust` und gegebenenfalls `== lint-shell`.
6. **Re-Onboarding:** Das neue Manifest ändert `manifest_sha256`, der Lock wird `stale-lock`. werft-api ist für den Sweep nicht erreichbar, solange es `modified` ist (PR-1-Spec 1 e); deshalb von Hand neu onboarden, danach übernimmt der Sweep wieder.
