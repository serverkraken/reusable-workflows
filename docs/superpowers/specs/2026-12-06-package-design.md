# Spec: Katalog-Atom `package.yml` (Paket-Workflow)

Zweck: Der Katalog bekommt ein Atom, das aus einem Spiel-Repo zwei Images baut (Spiel- und Adapter-Image), beide per Digest in einer `package.yaml` pinnt, das Manifest als OCI-Artefakt veröffentlicht und alle drei Digests selbst signiert. Die Signatur geht entweder keyless (nur öffentliche Repos) oder mit einem SOPS-verschlüsselten Schlüssel (private Repos). Maßgeblich für Herkunft und Absicht ist Kern-ADR-0123; dieses Dokument beschreibt nur den Katalog-Teil.

Ein Lauf ist an einen Versions-Tag `vX.Y.Z` gebunden. Das Atom ist zugleich der Wächter: Es verweigert Läufe, deren Sichtbarkeit, Modus und Token-Zustand nicht zusammenpassen, bevor gebaut wird.

## Entscheidungen (Soenne, 2026-12-06)

Freigegeben wie empfohlen; so sind sie im Design umgesetzt:

- **Testrepo:** das öffentliche Testrepo `serverkraken/arena-pakettest` mit Spiel `pakettest`. Der Schlüssel-Lauf im privaten Bereich läuft in einem eigenen privaten Repo: ein korrekter Schlüssel-Lauf, zwei Negativläufe (keyless mit `id-token`; key mit `id-token`), danach archiviert.
- **Rechte von `docker-build.yml`:** zwei Stufen (siehe unten), damit kein blockloser Job die breiten Workflow-Rechte eines Aufrufers erbt.
- **Tag-Ruleset** `release-tags` nur in Repos mit `workflows.package`.
- **Aufräumen:** Signatur-Fallback-Tags bleiben, solange ihr Subjekt existiert.
- **Skript-Herkunft:** die Skripte kommen vom selben Commit wie der aufgerufene Workflow, nie von einem beweglichen Tag.
- **Schlüssel ohne cosign-Passwort:** geschützt nur durch SOPS mit einem age-Schlüssel im Repo-Secret; cosign liest ihn aus der Umgebung (`env://`), nie aus einer Datei.
- **Aufruferzeile `package.yml@vX.Y.Z`:** Renovate hebt sie auf den nächsten vollen Tag, nie SHA, ohne Automerge.
- **Major v5:** Release B als Major v5; v4-Aufrufer unberührt; Angehoben wird per Sweep-Drift-PR oder per Renovate-PR.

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
| input | `adapter_build_secret_repos` | string | nein | `''` | Modulzugang der Build-Secrets, an `docker-build.yml` durchgereicht |
| input | `platforms` | string | nein | `linux/amd64,linux/arm64` | an `docker-build.yml` durchgereicht |
| input | `sbom` | boolean | nein | `true` | an `docker-build.yml` durchgereicht |
| input | `key_file` | string | nein | `.cosign/cosign.key.sops` | nur bei `signing: key` |
| input | `runs_on` | string | nein | `'["self-hosted","Linux","low-performance"]'` | Runner der eigenen Jobs des Atoms (`guard`, `plan`, `publish`, `sign-*`, `summary`); wird nicht durchgereicht |
| input | `runs_on_amd64`, `runs_on_arm64`, `runs_on_merge` | string | nein | wie `docker-build.yml` | an beide Builds bzw. den Merge durchgereicht |
| secret | `release_please_app_client_id`, `release_please_app_private_key` | – | ja | – | App-Token für den Katalog-Checkout |
| secret | `sops_age_key` | – | nein | – | nur bei `signing: key` nötig; fehlt er, bricht `sign-key` mit Meldung ab |
| secret | `dockerhub_username`, `dockerhub_token` | – | nein | – | wie `docker-build.yml` |
| output | `package_ref` | string | – | – | Form legt die Implementierung im Vertrag (`docs/contracts.md`) fest |
| output | `package_digest` | string | – | – | `sha256:…` des Paket-Manifests |
| output | `game_image`, `adapter_image` | string | – | – | `ref@sha256:…` mit Index-Digest |
| output | `signing` | string | – | – | der verwendete Modus |

`env: PACKAGE_API: 1` gilt auf Workflow-Ebene (siehe „Skript-Schnittstelle“).

## Jobfolge und Rechte

```
guard ─► plan ─► build-game ∥ build-adapter ─► publish ─► sign-keyless | sign-key ─► summary
```

- **Kein Rechteblock auf Workflow-Ebene.** Blocklos, also mit den Rechten des Aufrufers, sind nur `guard` und `sign-keyless`. Alle anderen Jobs tragen einen eigenen Block ohne `id-token`. Der Grund für die Blocklosigkeit ist in beiden Fällen dokumentiert (Kommentar im Workflow).
- `plan`: `contents: read`, `packages: read` (Vorprüfung der Paket-Sichtbarkeit).
- `summary`: `contents: read`.
- `build-game`, `build-adapter`: `contents: read`, `packages: write`, `pull-requests: write`.
- `publish`, `sign-key`: `contents: read`, `packages: write`.
- Begründung für den Verzicht auf Workflow-Rechte: Ein privater Aufrufer ohne `id-token: write` würde sonst mit `startup_failure` abbrechen (Strict-Intersection-Regel für Rechte geschachtelter Workflows). Deshalb trägt das Atom die Rechte jeweils im Job.

### Wächter

Das OIDC-Token existiert nur in Jobs, deren wirksame Rechte `id-token: write` enthalten. Darum prüft der blocklose Job `guard` als ersten Job Sichtbarkeit, Modus und Token-Zustand des Aufrufers, bevor irgendetwas gebaut wird. `guard` checkt kein Aufrufer-Repo aus.

Die Wahrheitstabelle von `scripts/package-guard.sh` (erste zutreffende Zeile gilt; fail-closed bei unbekannter oder leerer Sichtbarkeit):

| Bedingung | Ergebnis |
|---|---|
| `PACKAGE_API` ≠ `1` | Abbruch |
| `MODE` nicht `keyless`/`key`, oder `CHECK_TOKEN` nicht `0`/`1` | Abbruch |
| (`VISIBILITY`, `PRIVATE`) nicht `(public,false)`, `(private,true)` oder `(internal,true)` (auch leer) | Abbruch |
| `keyless` und Sichtbarkeit nicht `public` | Abbruch: keyless nur für öffentliche Repos |
| `keyless`, `CHECK_TOKEN=1`, Token-URL leer | Abbruch: Aufrufer gewährt kein `id-token: write` |
| `key`, `CHECK_TOKEN=1`, `PRIVATE=true`, Token-URL vorhanden | Abbruch: private Repos gewähren kein `id-token: write` (Vorlage) |
| sonst | ok |

`plan` und `sign-key` prüfen Sichtbarkeit und Modus ohne Token (`CHECK_TOKEN=0`); die Token-Regel trägt dort nur `guard`. `sign-keyless` prüft Sichtbarkeit und Token noch einmal direkt vor cosign. Der Grund für die Wiederholung: Ein privates Repo darf nie keyless signiert werden, weil der Repo-Name sonst im öffentlichen Rekor-Log stünde.

## Skript-Herkunft und Skript-Schnittstelle

Die Logik liegt in Skripten mit bats-Tests (Katalog-Konvention):

- `scripts/package-guard.sh`
- `scripts/package-manifest.sh` (Modi `check` und `fill`)
- `scripts/package-publish.sh`
- `scripts/package-sign.sh`

**Ziel der Herkunft:** Die Skripte kommen vom selben Commit wie der aufgerufene `package.yml`, nie von einem beweglichen Tag. Der Inline-Schritt `catalog-ref` in `guard` bestimmt diesen Commit und gibt ihn als `catalog_sha` aus. Jeder Job mit Katalog-Checkout (`guard`, `plan`, `publish`, `sign-*`) checkt den Katalog genau dort aus und bricht ab, wenn `git -C .catalog rev-parse HEAD` davon abweicht. `sign-keyless` gleicht zusätzlich den OIDC-Claim `job_workflow_sha` mit `catalog_sha` ab, bevor cosign läuft. Ruft ein fremdes Repo das Atom mit `signing: keyless` auf, verlangt `catalog-ref` einen vollen Tag `refs/tags/vX.Y.Z` als Katalog-Ref und bricht sonst ab: Ein Branch oder SHA ergäbe einen öffentlichen Rekor-Eintrag mit einem SAN, den die Prüfkette im Cluster ablehnt. Im Schlüssel-Modus bleibt es eine Warnung; die Self-CI des Katalogs (lokaler Aufruf) ist ausgenommen.

**Offen:** Ob der Runner den Commit des aufgerufenen Workflows liefert, ist noch nicht belegt. Die Kandidaten: (a) ein Kontextwert des Workflows (`job.workflow_sha`); (b) genau eine `uses:`-Zeile mit vollem Tag aus der Aufruferdatei (`…/package.yml@vX.Y.Z`), aufgelöst zu ihrem Commit; bei einem lokalen Self-CI-Aufruf `./…` der Wert `github.sha`. Lässt sich keiner belegen, bringt der Fallback die Skripte inline in `package.yml`. Die Einzelheiten folgen bei Bedarf. Ob der Mechanismus im ersten echten Paket-Lauf hält, zeigt sich dort.

**Skript-Schnittstelle:** Jedes Skript verlangt `PACKAGE_API=1` und bricht ab, wenn die Variable fehlt oder ungleich `1` ist. Eine inkompatible Schnittstelle zwischen Workflow und Skripten fällt damit laut auf, statt still falsch zu laufen.

## Manifest, Images und Artefakt

- **Image-Pfade:** `ghcr.io/<image_prefix>/game`, `…/adapter`, `…/package`; `image_prefix` klein geschrieben. Das Spiel- und das Adapter-Image werden über `docker-build.yml` mit `sign: false` und `attest: false` gebaut; signiert wird erst im Atom.
- **`package.yaml`:** genau zwei Einträge als Block-YAML: `{name: server, role: server, ref: ghcr.io/<prefix>/game@<GAME_DIGEST>}` und `{name: adapter, role: adapter, ref: ghcr.io/<prefix>/adapter@<ADAPTER_DIGEST>}`. Weitere Images sind in dieser Version nicht erlaubt. Die Identität steht als Block-Mapping mit Markierung für release-please:

  ```yaml
  identity:
    game: pakettest
    version: "0.1.0" # x-release-please-version
    workloadKind: GameServer
  ```

- **`check`** prüft den Tag gegen `^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$`, dann Spiel (`identity.game`), Version (`identity.version` gleich Tag ohne `v`), Namen, Rollen und Präfix. Jede Verletzung ist ein `::error::` mit rc=1.
- **`fill`** ruft zuerst `check`, ersetzt dann die beiden Platzhalter durch die Digests (je `^sha256:[0-9a-f]{64}$`) und prüft, dass kein Platzhalter bleibt und jeder Digest genau einmal vorkommt.
- **Artefakt:** OCI-Image-Manifest (`application/vnd.oci.image.manifest.v1+json`) mit `artifactType` `application/vnd.serverkraken.arena.package.v1`, genau ein Layer `application/vnd.serverkraken.arena.manifest.v1+yaml` (Datei `package.yaml`). Tag = Release-Tag. Annotation `org.opencontainers.image.source=https://github.com/<repo>`. Die Sichtbarkeit des Pakets wird geprüft, nicht vererbt: Ist das Repo privat, muss das Paket privat sein, sonst Abbruch; bei öffentlichem Repo nur ein Hinweis. Das Muster folgt `osm-extract-publish.sh`.
- **Signatur-Format:** cosign v3.1.4 `sign`; je Digest (Spiel, Adapter, Paket) ein Bundle mit `artifactType` `application/vnd.dev.sigstore.bundle.v0.3+json`. Das Bundle trägt DSSE mit `predicateType` `https://sigstore.dev/cosign/sign/v1` und genau einen RFC-3161-Zeitstempel, in beiden Modi. Die Signatur geht auf den Index-Digest, nie `--recursive`. Vor dem ersten `cosign sign` meldet sich cosign bei GHCR an (`./.catalog/actions/ghcr-login`).
  - **keyless:** zusätzlich ein Tlog-Eintrag (`tlogEntries` mindestens eins) und ein SCT im Zertifikat. Das SAN lautet `https://github.com/serverkraken/reusable-workflows/.github/workflows/package.yml@refs/tags/vX.Y.Z`.
  - **key:** ohne Rekor, `tlogEntries` leer, mit `--signing-config configs/sigstore/signing-config-key.json`. Die Signing-Config enthält nur einen TSA-Dienst (`https://timestamp.sigstore.dev/api/v1/timestamp`) und keinen Rekor. Der Schlüssel wird mit SOPS entschlüsselt, nur in eine Shell-Variable gelesen (`COSIGN_PRIVATE_KEY`, `COSIGN_PASSWORD` leer), mit `--key env://COSIGN_PRIVATE_KEY` verwendet und danach gelöscht. Es entsteht keine Schlüsseldatei.
- **Referrer oder Fallback-Tag (offen):** Ob GHCR das Bundle als Referrer ablegt oder als Fallback-Tag `sha256-<hex>`, ist nicht belegt. Die ersten Integrationsläufe klären das. Gefährlicher Fall: Die Referrers-Antwort ist leer (200 mit leerer Liste), und ein Fallback-Tag `sha256-<hex>` existiert. Der Katalog-Nachweis kann dann grün sein, während die Prüfkette der Abnehmer kein Bundle findet (`NoBundle`). Tritt der Fall auf, wird gestoppt; die Entscheidung trifft der Projektverantwortliche (Kern-ADR-0123).
- **Bundle-Nachweis:** nach dem Signieren prüft das Skript je Subjekt mit `oras discover --artifact-type application/vnd.dev.sigstore.bundle.v0.3+json`, dass mindestens ein Bundle da ist. Fehlt eines, bricht es ab, weil ein `NoBundle` nicht rückgängig zu machen ist.

## Jobs im Einzelnen

- **`guard`** (blocklos): Runs-on-Wächter, Inline-Schritt `catalog-ref`, Katalog-Checkout an `catalog_sha` über das App-Token (ohne Marker `catalog-major-ref`, kein Aufrufer-Checkout), `package-guard.sh` mit `CHECK_TOKEN=1`. Ausgabe `catalog_sha`.
- **`plan`:** Checkout des Aufrufers, Katalog an `catalog_sha` mit Prüfung, `package-guard.sh` mit `CHECK_TOKEN=0`, `package-publish.sh precheck` (in privaten Repos darf keines der Pakete `game`, `adapter`, `package` öffentlich sein, 404 = neu = in Ordnung), `package-manifest.sh check`. Ausgaben `tag`, `prefix`, `version`, `workload_kind`.
- **`build-game`, `build-adapter`:** `docker-build.yml` mit `image_name: <prefix>/game|adapter`, `prerelease: false`, `sign: false`, `attest: false`.
- **`publish`:** `package-manifest.sh fill`, dann `package-publish.sh`.
- **`sign-keyless`** (blocklos, nur bei `signing: keyless`): Katalog an `catalog_sha`, GHCR-Login, cosign-Installer (`cosign-release: v3.1.4`), `package-sign.sh` mit `CHECK_TOKEN=1` und `CATALOG_SHA`.
- **`sign-key`** (nur bei `signing: key`): wie `sign-keyless`, aber `CHECK_TOKEN=0`; ohne `sops_age_key` bricht er mit Meldung ab.
- **`summary`** (`if: always()`): Pflichtblock in `$GITHUB_STEP_SUMMARY` mit den drei Pins, dem Modus, dem erwarteten SAN und einem Schnipsel für eine `PackageVersion` (mit `workloadKind` aus `identity.workloadKind`). Bei Ereignis ≠ `push` oder Ref ohne `refs/tags/v*.*.*` steht eine Warnung, dass serverkraken-public diesen Lauf nicht akzeptiert. Die Pins sind maßgeblich; ein Wiederholungslauf desselben Tags erzeugt einen neuen Paket-Digest.

Concurrency des Atoms: `package-${{ github.repository }}-${{ inputs.tag || github.ref }}-…`, `cancel-in-progress: false`. In der Self-CI des Katalogs kommt `github.run_id` dazu, damit parallele Katalog-PRs mit festem Fixture-Tag sich nicht verdrängen.

## `docker-build.yml`: zwei Stufen

`docker-build.yml` trägt heute einen Workflow-Block mit `id-token: write`, den jeder Aufrufer erbt. Das wird in zwei Schritten geändert:

- **Stufe A (Release A):** Alle vom Katalog kontrollierten Aufrufer (`release.yml`, `docker-build-multi.yml`, `integration.yml`, `failure-paths-nightly.yml`, Vorlage `release.yml.tmpl`) bekommen einen Jobblock mit `contents: read`, `packages: write`, `id-token: write`, `pull-requests: write`. Das Gate `check-reusable-permissions.py` verlangt künftig:
  - (R1) Der Bedarf des Aufgerufenen ist die Vereinigung aus Workflow-Block und allen Jobblöcken.
  - (R2) Ein Job mit `uses: …/docker-build.yml` ohne `permissions:` ist ein Fehler.
  - (R3) Ohne literal `sign: false` und `attest: false` muss der Block `id-token: write` enthalten.
  - R2 und R3 gelten auch für gerenderte Goldens. Die Variante ohne `id-token` ist erst ab Stufe B nutzbar: Solange der Workflow-Block besteht, endet ein solcher Aufruf mit `startup_failure`.
  - Einzige Ausnahme: die Kommentarzeile `# gate: expects-missing-id-token` über einem Job, und nur in `failure-paths-nightly.yml`.
- **Stufe B (Release B):** Der Workflow-Block fällt weg.
  - `version` (`contents: read`), `build` und `merge` (je `contents: read`, `packages: write`) bekommen Blöcke ohne `id-token`.
  - Blocklos sind nur `id-token-check` und `sign`.
  - `id-token-check` läuft immer vor `merge`. Er hat keine Job-Bedingung, die Bedingung `sign || attest` sitzt am Schritt, damit `post-comment` nicht mitübersprungen wird. Er bricht bei `sign`/`attest` ohne Token ab, bevor ein Versions-Tag entsteht.
  - `merge` erzeugt den Versions-Tag und die SBOM und gibt `source_sha` aus, damit `sign` denselben Commit signiert.
  - Bewegliche Tags setzt `sign`, wenn signiert oder attestiert wird; sonst setzt sie `merge`.
  - `sign` signiert, attestiert und setzt danach die beweglichen Tags, ohne Checkout des Aufrufer-Repos und ohne SBOM.

Restrisiko: Ein handgeschriebener Aufrufer ohne Jobblock bekommt in `sign` und `id-token-check` die breiten Rechte seines Workflows. Das betrifft nur Aufrufer, die auf v5 gehoben werden, ohne dass ihr Job einen Block trägt; v4-Aufrufer bleiben unberührt. Angehoben wird per Sweep-Drift-PR (onboardete Repos; die gerenderte Vorlage enthält den Jobblock; der Sweep mergt nicht automatisch) oder per Renovate-PR. Handgeschriebene `docker-build`-Aufrufer brauchen den Block vor der Anhebung; nichts erzwingt das, denn die Gates R2 und R4 laufen nur im Katalog. Repos mit lokalen Änderungen (`behind+modified`) überspringt der Sweep, sie bleiben auf v4. KS2-Inventar vor Release B (v5): Für jede Fundstelle von `docker-build.yml@` im Default-Branch jedes Org-Repos hält eine Liste (Repo, Datei, Job, Block ja/nein) fest, ob der Job einen `permissions:`-Block trägt, der eine Teilmenge von `contents: read`, `packages: write`, `id-token: write`, `pull-requests: write` ist. Die Liste geht in den Release-PR. Sie blockiert Release B nicht: Weil Release B ein neuer Major ist, bleiben v4-Aufrufer unberührt; Repos mit Fundstellen ohne passenden Block bleiben auf v4 (Stand 2026-12-07: 18 Repos mit 39 Fundstellen). Die Bedingung gilt für Aufrufer von v5: Den Block vor der Anhebung auf v5 zu setzen, ist Pflicht des Repos; nichts erzwingt das, denn die Gates R2 und R4 laufen nur im Katalog.

## Aufräumen (`cleanup-images.yml`)

Ein Tag `sha256-<hex>` (mit oder ohne `.sig`, `.att`, `.sbom`) bleibt, solange das Subjekt existiert: eine Version mit `name == sha256:<hex>` ist vorhanden und wird im selben Lauf nicht gelöscht. Die Fallback-Tags werden erst nach den übrigen IDs berechnet. Die Altersgrenze `prerelease_age_days` gilt auch für ein Fallback-Tag ohne Subjekt; ein junger Tag bleibt. Unmarkierte Referrer werden nie entfernt. Paket-Repos bekommen gar keinen Cleanup, weil ihre Images gepinnt sind und ein gelöschtes Bundle endgültig fehlt.

## Onboarding

- **`workflows.package`** im Manifest (`.github/onboard.yml`): `game` (`^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$`, dieselbe Regel wie die Eingabe `game` von `package.yml`), `signing` (`keyless` oder `key`), optional `manifest`, `platforms`, `adapter_build_secret_repos`, `key_file` (Pflicht genau bei `signing: key`, sonst verboten) und `images.game`/`images.adapter` mit `dockerfile` und `context` (Standard-Kontext: Verzeichnis des Dockerfiles).
- Repo mit `workflows.package` ist **eine** Wurzelkomponente (`path: .`, `release_please_type: simple`). Paket-Dockerfiles stehen in keiner anderen Komponente. Zusammen mit mehr als einer Komponente im Manifest ist das ein Parserfehler.
- **Vorlage `package.yml.tmpl`:** Workflow `name: package`, `on: push: tags: ['v*.*.*']`, `concurrency: {group: package-${{ github.ref }}, cancel-in-progress: false}`, ein Job `package` mit `uses: serverkraken/reusable-workflows/.github/workflows/package.yml@<rendered_against>`. Das Rendern scheitert, wenn der Wert nicht `^v\d+\.\d+\.\d+$` ist. Kein SHA, kein Major-Tag (nie `@v5`, immer der volle Tag): Das SAN trägt diesen Ref.
  - Öffentliches Repo (`keyless`): Rechte `contents: read`, `packages: write`, `pull-requests: write`, `id-token: write`; `secrets: inherit`.
  - Privates Repo (`key`): dieselben Rechte **ohne** `id-token`; explizite Secrets mit `sops_age_key: ${{ secrets.SOPS_AGE_KEY }}`.
  - Kommentar in der Vorlage: „Voller Tag ist Pflicht, nie SHA, nie Major-Tag (nie `@v5`, immer der volle Tag): das SAN der Signatur trägt diesen Ref (Kern-ADR-0123). Renovate hebt die Zeile auf den nächsten vollen Tag; der Drift-Vergleich ignoriert den Tag.“
- **Besitz der Aufruferzeile:** Renovate hebt `package.yml@vX.Y.Z` auf den jeweils nächsten vollen Tag, nie SHA, ohne Automerge. Die Regel liegt außerhalb des Katalogs, im Renovate-Preset der Org: Manager `github-actions`, Paket `serverkraken/reusable-workflows`, Datei `.github/workflows/package.yml`, `pinDigests: false`, `automerge: false`. Die Regel steht im Preset **nach** der Automerge-Regel für `github-actions`, damit sie gewinnt (spätere Regeln überstimmen frühere). Ohne `pinDigests: false` pinnt Renovate die Zeile auf `@<sha> # vX.Y.Z`, was das SAN bräche. Der Drift-Vergleich ersetzt in dieser einen `uses:`-Zeile nur `@v\d+\.\d+\.\d+` auf beiden Seiten durch `@vX.Y.Z`. Ein Wechsel auf SHA, Branch oder einen Major-Tag wie `@v5` bleibt als Drift sichtbar, ebenso ein angehängter Kommentar (die Maske erkennt nur `…package.yml@vX.Y.Z` am Zeilenende, alles andere ist `modified`), ebenso jede andere Änderung der Datei, etwa an `permissions:`.
- Das Paket-Repo bekommt die `release-please-config.json` mit `extra-files` für das Manifest (`type: generic`). Ein reines Paket-Repo rendert kein `cleanup.yml`.
- Bash-Onboarding sagt bei `workflows.package` laut ab; die Go-Engine übernimmt.

## Tag-Ruleset `release-tags`

Beim Onboarding legt die Go-Engine in Repos mit `workflows.package` ein Ruleset `release-tags` an: Ziel `tag`, `enforcement: active`, Muster `refs/tags/v*.*.*`, Regeln `deletion`, `update`, `non_fast_forward`, keine Umgehung (`bypass_actors: []`). Der Abgleich ist idempotent; ein Drift wird korrigiert, ein gleicher Stand bleibt unangetastet. Im Katalog selbst wird das Ruleset manuell gesetzt, bevor Release B erscheint.

## Tests

- **bats** je Skript: Wahrheitstabelle des Wächters, Manifest-Regeln, Publish-Selbstprüfung, Signatur-Ablauf mit gestubbten `cosign`/`docker`/`oras`/`gh`/`curl`. Der Schlüssel darf nie in der Ausgabe stehen, und nach dem Lauf entsteht keine Datei.
- **catalog-ref:** Fälle für vollen Tag, lokalen Self-CI-Aufruf `./…` (nimmt `github.sha`), Branch- und SHA-Ref, Major-Tag (`@v5`), zwei Aufrufe in einer Datei, Aufruf außerhalb des Katalogs. Die Aufruferdatei-Fälle gelten nur bei Mechanismus (b).
- **Go:** Parser, Komponentenerkennung, Renderer, Drift mit Tag-Maske (inklusive Gegenprobe: andere Änderungen bleiben sichtbar), Ruleset-Abgleich. Golden-Dateien unter `tests/fixtures/onboard/arena-package/`.
- **Schlüssel-Fixture:** ein Wegwerf-age-Schlüssel als Katalog-Secret `PACKAGE_TEST_AGE_KEY`; der verschlüsselte Wegwerf-cosign-Schlüssel liegt als Fixture im Repo, der Klartext nie.
- **Integration (Katalog-CI):** `test-package-keyless` mit `id-token` und `test-package-key` ohne `id-token`. Beide prüfen Bundles und Signaturen. Die Gegenprobe: `cosign verify` mit der Identität `docker-build.yml` am Spiel-Image muss scheitern, damit kein zweites SAN im Spiel-Image steht. `test-docker-build-no-id-token` belegt Stufe B.
- **Fehlerpfade (nightly):** Versionsfehler; keyless ohne `id-token` (muss in `guard` abbrechen); Ref ohne vollen Tag (nur bei Mechanismus (b)); Signieren ohne `id-token` in `docker-build`.
- **Herkunft:** Der Gegentest, der den Skript-Mechanismus belegt, ist Teil der Implementierung, nicht dieses Dokuments.

## Offene Punkte

- **Mechanismus für den Katalog-Ref** (siehe „Skript-Herkunft“): nicht belegt, Fallback vorgesehen.
- **Referrer oder Fallback-Tag auf GHCR** (siehe „Signatur-Format“): offen; die Entscheidung bei Stopp trifft der Projektverantwortliche.
- **Rulesets in privaten Repos:** ob die Org-Plan-Stufe Rulesets für private Repos erlaubt (mögliche 403). Das Onboarding meldet einen 403 in privaten Repos als Warnung und scheitert nicht; in öffentlichen Repos bricht es ab, weil dort das Ruleset die Tags hinter der keyless-Signatur festhält.
- **Form von `package_ref`:** legt die Implementierung im Vertrag fest.
