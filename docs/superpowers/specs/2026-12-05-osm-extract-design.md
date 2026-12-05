# Spec: Katalog-Atom `osm-extract` (OSM-Ausschnitt als OCI-Artefakt)

Zweck: Der Katalog bekommt ein Atom, das aus einem datierten Geofabrik-Stand (oder einer PBF im aufrufenden Repo) einen Bbox-Ausschnitt schneidet und als privates OCI-Artefakt nach `ghcr.io/serverkraken/…` veröffentlicht. Grundlage sind der flow-Handoff `handoffs/2026-12-04-katalog-atome-strassenfuchs-generator` (Atom 6) und ADR 0019 im Generator-Repo (`straßenfuchs-map-station-generator`, Meilenstein M2c).

Der Plan dazu steht in `docs/superpowers/plans/2026-12-05-osm-extract.md`.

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

