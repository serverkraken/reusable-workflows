<p align="center">
  <img src="docs/logo.png" alt="reusable-workflows-Logo" width="160">
</p>

# serverkraken/reusable-workflows

[![validate](https://github.com/serverkraken/reusable-workflows/actions/workflows/validate.yml/badge.svg)](https://github.com/serverkraken/reusable-workflows/actions/workflows/validate.yml)
[![catalog-release](https://github.com/serverkraken/reusable-workflows/actions/workflows/catalog-release.yml/badge.svg)](https://github.com/serverkraken/reusable-workflows/actions/workflows/catalog-release.yml)
[![nightly-report](https://github.com/serverkraken/reusable-workflows/actions/workflows/nightly-report.yml/badge.svg)](https://github.com/serverkraken/reusable-workflows/actions/workflows/nightly-report.yml)
![go](docs/badges/go.svg)
![license](docs/badges/license.svg)

<!-- version-badges:start -->
![reusable-workflows: v5.17.0](docs/badges/reusable-workflows.svg)

| Component | Version | Tag |
|---|---|---|
| reusable-workflows | 5.17.0 | [v5.17.0](https://github.com/serverkraken/reusable-workflows/releases/tag/v5.17.0) |
<!-- version-badges:end -->

Versionierter, getesteter Katalog wiederverwendbarer GitHub-Actions-Workflows für die `serverkraken`-Organisation. Statt CI-Workflows zwischen Repos zu kopieren, referenziert jedes Repo den Katalog mit einer einzigen `uses:`-Zeile — und bekommt Updates über semantische Versionen.

## Überblick

Vor diesem Katalog pflegte jedes serverkraken-Repo (Go-Services, Python-Apps, Rust-Tools, Flutter-Apps, Helm-Charts, GitOps-Cluster) seine eigenen, nahezu identischen CI-Workflows. Jede Verbesserung — ein neuer Scanner, ein Signatur-Schritt, ein Bugfix im Multi-Arch-Build — musste in jedes Repo einzeln kopiert werden.

Dieser Katalog zieht die Duplikate in eine zentrale, versionierte Sammlung von `workflow_call`-Workflows zusammen. Adopter-Repos halten nur noch dünne Caller-Workflows:

```yaml
jobs:
  ci:
    uses: serverkraken/reusable-workflows/.github/workflows/trivy-fs.yml@v5
    secrets: inherit
```

Der Katalog ist in zwei Ebenen organisiert:

- **Atome** (`.github/workflows/*.yml`) — je ein aufrufbarer Workflow pro Aufgabe: Lint, Test, Security-Scan, Image-Build, Release. Adopter komponieren sie oder nutzen den fertigen Orchestrator `release.yml`.
- **Composite Actions** (`actions/*`) — gemeinsame Bausteine, die mehrere Atome teilen (Toolchain-Setup, Tool-Installation, Onboarding-Schritte).

Der Katalog testet sich selbst (Self-CI mit Fixtures, Integrationstests und nächtlichen Failure-Path-Tests) und released sich über die eigenen Atome — wenn das Release-Atom bricht, kann der Katalog selbst nicht mehr releasen ("Dogfooding").

## Features

- **Ein-Zeilen-Adoption:** Jede CI-Fähigkeit ist ein `uses:`-Aufruf; Onboarding neuer Repos ist komplett automatisiert (siehe unten).
- **End-to-End-Release-Pipeline:** release-please liest Conventional Commits, taggt `vX.Y.Z`, baut Multi-Arch-Images, signiert (Cosign keyless via OIDC), attestiert SLSA-Provenance, hängt ein SPDX-SBOM ans Release und scannt den Digest mit Trivy. Bei aktiviertem Scan setzt der Orchestrator die endgültigen Image-Tags erst nach Freigabe.
- **Native Multi-Arch-Builds:** amd64 und arm64 werden auf nativen Self-hosted Runnern parallel gebaut (kein QEMU), per Digest gepusht und zu einer Manifest-Liste zusammengeführt.
- **Sprach-Atome mit Coverage-Gate:** Go, Python, Rust und Flutter je mit Lint- und Test-Atom; die Test-Atome erzwingen eine Mindest-Coverage (Default 80 %, pro Repo überschreibbar).
- **Security als Standard:** Trivy-Filesystem-Scan auf jedem PR, Trivy-Image-Scan bei jedem Release, gitleaks-Secret-Scan, kube-linter und kubeconform für Kubernetes-Manifeste — auf öffentlichen Repos inklusive SARIF-Upload in den Code-Scanning-Tab (auf privaten Repos übersprungen, da dort kostenpflichtiges GitHub Code Security nötig wäre; Findings landen stattdessen im Step-Summary und als Artifact).
- **Automatisches Flottenmanagement:** Wöchentlicher `drift-check` vergleicht jeden Adopter gegen sein Lockfile; `onboard-sweep` re-onboardet veraltete Adopter und onboardet neue Repos der Org automatisch.
- **Per-Adopter-Overrides:** `SK_*`-GitHub-Variables (z.B. `SK_COVERAGE_THRESHOLD`) erlauben Abweichungen vom Template-Default, ohne die gerenderten Workflows anzufassen.
- **Stabile Verträge:** Die `inputs`/`outputs`/`secrets`-Form jedes Atoms ist die öffentliche API; Änderungen daran sind Major-Bumps. Alle Schemata stehen in [`docs/contracts.md`](docs/contracts.md).

## Architektur

Adopter-Repos rufen den Katalog auf, der Katalog delegiert intern an seine Atome und Composite Actions — ausgeführt wird alles auf den Self-hosted Runnern der Org:

![Architektur](docs/diagrams/architektur.png)

- **Adopter-Repo:** hält nur dünne Caller-Workflows (`ci.yml`, `release.yml`, `prerelease.yml`, `cleanup.yml`), gepinnt auf den aktuellen Katalog-Major `@v5`.
- **release.yml (Orchestrator):** die opinionated Komplett-Pipeline — release-please → Tag + Release → Multi-Arch-Build → Signatur/Attestation/SBOM → Trivy-Image-Scan. Die meisten Adopter brauchen nur diesen Einstiegspunkt.
- **Atome:** einzeln aufrufbare Workflows für Lint, Test, Scans und Builds — für Adopter mit Sonderwegen direkt komponierbar.
- **Composite Actions:** gemeinsame Bausteine wie Toolchain-Setup und Tool-Installation, intern von den Atomen genutzt.
- **Self-hosted Runner:** die Jobs laufen auf dem Runner-Pool der Org (x64 und arm64, Image aus [`actions-runner-image`](https://github.com/serverkraken/actions-runner-image)); über `runs_on`-Inputs kann jedes Atom auf `ubuntu-latest` umgelenkt werden.

## Onboarding und Flottenbetrieb

Neue Repos werden nicht von Hand verdrahtet: Der `onboard`-Workflow rendert die Caller-Workflows passend zum erkannten Repo-Profil (Go, Python, Rust, Flutter, Helm, GitOps oder Monorepo-Mix) und öffnet zwei PRs im Ziel-Repo. Danach hält die wöchentliche Automatik die Flotte aktuell:

![Onboarding-Kreislauf](docs/diagrams/onboarding.png)

- **onboard:** per `workflow_dispatch` aus dem Actions-Tab dieses Repos gestartet; erkennt das Profil des Ziel-Repos, rendert die Workflows und legt `.github/onboard.lock.json` mit den Hashes der gerenderten Dateien an. PR-A fügt hinzu, PR-B räumt abgelöste Legacy-Workflows ab.
- **drift-check:** wöchentlicher Abgleich jedes Adopters gegen sein Lockfile; das Ergebnis (`behind`, `modified`, `no-lock`) landet in einem einzigen rollierenden Drift-Report-Issue.
- **onboard-sweep:** re-onboardet Adopter mit Status `behind` automatisch gegen den aktuellen Katalog-Major und onboardet neue `serverkraken/*`-Repos (Opt-out per Repo-Topic `no-serverkraken-onboard`).

Ein Repo ohne Lint-/Test-Atom (Atome gibt es für Go, Python, Rust, Helm und Flutter; ohne Sprachmarker oder mit z. B. node bestünde die `ci.yml` nur aus `secscan`) mit `mise.toml` und einer mise-Task `ci` bekommt zusätzlich den Job `mise-ci`, der `mise run ci` über `mise-run.yml` ausführt. Repos mit einer dieser fünf Sprachen bekommen ihn nicht, außer sie setzen `ci.mise_task`; GitOps-Repos bekommen ihn nie; Bedingungen und Grenzen: [`docs/operations.md`](docs/operations.md) §13.

Repos, deren Layout die Erkennung nicht ableiten kann (Root-Modul + Image-Verzeichnisse, Charts neben Code, e2e-Suiten), deklarieren das in `.github/onboard.yml` — siehe [`docs/operations.md`](docs/operations.md) §11. Welche Lint-/Test-Atome laufen und welche Task der Job `mise-ci` ruft, legt der Block `ci` im selben Manifest fest.

Details und Operator-Handgriffe: [`docs/operations.md`](docs/operations.md) §5–§7.

## Nutzung

### Schnellstart (Adopter)

Voraussetzung ist nur die org-weit installierte GitHub App `serverkraken-release-bot` — keine per-Repo-Secrets, `secrets: inherit` genügt.

1. Im Actions-Tab dieses Katalog-Repos den Workflow **onboard** wählen.
2. "Run workflow" mit `target_repos: owner/repo` (kommasepariert für mehrere) starten.
3. PR-A im Ziel-Repo mergen, einen `feat:`/`fix:`-Commit pushen — release-please öffnet einen Release-PR. Diesen mergen → Image-Build, Scan und Release laufen automatisch.

### Was gerendert wird

Vier Workflows landen in `.github/workflows/` des Ziel-Repos, gepinnt auf `@v5`. Die Skeleton-Quellen sind die kanonische Referenz:

- [`ci.yml.tmpl`](docs/adopter-templates/skeletons/ci.yml.tmpl) — Lint + Test + trivy-fs (pull_request)
- [`release.yml.tmpl`](docs/adopter-templates/skeletons/release.yml.tmpl) — release-please → Image-Build → trivy-image (push auf main)
- [`prerelease.yml.tmpl`](docs/adopter-templates/skeletons/prerelease.yml.tmpl) — manueller Feature-Branch-Image-Build (workflow_dispatch)
- [`cleanup.yml.tmpl`](docs/adopter-templates/skeletons/cleanup.yml.tmpl) — GHCR-Retention (wöchentlicher Cron)

Alle vier lesen `SK_*`-Repo-/Org-Variables für Overrides pro Adopter — die vollständige Liste steht in den gerenderten Dateien, die Input-Schemata in [`docs/contracts.md`](docs/contracts.md).

### Atome direkt komponieren (fortgeschritten)

Wenn das Onboarding nicht passt (Repo außerhalb der Org, Sonder-Pipeline), lassen sich die Atome direkt aufrufen:

```yaml
# Beispiel: nur der PR-Security-Scan
jobs:
  scan:
    uses: serverkraken/reusable-workflows/.github/workflows/trivy-fs.yml@v5
    secrets: inherit
```

| Atom                         | Zweck                                                          |
|------------------------------|----------------------------------------------------------------|
| `release.yml`                | Orchestrator: release-please → Build → Sign/Attest/SBOM → Scan |
| `semantic-release.yml`       | release-please + wandernde Major-/Minor-Tags; optional Tags für Go-Untermodule (`submodule_tag_prefixes`) |
| `docker-build.yml`           | Multi-Arch-Build + Cosign + Attestation + SBOM                 |
| `docker-promote.yml`         | Geprüfte Image-Digests mit Versions-Tag und latest versehen |
| `verified-release-ref.yml` | Release-Tag und zugehörigen Hauptbranch-Lauf vor dem Nachliefern von Assets prüfen |
| `report-main.yml` | Fehler des aktuellen Hauptbranch-Laufs in einem fortlaufenden Issue verfolgen |
| `rescan-image.yml` | Tatsächlich im Verbraucher-Repo gepinnte Image-Digests regelmäßig nachprüfen |
| `weekly-mutation.yml` | Go-Mutationen mit wöchentlichem Bericht prüfen |
| `image-check.yml` | Betroffene Images lokal bauen und je Plattform mit Trivy prüfen |
| `image-ci.yml`               | Umfang für Image-PRs prüfen und gescannte Digests gemeinsam melden |
| `docker-build-multi.yml`     | Matrix über mehrere Dockerfiles pro Repo                       |
| `goreleaser.yml`             | goreleaser-Wrapper für CLI-Binary-Releases                     |
| `helm-publish.yml`           | helm lint + package + OCI-Push nach GHCR                       |
| `release-flutter-android.yml`| signiertes APK/AAB bauen und ans Release hängen                |
| `trivy-image.yml`            | Image-Scan (Vulns, Secrets, Misconfig)                         |
| `trivy-fs.yml`               | Filesystem-Scan (Vulns, Secrets, Misconfig)                    |
| `secret-scan.yml`            | gitleaks, git-history-aware                                    |
| `kube-lint.yml`              | kube-linter über Kubernetes-Manifeste                          |
| `kube-validate.yml`          | kustomize build + kubeconform-Schema-Validierung               |
| `e2e-kind.yml`               | Kubernetes-e2e mit kind (Consumer-Script, Diagnose-Artifact, Cleanup-Garantie) |
| `osm-extract.yml`            | OSM-Ausschnitt aus datiertem Geofabrik-Stand als privates OCI-Artefakt nach GHCR (PBF) |
| `package.yml`                | Arena-Spielpaket: Spiel- und Adapter-Image bauen, Manifest per Digest pinnen, als OCI-Artefakt veröffentlichen und alle drei Digests signieren (keyless oder SOPS-Schlüssel); Skripte vom Commit des aufgerufenen Workflows |
| `mise-run.yml`               | beliebige mise-Tasks des Repos nacheinander (Drift-, Vertrags-, SDK-Prüfungen), gepinntes mise, Ausgabe je Task in der Summary, `passed_count` |
| `npm-publish.yml`            | npm-Paket bauen und nur nach GitHub Packages veröffentlichen (öffentliche Registry, `access: public` und falsche Version brechen ab; `dry_run` packt nur) |
| `python-wheel.yml`           | Python-Wheel mit uv bauen (Version = Release-Tag, sonst rot) und als Asset an ein bestehendes Release hängen; kein PyPI, kein `--clobber` |
| `cleanup-images.yml`         | GHCR-Retention                                                 |
| `lint-go.yml` / `test-go.yml`           | go vet + golangci-lint / go test + Coverage-Gate    |
| `lint-python.yml` / `test-python.yml`   | ruff + mypy / pytest + Coverage-Gate (poetry/uv/pip automatisch erkannt) |
| `lint-rust.yml` / `test-rust.yml`       | cargo fmt + clippy / cargo test + cargo-llvm-cov; `test-rust` holt cargo-llvm-cov mit `tools_from_mise: true` aus der `mise.toml` (Details: [`docs/operations.md`](docs/operations.md) § 8) |
| `lint-flutter.yml` / `test-flutter.yml` | dart format + flutter analyze / flutter test + Coverage-Gate |
| `build-flutter-android.yml`  | PR-Gate: flutter build apk (debug, unsigniert) — kompiliert die Android-Seite |
| `lint-helm.yml`              | helm lint + ct lint                                            |
| `helm-render.yml`            | helm template je Beispiel-Values + kubeconform (CRD-Schemata) + dyff-Vergleich zum Basisstand |
| `lint-shell.yml`             | shellcheck über getrackte Shell-Skripte, optional shfmt; mit `tools_from_mise: true` in der Version aus der `mise.toml` ([`docs/operations.md`](docs/operations.md) § 8) |
| `test-bats.yml`              | bats-Suiten mit gepinntem bats, optional gepinnte apt-Pakete, Testzahlen aus JUnit |
| `crowdsec-test.yml`          | CrowdSec-Parser und -Szenarien gegen Beispiel-Logs prüfen (gepinntes Image, ohne Netz, `.expect` je Probe) |
| `tofu-validate.yml`          | tofu fmt + init + validate + tflint je Stack, credential-frei  |
| `tofu-plan.yml`              | tofu plan gegen das Backend, als Sticky-PR-Kommentar           |
| `tofu-apply.yml`             | wendet einen freigegebenen Plan an, dispatch-only              |
| `tofu-plan-apply.yml`        | plant frisch und wendet im selben Lauf an, nach Merge/Release |
| `tofu-destroy.yml`           | räumt eine Umgebung ab, zweistufig und dispatch-only           |
| `tofu-unlock.yml`            | löst einen liegengebliebenen State-Lock, dispatch-only         |
| `tofu-drift.yml`             | geplanter Plan gegen die echte Infrastruktur, rollendes Issue  |

### Versionierung und Pinning

Der Katalog folgt [Semantic Versioning](https://semver.org/), getrieben von [release-please](https://github.com/googleapis/release-please) über Conventional Commits.

| Pin       | Workflow-Definition       | nachgeladene Actions/Skripte |
|-----------|---------------------------|------------------------------|
| `@v5`     | immer das neueste 5.x.y   | `v5`                         |
| `@v5.0`   | immer das neueste 5.0.x   | `v5`                         |
| `@v5.0.0` | unveränderlich            | `v5`                         |

**Katalog-Pin für Workflows und interne Actions.** Bei einem Checkout des
Katalogs für Composite Actions und Skripte gilt der Commit des aufgerufenen
Workflows (`job.workflow_sha`). Damit bleiben auch bei einem erneuten Lauf
Workflow und Hilfsskripte auf demselben Stand. Ein expliziter `catalog_ref`
in `docker-build` muss eine vollständige Commit-SHA sein. Wer einen Commit
pinnt, übernimmt Korrekturen durch Aktualisieren dieses Pins. Ältere
Katalogversionen bis einschließlich v5.7.2 können intern noch `v5` nachladen.

**Breaking Changes** (jede Änderung an der Input-/Output-/Secret-Form eines Atoms) bumpen den Major. Details in [CONTRIBUTING.md](CONTRIBUTING.md).

## Composite Actions

Gemeinsame Bausteine unter `actions/`, intern von den Atomen genutzt und für fortgeschrittene Consumer verfügbar:

| Action                            | Zweck                                                        |
|-----------------------------------|--------------------------------------------------------------|
| `actions/install-oras`            | ORAS für Linux (amd64/arm64) per SHA-256 prüfen und als CLI bereitstellen |
| `actions/install-trivy`           | Trivy-CLI gepinnt installieren (direktes Binary, bewusst ohne trivy-action) |
| `actions/install-gitleaks`        | gitleaks-CLI gepinnt installieren                            |
| `actions/install-kube-linter`     | kube-linter-CLI gepinnt installieren                         |
| `actions/install-shellcheck`      | shellcheck-CLI gepinnt installieren (+ optional shfmt)       |
| `actions/install-bats`            | bats-core gepinnt aus dem GitHub-Release installieren (ohne sudo) |
| `actions/setup-kube-toolchain`    | kustomize + kubeconform (+ optional sops/age) bereitstellen  |
| `actions/setup-kind-toolchain`    | kind + kubectl + cilium-cli mit Presence-Check installieren, Fallback in job-privates Verzeichnis |
| `actions/setup-flutter-toolchain` | Java + Android-SDK + Flutter + pub get + build_runner        |
| `actions/setup-python-deps`       | Paketmanager erkennen (poetry/uv/pip) + Dependencies installieren |
| `actions/setup-tofu-toolchain`    | OpenTofu (+ optional tflint) gepinnt installieren            |
| `actions/setup-mise-tools`        | Werkzeuge (shellcheck, shfmt, cargo-llvm-cov) in der Version aus der `mise.toml` des Aufrufers installieren und prüfen |
| `actions/setup-sk-workflows`      | die Go-Onboarding-CLI aus Release-Assets oder Source installieren |
| `actions/ghcr-login`              | GHCR-Login-Wrapper                                           |
| `actions/compute-prerelease-tag`  | OCI-gültigen Tag aus Branch + Kurz-SHA berechnen             |
| `actions/post-prerelease-comment` | idempotenter PR-Kommentar mit `docker pull`-Kommando         |
| `actions/onboard-detect`          | Repo-Profil erkennen (Sprachen, Dockerfiles, GitOps, Monorepo) |
| `actions/onboard-render`          | Adopter-Workflows aus den Skeletons rendern                  |
| `actions/onboard-drift`           | Drift-Status eines Adopters gegen sein Lockfile berechnen    |
| `actions/onboard-apply-defaults`  | Repo-Settings-Defaults (Branch-Protection, Topics, Tag-Ruleset) anwenden |

## Die `sk-workflows`-CLI

Mit `sk-workflows plan --base origin/main` siehst du lokal, welche Images
von Änderungen betroffen sind. Für JSON ergänze `--format json`. Die
[Vorschau mit Prüfprofil](docs/operations.md#prüfumfang-für-images)
braucht Git und Python ab 3.9. Über eine Freigabe entscheidet allein die CI.

Die Onboarding-Logik (Profil-Erkennung, Rendering, Drift, Repo-Defaults) steckt in einer Go-CLI unter `cmd/sk-workflows` — die Workflows rufen sie auf, lokal lässt sie sich zum Vorschau-Rendern nutzen:

```bash
go build -o bin/sk-workflows ./cmd/sk-workflows
bin/sk-workflows preview \
  --repo-path ../ziel-repo \
  --out /tmp/sk-workflows-preview \
  --pin v5
```

Das schreibt `profile.json`, die gerenderten Workflow-Dateien und `.github/onboard.lock.json` in das Ausgabeverzeichnis — dieselben Artefakte, die der `onboard`-Workflow produzieren würde.

## Entwicklung

Statische Validierung und Tests, wie sie auch die Self-CI ausführt:

```bash
# Workflows linten
docker run --rm -v "$PWD:/repo" -w /repo rhysd/actionlint:latest

# YAML-Hygiene
pipx run yamllint .github/ actions/ tests/

# Shell-Logik (bats-Unit-Tests)
bats tests/shell/

# Go-CLI
go test ./...

# Integrationstests lokal (eingeschränkt — kein OIDC/GHCR/self-hosted)
act pull_request -W .github/workflows/integration.yml --container-architecture linux/amd64
```

Bei einem Entwurf laufen Validate, die Go-Prüfungen des Katalogs, Engine-Parität,
Secret- und Dateisystem-Scans. Die beiden schweren Pflichtprüfungen bleiben
bis zur Bereit-Markierung ausstehend. Die vollständige Regression läuft auf
`main`. Einzelheiten zur Prüfung des Release-Commits stehen im
[Betriebshandbuch](docs/operations.md#catalog-release-gate).

Im PR prüfen `validate` die Syntax und Konventionen, `self-ci` die Inspektions-Atome an Testdaten und `integration` den vollständigen Build- und Release-Ablauf.

Der [Nachtlauf](https://github.com/serverkraken/reusable-workflows/actions/workflows/failure-paths-nightly.yml) löst gezielt Fehler aus. Das Badge `nightly-report` zeigt die getrennte Auswertung der Kontrolljobs auf `main`. Der Bericht verlinkt den geprüften Versuch und zählt fehlgeschlagene Testjobs und Probleme mit den Kontrollen getrennt. Bei einer Teilwiederholung können alte Ergebnisse übernommen worden sein. Für einen vollständigen Nachweis deshalb den ganzen Nachtlauf wiederholen.

Commits folgen [Conventional Commits](https://www.conventionalcommits.org/). Alle Actions sind auf SHA-Digests gepinnt. Renovate pflegt die Pins. Details stehen in [CONTRIBUTING.md](CONTRIBUTING.md).

## Abhängigkeiten zu anderen Repos

- [serverkraken/actions-runner-image](https://github.com/serverkraken/actions-runner-image) — das Container-Image des Self-hosted-Runner-Pools, auf dem die Katalog-Jobs laufen; sein Bake-Set (vorinstallierte Tools) wird aus den Toolcache-Misses dieser Workflows gesteuert.
- [serverkraken/renovate-config](https://github.com/serverkraken/renovate-config) — das geteilte Renovate-Preset der Org, das `.github/renovate.json5` hier per `extends` einbindet.

## Lizenz

[MIT](LICENSE).
