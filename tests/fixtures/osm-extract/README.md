# Fixture für `osm-extract.yml`

Selbsttest-Eingabe für den Happy-Path-Aufruf in `integration.yml`: ohne externen Download, damit die PR-CI nicht von `download.geofabrik.de` abhängt.

## Inhalt

`monaco-ausschnitt.osm.pbf` ist ein OpenStreetMap-Ausschnitt von Monaco (Bbox `7.4190,43.7290,7.4270,43.7360`, 126 887 Byte; 5 003 Knoten, 868 Wege).

## Lizenz und Attribution

Die Daten stehen unter der **Open Database License (ODbL) 1.0**.

© OpenStreetMap contributors — siehe <https://www.openstreetmap.org/copyright>.

**Die MIT-Lizenz dieses Repos gilt für diese Datei nicht.** Wer die Datei weitergibt, muss die Attribution und die ODbL-Bedingungen beibehalten.

## Herkunft

| Angabe | Wert |
|---|---|
| Bezugsquelle | Geofabrik, `https://download.geofabrik.de/europe/monaco-260101.osm.pbf` |
| sha256 der Quelle | `2c0debd7676c0d0d80ec534251cb004a6797441d14512cb83d01fe1ad81363bf` |
| Datenstand | `2026-01-01T21:21:30Z` (`osmosis_replication_timestamp`) |
| sha256 der Fixture | `d502424ea559963e54eb1a04cc55873dc9df121b177437873a6466073f0b84c9` |

## Rezept

Einmalig, lokal, in einem leeren Verzeichnis außerhalb des Repos (`podman` oder `docker`):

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

Weicht eine der beiden Summen ab, ist das ein Fehler und kein Grund, die Erwartungswerte anzupassen.

## Erwartete Werte des Selbsttests

Der Selbsttest schneidet aus der Fixture die Bbox `7.4210,43.7305,7.4250,43.7345`:

| Wert | Erwartung |
|---|---|
| Knoten | 2 293 |
| Wege | 327 |
| Header-Box | `(7.421,43.7305,7.425,43.7345)` |
| Größe | 74 694 Byte |
| Datenstand | `2026-01-01T21:21:30Z` |

`assert-artifact.sh` prüft das veröffentlichte Artefakt gegen diese Werte (Manifest, Annotationen, gezogene PBF).
