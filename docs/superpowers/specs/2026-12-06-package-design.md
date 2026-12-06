# Spec: Katalog-Atom `package.yml` (Paket-Workflow)

Zweck: Der Katalog bekommt ein Atom, das aus einem Spiel-Repo zwei Images baut (Spiel- und Adapter-Image), beide per Digest in einer `package.yaml` pinnt, das Manifest als OCI-Artefakt veröffentlicht und alle drei Digests selbst signiert. Die Signatur geht entweder keyless (nur öffentliche Repos) oder mit einem SOPS-verschlüsselten Schlüssel (private Repos). Maßgeblich für Herkunft und Absicht ist Kern-ADR-0123; dieses Dokument beschreibt nur den Katalog-Teil.

Ein Lauf ist an einen Versions-Tag `vX.Y.Z` gebunden. Das Atom ist zugleich der Wächter: Es verweigert Läufe, deren Sichtbarkeit, Modus und Token-Zustand nicht zusammenpassen, bevor gebaut wird.

## Entscheidungen (Soenne, 2026-12-06)

Freigegeben wie empfohlen; die Entscheidungen sind im Design so umgesetzt:

- **Testrepo:** ein öffentliches Testrepo mit Spiel `pakettest`. Ein privater Schlüssel-Lauf läuft in einem eigenen privaten Repo `arena-pakettest-privat`, danach wird es archiviert.
- **Rechte von `docker-build.yml`:** zwei Stufen (siehe unten), damit kein Aufrufer breite Workflow-Rechte geerbt bleibt.
- **Tag-Ruleset** `release-tags` nur in Repos mit `workflows.package`.
- **Aufräumen:** Signatur-Fallback-Tags bleiben, solange ihr Subjekt existiert.
- **Skript-Herkunft:** die Skripte kommen vom selben Commit wie der aufgerufene Workflow, nie von einem beweglichen Major-Tag (`v4`).
- **Schlüssel ohne cosign-Passwort:** geschützt nur durch SOPS mit einem age-Schlüssel im Repo-Secret; cosign liest ihn aus der Umgebung.
- **Aufruferzeile `package.yml@vX.Y.Z`:** Renovate hebt sie auf den nächsten vollen Tag, ohne Automerge.

## Vertrag des Atoms `package.yml`

| Art | Name | Typ | Pflicht | Standard | Bedeutung |
|---|---|---|---|---|---|
| input | `game` | string | ja | – | entspricht `identity.game` im Manifest |
| input | `signing` | string | ja | – | `keyless` oder `key`, kein Standard |
| input | `tag` | string | nein | `''` | leer = `github.ref_name` |
| input | `manifest` | string | nein | `package.yaml` | Manifest im aufrufenden Repo |
| input | `image_prefix` | string | nein | `''` | leer = `github.repository`, klein geschrieben |
| input | `game_dockerfile` | string | ja | – | Dockerfile des Spiel-Images |
| input | `game_context` | string | nein | `.` | Build-Kontext des Spiel-Images |
| input | `adapter_dockerfile` | string | ja | – | Dockerfile des Adapter-Images |
| input | `adapter_context` | string | nein | `.` | Build-Kontext des Adapter-Images |
| input | `adapter_build_secret_repos` | string | nein | `''` | Modulzugang der Build-Secrets, durchgereicht |
| input | `platforms` | string | nein | `linux/amd64,linux/arm64` | an `docker-build.yml` durchgereicht |
| input | `sbom` | boolean | nein | `true` | an `docker-build.yml` durchgereicht |
| input | `key_file` | string | nein | `.cosign/cosign.key.sops` | nur bei `signing: key` |
| input | `runs_on`, `runs_on_amd64`, `runs_on_arm64`, `runs_on_merge` | string | nein | wie `docker-build.yml` | JSON-Arrays der Runner-Labels, durchgereicht |
| secret | `release_please_app_client_id`, `release_please_app_private_key` | – | ja | – | App-Token für den Katalog-Checkout |
| secret | `sops_age_key` | – | nein | – | nur bei `signing: key` nötig; fehlt er, bricht `sign-key` mit Meldung ab |
| secret | `dockerhub_username`, `dockerhub_token` | – | nein | – | wie `docker-build.yml` |
| output | `package_ref` | string | – | – | `ghcr.io/<prefix>/package:<tag>` |
| output | `package_digest` | string | – | – | `sha256:…` des Paket-Manifests |
| output | `game_image`, `adapter_image` | string | – | – | `ref@sha256:…` mit Index-Digest |
| output | `signing` | string | – | – | der verwendete Modus |

`env: PACKAGE_API: 1` gilt auf Workflow-Ebene (siehe „Skript-Schnittstelle“).

## Jobfolge und Rechte

```
guard ─► plan ─► build-game ∥ build-adapter ─► publish ─► sign-keyless | sign-key ─► summary
```

- **Kein Rechteblock auf Workflow-Ebene.** Blocklos (erben die Rechte des Aufrufers) sind nur `guard` und `sign-keyless`. Alle anderen Jobs tragen einen eigenen Block ohne `id-token`.
- `plan`, `summary`: `contents: read`.
- `build-game`, `build-adapter`: `contents: read`, `packages: write`, `pull-requests: write`.
- `publish`, `sign-key`: `contents: read`, `packages: write`.
- Begründung für den Verzicht auf Workflow-Rechte: Ein privater Aufrufer ohne `id-token: write` würde sonst mit `startup_failure` abbrechen (Strict-Intersection-Regel für Rechte geschachtelter Workflows). Deshalb trägt das Atom die Rechte jeweils im Job.

### Wächter

Das OIDC-Token existiert nur in Jobs, deren wirksame Rechte `id-token: write` enthalten. Darum prüft der blocklose Job `guard` als ersten Job Sichtbarkeit, Modus und Token-Zustand des Aufrufers, bevor irgendetwas gebaut wird. `guard` checkt kein Aufrufer-Repo aus.

Die Wahrheitstabelle von `scripts/package-guard.sh` (erste zutreffende Zeile gilt; fail-closed bei unbekannter Sichtbarkeit):

| Bedingung | Ergebnis |
|---|---|
| `PACKAGE_API` ≠ `1` | Abbruch |
| `MODE` nicht `keyless`/`key`, oder `CHECK_TOKEN` nicht `0`/`1` | Abbruch |
| (`VISIBILITY`, `PRIVATE`) nicht `(public,false)`, `(private,true)` oder `(internal,true)` | Abbruch |
| `keyless` und Sichtbarkeit nicht `public` | Abbruch: keyless nur für öffentliche Repos |
| `keyless`, `CHECK_TOKEN=1`, kein Token-URL | Abbruch: Aufrufer gewährt kein `id-token: write` |
| `key`, `CHECK_TOKEN=1`, privates Repo, Token-URL vorhanden | Abbruch: private Repos gewähren kein `id-token: write` |
| sonst | ok |

`plan` und `sign-key` prüfen Sichtbarkeit und Modus ohne Token (`CHECK_TOKEN=0`). `sign-keyless` prüft Sichtbarkeit und Token noch einmal direkt vor cosign. Der Grund für die Wiederholung: Ein privates Repo darf nie keyless signiert werden, weil der Repo-Name sonst im öffentlichen Rekor-Log stünde.

## Skript-Herkunft und Skript-Schnittstelle

Die Logik liegt in Skripten mit bats-Tests (Katalog-Konvention):

- `scripts/package-guard.sh`
- `scripts/package-manifest.sh` (Modi `check` und `fill`)
- `scripts/package-publish.sh`
- `scripts/package-sign.sh`

**Herkunft:** Die Skripte kommen vom selben Commit wie der aufgerufene `package.yml`, nie von einem beweglichen Tag. Der Inline-Schritt `catalog-ref` in `guard` bestimmt diesen Commit und gibt ihn als `catalog_sha` aus. Jeder Job checkt den Katalog genau dort aus und bricht ab, wenn `git -C .catalog rev-parse HEAD` davon abweicht. `sign-keyless` gleicht zusätzlich den OIDC-Claim `job_workflow_sha` mit `catalog_sha` ab, bevor cosign läuft.

**Offen:** Ob der Runner den Commit des aufgerufenen Workflows liefert, ist noch nicht belegt. Die Kandidaten in Reihenfolge: (a) ein Kontextwert des Workflows (`job.workflow_sha`); (b) der Ref aus der Aufruferdatei, genau eine `uses:`-Zeile mit vollem Tag, zu seinem Commit aufgelöst. Lässt sich keiner belegen, gilt der Fallback: Die Skripte wandern inline in `package.yml`, und bats prüft die `run`-Rümpfe aus der YAML. Der Mechanismus wird vor der Implementierung von `package.yml` mit einem Gegentest belegt.

**Skript-Schnittstelle:** Jedes Skript verlangt `PACKAGE_API=1` und bricht ab, wenn die Variable fehlt oder ungleich `1` ist. Eine inkompatible Schnittstelle zwischen Workflow und Skripten fällt damit laut auf, statt still falsch zu laufen.

## Manifest, Images und Artefakt

- **Image-Pfade:** `ghcr.io/<image_prefix>/game`, `…/adapter`, `…/package`. Das Spiel- und das Adapter-Image werden über `docker-build.yml` mit `sign: false` und `attest: false` gebaut; signiert wird erst im Atom.
- **`package.yaml`:** genau zwei Einträge, `server` (Rolle `server`, Spiel-Image) und `adapter` (Rolle `adapter`). Weitere Images sind in dieser Version nicht erlaubt. `identity.game` entspricht der Eingabe `game`, `identity.version` dem Tag ohne `v`.
- **`check`** prüft den Tag gegen `^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$`, Spiel, Version, Namen, Rollen und Präfix. Jede Verletzung ist ein `::error::` mit rc=1.
- **`fill`** ruft zuerst `check`, ersetzt dann die beiden Platzhalter durch die Digests und prüft, dass kein Platzhalter bleibt und jeder Digest genau einmal vorkommt.
- **Artefakt:** OCI-Image-Manifest mit `artifactType` `application/vnd.serverkraken.arena.package.v1`, genau ein Layer `application/vnd.serverkraken.arena.manifest.v1+yaml` (Datei `package.yaml`). Tag = Release-Tag. Annotation `org.opencontainers.image.source=https://github.com/<repo>`. Die Sichtbarkeit des Pakets folgt der des Repos.
- **Signatur:** cosign v3.1.4 `sign`, je Digest (Spiel, Adapter, Paket) ein Referrer mit `artifactType` `application/vnd.dev.sigstore.bundle.v0.3+json`. Die Signatur geht auf den Index-Digest, nie `--recursive`.
  - **keyless:** zusätzlich Tlog-Eintrag; Zertifikat mit SAN `https://github.com/serverkraken/reusable-workflows/.github/workflows/package.yml@refs/tags/vX.Y.Z`.
  - **key:** ohne Rekor, mit `--signing-config configs/sigstore/signing-config-key.json`. Die Signing-Config enthält nur einen TSA-Dienst und keinen Rekor. Der Schlüssel wird mit SOPS entschlüsselt, nur in eine Shell-Variable gelesen, mit `--key env://COSIGN_PRIVATE_KEY` verwendet und danach gelöscht. Es entsteht keine Schlüsseldatei.
- **Bundle-Nachweis:** nach dem Signieren findet `oras discover` je Subjekt mindestens ein Bundle. Fehlt eines, bricht das Skript ab, weil ein `NoBundle` nicht rückgängig zu machen ist.

## Jobs im Einzelnen

- **`guard`** (blocklos): Runs-on-Wächter, Inline-Schritt `catalog-ref`, Katalog-Checkout an `catalog_sha` über das App-Token (ohne Marker `catalog-major-ref`), `package-guard.sh` mit `CHECK_TOKEN=1`. Ausgabe `catalog_sha`.
- **`plan`:** Checkout des Aufrufers, Katalog an `catalog_sha` mit Prüfung, `package-guard.sh` mit `CHECK_TOKEN=0`, `package-manifest.sh check`. Ausgaben `tag`, `prefix`, `version`.
- **`build-game`, `build-adapter`:** `docker-build.yml` mit `image_name: <prefix>/game|adapter`.
- **`publish`:** `package-manifest.sh fill`, dann `package-publish.sh`.
- **`sign-keyless`** (blocklos, nur bei `signing: keyless`): GHCR-Login, cosign-Installer, `package-sign.sh` mit `CHECK_TOKEN=1` und `CATALOG_SHA`.
- **`sign-key`** (nur bei `signing: key`): wie `sign-keyless`, aber `CHECK_TOKEN=0`; ohne `sops_age_key` bricht er mit Meldung ab.
- **`summary`** (`if: always()`): Pflichtblock in `$GITHUB_STEP_SUMMARY` mit den drei Pins, dem Modus, dem erwarteten SAN und einem Schnipsel für eine `PackageVersion`. Bei Ereignis ≠ `push` oder Ref ohne `refs/tags/v*.*.*` steht ein Hinweis, dass serverkraken-public diesen Lauf nicht akzeptiert. Die Pins sind maßgeblich; ein Wiederholungslauf desselben Tags erzeugt einen neuen Paket-Digest.

Concurrency: Gruppe aus Repo und Tag. In Self-CI des Katalogs kommt die `run_id` dazu, damit parallele Katalog-PRs mit festem Fixture-Tag sich nicht verdrängen.

## `docker-build.yml`: zwei Stufen

`docker-build.yml` trägt heute einen Workflow-Block mit `id-token: write`, den jeder Aufrufer erbt. Das wird in zwei Schritten geändert:

- **Stufe A (Release A):** Alle vom Katalog kontrollierten Aufrufer (`release.yml`, `docker-build-multi.yml`, `integration.yml`, `failure-paths-nightly.yml`, Vorlage `release.yml.tmpl`) bekommen einen Jobblock mit den heutigen Rechten. Das Gate `check-reusable-permissions.py` verlangt künftig:
  - (R1) Der Bedarf des Aufgerufenen ist die Vereinigung aus Workflow-Block und allen Jobblöcken.
  - (R2) Ein Job mit `uses: …/docker-build.yml` ohne `permissions:` ist ein Fehler.
  - (R3) Ohne literal `sign: false` und `attest: false` muss der Block `id-token: write` enthalten.
  - Einzige Ausnahme: die Kommentarzeile `# gate: expects-missing-id-token` über einem Job, und nur in `failure-paths-nightly.yml`.
- **Stufe B (Release B):** Der Workflow-Block fällt weg. `version` und `build` bekommen Blöcke ohne `id-token`. Signieren, Attestieren und bewegliche Tags wandern in den blocklosen Job `sign` (Katalog-Checkout, GHCR-Login, cosign; kein Checkout des Adopter-Repos, keine SBOM). Der blocklose Job `id-token-check` läuft immer vor `merge` und bricht bei `sign`/`attest` ohne Token ab, bevor ein Versions-Tag entsteht. `merge` erzeugt Versions-Tag und SBOM und gibt `source_sha` aus, damit `sign` denselben Commit signiert.

Restrisiko bis Release B: Ein handgeschriebener Aufrufer ohne Jobblock bekommt in `sign` und `id-token-check` die breiten Rechte seines Workflows. Das Tor KS2 (Abschnitt „Onboarding“ unten) listet vor Release B alle Fundstellen und verlangt, dass jede Stelle einen Block trägt oder namentlich ausgenommen ist.

## Aufräumen (`cleanup-images.yml`)

Ein Tag `sha256-<hex>` (mit oder ohne `.sig`, `.att`, `.sbom`) bleibt, solange es in der Paketliste eine Version mit `name == sha256:<hex>` gibt. Die Fallback-Tags werden erst nach den übrigen IDs berechnet. Die Altersgrenze `prerelease_age_days` gilt auch für ein Fallback-Tag ohne Subjekt; ein junger Tag bleibt. Paket-Repos bekommen gar keinen Cleanup, weil ihre Images gepinnt sind und ein gelöschtes Bundle endgültig fehlt.

## Onboarding

- **`workflows.package`** im Manifest (`.github/onboard.yml`): `game`, `signing`, optional `manifest`, `platforms`, `adapter_build_secret_repos`, `key_file` (Pflicht genau bei `signing: key`) und `images.game`/`images.adapter` mit `dockerfile` und `context`.
- Repo mit `workflows.package` ist **eine** Wurzelkomponente (`path: .`, `release_please_type: simple`). Paket-Dockerfiles stehen in keiner anderen Komponente. Zusammen mit mehr als einer Komponente ist das ein Parserfehler.
- Die Vorlage `package.yml.tmpl` rendert einen Job `package`, der `uses: serverkraken/reusable-workflows/.github/workflows/package.yml@<rendered_against>` aufruft. Das Rendern scheitert, wenn der Wert nicht `^v\d+\.\d+\.\d+$` ist. Kein SHA, kein `@v4`: Das SAN trägt diesen Ref.
- **Besitz der Aufruferzeile:** Renovate hebt `package.yml@vX.Y.Z` auf den jeweils nächsten vollen Tag (Regel im Org-Preset, ohne Automerge). Der Drift-Vergleich maskiert den Tag auf beiden Seiten (`@vX.Y.Z`) und ignoriert nur diese `uses:`-Zeile. Andere Änderungen in derselben Datei, etwa an `permissions:`, bleiben sichtbar.
- Das Paket-Repo bekommt die `release-please-config.json` mit `extra-files` für das Manifest. Ein reines Paket-Repo rendert kein `cleanup.yml`.
- Bash-Onboarding sagt bei `workflows.package` laut ab; die Go-Engine übernimmt.

## Tag-Ruleset `release-tags`

Beim Onboarding legt die Go-Engine in Repos mit `workflows.package` ein Ruleset `release-tags` an: Ziel `tag`, Muster `refs/tags/v*.*.*`, Regeln `deletion`, `update`, `non_fast_forward`, keine Umgehung (`bypass_actors: []`). Der Abgleich ist idempotent; ein Drift wird korrigiert, ein gleicher Stand bleibt unangetastet. Im Katalog selbst wird das Ruleset manuell gesetzt, bevor Release B erscheint.

## Tests

- **bats** je Skript: Wahrheitstabelle des Wächters, Manifest-Regeln, Publish-Selbstprüfung, Signatur-Ablauf mit gestubbten `cosign`/`docker`/`oras`/`gh`/`curl`. Der Schlüssel darf nie in der Ausgabe stehen, und nach dem Lauf entsteht keine Datei.
- **catalog-ref:** Fälle für vollen Tag, lokalen Self-CI-Aufruf, Branch- und SHA-Ref, `@v4`, zwei Aufrufe in einer Datei.
- **Go:** Parser, Komponentenerkennung, Renderer, Drift mit Tag-Maske, Ruleset-Abgleich. Golden-Dateien unter `tests/fixtures/onboard/arena-package/`.
- **Integration (Katalog-CI):** `test-package-keyless` mit `id-token` und `test-package-key` ohne `id-token`. Beide prüfen Bundles und Signaturen. `test-docker-build-no-id-token` belegt Stufe B.
- **Fehlerpfade (nightly):** Versionsfehler, keyless ohne `id-token` (muss in `guard` abbrechen), Ref ohne vollen Tag, Signieren ohne `id-token` in `docker-build`.
- **Herkunft:** Der Gegentest, der den Skript-Mechanismus belegt, ist Teil der Implementierung, nicht dieses Dokuments.

## Offene Punkte

- Mechanismus für den Katalog-Ref (siehe „Skript-Herkunft“): nicht belegt, Fallback vorgesehen.
- Tor KS2 vor Release B: Liste aller `docker-build.yml`-Aufrufe ohne Jobblock im Org-Bestand.
- Renovate-Regel im Org-Preset für die Aufruferzeile.
