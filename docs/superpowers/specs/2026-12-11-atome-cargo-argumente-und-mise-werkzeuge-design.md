# Atome: Cargo-Argumente, Toolchain aus `rust-toolchain.toml`, Werkzeuge aus `mise.toml` — Design

**Datum:** 2026-12-11
**Status:** Freigegeben (Soenne, 2026-12-11; geprüft: Opus 5.5)
**Auslöser:** `serverkraken/werft-api`, ADR 0025 „CI aus Katalog-Atomen, Zuschnitt der
Katalog-PRs“ (`werft-api/docs/adr/0025-ci-aus-katalog-atomen-zuschnitt-der-katalog-prs.md`,
angenommen 2026-12-11), dort „Katalog-PRs“ Punkt 2.
**Vorgänger:** [`2026-12-11-onboard-mise-ci-neben-atomen-design.md`](2026-12-11-onboard-mise-ci-neben-atomen-design.md)
(Katalog-PR 1, veröffentlicht mit v5.1.0, Basis dieses Worktrees `e055ad9`). Diese Spec
löst deren Entscheidung 12 ein („die Atome bekommen die Version des Repos in Katalog-PR 2“)
und deren Abgrenzungen in den Nicht-Zielen (Zeile 123-135) und in 4.9 (Zeile 435-437).
**Entscheidungen:** Soenne hat am 2026-12-11 alle sieben Empfehlungen aus Abschnitt 12
übernommen und nach dem Plan-Review (Opus 5.5, Befund B3) Entscheidung 8 (Output
`failure_reason`) ergänzt. Überarbeitet nach dem Opus-Review desselben Tages (Urteil „nach Korrekturen“, drei
Blocker: `cargo fmt --all` ohne Lücke, Toolchain-Schritt ohne die Vorleistungen von
`dtolnay/rust-toolchain`, Katalog-Token in `lint-shell`); die geklärten Annahmen des Reviews
sind mit Beleg eingearbeitet.

## 1. Problem

ADR 0025 bindet ein Atom erst ein, wenn es „mindestens so streng prüft wie die lokale Stufe:
gleiche Pakete (`--workspace`), gleiche Ziele, `--locked`, gleiche Versionen und Schwelle aus
dem Repo“. Für den Referenz-Adopter werft-api (`atoms: []`, `mise_task: ci-repo`,
`werft-api/.github/onboard.yml:7-9`) erfüllt das heute keines der drei betroffenen Atome.

### 1.1 Lokale Stufe gegen Atom

| Prüfung | Lokal in werft-api | Atom heute | Lücke |
|---|---|---|---|
| Format | `cargo fmt --all --check` (`mise-tasks/check:45`) | `cargo fmt --check` (`lint-rust.yml:89-92`) | keine an der Workspace-Wurzel (rustfmt `get_targets_root_only` nimmt dort alle Member); `--all` nähme zusätzlich lokale Pfad-Abhängigkeiten außerhalb des Workspace mit, die werft-api nicht hat (4.1) |
| Clippy | `cargo clippy --workspace --all-targets --locked -- -D warnings` (`mise-tasks/check:46`) | `cargo clippy --no-deps -- $CLIPPY_ARGS` (`lint-rust.yml:106-108`) | kein `--workspace`, `--all-targets`, `--locked` |
| Tests | `cargo test --workspace --locked`, „includes the doctests“ (`mise-tasks/ci-repo:18-20`) | `cargo llvm-cov --json --summary-only …` (`test-rust.yml:175-177`) | kein `--workspace`, `--locked`; Doctests siehe 4.3 |
| Rust-Toolchain | `rust-toolchain.toml:5-7`: `1.100.1`, `rustfmt`, `clippy`, `llvm-tools-preview`; mise liest die Datei (`mise.toml:4`) | leerer `rust_toolchain` → `dtolnay/rust-toolchain@29eef33` (stable) installiert und setzt `stable` als Default (`lint-rust.yml:79-83`, `test-rust.yml:136-140`) | ob `1.100.1` benutzt wird, hängt an rustups Auto-Install, dessen Stand auf den Runnern unbekannt ist (1.3) |
| cargo-llvm-cov | nicht in `mise.toml` | `taiki-e/install-action` mit Eingang `cargo_llvm_cov_version`, Default `0.9.1` (`test-rust.yml:28-33`, `:146-148`) | zweiter Pin; werft-api hat keinen ersten |
| shellcheck | `aqua:koalaman/shellcheck` `0.12.0` (`mise.toml:10`); `shellcheck mise-tasks/* .claude/hooks/*.sh` ohne Optionen (`mise-tasks/ci-repo:11-16`) | `install-shellcheck` mit Pin `0.10.0` (`actions/install-shellcheck/action.yml:33-34`), Eingang `shellcheck_version` (`lint-shell.yml:25-29`) | andere Version; Pfade seit PR 1 über `ci.shell_paths` lösbar |

### 1.2 Wie die Atome heute Werkzeuge holen

- `lint-rust` und `test-rust` checken den Katalog **nicht** aus und deklarieren keine Secrets
  (`docs/contracts.md:380-389`, `:744-755`); Werkzeuge kommen aus gepinnten Actions Dritter
  (`dtolnay/rust-toolchain`, `Swatinem/rust-cache`, `taiki-e/install-action`).
- `lint-shell` checkt den Katalog mit App-Token nach `.catalog` aus (`lint-shell.yml:135-162`,
  Pflicht-Secrets `:92-98`) und nutzt die Composite-Action `install-shellcheck`
  (`:164-168`). Der Mint (`:136-143`) setzt kein `permission-contents`, der Checkout
  (`:156-162`) kein `persist-credentials: false`.
- `mise-run` ist das einzige Atom mit mise: gepinnte Version `MISE_VERSION: '2026.11.16'` mit
  Renovate-Marker (`mise-run.yml:74-77`), Zustand und XDG-Verzeichnisse unter `$RUNNER_TEMP`,
  weil `$HOME` auf den self-hosted Runnern nicht beschreibbar ist (`:153-178`),
  `jdx/mise-action@90f833d` (v5.2.10) mit `install: false`, `cache: false` (`:184-191`), dann
  `mise trust --all` und `mise install` mit `MISE_GITHUB_TOKEN` (`:193-207`), Aufräumen am Ende
  (`:315`). Den self-hosted Pfad prüft `nightly-runner-parity.yml:134-140`.

### 1.3 Toolchain: was belegt ist

- `dtolnay/rust-toolchain@29eef33` (`action.yml` an diesem SHA) installiert rustup, wenn es
  fehlt (`:74-79`), setzt `CARGO_HOME` (`:69-72`), `CARGO_INCREMENTAL=0` und
  `CARGO_TERM_COLOR` (`:111-123`), ruft `rustup toolchain install <toolchain> …
  --profile minimal --no-self-update` mit `RUSTUP_PERMIT_COPY_RENAME` (`:93-97`) und
  `rustup default <toolchain>` (`:99`). Es exportiert kein `RUSTUP_TOOLCHAIN`; der Eingang
  `toolchain` hat den Default `stable`, `components` ist frei.
- rustup installiert die Toolchain aus `rust-toolchain.toml` samt `components` beim ersten
  Proxy-Aufruf selbst nach, **ab 1.28.1 per Default**; in 1.28.0 war das aus, und es lässt sich
  mit `RUSTUP_AUTO_INSTALL=0` oder `rustup set auto-install disable` abschalten
  (rustup-CHANGELOG 1.28.0/1.28.1/1.28.2; Gegenprobe des Reviews mit rustup 1.29.3 und
  isoliertem `RUSTUP_HOME`: `rustc --version` installierte 1.100.1 samt `rustfmt`, eine
  nachträglich eingetragene Komponente `clippy` kam beim nächsten Aufruf nach).
  Die rustup-Version und die Einstellung auf dem self-hosted Pool und auf `ubuntu-latest` sind
  unbekannt. Deshalb verlässt sich das Atom nicht auf den Auto-Install (4.4).
- Self-CI prüft `lint-rust`/`test-rust` nur auf `ubuntu-latest` mit einem Ein-Crate-Fixture
  ohne `rust-toolchain.toml` (`self-ci.yml:176-183`, `:476-484`,
  `tests/fixtures/lint-test/rust-happy/`), Fehlerpfade nachts
  (`failure-paths-nightly.yml:193-205`).

## 2. Ziel

1. `lint-rust` und `test-rust` können auf Wunsch so streng prüfen wie werft-api lokal:
   `--workspace`, `--locked`, bei Clippy `--all-targets`.
2. Beide Rust-Atome benutzen nachweisbar die Toolchain aus `rust-toolchain.toml`.
3. `test-rust` (cargo-llvm-cov) und `lint-shell` (shellcheck, optional shfmt) installieren ihre
   Werkzeuge auf Wunsch zur Laufzeit in der Version aus der `mise.toml` des Repos, ohne
   Versionswert in `ci.yml`. Es gibt danach genau einen Pin je Werkzeug, den im Adopter-Repo.
4. `onboard` rendert diese Wünsche aus dem Manifest-Block `ci`. Ein Repo ohne die neuen
   Angaben bekommt Byte für Byte dieselben Dateien wie vorher.
5. werft-api kann danach `atoms: [lint-rust, test-rust, lint-shell]` setzen.

## 3. Nicht-Ziele

- Keine neuen Atome (`cargo-deny`, `cargo-shear`, vacuum, rumdl, lychee, `tsc`, `node --test`):
  Katalog-PR 3 (Abschnitt 9).
- Keine Änderung an `mise-run.yml` (Entscheidung 6).
- Kein freier Durchgriff auf Cargo-Argumente (Entscheidung 1); keine Features, Targets oder `-p`.
- Kein `cargo fmt --all` (4.1).
- Keine Doctests im Atom (4.3). Kein `clippy_args` im Manifest: werft-api nutzt lokal
  `-D warnings`, das ist schon der Default.
- Kein Abgleich, ob ein freigegebenes Atom so streng wie lokal prüft; das bleibt Sache des
  Adopters (PR-1-Spec, Nicht-Ziele, Zeile 147-148).
- Kein Wechsel des Standard-Runners der Atome.
- Keine Änderung der Bash-Engine: Manifeste liest nur Go (PR-1-Spec 4.8).

## 4. Entwurf

### 4.1 `lint-rust`: neue Eingänge

| Eingang | Typ | Default | Wirkung bei `true` |
|---|---|---|---|
| `workspace` | boolean | `false` | `cargo clippy --workspace …` |
| `locked` | boolean | `false` | `cargo clippy --locked …` |
| `all_targets` | boolean | `false` | `cargo clippy --all-targets …` |

Daraus wird der Aufruf `cargo clippy --no-deps [--workspace] [--all-targets] [--locked] --
$CLIPPY_ARGS`. Die Schalter werden im Skript aus `env:`-Werten zu einem Bash-Array
zusammengesetzt, nie per `${{ }}` in den Skripttext (Gate `check-run-interpolation.sh`).
`--no-deps` bleibt: Es betrifft nur Abhängigkeiten außerhalb der gewählten Pakete
(`cargo clippy --help`: „Run Clippy only on the given crate, without linting the
dependencies“); mit `--workspace` sind alle Member gewählt. werft-api hat außer der
Selbstreferenz `api/Cargo.toml:23` keine Pfad-Abhängigkeit außerhalb der Member.

**Kein `--all` bei `cargo fmt`.** An der Workspace-Wurzel prüft `cargo fmt --check` schon alle
Member (rustfmt `src/cargo-fmt/main.rs`, `get_targets_root_only`; Gegenprobe des Reviews mit
rustfmt aus 1.100.1: Formatfehler nur im Member → Exit 1 mit und ohne `--all`). `--all`
nähme nur lokale Pfad-Abhängigkeiten außerhalb des Workspace mit; die hat werft-api nicht, und
kein Adopter braucht sie bisher. Das ist eine bewusste Auslegung von ADR 0025 („bei
`cargo fmt` `--all`“): gleich streng für werft-api, ohne Schalter auf Vorrat. Braucht ein Repo
mit solchen Pfad-Abhängigkeiten den Schalter, kommt er dann als optionaler Eingang dazu.

Die Summary nennt die tatsächlich ausgeführten Befehle (`| cargo clippy --workspace
--all-targets --locked | ✓ |`), damit ein Review die Strenge im Lauf sieht.

### 4.2 `test-rust`: neue Eingänge

| Eingang | Typ | Default | Wirkung bei `true` |
|---|---|---|---|
| `workspace` | boolean | `false` | `cargo llvm-cov --workspace …` (Tests und Abdeckung aller Member) |
| `locked` | boolean | `false` | `cargo llvm-cov --locked …` |

Beide Schalter sind in `cargo-llvm-cov 0.9.2 llvm-cov --help` belegt (lokal geprüft; Pin des
Atoms ist `0.9.1`). Ohne `--workspace` laufen an der Wurzel nur die Tests des Wurzel-Pakets,
bei werft-api also nur die des Binarys `werft-server`. Kein `all_targets`: werft-api testet
lokal ohne, und `cargo test --all-targets` schließt Doctests aus (`cargo test --help`).

### 4.3 Doctests

`cargo llvm-cov` führt Doctests nur mit `--doctests` aus; der Schalter ist „unstable“ und
verlangt eine Nightly-Toolchain (cargo-llvm-cov README @v0.9.1, Zeile 14 und 397;
taiki-e/cargo-llvm-cov#2 offen). werft-api pinnt stable `1.100.1`. Nach ADR 0025 („sonst
bleiben sie in der repo-eigenen Task“) bleiben Doctests deshalb in der repo-eigenen Task des
Adopters, für werft-api als `cargo test --doc --workspace --locked` (Abschnitt 8). werft-api
hat heute keine Doctests (keine Code-Blöcke in Doc-Kommentaren unter `api/`, `core/`, `src/`);
die Stufe hält die Strenge für künftige.

### 4.4 Toolchain aus `rust-toolchain.toml`

Gilt für beide Rust-Atome. `dtolnay/rust-toolchain` bleibt der einzige Installationsweg, mit
seinen Vorleistungen (1.3); neu ist, dass er die Toolchain aus der Datei ausdrücklich bekommt,
statt sie rustups Auto-Install zu überlassen.

1. **Datei lesen** (neuer Schritt `toolchain-file`, nur bei leerem `rust_toolchain`): gesucht
   wird `rust-toolchain.toml`, dann `rust-toolchain`, im `working_directory` und darüber bis
   zur Wurzel des Checkouts (dieselbe Richtung, in der rustup sucht). Gelesen werden im
   Abschnitt `[toolchain]` die Zeile `channel = "…"` und eine einzeilige
   `components = [ … ]`. Die Altform `rust-toolchain` wird als TOML gelesen, wenn sie mit
   `[toolchain]` beginnt, sonst ist ihre erste Zeile der Kanalname.
   Jede andere Form (mehrzeilige `components` — seit Abschnitt 13 akzeptiert —, `path = …`,
   kein `channel`) bricht mit `unsupported_toolchain_file` ab: kein TOML-Parser, und eine halb gelesene Datei wäre eine
   stille Abweichung. Ausgaben: `channel`, `components`, `source` (Pfad).
   Die Ausgabe `components` ist eine kommagetrennte Liste nackter Namen ohne Anführungszeichen
   und Klammern. Jeder Name muss `^[A-Za-z0-9_-]+$` erfüllen, der Kanal `^[A-Za-z0-9._-]+$`;
   sonst `unsupported_toolchain_file` mit Nennung des Werts. Grund: dtolnay zerlegt
   `components` an Komma und Leerraum (`for c in ${components//,/ }`) und setzt Kanal und
   Komponenten per `${{ }}` direkt in sein `run:` ein (`action.yml` an `@3c5f7ea`).
   TOML-Anführungszeichen landeten sonst wörtlich bei rustup, und Werte aus der Adopter-Datei
   würden zu Shell-Quelltext (Shell-Einschleusung); das Gate `check-run-interpolation.sh` sieht
   das nicht, weil die Interpolation in der Action eines Dritten passiert. Doppelte Namen mit
   den Atom-Komponenten sind unschädlich (lokal geprüft:
   `rustup toolchain install 1.100.1 -c rustfmt -c rustfmt …` endet mit Exit 0).
2. **Installieren:** Die vorhandenen zwei `dtolnay`-Schritte werden zu einem, am heutigen Pin
   des expliziten Zweigs (`@3c5f7ea`, `lint-rust.yml:72-77`, `test-rust.yml:129-134`):
   `toolchain` ist `inputs.rust_toolchain`, sonst der Kanal aus Schritt 1, sonst `stable`;
   `components` sind die des Atoms (`rustfmt, clippy` bzw. `llvm-tools-preview`) plus die aus
   der Datei. Damit gelten rustup-Bootstrap, `CARGO_HOME`, `CARGO_INCREMENTAL=0`,
   `CARGO_TERM_COLOR` und `--no-self-update` wie heute. dtolnay setzt die Toolchain auch als
   Default; die Datei zeigt auf dieselbe, die beiden widersprechen sich nicht. `profile` und
   `targets` aus der Datei gehen nicht an dtolnay (immer `--profile minimal`, keine Targets);
   wird das je gebraucht, ist dtolnays Eingang `targets` der Weg.
3. **Prüfen** (nur bei Kanal aus der Datei): Geprüft wird das zweite Feld `v` von
   `rustc --version` im `working_directory` (Ausgabe z. B.
   `rustc 1.100.1 (20ddd0171 2026-11-25)`). Ein Kanal gilt als numerisch, wenn er
   `^[0-9]+\.[0-9]+(\.[0-9]+)?$` erfüllt. Dann muss `v` gleich dem Kanal sein oder mit Kanal
   plus `.` beginnen (`1.100` passt auf `1.100.1`, `1.10` nicht), sonst Abbruch
   `toolchain_mismatch`. Alle anderen Kanäle (`stable`, `beta`, `nightly`,
   `nightly-YYYY-MM-DD`, Kanal mit Host-Triple) werden nur in der Step-Summary ausgegeben.
   Weil `rustc` im `working_directory` der Datei folgt, belegt die Prüfung die tatsächlich
   benutzte Toolchain; sie schlägt an bei einem `RUSTUP_TOOLCHAIN` auf dem Runner oder wenn die
   Datei ignoriert wird. Die Summary nennt Toolchain und Quelle
   (`**Toolchain:** 1.100.1 (rust-toolchain.toml)`).

- Ohne Datei und ohne `rust_toolchain` bleibt es bei stable wie heute.
- Das gilt für alle Aufrufer, ohne neuen Eingang (Entscheidung 5): Es ist das Verhalten, das der
  Vertrag schon beschreibt (`docs/contracts.md:387`). Die Beschreibung von `rust_toolchain`
  in `test-rust` („Empty → rustup defaults“, `test-rust.yml:19`, `docs/contracts.md:750`)
  wird an `lint-rust` angeglichen.
- Rust kommt nicht über mise in die Atome: Für werft-api liest mise dieselbe Datei
  (`mise.toml:4`; `mise ls --current --json` meldet `rust` `1.100.1` mit
  `source.type: idiomatic-version-file`), der Pin ist also derselbe. Nur `test-rust` mit
  `tools_from_mise: true` prüft das: Meldet mise `rust` aus einer anderen Quelle
  (z. B. `rust = "…"` in `mise.toml`), bricht es ab (4.5, Parameter des Skripts). `lint-rust`
  hat kein mise und folgt still der Datei bzw. stable.

### 4.5 Werkzeuge aus `mise.toml`: Baustein

Neuer Eingang `tools_from_mise` (boolean, Default `false`) an `test-rust` und `lint-shell`.
`lint-rust` braucht ihn nicht: `rustfmt` und `clippy` sind Komponenten der Toolchain, und
deren Pin ist `rust-toolchain.toml` (4.4). ADR 0025 nennt `lint-rust` unter „Werkzeuge nach
der `mise.toml`“; diese Spec legt das bewusst so aus, dass der Pin der Datei gilt, die mise für
Rust selbst liest.

Bei `true` laufen statt `taiki-e/install-action` bzw. `install-shellcheck` diese Schritte,
gebündelt in einer neuen Composite-Action `actions/setup-mise-tools` mit Skript
`scripts/mise-tools.sh` (Entscheidung 3):

1. **Zustand isolieren** wie `mise-run.yml:165-178`: `MISE_DATA_DIR`, `MISE_CACHE_DIR`,
   `MISE_STATE_DIR` und die vier `XDG_*`-Verzeichnisse unter `$RUNNER_TEMP/mise`. Damit sieht
   mise auch keine globale Konfiguration des Runners.

2. **mise einrichten:** `jdx/mise-action` am selben SHA wie `mise-run`, `version:
   ${{ env.MISE_VERSION }}`, `install: false`, `cache: false`, `env: false`,
   `export_path: false`. `MISE_VERSION` steht in der Composite-Action mit demselben
   Renovate-Marker wie in `mise-run.yml:76`. Die Eingänge sind an der gepinnten Quelle belegt
   (`jdx/mise-action@90f833d`, `action.yml`); `install_args` wird nicht genutzt, weil das
   Skript erst den Schlüssel bestimmen muss.

3. **Schlüssel bestimmen** (`scripts/mise-tools.sh`, Eingaben: Liste der Binaries und der
   Schalter `--check-rust-source`, den nur `test-rust` setzt): `mise trust` für das Repo wie in
   `mise-run`, dann `mise ls --current --json` im `working_directory` (liefert je Schlüssel
   `version`, `requested_version` und `source.{type,path}`). Je Binary gilt eine feste Tabelle
   zulässiger Schlüssel (Entscheidung 7):

   | Binary | Zulässige Schlüssel in `mise.toml` | Versionsprobe |
   |---|---|---|
   | `shellcheck` | `shellcheck`, `aqua:koalaman/shellcheck`, `github:koalaman/shellcheck` | `shellcheck --version`, Zeile `version:` |
   | `shfmt` (nur bei `shfmt: true`) | `shfmt`, `aqua:mvdan/sh`, `github:mvdan/sh` | `shfmt --version`, führendes `v` entfernen (Release-Binary meldet `v3.15.0`, mise führt `3.15.0`; mvdan/sh `cmd/shfmt/main.go:171-181`) |
   | `cargo-llvm-cov` | `aqua:taiki-e/cargo-llvm-cov`, `github:taiki-e/cargo-llvm-cov` | `cargo-llvm-cov llvm-cov --version` |

   Der Kurzname `cargo-llvm-cov` steht nicht in der mise-Registry und fehlt deshalb in der
   Tabelle. Das aqua-Paket liefert `x86_64-` und `aarch64-unknown-linux-musl` mit
   `github_artifact_attestations` (aqua-registry `pkgs/taiki-e/cargo-llvm-cov/registry.yaml`;
   Release v0.9.1 hat beide Assets). Genau ein Treffer ist Pflicht. Kein Treffer → Fehler
   `tool_missing` mit dem Hinweis, welche Zeile in `mise.toml` fehlt; mehrere →
   `tool_ambiguous`; Quelle außerhalb des Checkouts → `tool_source_outside_repo`. Ein Fallback
   auf den Katalog-Pin entfällt (Entscheidung 4). Mit `--check-rust-source` zusätzlich: Meldet
   mise `rust` aus einer anderen Quelle als `rust-toolchain.toml`/`rust-toolchain`, Abbruch
   `rust_not_from_toolchain_file`.

4. **Installieren:** `mise install <schlüssel>` mit `MISE_GITHUB_TOKEN: ${{ github.token }}` nur
   in diesem Schritt (wie `mise-run.yml:195-201`). Ein bloßer Name installiert „the version your
   config requests for it“ (`mise install --help`, mise 2026.12.5 lokal). Das Verzeichnis aus
   `mise which <binary>` kommt **vor** alle anderen in `$GITHUB_PATH`.

5. **Prüfen:** Die Versionsprobe muss die Version aus Schritt 3 melden, sonst Abbruch
   `tool_version_mismatch`. Das fängt ein älteres Binary auf einem persistenten Runner ab.

`test-rust` ruft cargo-llvm-cov danach als eigenes Programm auf (`cargo-llvm-cov llvm-cov …`),
nicht als `cargo llvm-cov`: cargo stellt beim Subkommando `~/.cargo/bin` vor den `PATH` und
fände dort womöglich eine andere Version (Begründung und Muster in werft-api
`mise-tasks/check:5-8`). Ohne `tools_from_mise` bleibt der Aufruf wie heute.

Die Summary nennt Werkzeug, Version und Quelle (`**Tool:** cargo-llvm-cov 0.9.1 (mise.toml:
aqua:taiki-e/cargo-llvm-cov)`); ihr letzter Schritt entfernt `$RUNNER_TEMP/mise` wie
`mise-run.yml:315` (Composite-Actions haben keinen Post-Schritt).

### 4.6 `lint-shell` mit `tools_from_mise`

- Der Katalog-Checkout existiert schon (`lint-shell.yml:135-162`); die Composite-Action ersetzt
  bei `true` den Schritt `install-shellcheck` (`:164-168`), sonst bleibt er.
- **Token und Checkouts, unabhängig von `tools_from_mise`:** Der Mint setzt
  `permission-contents: read` (Muster `test-bats.yml:247-254`). Beide Checkouts (Adopter-Repo
  `:135`, Katalog `:156-162`) laufen mit `persist-credentials: false`. Heute bekommt der Token
  alle Rechte der App auf `reusable-workflows` und liegt in `.catalog/.git/config`; mit
  `tools_from_mise` liefe im selben Job erstmals Code aus der `mise.toml` des Adopters.
- `shellcheck_version` wird bei `true` nicht ausgewertet; ist er gesetzt, bricht das Atom ab
  (`shellcheck_version and tools_from_mise are mutually exclusive`), weil das zwei Pins wären.
  Der Default von `shellcheck_version` ist `''`, die Prüfung ist also eindeutig.
- `shfmt: true` holt shfmt ebenfalls aus `mise.toml`.
- Schärfe gegenüber werft-api lokal: Das Atom prüft mit `-S style`, `-x` (`follow_sources`
  Default `true`) und nimmt per `scan_shebangs` auch Dateien ohne `.sh` mit Shell-Shebang in den
  Globs; lokal läuft `shellcheck` ohne Optionen über `mise-tasks/* .claude/hooks/*.sh`. Das
  Atom prüft also mindestens so streng; `-x` kann neue Funde bringen (Risiko 10.4).

### 4.7 `test-rust` mit `tools_from_mise`

- `test-rust` braucht den Katalog-Checkout für die Composite-Action. Es bekommt die beiden
  Secrets `release_please_app_client_id` und `release_please_app_private_key` als **optional**
  (`required: false`), nach dem Muster von `lint-go.yml:56-62`. Token-Mint und
  Katalog-Checkout laufen nur bei `tools_from_mise: true`; fehlen die Secrets dann, bricht das
  Atom mit klarer Meldung ab (Muster `lint-go.yml:122`).
- Der Mint setzt `permission-contents: read`, beide Checkouts laufen mit
  `persist-credentials: false` (Muster `test-bats.yml:240-254`), weil danach Adopter-Code (die
  Tests) im Job läuft.
- `cargo_llvm_cov_version` wird bei `true` ignoriert; die Summary sagt das ausdrücklich. Ein
  Fehler wie bei `shellcheck_version` geht hier nicht, weil der Default `0.9.1` nicht leer ist
  und das Atom „gesetzt“ von „Default“ nicht unterscheiden kann. Das Template rendert die Zeile
  in diesem Fall nicht (4.9).

### 4.8 Vertrag und Versionssprung

Neue Zeilen in `docs/contracts.md` (gleicher Commit wie die Atome, `AGENTS.md:27`):

| Atom | Kind | Name | Typ | Required | Default |
|---|---|---|---|---|---|
| `lint-rust` | input | `workspace`, `locked`, `all_targets` | boolean | no | `false` |
| `test-rust` | input | `workspace`, `locked`, `tools_from_mise` | boolean | no | `false` |
| `test-rust` | secret | `release_please_app_client_id`, `release_please_app_private_key` | — | no | — |
| `lint-shell` | input | `tools_from_mise` | boolean | no | `false` |
| `test-rust` | output | `failure_reason` | — | — | — |
| `lint-shell` | output | `failure_reason` | — | — | — |

In `docs/contracts.md` folgen die Output-Zeilen der Form von `:423`/`:443`, z. B. für `test-rust`:
`| output | `failure_reason` | — | — | — | Why the job failed: `secrets_missing`, … or `rust_not_from_toolchain_file`. Empty when the job passed, failed on tests or coverage (or died before the checks ran). |`

**Output `failure_reason`** (Entscheidung 8, Muster `mise-run.yml:45-51`): Er nennt, an welcher
Ablehnung das Atom gescheitert ist, und ist leer, wenn das Atom keine Ablehnung meldet. Ein
roter Test, eine zu niedrige Abdeckung oder shellcheck-Funde lassen ihn leer; dafür gibt es die
bestehende Summary bzw. `findings_count`. Werte:

| Atom | Werte |
|---|---|
| `test-rust` | `secrets_missing` (4.7); `unsupported_toolchain_file`, `toolchain_mismatch` (4.4); `tool_missing`, `tool_ambiguous`, `tool_source_outside_repo`, `tool_version_mismatch`, `rust_not_from_toolchain_file` (4.5) |
| `lint-shell` | `tools_exclusive` (4.6, `shellcheck_version` und `tools_from_mise`); `tool_missing`, `tool_ambiguous`, `tool_source_outside_repo`, `tool_version_mismatch` (4.5) |

Die Codes aus 4.5 setzt `scripts/mise-tools.sh` innerhalb der Composite-Action. Ob die Outputs
einer gescheiterten Composite-Action beim Job ankommen, ist im Katalog nicht belegt: Alle
vorhandenen `failure_reason` stammen aus `run:`-Schritten des Atoms selbst. Deshalb schreibt das
Skript den Code zusätzlich nach `$RUNNER_TEMP/mise-tools.reason`, und ein Schritt des Atoms mit
`if: always()` übernimmt ihn in seinen eigenen Output. `lint-rust` bekommt den Output nicht
(nicht Teil der Entscheidung).

Neue Composite-Action `actions/setup-mise-tools` im Abschnitt „Composite Actions“. Nur
optionale Eingänge und Secrets mit sicherem Default: `feat:`, Minor (`AGENTS.md:25`). Der
Toolchain-Schritt (4.4) ändert kein Ergebnis, das heute grün ist, solange rustup die
Datei-Toolchain heute schon per Auto-Install benutzt; sonst macht er eine bisher stille
Abweichung sichtbar (Risiko 10.1). Die Stability-Kommentare am Kopf von `lint-shell.yml:4-8`
werden ergänzt.

### 4.9 Manifest, Profil, Template

**Manifest** (`internal/manifest/ci.go`): vier neue optionale Schlüssel im Block `ci`, flach
wie die vorhandenen (`allowKeys` in `ci.go:50`), gelesen mit `optionalBool`
(`manifest.go:639`):

```yaml
ci:
  atoms: [lint-rust, test-rust, lint-shell]
  tools_from_mise: true        # test-rust, lint-shell: Werkzeuge aus mise.toml
  cargo_workspace: true        # lint-rust (clippy), test-rust: --workspace
  cargo_locked: true           # lint-rust (clippy), test-rust: --locked
  cargo_all_targets: true      # lint-rust (clippy): --all-targets
```

`false` und Fehlen bedeuten dasselbe. Ein Nicht-Boolean ist ein Fehler mit Zeilennummer.
Keine Versionsfelder (PR-1-Spec, Nicht-Ziele). Die Schlüssel gelten repo-weit für **alle**
gerenderten Rust-Komponenten, wie die Freigabe in `ci.atoms` (PR-1-Spec 4.2); ein Repo mit
mehreren Rust-Komponenten kann sie nicht je Komponente unterscheiden.

**Profil** (`internal/domain/profile.go:30-33`, `internal/app/detect/manifest_ci.go:29-42`):
`CISpec` bekommt `ToolsFromMise`, `CargoWorkspace`, `CargoLocked`, `CargoAllTargets` als
`bool` mit `omitempty`; ohne die Schlüssel ändert sich das Profil-JSON nicht.

**Template** (`docs/adopter-templates/skeletons/ci.yml.tmpl`):

- `lint-rust-<suffix>` (`:115-123`): je gesetztem Schalter eine Zeile `workspace: true`,
  `locked: true`, `all_targets: true` nach `clippy_args`.
- `test-rust-<suffix>` (`:124-133`): `workspace: true`, `locked: true`; bei
  `tools_from_mise` die Zeile `tools_from_mise: true` **statt** `cargo_llvm_cov_version`
  (`:131`).
- `shellcheck` (`:271-286`): bei `tools_from_mise` `tools_from_mise: true` **statt**
  `shellcheck_version` (`:284`).
- Ohne die Schlüssel bleibt jede Zeile wie heute. Die neuen Werte sind Boolean-Literale, kein
  Profiltext; `check-template-scalar-quoting.py` hat nichts zu quoten.
- Kommentar am Kopf (`:12-16`) um die neuen Felder ergänzen.

**Warnungen** (`internal/app/detect/ci_warnings.go`, Code `ci_declared_unused`,
`:91-92`): `cargo_*` ohne gerendertes `lint-rust`/`test-rust`; `cargo_all_targets` ohne
`lint-rust`; `tools_from_mise` ohne gerendertes `test-rust` oder `lint-shell`. Neu
`declared_file_missing`-artig: `tools_from_mise` ohne reguläre Datei `mise.toml` an der Wurzel
(Warnung, gerendert wird trotzdem; das Atom scheitert dann laut, PR-1-Spec Entscheidung 5).
Ob das Werkzeug in `mise.toml` steht, prüft `onboard` nicht (kein TOML-Parser, PR-1-Spec
Nicht-Ziele); das prüft das Atom zur Laufzeit.

### 4.10 Beispiel werft-api

```yaml
schema: 1
components:
  - path: .
    language: rust
    release_type: simple
ci:
  atoms: [lint-rust, test-rust, lint-shell]
  mise_task: ci-repo
  coverage_threshold: 80          # Wert nach Messung im werft-api-Plan (ADR 0025)
  shell_paths:
    - "mise-tasks/*"
    - ".claude/hooks/*.sh"
  tools_from_mise: true
  cargo_workspace: true
  cargo_locked: true
  cargo_all_targets: true
```

Erwartete `ci.yml`: `secscan`; `lint-rust-root` mit `workspace`, `locked`, `all_targets`;
`test-rust-root` mit Schwelle als Literal, `workspace`, `locked`, `tools_from_mise`, ohne
`cargo_llvm_cov_version`; `shellcheck` mit beiden Pfaden und `tools_from_mise`, ohne
`shellcheck_version`; `mise-ci` mit `["ci-repo"]`. `rust_toolchain` und `clippy_args` bleiben
`vars`-Ausdrücke (PR-1-Spec Entscheidung 4).

## 5. Kompatibilität

- **Adopter ohne neue Schlüssel:** gerenderte Dateien byte-identisch, kein Lock wird
  `stale`; alle bestehenden `expected/`-Bäume und `tests/shell/golden/ci/` bleiben unverändert.
- **Handgeschriebene Aufrufer:** alle neuen Eingänge optional mit `false`; `test-rust` braucht
  Secrets nur bei `tools_from_mise: true`.
- **Fork-PRs:** Sie haben keine Secrets. `test-rust` mit `tools_from_mise: true` scheitert dort
  mit der Meldung zu fehlenden Secrets; das ist gewollt (laut statt mit anderer Version).
  `lint-shell` braucht die Secrets schon heute.
- **Toolchain-Schritt (4.4):** gilt für alle Aufrufer mit `rust-toolchain.toml` und leerem
  `rust_toolchain`. Ohne Datei unverändert. Eine Datei in einer Form, die der Schritt nicht
  liest, bricht ab (`unsupported_toolchain_file`).
- **`lint-shell`-Token:** `permission-contents: read` und `persist-credentials: false` gelten
  für alle Aufrufer; das Atom liest den Katalog nur.
- **Engine-Parität:** Profile ohne Manifest ändern sich nicht; `check-engine-parity.sh`
  braucht keine Änderung (PR-1-Spec Abschnitt 6).
- **Semver:** `feat(atoms): …`, Minor. Spec und Umsetzung im selben PR wie bei PR 1.

## 6. Tests

- **Go, Manifest** (`internal/manifest/manifest_test.go`): gültig mit allen vier Schlüsseln und
  mit `false`; abgelehnt: `tools_from_mise: ja`, `cargo_locked: 1`, `cargo_workspace: []`,
  unbekannter Schlüssel `cargo_args`.
- **Go, Profil und Warnungen** (`service_test.go`, `ci_warnings_test.go`): ohne Schlüssel kein
  neuer JSON-Schlüssel; mit Schlüsseln die Bool-Felder; `ci_declared_unused` für
  `cargo_all_targets` ohne `lint-rust`, für `tools_from_mise` ohne `test-rust`/`lint-shell`;
  Warnung bei `tools_from_mise` ohne `mise.toml`. 90 % Abdeckung der Go-Pfade (`AGENTS.md:54`).
- **Golden-Fixture** `tests/fixtures/onboard/ci-gate-rust-strict/` (Muster
  `ci-gate-rust-simple/`, PR-1-Spec Abschnitt 6) mit allen Schlüsseln aus 4.10: belegt die
  Zeilen aus 4.9, das Fehlen von `cargo_llvm_cov_version` und `shellcheck_version` und die
  Leerzeile vor `mise-ci` (Leerzeilentest `onboard-render.bats`).
- **bats** `tests/shell/mise-tools.bats` für `scripts/mise-tools.sh` mit Stub-`mise`
  (vorbereitete `mise ls --json`-Ausgaben): ein Treffer installiert und schreibt
  `$GITHUB_PATH`; kein Treffer → `tool_missing`; zwei → `tool_ambiguous`; Quelle außerhalb →
  Abbruch; Versionsprobe meldet andere Version → `tool_version_mismatch`; shfmt meldet
  `v3.15.0` bei mise-Version `3.15.0` → grün; `rust` aus `mise.toml` mit
  `--check-rust-source` → Abbruch, **ohne** den Schalter (Aufruf wie in `lint-shell`) → grün.
- **bats** für das Lesen der Toolchain-Datei (Skript des Schritts `toolchain-file`):
  `channel` und einzeilige `components` (Ausgabe ohne Anführungszeichen); Altform
  `rust-toolchain` als Kanalname und, wenn sie mit `[toolchain]` beginnt, als TOML; Datei eine
  Ebene über dem `working_directory`; mehrzeilige `components` (seit Abschnitt 13 akzeptiert, siehe dort), `path = …`, eine Komponente mit
  Leerzeichen oder `;` und ein Kanal mit `$` → `unsupported_toolchain_file`. Versionsprüfung:
  Kanal `1.100` gegen `rustc 1.100.1 …` grün, `1.10` gegen `1.100.1` rot, `stable` nur
  ausgegeben.
- **Self-CI, PR** (`self-ci.yml`, `ubuntu-latest` wie die bestehenden Rust-Jobs):
  - neue Fixture `tests/fixtures/lint-test/rust-workspace/`: Wurzel-Crate plus ein Member,
    eingechecktes `Cargo.lock`, `rust-toolchain.toml` mit einer festen, **nicht aktuellen**
    Version (der Prüfschritt scheitert, wenn stable benutzt würde), `mise.toml` mit
    `aqua:taiki-e/cargo-llvm-cov`;
  - `lint-rust-workspace-happy` (alle drei Schalter), `test-rust-mise-happy`
    (`workspace`, `locked`, `tools_from_mise`), `lint-shell-mise-happy` (Fixture mit
    `aqua:koalaman/shellcheck`); alle über `needs:` an `summary` (`check-summary-coverage.sh`).
- **Fehlerpfade, nachts** (`failure-paths-nightly.yml`, Muster `:193-205`), je eine Fixture,
  die **nur** mit dem jeweiligen Schalter rot wird, damit jeder Schalter Biss beweist:
  Clippy-Fund nur im Member (`lint-rust`, `workspace`); Clippy-Fund nur in `#[cfg(test)]`
  (`all_targets`); ein scheiternder Test nur im Member (`test-rust`, `workspace`; ohne
  Schalter liefen nur die Tests des Wurzel-Pakets); veraltetes `Cargo.lock` (`locked`, für
  `lint-rust` und `test-rust`); `mise.toml` ohne cargo-llvm-cov (`test-rust`, erwartet
  `failure_reason` = `tool_missing`); `lint-shell` mit `tools_from_mise` und
  `shellcheck_version` (erwartet `tools_exclusive`); `lint-shell` mit `tools_from_mise` ohne
  `shellcheck_version` an der Katalog-Wurzel ohne `mise.toml` (`test-lint-shell-mise-missing`,
  erwartet `tool_missing`; belegt die Verdrahtung von `setup-mise-tools` in `lint-shell`). Die
  Assertions prüfen `result` **und** `failure_reason` (Muster
  `failure-paths-nightly.yml:685-735`), damit ein Fehlschlag aus einem anderen Grund nicht als
  Beleg zählt.
- **Self-hosted** (`nightly-runner-parity.yml`, Muster `selfhosted-mise-run`, `:134-140`), auf
  dem Standard-Pool der Atome, weil nur dort `$HOME` nicht beschreibbar ist und rustup-Version
  und Auto-Install unbekannt sind: `lint-rust` mit der Fixture `rust-workspace`
  (Datei-Toolchain, nicht aktuelle Version) und `test-rust` mit `tools_from_mise`.
- **Gates:** `check-contracts.sh`, `check-contract-defaults.py`, `check-run-interpolation.sh`,
  `check-renovate-markers.py` (zweiter `MISE_VERSION`-Marker), `check-step-summary.sh`. Neu:
  eine Prüfung in bats, dass `MISE_VERSION` in `mise-run.yml` und in
  `actions/setup-mise-tools` gleich ist (Entscheidung 6).

## 7. Doku

- `docs/contracts.md`: Zeilen aus 4.8, Composite-Action; `rust_toolchain` in beiden
  Rust-Atomen (`:387`, `:750`): gesetzt wirkt er nur ohne Toolchain-Datei, weil die Datei vor
  dem Default gilt.
- `docs/operations.md` § 11.2: die vier `ci`-Schlüssel, Wirkung und Warnungen; § 8: Schalter
  der Rust-Atome und Toolchain aus der Datei; „Per-Adopter Overrides“ (`:391-410`):
  `SK_SHELLCHECK_VERSION` und `SK_CARGO_LLVM_COV_VERSION` wirken nicht mehr, sobald
  `ci.tools_from_mise` gesetzt ist; § 6.2: `test-rust` als neuer, optionaler Verbraucher des
  App-Keys (nur bei `tools_from_mise`), Tokens in `lint-shell` und `test-rust` nur
  `contents: read`.
- `README.md`, Atom-Tabelle: ein Satz zu `tools_from_mise`.

## 8. Folgen für werft-api

Reihenfolge nach Release dieses PRs, alles im werft-api-Plan:

1. `mise.toml`: `"aqua:taiki-e/cargo-llvm-cov" = "<Version>"` ergänzen (`mise ls-remote
   aqua:taiki-e/cargo-llvm-cov` löst auf). Lokal läuft ein anderes cargo-llvm-cov, wenn es per
   Homebrew oder in `~/.cargo/bin` liegt; die lokale Stufe ruft es deshalb als
   `cargo-llvm-cov llvm-cov` auf.
2. `mise-tasks/ci`: Stufen `lint-rust` (`cargo fmt --all --check`, `cargo clippy --workspace
   --all-targets --locked -- -D warnings`), `test-rust` (`cargo-llvm-cov llvm-cov --workspace
   --locked` mit Schwelle) und `lint-shell` (shellcheck wie das Atom: `-x`, `-S style`, dieselben
   Globs samt Shebang-Dateien) nach dem Muster `run_stage` (`mise-tasks/ci:9-18`). Lokal darf
   `--all` bleiben; das Atom prüft ohne es gleich viel (4.1).
3. `mise-tasks/ci-repo`: `shellcheck` und `cargo test --workspace --locked` entfallen;
   `cargo test --doc --workspace --locked` bleibt für die Doctests (4.3; ob `--doc` mit dem
   reinen Binary-Crate an der Wurzel ohne Fehler läuft, prüft der Plan). `rustfmt`/`clippy` in
   `mise-tasks/check` bleiben für Stufe 1; dass sie in `mise-ci` doppelt laufen, entscheidet
   werft-api.
4. `check-ci-stufen`: die Stub-Bedingung für `cargo` (`:149`) und die `has_call`-Prüfungen für
   `shellcheck` und `cargo test` (`:196-197`) folgen der neuen `ci-repo`; der Abgleich
   „Atom hat Stufe“ (`:232-248`) verlangt dann die Zeilen `== lint-rust`, `== test-rust`,
   `== lint-shell`. Er gleicht weiter Namen ab, nicht Befehle (`:3`, ADR 0025 Restrisiko).
5. `.github/onboard.yml` wie 4.10, dann Re-Onboarding von Hand (werft-api ist für den Sweep
   nicht erreichbar, solange es `modified` ist, PR-1-Spec 1 e).

## 9. Abgrenzung zu Katalog-PR 3

PR 3 baut neue Atome für `cargo-deny`, `cargo-shear`, vacuum, rumdl, lychee und `tsc`/`node
--test`. Sie holen ihre Werkzeuge über denselben Baustein `actions/setup-mise-tools`; die
Tabelle aus 4.5 bekommt dort ihre Zeilen. Dieser PR legt nur die drei Zeilen an, die er
braucht.

## 10. Risiken

1. **Toolchain-Schritt für alle:** Benutzt ein Adopter heute still stable statt seiner
   Datei-Toolchain (rustup vor 1.28.1 oder Auto-Install abgeschaltet), wird sein Lauf nach dem
   Update womöglich rot (z. B. andere Clippy-Lints). Das ist die Abweichung, die ADR 0025
   ausschließt; sie wird sichtbar statt behoben. Gegenmittel: Release-Notiz.
2. **mise-Konfiguration führt Adopter-Code aus** (`mise trust`, Hooks, `_.source`), jetzt
   auch in `lint-shell` und `test-rust`. Anders als `mise-run` liegt dabei ein
   Katalog-Lesetoken im Job; begrenzt durch `permission-contents: read` und nicht
   persistierte Credentials (4.6, 4.7). In `lint-shell` trägt der `github.token`, der während
   `mise install` als `MISE_GITHUB_TOKEN` erreichbar ist, die Job-Rechte
   `security-events: write` und `actions: read`. Fork-PRs haben keine Secrets.
3. **Neuer Verbraucher des App-Keys:** `test-rust` (nur bei `tools_from_mise`); § 6.2 nennt
   das eine bewusste Entscheidung (Entscheidung 3).
4. **`-x` in `lint-shell`** kann bei werft-api Funde bringen, die lokal fehlen; dann zuerst die
   lokale Stufe angleichen.
5. **Laufzeit:** mise-Setup ohne Cache in jedem Lauf; Größenordnung nicht gemessen.
6. **Org-Variablen:** `SK_RUST_TOOLCHAIN` wirkt nur ohne Toolchain-Datei; mit Datei installiert
   sie eine zweite Toolchain, die nicht benutzt wird, weil dtolnay nur den Default setzt und
   `rust-toolchain.toml` laut rustup-Doku `overrides.md` (Rang 4) vor dem Default (Rang 5)
   gilt. `SK_CLIPPY_ARGS` kann das Repo weiter überstimmen (PR-1-Spec Entscheidung 4); heute
   ist keine der beiden gesetzt.
7. **mise-Version:** Verhalten von `mise ls --json`, `mise which` und `mise install <name>` ist
   an mise 2026.12.5 (lokal) geprüft, gepinnt ist 2026.11.16.
8. **`cargo fmt` ohne `--all`:** Ein künftiger Adopter mit lokalen Pfad-Abhängigkeiten außerhalb
   des Workspace, der lokal `--all` nutzt, prüft im Atom weniger; dann kommt der Schalter (4.1).

## 11. Weiter offen

Vom Review geklärt und oben mit Beleg eingearbeitet: rustups Auto-Install (1.3), `cargo fmt`
an der Wurzel (4.1), `--doctests` braucht Nightly (4.3), aqua-Binaries für cargo-llvm-cov und
Format von `shfmt --version` (4.5). Offen bleiben:

- rustup-Version, `RUSTUP_HOME`/`CARGO_HOME` und `RUSTUP_AUTO_INSTALL` auf dem self-hosted Pool
  und auf `ubuntu-latest`; der Paritätslauf aus Abschnitt 6 belegt das Ergebnis.
- Verhalten von mise 2026.11.16 (Pin) gegenüber 2026.12.5 (lokal), insbesondere `mise which`.
- Ob die aqua-Attestation-Prüfung auf dem Pool Schreibzugriff außerhalb der
  XDG-Verzeichnisse braucht.
- Dass Renovate `mise.toml` in werft-api pflegt: übernommen aus PR-1-Spec Entscheidung 12; das
  Preset `serverkraken/renovate-config` (`default.json`) nennt mise nicht ausdrücklich.
- Ob `cargo test --doc --workspace` mit dem reinen Binary-Wurzel-Crate von werft-api fehlerfrei
  läuft (Abschnitt 8, Plan).

## 12. Entscheidungen

Soenne hat am 2026-12-11 jede Empfehlung übernommen. Begründung und verworfene Alternativen
bleiben zur Nachvollziehbarkeit stehen.

1. **Form der Cargo-Argumente im Atom.** **Entschieden: getypte Schalter `workspace`, `locked`,
   `all_targets` (Soenne, 2026-12-11).** (4.1, 4.2)
   - Vorteile: können nur verschärfen, nie abschwächen; kein Quoting- oder Injektionsthema;
     im Manifest als Booleans validierbar. Nachteil: jeder weitere Schalter ist ein neuer
     Eingang.
   - Freier String `cargo_args` (wie `clippy_args`): flexibel (`--features`, `-p`), aber
     auch `-p core` oder `--exclude` gehen durch, das Atom könnte schwächer prüfen als lokal,
     und für `cargo llvm-cov` müsste eine Sperrliste (`--no-run`, `--fail-under-*`,
     `--output-path`) gepflegt werden.
   - Strengere Defaults (`--workspace --locked` immer): kein neuer Eingang, aber
     Verhaltensänderung für alle Adopter, `--locked` macht Repos mit veraltetem Lock rot →
     Major.
2. **Woher kommen die Werte im gerenderten `ci.yml`?** **Entschieden: vier flache Booleans im
   Manifest-Block `ci` (Soenne, 2026-12-11).** (4.9)
   - Vorteile: Opt-in, byte-identisch für alle anderen, versioniert, im Lock über
     `manifest_sha256`, gleicher Weg wie PR 1. Nachteil: vier Schlüssel mehr.
   - Ein Sammelschalter `ci.strict: true` für alle drei Cargo-Schalter: kürzer, aber kein
     Repo kann einzeln wählen (z. B. `--locked` ohne `--all-targets`).
   - Aus der Erkennung ableiten (`[workspace]` in `Cargo.toml`, `Cargo.lock` vorhanden,
     `mise.toml` vorhanden): kein Manifest nötig, aber jeder Rust-Adopter wird `stale-lock`, der
     Sweep öffnet PRs, und `--locked` kann sie rot machen.
3. **Baustein für die mise-Werkzeuge.** **Entschieden: Composite-Action
   `actions/setup-mise-tools` plus Skript, `test-rust` mit optionalen Secrets und
   Katalog-Checkout nur bei `tools_from_mise` (Soenne, 2026-12-11).** (4.5, 4.7)
   - Vorteile: eine Stelle für PR 2 und PR 3 (sieben weitere Werkzeuge), Logik als Skript mit
     bats testbar, `lint-shell` hat den Checkout ohnehin, Muster wie `test-python`/`test-bats`.
     Nachteil: ein neuer, optionaler Verbraucher des App-Keys (§ 6.2).
   - Inline in jedem Atom, wie `lint-go` seine Token-Logik bewusst inline hält
     (`lint-go.yml:100-105`) plus Gleichheits-Gate: kein neuer Key-Verbraucher, aber die
     Auflöse-Logik stünde in drei, nach PR 3 in bis zu zehn Workflows, und Inline-`run:`-Blöcke
     lassen sich nicht mit bats prüfen.
4. **Werkzeug fehlt in `mise.toml`, obwohl `tools_from_mise: true`.** **Entschieden: Abbruch
   mit `tool_missing` und der fehlenden Zeile in der Meldung (Soenne, 2026-12-11).**
   - Vorteil: Wer den Schalter setzt, bekommt garantiert die Repo-Version (ADR 0025: „gleiche
     Versionen“). Nachteil: Der erste Lauf nach dem Umschalten kann rot sein.
   - Fallback auf den Katalog-Pin mit Warnung: nie rot, aber genau die stille Abweichung, die
     es heute bei shellcheck gibt (0.10.0 gegen 0.12.0).
5. **Rust-Toolchain.** **Entschieden: expliziter Schritt aus `rust-toolchain.toml` mit
   Versionsprüfung, für alle Aufrufer, ohne mise und ohne neuen Eingang (Soenne,
   2026-12-11).** Nach dem Review (Blocker B2) installiert weiter `dtolnay/rust-toolchain` am
   heutigen Pin, jetzt mit `toolchain` und `components` aus der Datei (4.4), damit
   rustup-Bootstrap und Umgebung erhalten bleiben.
   - Vorteile: belegt, was der Vertrag verspricht, unabhängig von rustups Auto-Install; eine
     Quelle mit werft-api (mise liest dieselbe Datei). Nachteil: kann bisher stille
     Abweichungen rot machen (Risiko 10.1).
   - Dasselbe nur als Opt-in-Eingang `toolchain_from_file`: kein Risiko für andere Adopter,
     aber ein Schalter für das, was ohnehin gelten soll.
   - Toolchain über mise (`mise install rust`) auch in `lint-rust`: deckt `rust = "…"` in
     `mise.toml` ab, braucht aber mise in jedem Rust-Lauf, und das rust-Backend von mise
     schreibt nach `RUSTUP_HOME`/`CARGO_HOME` (Home-Problem, nicht geprüft).
   - Nichts ändern, nur ein Self-CI-Test mit gepinnter Fixture: kleinster Eingriff, verlässt
     sich aber auf den Auto-Install, dessen Stand auf den Runnern unbekannt ist.
6. **`mise-run` auf die gemeinsame Grundlage umstellen?** **Entschieden: nein, nur gleicher
   `MISE_VERSION`-Pin mit bats-Prüfung (Soenne, 2026-12-11).**
   - Vorteil: `mise-run` bleibt unberührt (installiert bewusst alles, keine Secrets).
     Nachteil: die Isolations-Schritte stehen zweimal.
   - Umstellen: DRY, aber `mise-run` bräuchte dann den Katalog-Checkout und damit Secrets, die
     es heute bewusst nicht hat (`docs/operations.md`, § 13 „Rechte“).
7. **Wie findet das Atom den Eintrag in `mise.toml`?** **Entschieden: feste Tabelle zulässiger
   Schlüssel je Binary (Soenne, 2026-12-11).** (4.5, Schritt 3)
   - Vorteile: installiert nur, was das Atom braucht; eindeutige Fehler; erweiterbar je Zeile.
     Nachteil: ein Repo mit anderem Backend (z. B. `cargo:cargo-llvm-cov`, `ubi:`) muss
     umstellen oder die Tabelle erweitern lassen.
   - Alles aus `mise.toml` installieren (`mise install` wie `mise-run`), dann `mise which
     <binary>`: jedes Backend geht, aber werft-api lüde node, lychee, vacuum usw. in jeden
     Lint-Lauf, und jede kaputte Zeile in `mise.toml` bräche alle Atome.
8. **Output `failure_reason` an `test-rust` und `lint-shell`.** **Entschieden: ja (Soenne,
   2026-12-11).** Ergänzt nach dem Plan-Review (Opus 5.5, B3). (4.8, 6)
   - Vorteile: Die Fehlerpfade belegen den Grund des Abbruchs, nicht nur „rot“. Ohne ihn wäre
     `lint-shell` mit `tools_from_mise` an der Katalog-Wurzel immer rot (`tool_missing`), und
     eine fehlende Exklusivprüfung fiele nicht auf. Muster wie `mise-run`, `npm-publish`,
     `crowdsec-test`. Nachteil: Der Vertrag wächst um einen Output je Atom (Minor).
   - Kein Output, nur Strukturtests auf die Workflow-Datei: kein Vertragszuwachs, aber die
     Verdrahtung in `lint-shell` wäre nur strukturell belegt.

## 13. Abweichungen in der Umsetzung

Die Spec bleibt oben unverändert; dieser Abschnitt hält fest, wo die Umsetzung bewusst von
ihrem Wortlaut abweicht (Plan-Annahmen A2, A4, A5, A6, dazu eine Entscheidung während der
Umsetzung).

- **A2, Abschnitt 6: kein Self-CI-Job `lint-shell-mise-happy`.** `lint-shell` hat kein
  `working_directory` und liest `mise.toml` an der Wurzel; im Katalog liegt dort keine, und
  eine angelegte würde die Fixtures von `mise-run` beeinflussen. Ersatz: der direkte Job
  `setup-mise-tools-shellcheck` prüft den Baustein mit shellcheck, die Verdrahtung in
  `lint-shell` belegt der Nachtpfad `test-lint-shell-mise-missing`. Ein grüner Lauf von
  `lint-shell` mit `tools_from_mise` fehlt damit bis zum ersten Adopter (werft-api).
- **A4, Abschnitt 4.5 Schritt 5: Soll-Version aus dem zweiten `mise ls`.** Vor `mise install`
  kann `version` eine unaufgelöste Angabe sein (z. B. `0.12`); das Skript liest die Soll-Version
  deshalb nach der Installation aus einem zweiten `mise ls --current --json` statt „aus Schritt 3“.
- **A5, Abschnitt 4.7: Adopter-Checkout in `test-rust` mit `persist-credentials: ${{
  !inputs.tools_from_mise }}`.** Die Spec verlangt `false` im Abschnitt zu `tools_from_mise`;
  ohne den Schalter bleibt das Verhalten wie heute (Abschnitt 5, handgeschriebene Aufrufer).
  Der Katalog-Checkout und beide Checkouts in `lint-shell` laufen immer mit `false`.
- **A6, Abschnitt 4.4: `rust-toolchain.toml` und `rust-toolchain` in einem Verzeichnis werden
  abgelehnt** (`unsupported_toolchain_file`), statt rustups Vorrang nachzubilden: eine
  Doppeldeklaration ist ein Konfigurationsfehler, und der Vorrang wäre eine weitere stille Regel.
- **Mehrzeilige `components`-Arrays werden akzeptiert (Abschnitt 4.4, Ruling während Task 3).**
  Die Spec nannte nur die einzeilige Form. Mehrzeilig in Doppelanführungszeichen ist verbreitet;
  eine Ablehnung hätte bestehende Adopter rot gemacht. Jedes Element wird einzeln gegen
  `^[A-Za-z0-9_-]+$` geprüft, die Schutzwirkung gegen Shell-Einschleusung bleibt.
- **Kommentar hinter einem Wert und einfache Anführungszeichen bleiben abgelehnt (Abschnitt 4.4,
  Entscheidung Soenne 2026-12-12).** `channel = "1.85.0" # pinned` ist gültiges TOML, wird aber
  mit `unsupported_toolchain_file` abgelehnt, ebenso `channel = 'stable'`. Die einfache Form
  bleibt eng; die Ablehnung ist laut und in `docs/operations.md` beschrieben.
