# Katalog-Atom `osm-extract` (OSM-Ausschnitt als OCI-Artefakt) – Implementierungsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ein wiederverwendbarer Workflow `osm-extract.yml` im Katalog `serverkraken/reusable-workflows`, der aus einem datierten Geofabrik-Stand (oder einer PBF im aufrufenden Repo) einen Bbox-Ausschnitt schneidet und ihn als privates OCI-Artefakt nach `ghcr.io/serverkraken/…` veröffentlicht; Ausgabe ist der Digest.

**Architecture:** Das Atom ist ein reiner `workflow_call`-Workflow; der Cron steht wie bei `cleanup-images` im Aufrufer. Das Artefakt enthält nur die PBF (ADR 0019 im Generator). Die Logik liegt in vier kleinen Bash-Skripten unter `scripts/` (Katalog-Muster `kube-validate.sh`), jedes mit bats-Tests gegen Stubs für `docker`, `curl`, `gh`. `osmium` und `oras` laufen als Container, gepinnt per `tag@sha256`; das Atom lädt die Skripte über den üblichen `.catalog`-Checkout.

**Tech Stack:** GitHub Actions (`workflow_call`), Bash, bats, jq, docker; Images `ghcr.io/serverkraken/openstreetmap-overpass` (bringt `osmium` 1.18.0 mit, laut ADR 0019 die Quelle für `osmium`) und `ghcr.io/oras-project/oras` v1.4.0; Renovate (customManager), release-please.

**Spec:** Es gibt noch keine Spec-Datei im Katalog. Grundlage sind der flow-Handoff `handoffs/2026-12-04-katalog-atome-strassenfuchs-generator` (Dokument `01a241ab-d2c3-74b1-af67-626526d10dd8`, Atom 6), im Generator-Repo ADR 0019, 0009, 0015 und Spec §7 Zeile M2c (`docs/superpowers/specs/2026-12-02-zielbild-entwicklungsgrundsaetze-design.md:500`) sowie der Abschnitt „Entscheidungen (Soenne/Controller, 2026-12-05)“ am Ende dieses Plans. Task 0 legt den Abschnitt „Entwurf“ als Spec im Katalog ab. Freigabe der Arbeit im Katalog: Soenne, 2026-12-05.

**Repos:** Katalog `/Users/msoent/SourceCode/serverkraken/reusable-workflows` (Stand `main` = `10eff97`, v4.35.1). Generator `/Users/msoent/SourceCode/serverkraken/straßenfuchs-map-station-generator` (GitHub: `serverkraken/strassenfuchs-map-station-generator`) – dort entsteht in diesem Plan **kein** Task.

---

## Hinweise und eine offene Frage

Die Fragen des ersten Entwurfs sind entschieden (Abschnitt „Entscheidungen“ am Ende). Es bleiben:

1. **Hinweis – `osmium` kommt weiter aus dem privaten Overpass-Image.** Auch ohne Overpass-Layer nutzt das Atom `ghcr.io/serverkraken/openstreetmap-overpass` als Werkzeug-Image, weil ADR 0019 `osmium` von dort vorgibt. Die Ausnahme von der 14-Tage-Regel (Entscheidung 3) und die Paketrechte (Entscheidung 4) betreffen deshalb das Atom selbst und nicht nur die Übergabe.
2. **Nötige Paketzugriffe** (der Controller prüft und setzt sie per `gh api`): Paket `openstreetmap-overpass` (Org `serverkraken`, Typ container), Actions-Zugriff **read** für
   - `serverkraken/reusable-workflows` – Selbsttest in `integration.yml` und nächtliche Läufe; ohne den Zugriff scheitert Task 6 am Pull,
   - `serverkraken/strassenfuchs-map-station-generator` – Aufrufer in M2c.

   Die veröffentlichten Artefakt-Pakete legt das jeweils aufrufende Repo mit seinem `GITHUB_TOKEN` selbst an; dafür ist nichts freizugeben. Das OSRM-Image ist öffentlich und wird im Atom nicht gebraucht.
3. **Offene Frage – Ort des nächtlichen Download-Laufs.** Der echte Geofabrik-Download soll nur nachts laufen. `failure-paths-nightly.yml` ist dem Namen nach für Fehlerpfade da, `nightly-runner-parity.yml` für den self-hosted Pool (auf dem dieses Atom nicht läuft). **Empfehlung und Annahme im Plan:** der Happy-Path-Lauf mit Download kommt in `failure-paths-nightly.yml` neben die zwei Fehlerpfade des Atoms; dessen Aggregator `report-regressions` wertet `needs` generisch aus und meldet Rot als Issue. Alternative: eine eigene Datei `osm-extract-nightly.yml` – ein weiterer geplanter Workflow für einen einzigen Job.
4. **Hinweis – zweite Eingabeform.** Der Selbsttest ohne externen Download braucht eine Quelle aus dem Repo. Das Atom bekommt deshalb `source_path` neben `source_url` (genau eine von beiden). Das ist öffentliche Vertragsfläche, die außer dem Selbsttest zunächst niemand nutzt.

---

## Messwerte (lokal, 2026-12-05, podman-VM 4 CPU / 8 GiB auf Apple Silicon)

| Schritt | Dauer | Speicher | Größe |
|---|---|---|---|
| Download NRW `nordrhein-westfalen-260101.osm.pbf` | 9,5 min bei 1,6 MB/s (Heimleitung, kein Maß für CI) | – | 891,6 MB, md5 `c85d87fa…`, sha256 `0b3590ce6a6339d6ee1e3ef3030829771fc965c76049d6a9f31c5ca74a715696` |
| `osmium extract` Bbox `6.6610,50.9059,6.6896,50.9240`, `complete_ways` | 14–17 s arm64 nativ (27–30 s mit 1 Thread; 2 min 37 s amd64 emuliert) | 1 647 MiB anonym; OOM bei Limit ≤ 1,5 GiB, läuft bei 2 GiB | 302 902 Byte; 24 808 Knoten, 5 237 Wege, 110 Relationen |
| dasselbe aus Monaco (673 KB Quelle) | 0,4–2,5 s | 2 131 MiB (`complete_ways`), 1 176 MiB (`simple`); OOM bei 400 MiB | 334 713 Byte |
| Fixture-Rezept: Monaco 260101, Bbox `7.4190,43.7290,7.4270,43.7360` | < 3 s | wie oben | 126 887 Byte, sha256 `d502424ea559963e54eb1a04cc55873dc9df121b177437873a6466073f0b84c9`; 5 003 Knoten, 868 Wege |
| Selbsttest-Schnitt aus der Fixture, Bbox `7.4210,43.7305,7.4250,43.7345` | < 3 s | wie oben | 74 694 Byte; 2 293 Knoten, 327 Wege; Header-Box `(7.421,43.7305,7.425,43.7345)` |
| Push eines 303-KB-Layers mit oras in eine lokale Registry | < 2 s | – | – |

Weitere Befunde:

- **Speicher des Schnitts hängt nicht an der Eingabegröße** (dichte ID-Bitmaps), ist nicht per Threads oder Queues zu senken und liegt bei 1,2–2,1 GiB. Der dind-Sidecar der self-hosted Runner hat 768 MiB (`homelab-study/kubernetes/apps/actions-runner-controller/actions-runner-controller/app/serverkraken-runners.yaml`), der Schnitt wird dort OOM-gekillt.
- **Reproduzierbarkeit:** Der Ausschnitt ist bitgleich über Läufe und über arm64/amd64 (NRW: sha256 `8971aa91…0500c3` ohne, `76e02e1e…709e9c` mit `--output-header=osmosis_replication_timestamp=…`). Mit fest gesetzter Annotation `org.opencontainers.image.created` ergeben zwei oras-Pushes denselben Manifest-Digest; ohne sie ändert er sich bei jedem Push. Ein Artefakt nur aus der PBF hat damit bei gleichen Eingaben denselben Digest.
- **Datenstand:** Die Geofabrik-Quelle trägt `osmosis_replication_timestamp` im Header (260101: `2026-01-01T21:21:30Z`); `osmium extract` verliert ihn, `--output-header` trägt ihn in den Ausschnitt.
- **Geofabrik-Aufbewahrung** (Verzeichnis am 2026-12-05): Jahresstände `YY0101` seit 2014 dauerhaft, Monatsersten rund 3 Monate, Tagesstände rund 1 Woche; `.md5` nur für Dateien ab 2026. Die URL leitet auf ein Unterverzeichnis um.
- **Nicht gemessen:** Laufzeit auf `ubuntu-latest` (Schätzung 1–3 min, davon Download und Image-Pull der größte Teil) und Plattenbedarf dort (Schätzung 1,3 GiB: PBF 0,85, Images 0,35).

Die Messwerte zu OSRM und Overpass stehen im Abschnitt „Übergabe an den Generator“.

---

## Entwurf

### Vertrag des Atoms `osm-extract.yml`

| Art | Name | Typ | Pflicht | Standard | Bedeutung |
|---|---|---|---|---|---|
| input | `source_url` | string | nein | `''` | HTTPS-URL der datierten PBF; `{date}` wird durch das Datum ersetzt, z. B. `https://download.geofabrik.de/europe/germany/nordrhein-westfalen-{date}.osm.pbf` |
| input | `source_path` | string | nein | `''` | PBF im aufrufenden Repo, relativ zur Wurzel. Genau eine von `source_url` und `source_path` muss gesetzt sein |
| input | `data_date` | string | nein | `''` | `YYMMDD`; leer = Jahresstand `YY0101` des laufenden Jahres (UTC). Wird zum Tag |
| input | `source_sha256` | string | nein | `''` | erwartete sha256 der Quelle; leer = bei `source_url` nur Abgleich mit `<url>.md5`, falls vorhanden |
| input | `bbox` | string | ja | – | `West,Süd,Ost,Nord` in Dezimalgrad |
| input | `artifact_name` | string | ja | – | Paketpfad unter `ghcr.io/<owner>/`, z. B. `strassenfuchs-map-station-generator/osm-kerpen-sindorf` |
| input | `osmium_image` | string | nein | `'ghcr.io/serverkraken/openstreetmap-overpass:v0.1.0@sha256:a49865d9fd605e9577da69b2a74dff92349b28493d17fb611017d7d5fed6b128'` | Image, das `osmium` mitbringt (derselbe Pin wie in study, `values-overpass.yaml:9`) |
| input | `oras_image` | string | nein | `'ghcr.io/oras-project/oras:v1.4.0@sha256:5fabb4e523de1781443c227fca62782a51aeacd044413c07f54dc64935d7f013'` | Push und Abfrage der Registry |
| input | `runs_on` | string | nein | `'["ubuntu-latest"]'` | JSON-Array der Runner-Labels |
| input | `timeout_minutes` | number | nein | `15` | Job-Timeout |
| secret | `release_please_app_client_id` | – | ja | – | App-Token für den Katalog-Checkout |
| secret | `release_please_app_private_key` | – | ja | – | App-Token für den Katalog-Checkout |
| output | `digest` | string | – | – | `sha256:…` des Manifests |
| output | `image` | string | – | – | `ghcr.io/<owner>/<artifact_name>` (klein geschrieben) |
| output | `tag` | string | – | – | aufgelöstes Datum `YYMMDD` |
| output | `data_timestamp` | string | – | – | `osmosis_replication_timestamp` der Quelle |
| output | `nodes` | string | – | – | Knoten im Ausschnitt |
| output | `ways` | string | – | – | Wege im Ausschnitt |

`permissions`: `contents: read`, `packages: write` (Pull des privaten Werkzeug-Images und Push; mehr nicht). `concurrency`: Gruppe `osm-extract-${{ github.repository }}-${{ inputs.artifact_name }}`, `cancel-in-progress: false`.

**Runner:** Der Standard `ubuntu-latest` weicht von der Katalog-Konvention (self-hosted als Standard) ab. Begründung, die wörtlich in den Kopfkommentar des Atoms und nach `docs/operations.md` gehört: `osmium extract` braucht rund 2 GiB unabhängig von der Eingabegröße; Container laufen auf den self-hosted Pods im dind-Sidecar mit 768 MiB und werden dort OOM-gekillt.

### Ablauf (ein Job `build`)

1. Wächter gegen leeres `runs_on` (wörtlich aus `helm-publish.yml:96-115`), Checkout des Aufrufers, App-Token, Katalog-Checkout nach `.catalog` (wörtlich aus `kube-validate.yml:119-146`, samt `# renovate-marker: catalog-major-ref`), `./.catalog/actions/ghcr-login`.
2. `osm-extract-plan.sh` – Eingaben prüfen, Datum, URL und Ziel ableiten.
3. `osm-extract-fetch.sh` – Quelle laden oder aus dem Repo übernehmen, Prüfsummen, Datenstand.
4. `osm-extract-build.sh` – Ausschnitt schneiden, zählen, Header prüfen.
5. `osm-extract-publish.sh` – Push, Digest, Sichtbarkeit `private` prüfen.
6. Step-Summary (`if: always()`), Arbeitsverzeichnis entfernen (`if: always()`).

Arbeitsverzeichnis ist `"$RUNNER_TEMP/osm-extract"`: falls jemand doch auf self-hosted überschreibt, liegt nur `_work` auch im dind-Container; Bind-Mounts aus `/tmp` wären dort leer.

### Layout des Artefakts

- `artifactType`: `application/vnd.serverkraken.osm-extract.v1`
- genau ein Layer: `ausschnitt.osm.pbf`, Medientyp `application/vnd.serverkraken.osm-extract.pbf`; der PBF-Header trägt die Bbox und `osmosis_replication_timestamp`
- Manifest-Annotations (neun):

| Schlüssel | Wert |
|---|---|
| `org.opencontainers.image.created` | Datenstand der Quelle (macht den Digest unabhängig von der Uhrzeit) |
| `org.opencontainers.image.source` | `https://github.com/<aufrufendes Repo>` (verknüpft das Paket mit dem Repo) |
| `org.opencontainers.image.licenses` | `ODbL-1.0` |
| `org.opencontainers.image.description` | `OpenStreetMap extract, © OpenStreetMap contributors` |
| `de.serverkraken.osm-extract.source.url` | aufgelöste URL, bei `source_path` der Wert `repo:<pfad>` |
| `de.serverkraken.osm-extract.source.sha256` | sha256 der Quelle |
| `de.serverkraken.osm-extract.source.date` | `YYMMDD` |
| `de.serverkraken.osm-extract.data.timestamp` | wie `created` |
| `de.serverkraken.osm-extract.bbox` | Eingabe `bbox` |

Keine Lauf-ID, kein Commit, keine Uhrzeit, kein Image-Digest: Der Digest soll nur von Quelle, Bbox, osmium-Version (steht als `generator` im PBF-Header) und aufrufendem Repo abhängen. Ein zweiter Lauf mit denselben Eingaben pusht dieselben Bytes; der Tag bleibt, wo er ist. Eine Vorab-Abfrage der Registry ist deshalb nicht nötig.

### Dateien

| Datei | Aufgabe |
|---|---|
| `scripts/osm-extract-plan.sh` | Eingaben prüfen und ableiten, kein Netz, kein Docker |
| `scripts/osm-extract-fetch.sh` | Quelle holen, Prüfsummen, Datenstand |
| `scripts/osm-extract-build.sh` | Ausschnitt schneiden und prüfen |
| `scripts/osm-extract-publish.sh` | Push, Digest, Sichtbarkeit |
| `tests/shell/osm-extract-{plan,fetch,build,publish}.bats` | je Skript eine Suite |
| `.github/workflows/osm-extract.yml` | das Atom |
| `.github/renovate.json5` | Image-Pins mit Digest per Marker |
| `docs/contracts.md`, `README.md`, `docs/operations.md`, `CONTRIBUTING.md`, `docs/conventions/step-summary.md` | Vertrag, Betrieb, Pin-Regel |
| `tests/fixtures/osm-extract/monaco-ausschnitt.osm.pbf`, `…/README.md`, `…/assert-artifact.sh` | Fixture mit ODbL-Vermerk, Prüfung des Artefakts |
| `.github/workflows/integration.yml` | Selbsttest ohne externen Download |
| `.github/workflows/failure-paths-nightly.yml` | nächtlich: echter Download, zwei Fehlerpfade |

---

## Global Constraints

- **Vertrag ist öffentliche API** (`AGENTS.md`): Eingaben, Ausgaben, Secrets und `docs/contracts.md` ändern sich im selben Commit; `check-contracts.sh` und `check-contract-defaults.py` müssen grün sein.
- **Gates aus `validate.yml`** gelten für jede Datei: actionlint 1.7.12, yamllint (Zeilen ≤ 200), `check-step-summary.sh` (`## osm-extract`, nur `>>`, mit `|| true`), `check-runs-on-guard.py`, `check-timeout-input.py`, `check-run-interpolation.sh` (kein `${{ inputs.* }}` in `run:`, Werte nur über `env:`), `check-renovate-markers.py`, `check-reusable-permissions.py`, `check-summary-coverage.sh`, `check-pin-scope-doc.py`, `check-no-symlinks.sh`.
- **Pins:** jede Action per Commit-SHA mit `# vX`-Trailer (die vorhandenen SHAs aus `kube-validate.yml` übernehmen); jedes Image als `name:tag@sha256:<64 hex>` mit `# renovate: datasource=docker depName=<name>` darüber; nie `latest`. Fremde Versionen sind am 2026-12-05 mindestens 14 Tage alt (oras v1.4.0 vom 2026-11-17). Eigene Images `ghcr.io/serverkraken/*` sind von der 14-Tage-Regel ausgenommen und per Digest gepinnt (Entscheidung 3). `plan.sh` lehnt einen Image-Wert ohne Digest ab.
- **Rechte:** `contents: read`, `packages: write` im Atom; Aufrufer-Jobs im Selbsttest gewähren genau diese.
- **Keine Geheimnisse im Log:** Das Token geht nur über stdin (`--password-stdin`) an oras, nie als Argument oder in `echo`; kein `set -x` in den Skripten.
- **Architektur:** Das Atom läuft auf amd64- und arm64-Runnern (beide Images sind Multi-Arch, an der Registry geprüft); der Ausschnitt ist auf beiden bitgleich.
- **Skripte:** `#!/usr/bin/env bash`, `set -euo pipefail`, Eingaben nur über Umgebungsvariablen, Ausgaben nach `$GITHUB_OUTPUT`, Fehler als `::error::…` auf stderr, englische Meldungen wie im übrigen Katalog, Kommentare deutsch. Ziel sind Linux-Runner; die bats-Suiten stubben `docker`, `curl`, `gh`, `sha256sum`, `md5sum`, `date`, damit sie auch auf macOS laufen. shellcheck-sauber (`scripts/shellcheck-run.sh`).
- **Fehler nie zu leerem Ergebnis machen** (Katalog-Audit F-7, K-3): ein gescheiterter Aufruf ist ein Abbruch, nicht „nichts gefunden“.
- **Tests:** bats, Stil wie `tests/shell/kube-validate.bats` (`load 'lib/assertions'`, Stubs in `$BINDIR`, Aufrufprotokoll `$ARGLOG`); jeder Test prüft Verhalten und wird vor der Umsetzung rot gesehen.
- **Kein externer Download in der PR-CI:** `integration.yml` nutzt nur die Fixture; `download.geofabrik.de` wird ausschließlich in `failure-paths-nightly.yml` angesprochen.
- **Arbeitsweise:** `wb repo ready`, dann je PR `wb repo start …`; gearbeitet wird im ausgegebenen Worktree-Pfad (`<hub>/.worktrees/<typ>-<name>`). Commits nur mit `wb repo commit`, Pushes nur mit `wb repo push`; neue Dateien vorher mit `git -C <worktree> add <pfade>` vormerken.
- **Commits:** Conventional Commits mit deutschem Betreff, Scope `osm-extract`, jeder mit
  `--trailer "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" --trailer "Claude-Session: https://claude.ai/code/session_01RxYZcywKwc2gnw8qztpJcU"`.
- **Release:** nie von Hand taggen, `CHANGELOG.md` nicht anfassen. Nach dem Merge von PR 1 öffnet release-please den Release-PR (erwartet 4.36.0); warten und mergen ausschließlich mit dem Skill `pr-waechter`. `catalog-release.yml` verschiebt `v4` und `v4.36`. PRs bleiben Entwurf bis zum Branch-Review.
- **Reviews:** Plan und jeder Branch werden von Opus in frischem Kontext geprüft; PR 1 berührt Rechte und Registry-Zugang, dafür Fable über `agent-job run "Review PR #<n>: …" --repo serverkraken/reusable-workflows --ref <branch> --model fable --effort high --budget <Betrag>`.

## Review Focus

1. **Quelle fehlt** (Monats- oder Tagesstand abgelaufen, Jahresstand am 1. Januar noch nicht da, HTTP 404): erwartet wird ein Abbruch mit Hinweis auf die Jahresstände `YY0101`, kein leerer Ausschnitt. → Task 2, Test `404 names the yearly snapshots`.
2. **Zu wenig Speicher** (Exit 137 beim Schnitt, z. B. nach Überschreiben auf einen self-hosted Runner): erwartet wird die Meldung „needs about 2 GiB“ statt eines nackten Exit-Codes. → Task 3, Test `exit 137 explains the memory need`.
3. **Beide oder keine Quelle angegeben:** erwartet wird ein Abbruch vor jedem Netzzugriff mit dem Namen beider Eingaben. → Task 1, Tests `rejects both sources` und `rejects no source`.
4. **`source_path` zeigt aus dem Repo heraus** (`../x`, absoluter Pfad): erwartet wird ein Abbruch; das Atom veröffentlicht keine Datei von außerhalb des Checkouts. → Task 1, Test `rejects a path outside the repository`.
5. **Paket ist nach dem Push nicht privat** (Org-Voreinstellung geändert): erwartet wird ein roter Lauf mit Paketname. → Task 4, Test `fails when the package is not private`.

---

## PR-Schnitt

| PR | Branch | Inhalt | Commit-Typ | Release |
|---|---|---|---|---|
| 1 | `feat/osm-extract-atom` | Tasks 0–6: Spec und Plan, vier Skripte mit bats, Atom, Renovate, Doku, Fixture und Selbsttest | `docs`, `feat`, `test` | minor (4.36.0) |
| 2 | `test/osm-extract-nachtlauf` | Task 7: nächtlicher Download-Lauf und zwei Fehlerpfade | `test` | keiner |

PR 1 ist bewusst ein Stück: Skripte ohne Atom wären toter Code, und ein Atom ohne Aufrufer in `integration.yml` widerspricht der Regel „jedes Atom hat einen Happy-Path-Aufrufer“. Die Tasks 1–4 sind voneinander unabhängig (parallele Agenten, je eigener Worktree per `wb repo start`, danach in den PR-Branch zusammenführen) – oder nacheinander im selben Worktree; Task 5 braucht 1–4, Task 6 braucht 5.

---

### Task 0: Spec und Plan im Katalog ablegen

**Modell:** haiku

**Files:**
- Create: `docs/superpowers/specs/2026-12-05-osm-extract-design.md`
- Create: `docs/superpowers/plans/2026-12-05-osm-extract.md`

- [ ] **Step 1:** `wb repo ready`, dann `wb repo start feat osm extract atom`; den ausgegebenen Pfad für alle weiteren Schritte von PR 1 verwenden.
- [ ] **Step 2:** Diesen Plan unverändert nach `docs/superpowers/plans/2026-12-05-osm-extract.md` kopieren. Die Spec besteht aus zwei Sätzen Zweck (Handoff Atom 6, ADR 0019 im Generator) und den Abschnitten „Entscheidungen“, „Messwerte“ und „Entwurf“ dieses Plans.
- [ ] **Step 3:** `git -C <worktree> status --short` zeigt genau zwei neue Dateien.
- [ ] **Step 4:** Commit `docs(osm-extract): Spec und Plan für das Atom OSM-Ausschnitt`. Danach beide Dateien mit `flow_sync_file` am Knoten des Katalogs spiegeln (Typ `spec` bzw. `plan`).

---

### Task 1: `osm-extract-plan.sh` – Eingaben prüfen und ableiten

**Modell:** haiku

**Files:**
- Create: `scripts/osm-extract-plan.sh`
- Test: `tests/shell/osm-extract-plan.bats`

**Interfaces:**
- Consumes (Umgebung): `SOURCE_URL`, `SOURCE_PATH`, `DATA_DATE`, `BBOX`, `ARTIFACT_NAME`, `OSMIUM_IMAGE`, `ORAS_IMAGE`, `REPO_OWNER`, `GITHUB_OUTPUT`; Arbeitsverzeichnis ist die Wurzel des aufrufenden Repos.
- Produces (`$GITHUB_OUTPUT`): `date` (`YYMMDD`), `tag` (= `date`), `url` (aufgelöst, leer bei `source_path`), `source_label` (aufgelöste URL bzw. `repo:<pfad>`), `image` (`ghcr.io/<owner klein>/<artifact_name>`).

- [ ] **Step 1: Tests schreiben** (jede Zeile ein `@test`; `setup` setzt gültige Standardwerte mit `SOURCE_URL` und leerem `SOURCE_PATH`, der Test ändert genau das Genannte):

| Test | Eingabe | Erwartung |
|---|---|---|
| `resolves date placeholder` | `SOURCE_URL=https://h/x-{date}.osm.pbf`, `DATA_DATE=261101` | Status 0; `url=https://h/x-261101.osm.pbf`, `date=261101`, `tag=261101`, `source_label` = dieselbe URL |
| `empty date is the yearly snapshot of the current year` | `DATA_DATE=''`, `date`-Stub liefert `26` für `+%y` | `date=260101` |
| `rejects both sources` | zusätzlich `SOURCE_PATH=a.osm.pbf` | Status 1, Ausgabe enthält `exactly one of source_url and source_path` |
| `rejects no source` | `SOURCE_URL=''` | Status 1, dieselbe Meldung |
| `rejects non-https url` | `SOURCE_URL=http://h/x-{date}.osm.pbf` | Status 1, `source_url must start with https://` |
| `rejects url without placeholder` | `SOURCE_URL=https://h/x.osm.pbf` | Status 1, `must contain {date}` |
| `accepts a file in the repository` | `SOURCE_URL=''`, `SOURCE_PATH=fx/a.osm.pbf`, Datei im Testverzeichnis angelegt | Status 0; `url=` leer; `source_label=repo:fx/a.osm.pbf` |
| `rejects a path outside the repository` | `SOURCE_PATH=../a.osm.pbf`; ebenso `/etc/a.osm.pbf` und `fx/../../a.osm.pbf` | Status 1, `source_path must stay inside the repository` |
| `rejects a missing file` | `SOURCE_PATH=fx/fehlt.osm.pbf` | Status 1, `source_path not found` |
| `rejects a path that is not a pbf` | `SOURCE_PATH=fx/a.txt` | Status 1, `must end in .osm.pbf` |
| `rejects malformed date` | `DATA_DATE=2026-01-01`; ebenso `261301`, `260132` | Status 1, `data_date must be YYMMDD` |
| `rejects bbox with wrong order` | `BBOX=6.6896,50.9059,6.6610,50.9240` | Status 1, `west must be less than east` |
| `rejects bbox with three values` | `BBOX=6.66,50.90,6.68` | Status 1, `bbox must be W,S,E,N` |
| `rejects bbox out of range` | `BBOX=6.66,50.90,6.68,91` | Status 1, `latitude out of range` |
| `derives image and lowercases the owner` | `REPO_OWNER=ServerKraken`, `ARTIFACT_NAME=gen/osm-kerpen-sindorf` | `image=ghcr.io/serverkraken/gen/osm-kerpen-sindorf` |
| `rejects artifact name with uppercase or leading slash` | `Gen/x`, `/x`, `x//y` | Status 1, `artifact_name` |
| `rejects image without digest` | `OSMIUM_IMAGE=ghcr.io/serverkraken/openstreetmap-overpass:v0.1.0` (ebenso ein Test für `ORAS_IMAGE`) | Status 1, `must be pinned as name:tag@sha256:<64 hex>` |

- [ ] **Step 2:** `bats tests/shell/osm-extract-plan.bats` → alle rot („No such file“).
- [ ] **Step 3: Skript schreiben.** Reihenfolge der Prüfungen wie in der Tabelle; Zahlenvergleiche mit `awk`. Muster: Datum `^[0-9]{2}(0[1-9]|1[0-2])(0[1-9]|[12][0-9]|3[01])$`; Bbox-Zahl `^-?[0-9]+(\.[0-9]+)?$`; `artifact_name` `^[a-z0-9]+([._-][a-z0-9]+)*(/[a-z0-9]+([._-][a-z0-9]+)*)*$`; Image `^[^[:space:]@]+:[^[:space:]@:]+@sha256:[0-9a-f]{64}$`. `source_path` gilt als außerhalb, wenn er mit `/` beginnt oder ein Segment `..` enthält.
- [ ] **Step 4:** bats grün; `bash scripts/shellcheck-run.sh` ohne Befund für die neue Datei.
- [ ] **Step 5:** Commit `feat(osm-extract): Eingaben prüfen und Ziel ableiten`.

---

### Task 2: `osm-extract-fetch.sh` – Quelle holen, Prüfsummen, Datenstand

**Modell:** sonnet

**Files:**
- Create: `scripts/osm-extract-fetch.sh`
- Test: `tests/shell/osm-extract-fetch.bats`

**Interfaces:**
- Consumes: `URL` (leer bei Repo-Datei), `SOURCE_PATH`, `SOURCE_SHA256` (darf leer sein), `OSMIUM_IMAGE`, `WORK_DIR`, `GITHUB_OUTPUT`.
- Produces: Datei `$WORK_DIR/source.osm.pbf`; Ausgaben `source_sha256`, `data_timestamp`.

Befehle, die das Skript absetzt (die Stubs protokollieren sie):
- Download (nur bei `URL`): `curl -fSL --proto '=https' --proto-redir '=https' --retry 5 --retry-all-errors --retry-delay 15 --speed-limit 10240 --speed-time 120 -o "$WORK_DIR/source.osm.pbf" "$URL"`.
- md5 (nur bei `URL`): `curl -sSL --proto '=https' -o "$WORK_DIR/source.md5" -w '%{http_code}' "$URL.md5"`; HTTP 404 = keine Prüfsumme vorhanden (Jahre vor 2026), nur `::notice::`; jeder andere Status außer 200 bricht ab.
- Repo-Datei: `cp "$SOURCE_PATH" "$WORK_DIR/source.osm.pbf"`.
- Datenstand: `docker run --rm --entrypoint osmium -v "$WORK_DIR:/in:ro" "$OSMIUM_IMAGE" fileinfo -g header.option.osmosis_replication_timestamp /in/source.osm.pbf`.

- [ ] **Step 1: Tests schreiben:**

| Test | Aufbau | Erwartung |
|---|---|---|
| `download writes sha256 and timestamp` | `curl`-Stub legt Datei an, md5 passt, `docker`-Stub gibt `2026-01-01T21:21:30Z` | Status 0; `data_timestamp=2026-01-01T21:21:30Z`; `source_sha256` = sha256 der angelegten Datei |
| `repository file is copied without any network call` | `URL=''`, `SOURCE_PATH` auf eine Testdatei | Status 0; `$WORK_DIR/source.osm.pbf` hat denselben Inhalt; `$ARGLOG` enthält kein `curl` |
| `404 names the yearly snapshots` | `curl`-Stub endet für die PBF mit Exit 22 | Status 1; Ausgabe enthält `not found` und `YY0101` |
| `md5 mismatch fails` | `.md5` nennt andere Summe | Status 1, `md5 mismatch` |
| `missing md5 file is a notice, not an error` | md5-Abruf liefert `404` | Status 0, Ausgabe enthält `::notice::` |
| `md5 fetch error other than 404 fails` | md5-Abruf liefert `500` | Status 1 |
| `source_sha256 mismatch fails` | `SOURCE_SHA256` = 64 Nullen | Status 1, `sha256 mismatch`, nennt erwartete und tatsächliche Summe |
| `empty replication timestamp fails` | `docker`-Stub gibt leere Zeile | Status 1, `source has no osmosis_replication_timestamp` |
| `timestamp must be RFC 3339` | `docker`-Stub gibt `gestern` | Status 1, `unexpected timestamp` |
| `does not follow a redirect to http` | – | `$ARGLOG` enthält `--proto-redir =https` |

- [ ] **Step 2:** bats rot.
- [ ] **Step 3: Skript schreiben.** Exit 22 von curl (HTTP ≥ 400) wird zur Meldung `::error::source not found: <url> — Geofabrik keeps monthly snapshots for about three months; yearly snapshots (YY0101) stay`. Zeitstempel-Muster `^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$`.
- [ ] **Step 4:** bats grün, shellcheck sauber.
- [ ] **Step 5:** Commit `feat(osm-extract): Quelle holen und Datenstand lesen`.

---

### Task 3: `osm-extract-build.sh` – Ausschnitt schneiden und prüfen

**Modell:** sonnet

**Files:**
- Create: `scripts/osm-extract-build.sh`
- Test: `tests/shell/osm-extract-build.bats`

**Interfaces:**
- Consumes: `WORK_DIR` (enthält `source.osm.pbf`), `BBOX`, `DATA_TIMESTAMP`, `OSMIUM_IMAGE`, `GITHUB_OUTPUT`.
- Produces: `$WORK_DIR/art/ausschnitt.osm.pbf` (Eigentümer = aufrufender Benutzer); Ausgaben `nodes`, `ways`, `pbf_bytes`, `pbf_sha256`.

Gemessene Befehle, genau so abzusetzen (je `docker run --rm --entrypoint osmium -v "$WORK_DIR:/work" "$OSMIUM_IMAGE" …`):

```bash
# 1 Schnitt
extract --bbox "$BBOX" --strategy complete_ways --set-bounds --overwrite \
  --output-header="osmosis_replication_timestamp=$DATA_TIMESTAMP" \
  -o /work/art/ausschnitt.osm.pbf /work/source.osm.pbf
# 2 Zählen und Header lesen (je ein Aufruf)
fileinfo -e -g data.count.nodes /work/art/ausschnitt.osm.pbf
fileinfo -e -g data.count.ways  /work/art/ausschnitt.osm.pbf
fileinfo -g header.boxes        /work/art/ausschnitt.osm.pbf     # Form: (7.421,43.7305,7.425,43.7345)
fileinfo -g header.option.osmosis_replication_timestamp /work/art/ausschnitt.osm.pbf
# 3 Eigentümer zurückgeben (Entrypoint chown): chown -R "$(id -u):$(id -g)" /work
```

- [ ] **Step 1: Tests schreiben** (der `docker`-Stub erkennt den Schritt am Argument – `extract`, `data.count.nodes`, `data.count.ways`, `header.boxes`, `osmosis_replication_timestamp`, `chown` – und legt beim Schnitt die Zieldatei an; Ausgaben und Exit je Schritt über Variablen steuerbar):

| Test | Aufbau | Erwartung |
|---|---|---|
| `cuts the extract and reports counts` | Stub: `2293`, `327`, Box `(7.421,43.7305,7.425,43.7345)`, Zeitstempel passend; `BBOX=7.4210,43.7305,7.4250,43.7345` | Status 0; `nodes=2293`, `ways=327`; `pbf_bytes` > 0; `pbf_sha256` = sha256 der Zieldatei |
| `extract carries bbox, strategy and timestamp header` | – | `$ARGLOG` enthält `--bbox 7.4210,43.7305,7.4250,43.7345`, `--strategy complete_ways`, `--set-bounds`, `--output-header=osmosis_replication_timestamp=2026-01-01T21:21:30Z` |
| `exit 137 explains the memory need` | Stub endet beim Schnitt mit 137 | Status 1; Ausgabe enthält `osmium extract was killed (exit 137)`, `needs about 2 GiB` und `dind` |
| `any other extract failure keeps its exit code in the message` | Stub endet beim Schnitt mit 1 | Status 1, `osmium extract failed (exit 1)` |
| `empty extract fails` | `ways=0` (zweiter Fall `nodes=0`) | Status 1, `extract contains no ways — check bbox` bzw. `no nodes` |
| `non-numeric count fails` | Stub gibt leere Zeile für `data.count.ways` | Status 1, `could not read object counts` |
| `header box must equal the requested bbox` | Box `(7.4,43.7,7.5,43.8)` | Status 1, `extract header bbox`, nennt beide Werte |
| `header box comparison is numeric` | `BBOX=7.4210,43.7305,7.4250,43.7345`, Box `(7.421,43.7305,7.425,43.7345)` | Status 0 |
| `timestamp header must survive the cut` | Stub gibt anderen Zeitstempel | Status 1, `extract lost the data timestamp` |
| `returns ownership of the work directory` | – | `$ARGLOG` enthält `chown -R` mit der Benutzer-ID des Tests |

- [ ] **Step 2:** bats rot.
- [ ] **Step 3: Skript schreiben.** Meldung zu Exit 137: `::error::osmium extract was killed (exit 137): it needs about 2 GiB of memory regardless of input size; a dind sidecar with less cannot run it — use a GitHub-hosted runner`. Der Box-Vergleich zerlegt beide Seiten in vier Zahlen und vergleicht sie mit `awk` (`7.4210` gleich `7.421`).
- [ ] **Step 4:** bats grün, shellcheck sauber.
- [ ] **Step 5:** Commit `feat(osm-extract): Ausschnitt schneiden und prüfen`.

---

### Task 4: `osm-extract-publish.sh` – Push, Digest, Sichtbarkeit

**Modell:** sonnet

**Files:**
- Create: `scripts/osm-extract-publish.sh`
- Test: `tests/shell/osm-extract-publish.bats`

**Interfaces:**
- Consumes: `WORK_DIR` (mit `art/ausschnitt.osm.pbf`), `IMAGE`, `TAG`, `ORAS_IMAGE`, `REGISTRY_USER`, `REGISTRY_TOKEN`, `SOURCE_LABEL`, `SOURCE_SHA256`, `DATA_TIMESTAMP`, `BBOX`, `REPO` (`owner/name`), `GH_TOKEN`, `GITHUB_OUTPUT`.
- Produces: Ausgabe `digest`.

oras läuft als Container; das Token kommt über stdin:
`printf '%s' "$REGISTRY_TOKEN" | docker run --rm -i -v "$WORK_DIR/art:/workspace" -w /workspace "$ORAS_IMAGE" <befehl> --username "$REGISTRY_USER" --password-stdin …`

- Push: `oras push --artifact-type application/vnd.serverkraken.osm-extract.v1 --annotation …` (alle neun Schlüssel aus dem Entwurf) `"$IMAGE:$TAG" ausschnitt.osm.pbf:application/vnd.serverkraken.osm-extract.pbf`.
- Digest: `oras resolve "$IMAGE:$TAG"`.
- Sichtbarkeit: Paketname = `IMAGE` ohne `ghcr.io/<owner>/`, URL-kodiert; `gh api "/orgs/<owner>/packages/container/<kodiert>" --jq .visibility` muss `private` sein.

- [ ] **Step 1: Tests schreiben:**

| Test | Aufbau | Erwartung |
|---|---|---|
| `pushes one layer with media and artifact type` | – | `$ARGLOG` enthält `ausschnitt.osm.pbf:application/vnd.serverkraken.osm-extract.pbf` und `--artifact-type application/vnd.serverkraken.osm-extract.v1`; kein zweites `datei:medientyp`-Argument |
| `sets every annotation` | – | für jeden der neun Schlüssel steht `--annotation <schlüssel>=<wert>` in `$ARGLOG`; `created` und `data.timestamp` = `DATA_TIMESTAMP`; `source` = `https://github.com/$REPO`; `source.date` = `TAG`; `licenses` = `ODbL-1.0` |
| `carries no run-specific annotation` | `GITHUB_RUN_ID=4711`, `GITHUB_SHA=abc123` gesetzt | `$ARGLOG` enthält weder `4711` noch `abc123` |
| `reports the resolved digest` | `resolve` gibt `sha256:` + 64 × `b` | `digest` = dieser Wert |
| `rejects a malformed digest` | `resolve` gibt leere Zeile | Status 1, `registry returned no digest` |
| `a failed push fails the script` | Stub endet beim `push` mit 1 | Status 1; kein `resolve` in `$ARGLOG`; kein `digest` in `$GITHUB_OUTPUT` |
| `fails when the package is not private` | `gh`-Stub gibt `public` | Status 1, `package <name> is public, expected private` |
| `fails when visibility cannot be read` | `gh`-Stub endet mit 1 | Status 1, `could not read package visibility` |
| `url-encodes a nested package name` | `IMAGE=ghcr.io/serverkraken/gen/osm-x` | `gh`-Aufruf enthält `/orgs/serverkraken/packages/container/gen%2Fosm-x` |
| `token never appears in arguments or output` | `REGISTRY_TOKEN=s3cr3t-token-value` | weder `$ARGLOG` noch `$output` enthalten den Wert; `$ARGLOG` enthält `--password-stdin` |

- [ ] **Step 2:** bats rot.
- [ ] **Step 3: Skript schreiben.** Digest-Muster `^sha256:[0-9a-f]{64}$`.
- [ ] **Step 4:** bats grün, shellcheck sauber.
- [ ] **Step 5:** Commit `feat(osm-extract): Ausschnitt als privates OCI-Artefakt veröffentlichen`.

---

### Task 5: Atom `osm-extract.yml`, Renovate-Manager, Vertrag und Doku

**Modell:** sonnet

**Files:**
- Create: `.github/workflows/osm-extract.yml`
- Modify: `.github/renovate.json5` (dritter customManager, nach dem Eintrag „Variante mit Digest“)
- Modify: `docs/contracts.md` (neuer Abschnitt ``### `osm-extract.yml` `` zwischen `lint-shell.yml` und `release-flutter-android.yml`)
- Modify: `README.md:101-140` (Tabellenzeile nach `e2e-kind.yml`) und `README.md:156` (`24 Atome` → `25 Atome`)
- Modify: `docs/operations.md` (neuer Abschnitt am Ende: `## 12. OSM-Ausschnitt als OCI-Artefakt`)
- Modify: `CONTRIBUTING.md` (neuer Abschnitt `## Image Pinning` nach `## Action Pinning`)
- Modify: `docs/conventions/step-summary.md` (Zeile in „Per-Class Body“)

**Interfaces:**
- Consumes: die vier Skripte mit den Umgebungsvariablen aus Tasks 1–4.
- Produces: den Vertrag aus dem Abschnitt „Entwurf“ – unverändert.

- [ ] **Step 1: Renovate-Manager ergänzen.** Neuer Eintrag in `customManagers`, gleiche `fileMatch` wie die beiden vorhandenen, ein `matchStrings`-Element:

```
'#\\s*renovate:\\s*datasource=(?<datasource>\\S+)\\s+depName=(?<depName>\\S+)[^\\n]*\\n\\s*[a-z_]+_image:[\\s\\S]*?default:\\s*[\'"]?\\S+?:(?<currentValue>[^@\\s\'"]+)@(?<currentDigest>sha256:[0-9a-f]{64})[\'"]?\\s'
```

  Kommentar dazu wie bei den Nachbarn (deutsch): Form 3, Eingabe `*_image` mit `name:tag@sha256`, Tag und Digest ziehen gemeinsam nach.
- [ ] **Step 2: Rot sehen.** Im Atom-Gerüst zuerst nur die zwei Image-Eingaben mit Marker anlegen und den neuen Manager auskommentieren: `python3 tests/conventions/check-renovate-markers.py` → „2 von … Renovate-Markern werden von keinem customManager gegriffen“. Manager wieder aktivieren → `OK: alle … Marker`. Dazu `npx --yes --package renovate renovate-config-validator .github/renovate.json5` → gültig.
- [ ] **Step 3: Atom schreiben.** Kopfkommentar wie `helm-publish.yml` (Zweck, Vertrag, „Summary convention“), dazu ein Absatz **„Warum `ubuntu-latest` der Standard ist“** mit der Begründung aus dem Entwurf (rund 2 GiB für `osmium extract` unabhängig von der Eingabegröße, dind-Sidecar 768 MiB, gemessen 2026-12-05). Aufbau:
  - `on.workflow_call` mit Eingaben, Secrets und `outputs` (jeweils `value: ${{ jobs.build.outputs.<name> }}`) laut Entwurf; über `osmium_image` steht `# renovate: datasource=docker depName=ghcr.io/serverkraken/openstreetmap-overpass`, über `oras_image` `# renovate: datasource=docker depName=ghcr.io/oras-project/oras`.
  - Job `build`: `runs-on: ${{ fromJSON(inputs.runs_on) }}`, `timeout-minutes: ${{ inputs.timeout_minutes }}`, `outputs` aus den Schritt-IDs `plan` (`image`, `tag`), `fetch` (`data_timestamp`), `build` (`nodes`, `ways`), `publish` (`digest`).
  - Schritte in der Reihenfolge aus „Ablauf“. Jeder Skriptaufruf als `run: bash .catalog/scripts/<skript>` mit allen Werten in `env:`; `WORK_DIR: ${{ runner.temp }}/osm-extract`, `REGISTRY_USER: ${{ github.actor }}`, `REGISTRY_TOKEN` und `GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}`, `REPO: ${{ github.repository }}`, `REPO_OWNER: ${{ github.repository_owner }}`. Vor `fetch` legt ein Schritt `"$WORK_DIR/art"` an.
  - Summary-Schritt (`if: always()`): `## osm-extract`; `**Tools:**` mit den zwei Image-Tags; `**Result:**` `✓ published` oder `✗ failed`; Tabelle `| Field | Value |` mit Artefakt (`image:tag`), Digest, Quelle, sha256 der Quelle, Datenstand, Bbox, Knoten, Wege, Größe der PBF.
  - Letzter Schritt (`if: always()`): Arbeitsverzeichnis entfernen (`WORK_DIR` aus `env:`, vorher `[[ -n "$WORK_DIR" ]]` prüfen).
- [ ] **Step 4: Vertrag und Doku.**
  - `docs/contracts.md`: ein Absatz Zweck (inklusive „Standard-Runner ist GitHub-hosted, siehe operations.md §12“), dann die Tabelle aus dem Entwurf im Spaltenformat der Nachbarn (`| Kind | Name | Type | Required | Default | Description |`), Standardwerte zeichengenau wie in der YAML.
  - `README.md`: Zeile ``| `osm-extract.yml` | OSM-Ausschnitt aus datiertem Geofabrik-Stand als privates OCI-Artefakt nach GHCR (PBF) |``; Zahl 24 → 25.
  - `docs/operations.md` Abschnitt 12 mit vier Unterpunkten: **Runner** (Abweichung von der Konvention samt Messwerten: 1,2–2,1 GiB für den Schnitt auch bei 673 KB Eingabe, dind-Sidecar 768 MiB, deshalb Standard `ubuntu-latest`, überschreibbar); **Voraussetzungen** (Actions-Lesezugriff auf das Paket `openstreetmap-overpass` für das aufrufende Repo, `secrets: inherit`, `packages: write`); **Datum und Tag** (Tag `YYMMDD`, Standard Jahresstand, Geofabrik-Aufbewahrung, gleicher Eingang ergibt gleichen Digest); **Aufbewahrung** (das Artefakt-Paket nicht in `cleanup-images` aufnehmen, sonst verschwinden per Digest gepinnte Stände).
  - `CONTRIBUTING.md` `## Image Pinning`: Container-Images in Workflows stehen als `name:tag@sha256:<digest>` unter einem Marker `# renovate: datasource=docker depName=<name>`; fremde Images müssen beim Einführen mindestens 14 Tage alt sein; eigene Images `ghcr.io/serverkraken/*` sind davon ausgenommen (signiert, attestiert und gescannt durch den Katalog selbst; Entscheidung Soenne 2026-12-05), bleiben aber per Digest gepinnt.
  - `docs/conventions/step-summary.md`: Zeile ``| `osm-extract` | Artifact ref; digest; source and data timestamp; bbox; object counts; extract size |``.
- [ ] **Step 5: Gates grün.** Im Worktree:

```bash
podman run --rm -v "$PWD:/repo" -w /repo docker.io/rhysd/actionlint:1.7.12 \
  -ignore 'input "client-id" is not defined in action "actions/create-github-app-token@v3"' \
  -ignore 'missing input "app-id" which is required by action "actions/create-github-app-token@v3"'
pipx run yamllint .github/ actions/ tests/
for f in tests/conventions/*.sh; do bash "$f"; done
for f in tests/conventions/*.py; do python3 "$f"; done
bats tests/shell/
```

  Erwartet: alles ohne Befund, mit einer Ausnahme: `check-summary-coverage.sh` ist nicht betroffen, aber die Regel „jedes Atom hat einen Aufrufer“ erfüllt erst Task 6. `check-engine-parity.sh` braucht die Go-CLI und läuft nur in `self-ci`.
- [ ] **Step 6:** Commit `feat(osm-extract): Atom für OSM-Ausschnitt als privates OCI-Artefakt`, im Rumpf (`--body`) ein Satz zum Zweck und „Handoff Atom 6, Generator ADR 0019“.

---

### Task 6: Fixture und Selbsttest in `integration.yml`

**Modell:** sonnet

**Files:**
- Create: `tests/fixtures/osm-extract/monaco-ausschnitt.osm.pbf` (126 887 Byte)
- Create: `tests/fixtures/osm-extract/README.md`
- Create: `tests/fixtures/osm-extract/assert-artifact.sh`
- Modify: `.github/workflows/integration.yml` (drei Jobs vor `summary`, `needs` von `summary` ergänzen)

**Interfaces:**
- Consumes: Ausgaben `digest`, `image`, `tag`, `data_timestamp`, `nodes`, `ways` des Atoms.
- Produces: Jobs `test-osm-extract`, `test-osm-extract-again`, `assert-osm-extract`.

Feste Werte (gemessen): Fixture-sha256 `d502424ea559963e54eb1a04cc55873dc9df121b177437873a6466073f0b84c9`; Selbsttest-Bbox `7.4210,43.7305,7.4250,43.7345`; erwartet 2 293 Knoten, 327 Wege, Header-Box `(7.421,43.7305,7.425,43.7345)`, Datenstand `2026-01-01T21:21:30Z`.

- [ ] **Step 1: Fixture erzeugen** (einmalig, lokal, außerhalb des Repos in einem leeren Verzeichnis; `podman` oder `docker`):

```bash
curl -fsSL --proto-redir =https -o monaco-260101.osm.pbf https://download.geofabrik.de/europe/monaco-260101.osm.pbf
sha256sum monaco-260101.osm.pbf   # 2c0debd7676c0d0d80ec534251cb004a6797441d14512cb83d01fe1ad81363bf
podman run --rm --entrypoint osmium -v "$PWD:/w" \
  ghcr.io/serverkraken/openstreetmap-overpass:v0.1.0@sha256:a49865d9fd605e9577da69b2a74dff92349b28493d17fb611017d7d5fed6b128 \
  extract --bbox 7.4190,43.7290,7.4270,43.7360 --strategy complete_ways --set-bounds --overwrite \
  --output-header=osmosis_replication_timestamp=2026-01-01T21:21:30Z \
  -o /w/monaco-ausschnitt.osm.pbf /w/monaco-260101.osm.pbf
sha256sum monaco-ausschnitt.osm.pbf   # d502424ea559963e54eb1a04cc55873dc9df121b177437873a6466073f0b84c9
```

  Weicht eine der beiden Summen ab: STOPP und melden, nicht die Erwartungswerte anpassen. Die Datei nach `tests/fixtures/osm-extract/` kopieren, die Hilfsdateien löschen.
- [ ] **Step 2: `README.md` der Fixture** mit genau diesen Angaben: Inhalt (OpenStreetMap-Ausschnitt Monaco), Lizenz **Open Database License (ODbL) 1.0**, Attribution „© OpenStreetMap contributors“ mit Verweis auf `https://www.openstreetmap.org/copyright`, Bezugsquelle Geofabrik `monaco-260101.osm.pbf` samt sha256, Datenstand `2026-01-01T21:21:30Z`, das Rezept aus Step 1, die sha256 der Fixture und der Satz, dass die MIT-Lizenz des Repos für diese Datei nicht gilt.
- [ ] **Step 3: `assert-artifact.sh` schreiben** (Umgebung: `IMAGE`, `DIGEST`, `EXPECT_BBOX_BOX`, `EXPECT_NODES`, `EXPECT_WAYS`, `EXPECT_TIMESTAMP`, `EXPECT_SOURCE_SHA256`, `ORAS_IMAGE`, `OSMIUM_IMAGE`, `REGISTRY_USER`, `REGISTRY_TOKEN`, `WORK_DIR`). Es prüft in dieser Reihenfolge und bricht beim ersten Fehler mit `::error::` ab:
  1. `DIGEST` hat die Form `sha256:<64 hex>`.
  2. `oras manifest fetch "$IMAGE@$DIGEST"`: `artifactType` ist `application/vnd.serverkraken.osm-extract.v1`; genau ein Layer mit Medientyp `application/vnd.serverkraken.osm-extract.pbf` und Titel `ausschnitt.osm.pbf`; Annotations `source.sha256` = `EXPECT_SOURCE_SHA256`, `data.timestamp` und `org.opencontainers.image.created` = `EXPECT_TIMESTAMP`, `bbox` = Eingabe, `licenses` = `ODbL-1.0`.
  3. `oras pull "$IMAGE@$DIGEST"` nach `$WORK_DIR/pull`; die sha256 von `ausschnitt.osm.pbf` gleicht dem Layer-Digest im Manifest.
  4. `osmium fileinfo` auf die gezogene Datei: `header.boxes` = `EXPECT_BBOX_BOX`, `data.count.nodes` = `EXPECT_NODES`, `data.count.ways` = `EXPECT_WAYS`, `header.option.osmosis_replication_timestamp` = `EXPECT_TIMESTAMP`.
- [ ] **Step 4: Jobs ergänzen.**

```yaml
  # ----- osm-extract: Fixture aus dem Repo, echter Push in ein Wegwerf-Paket je Lauf.
  #       Kein externer Download im PR-Pfad; den prueft failure-paths-nightly. -----
  test-osm-extract:
    uses: ./.github/workflows/osm-extract.yml
    secrets: inherit
    permissions:
      contents: read
      packages: write
    with:
      source_path: tests/fixtures/osm-extract/monaco-ausschnitt.osm.pbf
      source_sha256: d502424ea559963e54eb1a04cc55873dc9df121b177437873a6466073f0b84c9
      data_date: '260101'
      bbox: '7.4210,43.7305,7.4250,43.7345'
      artifact_name: selftest-${{ github.run_id }}/osm-extract
```

  `test-osm-extract-again`: identischer Aufruf mit `needs: test-osm-extract` (beide teilen die concurrency-Gruppe; Verkettung wie bei `test-helm-publish-real`).
  `assert-osm-extract`: `needs: [test-osm-extract, test-osm-extract-again]`, `if: always()`, `runs-on: ubuntu-latest`, `timeout-minutes: 10`, `permissions: {contents: read, packages: write}`. Schritte:
  - Checkout; `./actions/ghcr-login`.
  - „Assert both runs“: beide `result == success`; beide `digest` nicht leer und **gleich** (gleicher Eingang, gleicher Digest); `tag == '260101'`; `nodes == '2293'`, `ways == '327'`.
  - „Read image pins“: liest die Standardwerte `osmium_image` und `oras_image` mit `awk` aus `.github/workflows/osm-extract.yml` (die Zeile `default:` nach dem jeweiligen Eingabenamen) nach `$GITHUB_ENV` und bricht ab, wenn einer leer ist oder kein `@sha256:` enthält; so bleibt das Atom die einzige gepflegte Stelle der Pins.
  - „Assert the artifact“: `bash tests/fixtures/osm-extract/assert-artifact.sh` mit `EXPECT_BBOX_BOX: '(7.421,43.7305,7.425,43.7345)'`, `EXPECT_NODES: '2293'`, `EXPECT_WAYS: '327'`, `EXPECT_TIMESTAMP: '2026-01-01T21:21:30Z'`, `EXPECT_SOURCE_SHA256` = Fixture-sha256.
  - „Assert the package is private“: `gh api` wie im Skript aus Task 4, Wert muss `private` sein.
  - „Remove the fixture package“ (`if: always()`) wie `integration.yml:695-704` mit `PKG: selftest-${{ github.run_id }}/osm-extract`.
- [ ] **Step 5:** `summary.needs` um `test-osm-extract`, `test-osm-extract-again`, `assert-osm-extract` ergänzen.
- [ ] **Step 6: Rot sehen.** Lokal: `bash tests/conventions/check-summary-coverage.sh` schlägt fehl, solange Step 5 fehlt, und ist danach grün; `python3 tests/conventions/check-reusable-permissions.py`, actionlint und yamllint grün. Biss in der CI: den Entwurfs-PR einmal mit absichtlich falschem `EXPECT_NODES: '1'` pushen – `assert-osm-extract` muss rot werden –, dann korrigieren; beide Läufe im PR-Text verlinken.
- [ ] **Step 7:** Commit `test(osm-extract): Selbsttest mit Fixture, echtem Push und Prüfung der PBF`.
- [ ] **Step 8: PR 1.** `wb repo push`, Entwurfs-PR anlegen (Titel `feat(osm-extract): Atom für OSM-Ausschnitt als privates OCI-Artefakt`), im Text: Messwerte-Tabelle, Entscheidungen, Hinweis auf den nötigen Paketzugriff. Branch-Review (Opus, zusätzlich Fable per `agent-job`), danach `bats tests/shell/` und alle Gates einmal vollständig, PR bereit schalten, mit `pr-waechter` auf grün warten und mergen. Den Release-PR von release-please ebenfalls mit `pr-waechter` mergen; danach `wb repo done --merged --yes`.

---

### Task 7: Nachtlauf mit echtem Download und Fehlerpfade (PR 2)

**Modell:** haiku

**Files:**
- Modify: `.github/workflows/failure-paths-nightly.yml` (sechs Jobs nach dem Block `e2e-kind: fail-path`, `needs` von `report-regressions` ergänzen)

- [ ] **Step 1:** `wb repo start test osm extract nachtlauf`.
- [ ] **Step 2: Jobs ergänzen.** Alle Aufrufe mit `secrets: inherit` und `permissions: {contents: read, packages: write}`.
  - `test-osm-extract-download` (Happy Path mit Netz): `source_url: 'https://download.geofabrik.de/europe/monaco-{date}.osm.pbf'`, `data_date: '260101'`, `source_sha256: 2c0debd7676c0d0d80ec534251cb004a6797441d14512cb83d01fe1ad81363bf`, `bbox: '7.4210,43.7305,7.4250,43.7345'`, `artifact_name: selftest-${{ github.run_id }}/osm-extract-download`.
    `assert-osm-extract-download` (`if: always()`): `result == success`, `digest` nicht leer, `data_timestamp == '2026-01-01T21:21:30Z'`, `nodes` und `ways` größer 0 (die Zählwerte aus dem vollen Monaco-Stand sind für diese Bbox nicht gemessen, deshalb hier kein fester Wert); danach das Paket entfernen (`if: always()`).
  - `test-osm-extract-checksum-fail`: Aufruf wie `test-osm-extract` in Task 6, aber `source_sha256` = 64 Nullen und `artifact_name: selftest-${{ github.run_id }}/osm-extract-checksum`. `assert-osm-extract-checksum-fail`: `result` muss `failure` sein (Muster `failure-paths-nightly.yml:1079-1092`).
  - `test-osm-extract-empty-fail`: Aufruf wie in Task 6, aber `bbox: '7.5000,43.6000,7.5100,43.6100'` (offenes Meer; gemessen 0 Knoten, 0 Wege) und `artifact_name: selftest-${{ github.run_id }}/osm-extract-empty`. `assert-osm-extract-empty-fail`: `result` muss `failure` sein; zusätzlich darf das Paket nicht existieren (`gh api` auf das Paket endet mit HTTP 404 – jeder andere Fehler lässt den Assert-Job scheitern).
- [ ] **Step 3:** Die drei `assert-…`-Jobs in `report-regressions.needs` eintragen (der Bericht wertet `toJson(needs)` generisch aus); `bash tests/conventions/check-summary-coverage.sh`, `python3 tests/conventions/check-reusable-permissions.py`, actionlint, yamllint grün.
- [ ] **Step 4:** Commit `test(osm-extract): Nachtlauf mit Geofabrik-Download und Fehlerpfaden`; `wb repo push`, PR, Opus-Review, `pr-waechter`. Der nächste nächtliche Lauf ist die Abnahme und liefert die bisher nicht gemessene Laufzeit auf `ubuntu-latest`; ein manueller Start per `workflow_dispatch` ist Soennes Entscheidung.

Kein Job in `nightly-runner-parity.yml`: das Atom läuft nicht auf dem self-hosted Pool.

---

## Übergabe an den Generator (M2c) – kein Task in diesem Plan

**Was der Katalog liefert:** ein privates OCI-Artefakt mit genau einer Datei `ausschnitt.osm.pbf`; Bbox und `osmosis_replication_timestamp` stehen im PBF-Header und als Annotation. Wie ADR 0019 es vorsieht, entstehen OSRM- und Overpass-Daten erst beim Start auf der jeweiligen Architektur.

**Aufrufer** `.github/workflows/osm-ausschnitt.yml` im Generator: `workflow_dispatch` und ein `schedule`; ein Job mit `uses: serverkraken/reusable-workflows/.github/workflows/osm-extract.yml@v4`, `secrets: inherit`, `permissions: {contents: read, packages: write}` und

- `source_url: 'https://download.geofabrik.de/europe/germany/nordrhein-westfalen-{date}.osm.pbf'`
- `bbox: '6.6610,50.9059,6.6896,50.9240'` – Mittelpunkt der Aufnahme Kerpen-Sindorf (50.914927, 6.675298; `cmd/record/main.go:45-46`) ± 1 km, also rund 2,0 × 2,0 km; der größte Preset-Radius ist 450 m, es bleiben 550 m Rand für das OSRM-Snapping. Gemessen: 303 KB, 24 808 Knoten, 5 237 Wege.
- `artifact_name: strassenfuchs-map-station-generator/osm-kerpen-sindorf`
- `data_date` leer = Jahresstand des laufenden Jahres; für 2026 `260101` (sha256 der Quelle `0b3590ce6a6339d6ee1e3ef3030829771fc965c76049d6a9f31c5ca74a715696`, als `source_sha256` pinnbar). Ein wiederholter Lauf mit gleichem Eingang ergibt denselben Digest; ein Cron ist damit ein Nachweis, dass sich der Stand nachbauen lässt, und bringt erst im neuen Jahr einen neuen Tag. Am 1. Januar selbst liegt der neue Jahresstand noch nicht bereit (das Atom meldet dann „source not found“); den Cron also nicht auf die ersten Januartage legen.

**Pin im Generator:** eine Zeile `ghcr.io/serverkraken/strassenfuchs-map-station-generator/osm-kerpen-sindorf:<YYMMDD>@sha256:<digest>` mit `# renovate: datasource=docker depName=…` darüber; die Tags sind Datumswerte, die Renovate-Regel braucht `versioning=regex:^(?<major>\d{2})(?<minor>\d{2})(?<patch>\d{2})$`.

**Holen:** `oras pull <ref>@<digest>` (oras als mise-Tool, ADR 0014; Anmeldung an ghcr nötig, das Paket ist privat).

**OSRM lokal bauen und starten** (Profil `foot`, MLD wie study; Image wie study `ghcr.io/project-osrm/osrm-backend:v26.4.0@sha256:d01fa0c7b74cea5ef89565222840e66c7359e0db1d8a2ff59eb62dec1dc6858e`, öffentlich, `linux/amd64` und `linux/arm64` an der Registry geprüft):

```sh
osrm-extract -p /opt/foot.lua /data/ausschnitt.osm.pbf
osrm-partition /data/ausschnitt.osrm
osrm-customize /data/ausschnitt.osrm
osrm-routed --algorithm mld /data/ausschnitt.osrm      # Port 5000
```

Gemessen für den Sindorf-Ausschnitt: zusammen 1,2 s auf arm64 nativ (5 s amd64 emuliert), Spitze 47 MiB (92 MiB emuliert), 988 KB Daten. Die Daten sind nie bitgleich (`.partition` wechselt auch mit `--threads 1`), die Route ist auf beiden Architekturen dieselbe (Probe: 2 314,9 m / 1 666,7 s). Mit `car.lua` wären es 616 KB, aber ohne Fußwege – der Generator fragt `foot` an (`internal/adapter/osrm/client.go:123,149`).

**Overpass lokal bauen und starten** (Image wie study `ghcr.io/serverkraken/openstreetmap-overpass:v0.1.0@sha256:a49865d9fd605e9577da69b2a74dff92349b28493d17fb611017d7d5fed6b128`, privat, beide Architekturen an der Registry geprüft; eigenes Image, von der 14-Tage-Regel ausgenommen). Import ohne `--meta`, mit `--version`:

```bash
TS=$(osmium fileinfo -g header.option.osmosis_replication_timestamp /in/ausschnitt.osm.pbf)
mkdir -p /db/db/rules
osmium cat /in/ausschnitt.osm.pbf -f osm -o - \
  | /app/bin/update_database --version="$TS" --flush-size=4 --db-dir=/db/db
cp /app/etc/rules/areas.osm3s /db/db/rules/areas.osm3s
chown -R overpass:overpass /db
# Dienst: OVERPASS_MODE=run OVERPASS_USE_AREAS=false OVERPASS_ALLOW_DUPLICATE_QUERIES=yes /app/docker-entrypoint.sh   (Port 80)
```

Gemessen: Import 9–10 s auf arm64 (14 s amd64 emuliert), Spitze 215–218 MiB inklusive Cache, läuft unter einem 400-MiB-Limit; die DB ist 220 MB groß (ID-indizierte `nodes.map`/`ways.map`, gepackt nur 0,8 MB) und muss **beschreibbar** liegen, weil der Dispatcher dort seinen Socket anlegt. Der Dienst ist nach 1 s bereit und braucht rund 30 MB. Die Abfrage des Generators für den größten Preset-Radius (450 m) liefert 181 Wege und 1 045 Knoten; `osm3s.timestamp_osm_base` ist der mit `--version` gesetzte Datenstand (ohne `--version` bleibt er leer, der Generator liest ihn als `Stand`). Ohne `--meta` ist die DB über Läufe bitgleich; mit `--meta` wechselt `user_data.bin`, und die Abfrage (`out body`) braucht keine Metadaten.

**Für M5b (kind im dind-Sidecar):** OSRM-Bau und Overpass-Import passen mit 47 bzw. rund 218 MiB neben den Docker-Daemon in die 768 MiB; nur der Schnitt selbst passt dort nicht, und der steckt bereits im Artefakt.

**Aufbewahrung:** Das Paket `osm-kerpen-sindorf` gehört nicht in den `cleanup-images`-Aufruf des Generators.

**ADR 0019** bleibt unverändert gültig (nur PBF im Artefakt, `osmium` aus dem Overpass-Image, `foot`, MLD). Die Abnahme laut Handoff („`mise run kartendienste` startet OSRM und Overpass per `podman kube play` aus dem Artefakt auf arm64 und amd64“) bleibt Aufgabe von M2c.

---

## Entscheidungen (Soenne/Controller, 2026-12-05)

Verbindlich, Soenne:

1. **Nur die PBF im Artefakt**, wie ADR 0019. Kein OSRM- und kein Overpass-Layer im Atom. Der Selbsttest prüft die PBF (`osmium fileinfo`, Bbox, Knoten) sowie Push und Digest. Wie der Generator daraus lokal OSRM und Overpass baut, steht nur in der Übergabe.
2. **Runner:** `ubuntu-latest` ist der Standard dieses Atoms und als Eingabe überschreibbar. Die Abweichung von der Katalog-Konvention wird im Kopfkommentar des Atoms und in `docs/operations.md` begründet (osmium braucht rund 2 GiB, dind-Sidecar 768 MiB).
3. **Eigene Images** (`ghcr.io/serverkraken/*`) sind von der 14-Tage-Regel ausgenommen und per Digest gepinnt; festgehalten in `CONTRIBUTING.md` (Task 5).
4. **Paketrechte** prüft der Controller per `gh api`; der Plan listet nur die nötigen Zugriffe (Hinweis 2 oben).

Controller:

5. Profil für die Übergabe: `foot`.
6. Overpass-Import in der Übergabe: ohne `--meta`, mit `--version`.
7. Tag `YYMMDD`; Standard ist der Jahresstand `YY0101`.
8. PR-Selbsttest ohne externen Download: kleiner eingecheckter PBF-Ausschnitt als Fixture, ODbL-Lizenz und Attribution im Repo vermerkt; echter Geofabrik-Download nur im nächtlichen Lauf.

Was gegenüber dem ersten Entwurf entfällt: die Skripte für Dienstprüfung (`verify`) und Registry-Abfrage (`lookup`), die Layer und Medientypen für OSRM und Overpass, die Eingaben `osrm_profile`, `osrm_image`, `overpass_image`, die Ausgabe `changed`, der Fingerabdruck samt Annotations zu Images und Architektur, die tar-Archive, der Monaco-Download in der PR-CI. Neu sind `source_path`, `osmium_image`, die Ausgaben `nodes` und `ways`, die Fixture und der Abschnitt `Image Pinning`.

---

## Self-Review

1. **Abdeckung.** Entscheidung 1: Layout mit einem Layer (Entwurf), Push eines Layers und Test „kein zweites Layer-Argument“ (Task 4), Prüfung von Bbox, Knoten, Wegen, Zeitstempel an der gezogenen PBF (Task 6), Bau-Anleitung mit Messwerten nur in der Übergabe. Entscheidung 2: Standard im Vertrag, Begründung im Atom-Kommentar und in `operations.md` §12 (Task 5), Exit-137-Meldung (Task 3). Entscheidung 3: `CONTRIBUTING.md` (Task 5), Global Constraints. Entscheidung 4: Hinweis 2. Entscheidungen 5 und 6: Übergabe. Entscheidung 7: `data_date`-Standard und Test in Task 1. Entscheidung 8: Fixture mit README (Task 6), Download nur in Task 7, Regel in den Global Constraints. Übrige Anforderungen des Auftrags: Eingaben URL und Datum, Bbox, Zielname, Image-Pins (Vertrag, Task 1); privat (Task 4, Task 6); Digest als Ausgabe (Task 4, 5); Multi-Arch der Images (an der Registry geprüft); Reproduzierbarkeit (Annotations ohne Laufdaten, Test „gleicher Digest in zwei Läufen“ in Task 6); Release-Vorgehen und Worktrees (Global Constraints, Task 6 Schritt 8).
2. **Schritte.** Jeder Test nennt Eingabe, Status und Meldung; jeder Skript-Schritt die gemessenen Befehle. Fund beim Durchgehen: Task 5 Schritt 5 behauptete zunächst, alle Gates seien grün – der Happy-Path-Aufrufer kommt aber erst mit Task 6; der Schritt sagt das jetzt. Zweiter Fund: der Nachtlauf mit dem vollen Monaco-Stand hat für die Selbsttest-Bbox keine gemessenen Zählwerte; Task 7 prüft dort deshalb „größer 0“ statt fester Zahlen und sagt, warum.
3. **Namen und Typen.** `plan.sh` liefert `date`, `tag`, `url`, `source_label`, `image`; `fetch.sh` verbraucht `URL`, `SOURCE_PATH` und liefert `source_sha256`, `data_timestamp`; `build.sh` verbraucht `DATA_TIMESTAMP` und liefert `nodes`, `ways`, `pbf_bytes`, `pbf_sha256`; `publish.sh` verbraucht `IMAGE`, `TAG`, `SOURCE_LABEL`, `SOURCE_SHA256`, `DATA_TIMESTAMP`, `BBOX` und liefert `digest`. Das Atom führt `image`, `tag`, `data_timestamp`, `nodes`, `ways`, `digest` als Ausgaben; Task 6 und 7 lesen genau diese. Eingabename durchgehend `osmium_image` (nicht mehr `overpass_image`). Neun Annotation-Schlüssel im Entwurf, neun in Task 4.
4. **Review Focus.** Alle fünf Punkte haben einen benannten Test in Task 1, 2, 3 oder 4.
5. **Proportion.** Wörtliche Befehle stehen nur dort, wo sie gemessen wurden (Task 3, Fixture-Rezept, Übergabe) oder sich nicht aus Signatur und Test ergeben (Renovate-Muster); Skriptrümpfe schreibt der Umsetzer.
6. **Verbleibende Abweichungen von Katalog-Konventionen:** Standard-Runner GitHub-hosted (entschieden und dokumentiert), neue Marker-Form für Images (per Gate abgesichert), ein Happy-Path-Job in `failure-paths-nightly.yml` (offene Frage 3), eine Binärdatei unter fremder Lizenz in `tests/fixtures` (README mit ODbL-Vermerk). Der Katalog hat kein `docs/adr/`; dieser Plan legt keines an.

## Nachtrag des Controllers (2026-12-05, verbindlich)

- **Paketrechte:** `ghcr.io/serverkraken/openstreetmap-overpass` ist **öffentlich**, geprüft per `gh api /orgs/serverkraken/packages/container/openstreetmap-overpass`: `visibility=public`. Für `osmium` aus diesem Image braucht es keine Actions-Zugriffsrechte; der Abschnitt dazu entfällt. Nötig bleibt nur der Lesezugriff des Generator-Repos auf das **neue, private** OSM-Artefakt. Das richtet Soenne nach dem ersten Push in den Package-Settings ein; der Controller nennt dann den genauen Paketnamen.
- **Nachtlauf:** Der Happy-Path-Download-Job kommt in die bestehende `failure-paths-nightly.yml`, wie empfohlen.

## Korrekturen aus dem Plan-Review (Opus, 2026-12-05; verbindlich, gehen allem oben vor)

1. **Sichtbarkeit (Blocker):** `publish.sh` liest `gh api "repos/$REPO" --jq .private`.
   - Ist das Repo privat, muss das Paket privat sein; sonst Abbruch mit `package <name> is public, expected private`.
   - Ist das Repo öffentlich (wie der Katalog selbst), gibt es nur `::notice::package inherits public visibility`.
   - Task 6 heißt „Assert the package visibility“ und erwartet im Katalog `public`.
   - Neuer bats-Test `public repository allows a public package`.
   - Das echte Artefakt baut das private Generator-Repo; es erbt dessen Sichtbarkeit und ist privat.
2. **Prüfsumme auch für Dateien aus dem Repo (Blocker):** Task 2 bekommt den Test `source_sha256 mismatch fails for a repository file too`. Aufbau: `URL=''`, `SOURCE_PATH` zeigt auf die Testdatei, als Prüfsumme 64 Nullen. Erwartet werden Status 1 und `sha256 mismatch`.
3. **Größenlimit:** Der Download bekommt `--max-filesize 4294967296`, dazu der Test `oversized source fails` (der curl-Stub endet mit Exit 63).
4. **oras ohne root:** Der Unterbefehl läuft ohne vorangestelltes `oras` (`… "$ORAS_IMAGE" push …`). Jedes `docker run` (osmium und oras, auch in `assert-artifact.sh`) bekommt `--user "$(id -u):$(id -g)"`. Der chown-Schritt in Task 3 und sein Test entfallen.
5. **Token:** Der Schritt `ghcr-login` entfällt, weil das Overpass-Image öffentlich ist. oras bekommt das Token nur über stdin. Der Checkout des Aufrufers läuft mit `persist-credentials: false`.
6. **Plattform:** `test-osm-extract-again` läuft mit `runs_on: '["ubuntu-24.04-arm"]'`. Der gleiche Digest belegt dann die Bitgleichheit zwischen amd64 und arm64.
7. **plan.sh:** Neue Tests `rejects a symlinked source_path` (ein Symlink oder ein `realpath` außerhalb von `$PWD` führt zum Abbruch) und `rejects malformed source_sha256` (Muster `^([0-9a-f]{64})?$`). `plan.sh` bekommt `SOURCE_SHA256` als Eingabe.
8. **Annotationen:** `docs/contracts.md` erklärt in einem Satz, warum keine Image-Digests in den Annotationen stehen: Ein Renovate-Bump soll den Digest nicht ändern, und die osmium-Version steht im Header des PBF.
9. **Übergabe an M2c:**
   - Das Paket verknüpft sich über die `source`-Annotation mit dem Generator-Repo. Der Lesezugriff wird nach dem ersten Push geprüft und nur eingerichtet, wenn er fehlt.
   - Renovate braucht im Generator `hostRules` für das private ghcr-Paket.
   - Die PBF kommt lokal nach `oras pull` per `hostPath` in den Pod. In kind (M5b) geht es per ConfigMap mit `binaryData` (303 KB) oder per Init-Container mit oras und imagePullSecret.
