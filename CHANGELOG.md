# Changelog

## [5.21.0](https://github.com/serverkraken/reusable-workflows/compare/v5.20.0...v5.21.0) (2027-01-02)


### Features

* scan protected ci-artifacts pushes with Gitleaks on ARC (Study ADR-0024) ([#577](https://github.com/serverkraken/reusable-workflows/issues/577)) ([ad0d9cd](https://github.com/serverkraken/reusable-workflows/commit/ad0d9cd35f1205179936c5f85fc63ba02d5b82f1))

## [5.20.0](https://github.com/serverkraken/reusable-workflows/compare/v5.19.0...v5.20.0) (2027-01-02)


### Features

* ARC-Prüfwerkzeuge über den Study-Cache beziehen (ADR-0006) ([#575](https://github.com/serverkraken/reusable-workflows/issues/575)) ([ae15734](https://github.com/serverkraken/reusable-workflows/commit/ae157340e19399fff364662c7223a454dffb903d))

## [5.19.0](https://github.com/serverkraken/reusable-workflows/compare/v5.18.0...v5.19.0) (2027-01-01)


### Features

* allow self-hosted mutation and main reporting for private services ([#573](https://github.com/serverkraken/reusable-workflows/issues/573)) ([a021274](https://github.com/serverkraken/reusable-workflows/commit/a021274930581c78336f42993031c2ad9f8ef8e5))

## [5.18.0](https://github.com/serverkraken/reusable-workflows/compare/v5.17.0...v5.18.0) (2027-01-01)


### Features

* Arbeitsartefakte optional in Study übertragen (ADR 0005) ([#572](https://github.com/serverkraken/reusable-workflows/issues/572)) ([e693eb2](https://github.com/serverkraken/reusable-workflows/commit/e693eb20c2b4dff613d150885fe8903abf2f3d88))


### Bug Fixes

* **actions:** install verified tools in private job directories without sudo ([#569](https://github.com/serverkraken/reusable-workflows/issues/569)) ([8a8f6ea](https://github.com/serverkraken/reusable-workflows/commit/8a8f6ea1d300eb280530f355b031fc95e12dbf9e))
* **actions:** pin both Linux checksums for ShellCheck 0.12.0 ([#570](https://github.com/serverkraken/reusable-workflows/issues/570)) ([98178bf](https://github.com/serverkraken/reusable-workflows/commit/98178bf9a45446f97749882dd4e0669c2cc0125e))

## [5.17.0](https://github.com/serverkraken/reusable-workflows/compare/v5.16.0...v5.17.0) (2026-12-29)


### Features

* Freigaben an geprüfte Commits binden und unnötige Jobs vermeiden (ADR-0001 bis ADR-0004) ([#567](https://github.com/serverkraken/reusable-workflows/issues/567)) ([91b58c0](https://github.com/serverkraken/reusable-workflows/commit/91b58c0cf8156154076673f037aacd9dbc5f483a))

## [5.16.0](https://github.com/serverkraken/reusable-workflows/compare/v5.15.0...v5.16.0) (2026-12-29)


### Features

* Release-Tags eindeutig binden und Flutter-Testreleases trennen ([#565](https://github.com/serverkraken/reusable-workflows/issues/565)) ([b61a70c](https://github.com/serverkraken/reusable-workflows/commit/b61a70cd20f8d9eeaf954abf971ba1fb112c7206))

## [5.15.0](https://github.com/serverkraken/reusable-workflows/compare/v5.14.0...v5.15.0) (2026-12-28)


### Features

* Image-Prüfungen und Katalogtests anhand belegter Änderungen auswählen (ADR-0003) ([#562](https://github.com/serverkraken/reusable-workflows/issues/562)) ([b59eb29](https://github.com/serverkraken/reusable-workflows/commit/b59eb299746c01c3f73cf97681037e8ec55fc529))

## [5.14.0](https://github.com/serverkraken/reusable-workflows/compare/v5.13.0...v5.14.0) (2026-12-28)


### Features

* Private GHCR-Digests mit explizitem Lesezugang nachprüfen (ADR-0002) ([#560](https://github.com/serverkraken/reusable-workflows/issues/560)) ([f9009d3](https://github.com/serverkraken/reusable-workflows/commit/f9009d3430ed938f535f9bd8953756dc11e2c582))

## [5.13.0](https://github.com/serverkraken/reusable-workflows/compare/v5.12.0...v5.13.0) (2026-12-27)


### Features

* API-Vergleich an Ereignisbasis binden und Manifeständerungen ohne Werte zeigen ([#556](https://github.com/serverkraken/reusable-workflows/issues/556)) ([7e1b60f](https://github.com/serverkraken/reusable-workflows/commit/7e1b60f2752e57eb6d1479ed26796b37292c9225))
* Gemeinsamen Release-Commit für alle signierten Komponenten prüfen (ADR-0004) ([#559](https://github.com/serverkraken/reusable-workflows/issues/559)) ([bfd16e2](https://github.com/serverkraken/reusable-workflows/commit/bfd16e2a16104f03656c87082f9d3eef45547eb6))
* Image-Prüfungen, Labor und laufende Sicherheitsberichte verbinden (ADR-0002) ([#553](https://github.com/serverkraken/reusable-workflows/issues/553)) ([1315294](https://github.com/serverkraken/reusable-workflows/commit/13152948fc3e41dab2c154ffced4e7f6600bea38))
* Signierte Plattformbelege für die Wiederaufnahme prüfen (ADR-0004) ([#557](https://github.com/serverkraken/reusable-workflows/issues/557)) ([0a6bb47](https://github.com/serverkraken/reusable-workflows/commit/0a6bb47090ca7e893b7f8f9f1ec6d52c40652b4c))
* TypeScript und Browser gemeinsam prüfen und Verbraucher-Pins abgleichen ([#554](https://github.com/serverkraken/reusable-workflows/issues/554)) ([008f082](https://github.com/serverkraken/reusable-workflows/commit/008f0825ad66fe3d0e6bb1e1b5c765a5077a96db))

## [5.12.0](https://github.com/serverkraken/reusable-workflows/compare/v5.11.0...v5.12.0) (2026-12-27)


### Features

* Image-Digests vor der Freigabe und bei Wiederholungen prüfen ([#551](https://github.com/serverkraken/reusable-workflows/issues/551)) ([f5b35f7](https://github.com/serverkraken/reusable-workflows/commit/f5b35f78d023d326938c01da187aff2ac6bf9f64))
* ORAS als geprüftes Linux-Binary für OCI-Pakete einsetzen ([#550](https://github.com/serverkraken/reusable-workflows/issues/550)) ([a720462](https://github.com/serverkraken/reusable-workflows/commit/a720462abbcebcdccb1a32d3f6c25d677b45eff0))

## [5.11.0](https://github.com/serverkraken/reusable-workflows/compare/v5.10.1...v5.11.0) (2026-12-27)


### Features

* lokale Docker-Images anhand ihrer unveränderlichen ID prüfen ([#541](https://github.com/serverkraken/reusable-workflows/issues/541)) ([870787e](https://github.com/serverkraken/reusable-workflows/commit/870787e419e70f2817d258f372b7a4e7855d4432))
* Pflichtchecks mit App-Bindung und Zeit bis zur Entscheidung auswerten ([#538](https://github.com/serverkraken/reusable-workflows/issues/538)) ([b5b77d1](https://github.com/serverkraken/reusable-workflows/commit/b5b77d16a09ff881a9af78b20b5df4fcb61ddf92))


### Bug Fixes

* Drift anhand stabiler Versionen prüfen und CrowdSec-Vergleiche absichern ([#546](https://github.com/serverkraken/reusable-workflows/issues/546)) ([ac5f059](https://github.com/serverkraken/reusable-workflows/commit/ac5f0593ffc27adece08950ce214df3841b8c5ee))
* Scanberichte, Release-Tags und konkurrierende Prüfungen absichern ([#537](https://github.com/serverkraken/reusable-workflows/issues/537)) ([4e213bc](https://github.com/serverkraken/reusable-workflows/commit/4e213bc10c65229c9fb366286941db48aefe63e7))
* unvollständige Zeitbereiche beim Onboarding ablehnen und Komponentenerkennung absichern ([#545](https://github.com/serverkraken/reusable-workflows/issues/545)) ([4a8fab4](https://github.com/serverkraken/reusable-workflows/commit/4a8fab41fad23d12f05b815c202bc4220967047f))


### Performance

* Release-Trockenläufe von wartenden Veröffentlichungen entkoppeln ([#544](https://github.com/serverkraken/reusable-workflows/issues/544)) ([4a63c36](https://github.com/serverkraken/reusable-workflows/commit/4a63c36184805047a4187bd22982b833f1fe3cbf))
* SPDX je Plattform am gepushten Digest vor dem Manifest prüfen ([#540](https://github.com/serverkraken/reusable-workflows/issues/540)) ([93d5bbc](https://github.com/serverkraken/reusable-workflows/commit/93d5bbca2642b65375d99bb8d31229edbab524a6))

## [5.10.1](https://github.com/serverkraken/reusable-workflows/compare/v5.10.0...v5.10.1) (2026-12-27)


### Bug Fixes

* Fehler im lokalen Trivy-Scan bis zur Freigabe durchreichen ([#536](https://github.com/serverkraken/reusable-workflows/issues/536)) ([81bdd9b](https://github.com/serverkraken/reusable-workflows/commit/81bdd9ba0a4313876f0d60da4645a4d734382b0d))

## [5.10.0](https://github.com/serverkraken/reusable-workflows/compare/v5.9.3...v5.10.0) (2026-12-26)


### Features

* Image-Prüfungen beschleunigen und Freigaben vollständig absichern ([#533](https://github.com/serverkraken/reusable-workflows/issues/533)) ([efc3a5a](https://github.com/serverkraken/reusable-workflows/commit/efc3a5af58d4a7ca273cc067f373968c37a37cb3))

## [5.9.3](https://github.com/serverkraken/reusable-workflows/compare/v5.9.2...v5.9.3) (2026-12-26)


### Bug Fixes

* HTTP/2-Protokollfehler beim Trivy-Download einmal wiederholen ([#531](https://github.com/serverkraken/reusable-workflows/issues/531)) ([bce34d0](https://github.com/serverkraken/reusable-workflows/commit/bce34d0d48c3e54cac131e6f260ec3a176b6329d))

## [5.9.2](https://github.com/serverkraken/reusable-workflows/compare/v5.9.1...v5.9.2) (2026-12-26)


### Bug Fixes

* Zeitlimit für den lokalen Trivy-Scan an den Plattformjob binden ([#529](https://github.com/serverkraken/reusable-workflows/issues/529)) ([762d3a7](https://github.com/serverkraken/reusable-workflows/commit/762d3a732ba5841aaca9e599214d69ec8c614a6d))

## [5.9.1](https://github.com/serverkraken/reusable-workflows/compare/v5.9.0...v5.9.1) (2026-12-26)


### Bug Fixes

* Überholte Image-Prüfungen geben die PR-Warteschlange frei ([#527](https://github.com/serverkraken/reusable-workflows/issues/527)) ([5355fa2](https://github.com/serverkraken/reusable-workflows/commit/5355fa217bb0b64c9b2aa22f52692c93a439fcff))

## [5.9.0](https://github.com/serverkraken/reusable-workflows/compare/v5.8.1...v5.9.0) (2026-12-26)


### Features

* Image-Prüfungen an Quellstand und Digest binden und Freigaben absichern ([#525](https://github.com/serverkraken/reusable-workflows/issues/525)) ([2913cc4](https://github.com/serverkraken/reusable-workflows/commit/2913cc4c2604fdac821713faabde9b157a13f7b5))

## [5.8.1](https://github.com/serverkraken/reusable-workflows/compare/v5.8.0...v5.8.1) (2026-12-26)


### Bug Fixes

* **trivy:** Zeitlimit des Image-Jobs an den Scanner weitergeben ([#523](https://github.com/serverkraken/reusable-workflows/issues/523)) ([e34cfc9](https://github.com/serverkraken/reusable-workflows/commit/e34cfc9af93de3bad921f9589a877a4104539a1b))

## [5.8.0](https://github.com/serverkraken/reusable-workflows/compare/v5.7.2...v5.8.0) (2026-12-25)


### Features

* **ci:** Release-Commits absichern und Image-Prüfungen nach Umfang staffeln ([#520](https://github.com/serverkraken/reusable-workflows/issues/520)) ([0a116bd](https://github.com/serverkraken/reusable-workflows/commit/0a116bd0409b5c286a795cf4e4d5029b8326e691))

## [5.7.2](https://github.com/serverkraken/reusable-workflows/compare/v5.7.1...v5.7.2) (2026-12-24)


### Bug Fixes

* match pending releases to the verified default branch ([#518](https://github.com/serverkraken/reusable-workflows/issues/518)) ([c04f013](https://github.com/serverkraken/reusable-workflows/commit/c04f01332085cb3f69aca1c56e82a6b114d63d2a))

## [5.7.1](https://github.com/serverkraken/reusable-workflows/compare/v5.7.0...v5.7.1) (2026-12-24)


### Bug Fixes

* release cancelled PR groups and isolate independent CI runs ([#516](https://github.com/serverkraken/reusable-workflows/issues/516)) ([ec488fd](https://github.com/serverkraken/reusable-workflows/commit/ec488fd36c4c635ded23f4195f21d5c4fbf7f219))

## [5.7.0](https://github.com/serverkraken/reusable-workflows/compare/v5.6.0...v5.7.0) (2026-12-24)


### Features

* separate optional adopter integrations and verify release metadata ([#512](https://github.com/serverkraken/reusable-workflows/issues/512)) ([d53cfeb](https://github.com/serverkraken/reusable-workflows/commit/d53cfebe39d70aeddea6d6bafa2169c8ed18f3ca))

## [5.6.0](https://github.com/serverkraken/reusable-workflows/compare/v5.5.0...v5.6.0) (2026-12-24)


### Features

* verify catalog callers, release candidates and scan coverage ([#511](https://github.com/serverkraken/reusable-workflows/issues/511)) ([a7356e1](https://github.com/serverkraken/reusable-workflows/commit/a7356e1a30bf488717039d1d0a3dbb65fa358449))

## [5.5.0](https://github.com/serverkraken/reusable-workflows/compare/v5.4.0...v5.5.0) (2026-12-24)


### Features

* **ci:** gate releases on full main regression and select draft checks ([#508](https://github.com/serverkraken/reusable-workflows/issues/508)) ([e6d6546](https://github.com/serverkraken/reusable-workflows/commit/e6d65461a0b395935d6dad7a5e93cf4c2a5739cd))
* **ci:** parallelize validation and align onboarding, release and test gates ([#506](https://github.com/serverkraken/reusable-workflows/issues/506)) ([87f60ca](https://github.com/serverkraken/reusable-workflows/commit/87f60cae74d9b62efd068ae1c719f0e45d45e905))
* **ci:** select Android builds, protect dry runs and report regressions ([#509](https://github.com/serverkraken/reusable-workflows/issues/509)) ([81616b6](https://github.com/serverkraken/reusable-workflows/commit/81616b6f730360515d68b8939d206874b3c2812f))
* **release:** gate image publication on scans and build only selected platforms ([#507](https://github.com/serverkraken/reusable-workflows/issues/507)) ([c5d36a5](https://github.com/serverkraken/reusable-workflows/commit/c5d36a566a63c45f11ca58b2381edcf5d854067f))


### Bug Fixes

* **ci:** preserve required checks and isolate concurrent workflow targets ([#504](https://github.com/serverkraken/reusable-workflows/issues/504)) ([8ee3530](https://github.com/serverkraken/reusable-workflows/commit/8ee35302369909f60a2d0a17505cdbd8bb8dafca))

## [5.4.0](https://github.com/serverkraken/reusable-workflows/compare/v5.3.0...v5.4.0) (2026-12-21)


### Features

* **goreleaser:** erwartete CLI-Releases prüfen und fehlende Pakete ergänzen ([#502](https://github.com/serverkraken/reusable-workflows/issues/502)) ([2ab90e4](https://github.com/serverkraken/reusable-workflows/commit/2ab90e410ad2bf6a9c1648c177aaf79d8573c46a))

## [5.3.0](https://github.com/serverkraken/reusable-workflows/compare/v5.2.1...v5.3.0) (2026-12-15)


### Features

* **helm-publish:** Images per image_pins vor dem Paketieren pinnen ([#498](https://github.com/serverkraken/reusable-workflows/issues/498)) ([2f73b11](https://github.com/serverkraken/reusable-workflows/commit/2f73b11814d3b05040ff0557dc3caf25b023a7fa))

## [5.2.1](https://github.com/serverkraken/reusable-workflows/compare/v5.2.0...v5.2.1) (2026-12-12)


### Bug Fixes

* **docker-build:** Artefakte je Tag benennen; SC2337 in run-Bodies beheben ([#496](https://github.com/serverkraken/reusable-workflows/issues/496)) ([c051bad](https://github.com/serverkraken/reusable-workflows/commit/c051badfc8e8bf65ae59ef8d2ba9ff4b5515524a))

## [5.2.0](https://github.com/serverkraken/reusable-workflows/compare/v5.1.0...v5.2.0) (2026-12-12)


### Features

* **atoms:** Cargo-Schalter, Toolchain aus rust-toolchain.toml und Werkzeuge aus mise.toml ([#493](https://github.com/serverkraken/reusable-workflows/issues/493)) ([eedf6dc](https://github.com/serverkraken/reusable-workflows/commit/eedf6dc0a3c9bb37f0331b49c443e0b74f20bb2d))


### Bug Fixes

* **atoms:** mise-run meldet task_failed, npm-publish-Fehlerpfade ohne Verdrängung ([#494](https://github.com/serverkraken/reusable-workflows/issues/494)) ([bf27fdc](https://github.com/serverkraken/reusable-workflows/commit/bf27fdc9dc7511a16ac00d4cafdbbad13211b40b))

## [5.1.0](https://github.com/serverkraken/reusable-workflows/compare/v5.0.1...v5.1.0) (2026-12-11)


### Features

* **onboard:** mise-ci neben Atomen, Atom-Freigabe und Werte aus dem Manifest ([#492](https://github.com/serverkraken/reusable-workflows/issues/492)) ([34f3d21](https://github.com/serverkraken/reusable-workflows/commit/34f3d219c55780877eca537556ea54738db65b32))
* **onboard:** mise-ci-Job für Repos ohne Lint- und Test-Atom rendern ([#490](https://github.com/serverkraken/reusable-workflows/issues/490)) ([ca727b0](https://github.com/serverkraken/reusable-workflows/commit/ca727b079dcba15bb0d5cc64dd72440fd5f69daf))

## [5.0.1](https://github.com/serverkraken/reusable-workflows/compare/v5.0.0...v5.0.1) (2026-12-07)


### Bug Fixes

* **catalog:** Standard-Katalog-Ref v4 auf v5 ([#488](https://github.com/serverkraken/reusable-workflows/issues/488)) ([79b5de1](https://github.com/serverkraken/reusable-workflows/commit/79b5de10206b234ab381c455c47c3f5a547abd5d))

## [5.0.0](https://github.com/serverkraken/reusable-workflows/compare/v4.40.0...v5.0.0) (2026-12-07)


### ⚠ BREAKING CHANGES

* **package:** Paket-Workflow für Arena-Pakete, Release v5 (V10c) ([#486](https://github.com/serverkraken/reusable-workflows/issues/486))

### Features

* **package:** Paket-Workflow für Arena-Pakete, Release v5 (V10c) ([#486](https://github.com/serverkraken/reusable-workflows/issues/486)) ([5c9f864](https://github.com/serverkraken/reusable-workflows/commit/5c9f8644dbae48c4167def79e2bc7a837ab932a7))

## [4.40.0](https://github.com/serverkraken/reusable-workflows/compare/v4.39.0...v4.40.0) (2026-12-06)


### Features

* **docker-build:** Aufrufer tragen eigene Rechte, Gate erzwingt sie ([#484](https://github.com/serverkraken/reusable-workflows/issues/484)) ([81f5a28](https://github.com/serverkraken/reusable-workflows/commit/81f5a28787771fc6e9fa15bb7ff478a1341d6edc))

## [4.39.0](https://github.com/serverkraken/reusable-workflows/compare/v4.38.0...v4.39.0) (2026-12-06)


### Features

* **npm-publish:** Atom veröffentlicht npm-Pakete nur nach GitHub Packages ([#477](https://github.com/serverkraken/reusable-workflows/issues/477)) ([465ee9a](https://github.com/serverkraken/reusable-workflows/commit/465ee9add6b3a544127b979991cf9a1797abcbe8))
* **python-wheel:** Atom baut ein Wheel mit uv und hängt es an ein Release ([#478](https://github.com/serverkraken/reusable-workflows/issues/478)) ([aa06bc3](https://github.com/serverkraken/reusable-workflows/commit/aa06bc300b66ec7ed1580f60809b8ff506c21502))
* **semantic-release:** Eingabe submodule_tag_prefixes taggt Go-Untermodule ([#479](https://github.com/serverkraken/reusable-workflows/issues/479)) ([2c2e174](https://github.com/serverkraken/reusable-workflows/commit/2c2e1747e900d44c6b06be9e31aaf22631b910fd))


### Bug Fixes

* **mise-run:** sigstore-Daten unter RUNNER_TEMP, Selbsttest auf self-hosted Runnern ([#480](https://github.com/serverkraken/reusable-workflows/issues/480)) ([97bce08](https://github.com/serverkraken/reusable-workflows/commit/97bce08dcdace05eee97c85f3e139f235406c799))

## [4.38.0](https://github.com/serverkraken/reusable-workflows/compare/v4.37.0...v4.38.0) (2026-12-05)


### Features

* **crowdsec-test:** Wiederholungstest für CrowdSec-Parser und -Szenarien ([#475](https://github.com/serverkraken/reusable-workflows/issues/475)) ([3d3da69](https://github.com/serverkraken/reusable-workflows/commit/3d3da6904e22aca17a4a0e23f3e4e645ee091efd))

## [4.37.0](https://github.com/serverkraken/reusable-workflows/compare/v4.36.0...v4.37.0) (2026-12-05)


### Features

* **mise-run:** Atom führt mise-Tasks des Repos nacheinander aus ([#473](https://github.com/serverkraken/reusable-workflows/issues/473)) ([27fe947](https://github.com/serverkraken/reusable-workflows/commit/27fe9477c6fca2c0e6a9aa5ca6ea117a342f1682))

## [4.36.0](https://github.com/serverkraken/reusable-workflows/compare/v4.35.1...v4.36.0) (2026-12-05)


### Features

* **osm-extract:** Atom baut gepinnten OSM-Ausschnitt als OCI-Artefakt ([#471](https://github.com/serverkraken/reusable-workflows/issues/471)) ([985369a](https://github.com/serverkraken/reusable-workflows/commit/985369a8d2eac0678ee75f9b752620e3bf28a39e))

## [4.35.1](https://github.com/serverkraken/reusable-workflows/compare/v4.35.0...v4.35.1) (2026-12-03)


### Bug Fixes

* **release:** Summary nennt Release-Tags von Unterpaketen ([#469](https://github.com/serverkraken/reusable-workflows/issues/469)) ([3d7b2a1](https://github.com/serverkraken/reusable-workflows/commit/3d7b2a16eb1f1ec767dd309734f2f472c0d83360))

## [4.35.0](https://github.com/serverkraken/reusable-workflows/compare/v4.34.1...v4.35.0) (2026-12-02)


### Features

* **go:** privater Modulzugang für test-go und lint-go ([#465](https://github.com/serverkraken/reusable-workflows/issues/465)) ([97b96c2](https://github.com/serverkraken/reusable-workflows/commit/97b96c2e059af0c1485fc7677a34e897d244b69d))


### Bug Fixes

* **fixtures:** sauberes Fixture-Image trotz neuer Alpine-CVEs ([#466](https://github.com/serverkraken/reusable-workflows/issues/466)) ([69753b6](https://github.com/serverkraken/reusable-workflows/commit/69753b6b55aefcb118d776dacb4e07d4bbf7e94c))

## [4.34.1](https://github.com/serverkraken/reusable-workflows/compare/v4.34.0...v4.34.1) (2026-11-23)


### Bug Fixes

* **fixtures:** keine getrackten Symlinks mehr — Composite-Actions wieder ladbar ([#460](https://github.com/serverkraken/reusable-workflows/issues/460)) ([a25c51a](https://github.com/serverkraken/reusable-workflows/commit/a25c51abcc553a3b578f77146b71a313fa7fccff))

## [4.34.0](https://github.com/serverkraken/reusable-workflows/compare/v4.33.0...v4.34.0) (2026-11-16)


### Features

* **test-bats:** Atom für bats-Suiten mit gepinntem bats ([#455](https://github.com/serverkraken/reusable-workflows/issues/455)) ([f2db3f5](https://github.com/serverkraken/reusable-workflows/commit/f2db3f5c7af8b00b8d27b3a7f0173b14b6ff08b8))

## [4.33.0](https://github.com/serverkraken/reusable-workflows/compare/v4.32.0...v4.33.0) (2026-11-16)


### Features

* Timeouts überall überschreibbar ([#444](https://github.com/serverkraken/reusable-workflows/issues/444)) ([3026b7a](https://github.com/serverkraken/reusable-workflows/commit/3026b7a7554704bc676193ccef0c6a38dbbf3b36))

## [4.32.0](https://github.com/serverkraken/reusable-workflows/compare/v4.31.0...v4.32.0) (2026-11-16)


### Features

* **lint-helm:** Werte-Datei für helm lint per lint_values ([#452](https://github.com/serverkraken/reusable-workflows/issues/452)) ([29b8978](https://github.com/serverkraken/reusable-workflows/commit/29b89785a511b8a92504e5d91c1a07eae4ea3cb4))

## [4.31.0](https://github.com/serverkraken/reusable-workflows/compare/v4.30.2...v4.31.0) (2026-11-16)


### Features

* **helm:** Abhängigkeiten bauen und Charts gegen CRD-Schemata prüfen ([#448](https://github.com/serverkraken/reusable-workflows/issues/448)) ([db4c5a6](https://github.com/serverkraken/reusable-workflows/commit/db4c5a6a435bb4e6f390bf53007917a2005d2a3d))

## [4.30.2](https://github.com/serverkraken/reusable-workflows/compare/v4.30.1...v4.30.2) (2026-11-16)


### Bug Fixes

* **ci:** Drift bei Flutter, Trivy-Fixtures und Rust-Coverage beheben ([#449](https://github.com/serverkraken/reusable-workflows/issues/449)) ([925cf55](https://github.com/serverkraken/reusable-workflows/commit/925cf5574f3d3d577bfd40f945d83748a06d9976))

## [4.30.1](https://github.com/serverkraken/reusable-workflows/compare/v4.30.0...v4.30.1) (2026-10-25)


### Documentation

* AGENTS.md mit Katalog-Überblick ([#439](https://github.com/serverkraken/reusable-workflows/issues/439)) ([d6c0816](https://github.com/serverkraken/reusable-workflows/commit/d6c0816c8a8c94d3a4c67eb35a9621321be0d76b))
* **v5:** Entwurf fuer den Token-Vertrag (D-1) ([#404](https://github.com/serverkraken/reusable-workflows/issues/404)) ([ba77c79](https://github.com/serverkraken/reusable-workflows/commit/ba77c7918a7de39fade943c0389c774bafbaf057))

## [4.30.0](https://github.com/serverkraken/reusable-workflows/compare/v4.29.0...v4.30.0) (2026-10-21)


### Features

* **tofu-plan-apply:** frisch planen und anwenden nach Merge/Release; fix(tofu-apply): tfplan-Pfad ([#436](https://github.com/serverkraken/reusable-workflows/issues/436)) ([4b994a1](https://github.com/serverkraken/reusable-workflows/commit/4b994a1dbceca08dc4684260cfbec1696fe1ec73))

## [4.29.0](https://github.com/serverkraken/reusable-workflows/compare/v4.28.2...v4.29.0) (2026-10-21)


### Features

* **docker-build:** build_secret_repos — scoped App-Token als BuildKit-Secret ([#434](https://github.com/serverkraken/reusable-workflows/issues/434)) ([9ea7187](https://github.com/serverkraken/reusable-workflows/commit/9ea7187df7a31f3d815b4f71aa8ac4e4214d1874))

## [4.28.2](https://github.com/serverkraken/reusable-workflows/compare/v4.28.1...v4.28.2) (2026-10-06)


### Bug Fixes

* **test-rust:** Schwelle in der Shell pruefen statt per --fail-under-lines ([#429](https://github.com/serverkraken/reusable-workflows/issues/429)) ([63a9295](https://github.com/serverkraken/reusable-workflows/commit/63a929552457fcf7f0e608d3dcb2c80d1cd8d37e))

## [4.28.1](https://github.com/serverkraken/reusable-workflows/compare/v4.28.0...v4.28.1) (2026-10-06)


### Bug Fixes

* **test-rust:** Coverage-Bericht nur einmal und nur als Summe erzeugen ([#427](https://github.com/serverkraken/reusable-workflows/issues/427)) ([f30698f](https://github.com/serverkraken/reusable-workflows/commit/f30698fa89840976a068b0e3cf5cef91981780c6))

## [4.28.0](https://github.com/serverkraken/reusable-workflows/compare/v4.27.0...v4.28.0) (2026-09-20)


### Features

* **test-python:** timeout_minutes als Eingabe, Vorgabe bleibt 30 ([#419](https://github.com/serverkraken/reusable-workflows/issues/419)) ([160dad1](https://github.com/serverkraken/reusable-workflows/commit/160dad12c63162faaa7cc4253c1721a325e771de))

## [4.27.0](https://github.com/serverkraken/reusable-workflows/compare/v4.26.0...v4.27.0) (2026-09-12)


### Features

* **security:** auto-skip SARIF upload on private repos ([#412](https://github.com/serverkraken/reusable-workflows/issues/412)) ([b970ee0](https://github.com/serverkraken/reusable-workflows/commit/b970ee0a0490fb8c34cf16db405668f93b06dd47))
* **test-rust:** timeout_minutes als Eingabe, Vorgabe bleibt 30 ([#413](https://github.com/serverkraken/reusable-workflows/issues/413)) ([5ef6227](https://github.com/serverkraken/reusable-workflows/commit/5ef6227bdefea9d1bf6c98f0ce9c27e08f930f9e))


### Bug Fixes

* **ci:** Dry-Runs raus aus der repo-weiten Push-Gruppe — sie pushen nichts ([#416](https://github.com/serverkraken/reusable-workflows/issues/416)) ([9ea77d9](https://github.com/serverkraken/reusable-workflows/commit/9ea77d938e410fcc55c266e723018b0ee57c9403))
* **detect:** die Komponentenreihenfolge hing an der readdir-Laune des Dateisystems ([#414](https://github.com/serverkraken/reusable-workflows/issues/414)) ([3204a66](https://github.com/serverkraken/reusable-workflows/commit/3204a667e8c969701295996b6485600faa0ff6ab))

## [4.26.0](https://github.com/serverkraken/reusable-workflows/compare/v4.25.0...v4.26.0) (2026-08-28)


### Features

* Postgres-Backend als erste Wahl für den State ([#409](https://github.com/serverkraken/reusable-workflows/issues/409)) ([1e81d4b](https://github.com/serverkraken/reusable-workflows/commit/1e81d4b814af94c20e397b9470eab81839cc407f))

## [4.25.0](https://github.com/serverkraken/reusable-workflows/compare/v4.24.0...v4.25.0) (2026-08-28)


### Features

* OpenTofu Apply, Destroy, Unlock und Drift — plus Reparatur der Renovate-Marker ([#407](https://github.com/serverkraken/reusable-workflows/issues/407)) ([c1610e6](https://github.com/serverkraken/reusable-workflows/commit/c1610e65f468871306c47a83c7d024b025ee0e99))

## [4.24.0](https://github.com/serverkraken/reusable-workflows/compare/v4.23.0...v4.24.0) (2026-08-27)


### Features

* IaC- und Shell-Atome für den Katalog ([#405](https://github.com/serverkraken/reusable-workflows/issues/405)) ([6d7608d](https://github.com/serverkraken/reusable-workflows/commit/6d7608d1a64a95cd0fc2af653887b286d5394bbd))

## [4.23.0](https://github.com/serverkraken/reusable-workflows/compare/v4.22.1...v4.23.0) (2026-08-27)


### Features

* **fixtures:** die build_runner-Vorgabe der Flutter-Atome lief nie ([#403](https://github.com/serverkraken/reusable-workflows/issues/403)) ([408c1f6](https://github.com/serverkraken/reusable-workflows/commit/408c1f618b98dd88b692a1e9c82fa74ef0de79f0))
* **onboard:** der Prerelease-Trigger war fest auf develop gebacken ([#400](https://github.com/serverkraken/reusable-workflows/issues/400)) ([83a058a](https://github.com/serverkraken/reusable-workflows/commit/83a058a89af8692881d2e3dcfc62819972cb6b32))


### Bug Fixes

* **templates:** e2e.yml quotet Skript und Cron jetzt selbst ([#402](https://github.com/serverkraken/reusable-workflows/issues/402)) ([ed6ca55](https://github.com/serverkraken/reusable-workflows/commit/ed6ca5548141b11f5076b68a0cc3919b2c998414))

## [4.22.1](https://github.com/serverkraken/reusable-workflows/compare/v4.22.0...v4.22.1) (2026-08-27)


### Bug Fixes

* **ci:** zu enge Rechte am Aufrufer killten den ganzen Lauf ohne jede Meldung ([#397](https://github.com/serverkraken/reusable-workflows/issues/397)) ([c13eab0](https://github.com/serverkraken/reusable-workflows/commit/c13eab0b47c2a16744939fa4e34f83045a7de8e5))

## [4.22.0](https://github.com/serverkraken/reusable-workflows/compare/v4.21.10...v4.22.0) (2026-08-27)


### Features

* **atoms:** der scharfe Pfad von vier Publish-Atomen lief nie ([#395](https://github.com/serverkraken/reusable-workflows/issues/395)) ([9346816](https://github.com/serverkraken/reusable-workflows/commit/934681620e47fd6e94d68b7d5a8dbd542e069b17))

## [4.21.10](https://github.com/serverkraken/reusable-workflows/compare/v4.21.9...v4.21.10) (2026-08-27)


### Bug Fixes

* **atoms:** leeres runs_on liess 25 Atome auf einem beliebigen Runner arbeiten ([#393](https://github.com/serverkraken/reusable-workflows/issues/393)) ([fc84692](https://github.com/serverkraken/reusable-workflows/commit/fc84692cc26e298e79b6db3062fc2222a6bf12e3))

## [4.21.9](https://github.com/serverkraken/reusable-workflows/compare/v4.21.8...v4.21.9) (2026-08-27)


### Bug Fixes

* **cleanup-images:** der Prune scheiterte an GitHubs letzter getaggter Version ([#391](https://github.com/serverkraken/reusable-workflows/issues/391)) ([61d0f46](https://github.com/serverkraken/reusable-workflows/commit/61d0f4670ecd648316fa35fbb54366b180678a83))

## [4.21.8](https://github.com/serverkraken/reusable-workflows/compare/v4.21.7...v4.21.8) (2026-08-27)


### Bug Fixes

* **onboard:** die beiden Engines liefen nebeneinander, ohne je verglichen zu werden ([#388](https://github.com/serverkraken/reusable-workflows/issues/388)) ([ecd703e](https://github.com/serverkraken/reusable-workflows/commit/ecd703e18343312b8c3a1829ed3c23439a7a6ab2))

## [4.21.7](https://github.com/serverkraken/reusable-workflows/compare/v4.21.6...v4.21.7) (2026-08-27)


### Bug Fixes

* **sweep:** gescheiterter PR-Check galt als "kein PR", zwei Workflows pushten gegeneinander, und der Klon-Pfad war ungeprueft ([#385](https://github.com/serverkraken/reusable-workflows/issues/385)) ([d8518c3](https://github.com/serverkraken/reusable-workflows/commit/d8518c3a22538250a80f3ddb154d9feaca12997f))

## [4.21.6](https://github.com/serverkraken/reusable-workflows/compare/v4.21.5...v4.21.6) (2026-08-27)


### Bug Fixes

* **atome:** Monorepo-Stille, unerreichbarer Daemon als "sauber", SARIF nie hochgeladen ([#383](https://github.com/serverkraken/reusable-workflows/issues/383)) ([f7faf9c](https://github.com/serverkraken/reusable-workflows/commit/f7faf9cc1d2bb792265265691dbd93575462e910))

## [4.21.5](https://github.com/serverkraken/reusable-workflows/compare/v4.21.4...v4.21.5) (2026-08-27)


### Bug Fixes

* **atome:** Pruefungen, die bestehen, ohne etwas geprueft zu haben ([#380](https://github.com/serverkraken/reusable-workflows/issues/380)) ([6113c2c](https://github.com/serverkraken/reusable-workflows/commit/6113c2c977d4ca529d1288fc9a8480611f353005))
* **go:** halbe Renderdatei, Panic nach den Mutationen und ein Lauf ohne Frist ([#382](https://github.com/serverkraken/reusable-workflows/issues/382)) ([9cadf76](https://github.com/serverkraken/reusable-workflows/commit/9cadf766da5091eff36da5f925564d58edbf4c3b))

## [4.21.4](https://github.com/serverkraken/reusable-workflows/compare/v4.21.3...v4.21.4) (2026-08-27)


### Bug Fixes

* **manifest:** Cron-Bereiche, BOM, Flow-Mappings, app_version an der Wurzel und eine unechte Vereinigung ([#377](https://github.com/serverkraken/reusable-workflows/issues/377)) ([e987f24](https://github.com/serverkraken/reusable-workflows/commit/e987f245f2b8927b816628a3bec76ef13946c0ec))
* **scripts:** Version als Regex, unmaskierte Annotationen, spaete Modus-Pruefung und kollidierende Badge-Namen ([#379](https://github.com/serverkraken/reusable-workflows/issues/379)) ([14e0c0c](https://github.com/serverkraken/reusable-workflows/commit/14e0c0c59ea4370f26401e5fa775ae9ac2c6cc47))

## [4.21.3](https://github.com/serverkraken/reusable-workflows/compare/v4.21.2...v4.21.3) (2026-08-27)


### Bug Fixes

* **scripts:** Float-Tag-Pin, Seite-1-Kappungen und die eigene Ausgabe als Legacy ([#375](https://github.com/serverkraken/reusable-workflows/issues/375)) ([cfa9a69](https://github.com/serverkraken/reusable-workflows/commit/cfa9a694953196bb5434a8b4f21342277b2da91a))

## [4.21.2](https://github.com/serverkraken/reusable-workflows/compare/v4.21.1...v4.21.2) (2026-08-26)


### Bug Fixes

* **templates:** Cleanup putzte nur die release-faehigen Images, prerelease pusht aber alle ([#372](https://github.com/serverkraken/reusable-workflows/issues/372)) ([71ac276](https://github.com/serverkraken/reusable-workflows/commit/71ac276a05316a99833ec42bb3a8ce5647c8e1df))
* **templates:** eine einzelne Nicht-Wurzel-Komponente wurde nie gebaut - grün und still ([#374](https://github.com/serverkraken/reusable-workflows/issues/374)) ([bd7bd36](https://github.com/serverkraken/reusable-workflows/commit/bd7bd36cdd400d9308e1b6c99ac8db7c25caaebd))

## [4.21.1](https://github.com/serverkraken/reusable-workflows/compare/v4.21.0...v4.21.1) (2026-08-26)


### Bug Fixes

* **detect:** helm-only Manifest-Schluessel an einer Nicht-Helm-Komponente blieben stumm ([#371](https://github.com/serverkraken/reusable-workflows/issues/371)) ([565c110](https://github.com/serverkraken/reusable-workflows/commit/565c110b528ade75b8a290f0ff588b9619a31e75))
* **onboard:** ein GitOps-Repo ohne Workload-Manifeste bekam einen Job, der nur scheitern kann ([#369](https://github.com/serverkraken/reusable-workflows/issues/369)) ([c54efcd](https://github.com/serverkraken/reusable-workflows/commit/c54efcd154664100ee98f73a14e8807079310e61))
* **templates:** prerelease-on-push baute nur die erste Komponente ([#367](https://github.com/serverkraken/reusable-workflows/issues/367)) ([ec2da0c](https://github.com/serverkraken/reusable-workflows/commit/ec2da0c3db548b5601b46a0aaf9060db306acfbc))
* **templates:** Trigger und Dispatch-Inputs richteten sich nach der falschen Komponente ([#370](https://github.com/serverkraken/reusable-workflows/issues/370)) ([73bd212](https://github.com/serverkraken/reusable-workflows/commit/73bd21238e30b033d1e0e9a18c20c31382474b8b))

## [4.21.0](https://github.com/serverkraken/reusable-workflows/compare/v4.20.2...v4.21.0) (2026-08-26)


### Features

* **release:** der öffentliche Orchestrator war nie aufgerufen worden ([#365](https://github.com/serverkraken/reusable-workflows/issues/365)) ([9683dd3](https://github.com/serverkraken/reusable-workflows/commit/9683dd3e0cd7dea633ff6ff83531ea671dd9ad81))


### Bug Fixes

* **nightly:** eine behobene Regression blieb für immer offen ([#364](https://github.com/serverkraken/reusable-workflows/issues/364)) ([6008dd0](https://github.com/serverkraken/reusable-workflows/commit/6008dd0270ff8a2fecdd836d1abac73e924dfbab))

## [4.20.2](https://github.com/serverkraken/reusable-workflows/compare/v4.20.1...v4.20.2) (2026-08-26)


### Bug Fixes

* **drift:** ein Adopter ohne Ergebnis verschwand still aus dem Bericht ([#363](https://github.com/serverkraken/reusable-workflows/issues/363)) ([c6dc1f1](https://github.com/serverkraken/reusable-workflows/commit/c6dc1f198ddff3620e59c22096587aaef8633fc0))
* **sweep:** ein gescheitertes enumerate meldete gar nichts ([#361](https://github.com/serverkraken/reusable-workflows/issues/361)) ([6851261](https://github.com/serverkraken/reusable-workflows/commit/68512617b8ae197789e33923e905a811fb07a3f2))

## [4.20.1](https://github.com/serverkraken/reusable-workflows/compare/v4.20.0...v4.20.1) (2026-08-26)


### Bug Fixes

* **gh:** der Adapter verschluckte Fehler und machte die Fehlerbehandlung darüber zu totem Code ([#356](https://github.com/serverkraken/reusable-workflows/issues/356)) ([1fb101a](https://github.com/serverkraken/reusable-workflows/commit/1fb101a10a2429507cda6e9d2b9f999b3ea32621))
* **templates:** Profildaten in string-Eingaengen quoten, sonst kippt der Typ ([#358](https://github.com/serverkraken/reusable-workflows/issues/358)) ([cfb272b](https://github.com/serverkraken/reusable-workflows/commit/cfb272bcd7cccae09eb04e4187bd88c8faf3916e))

## [4.20.0](https://github.com/serverkraken/reusable-workflows/compare/v4.19.0...v4.20.0) (2026-08-26)


### Features

* **badges:** der Katalog nutzt jetzt seine eigenen Badges ([#350](https://github.com/serverkraken/reusable-workflows/issues/350)) ([04fdcfe](https://github.com/serverkraken/reusable-workflows/commit/04fdcfea0418aa1b02e3747bba1c9810d966d298))


### Bug Fixes

* **detect:** ein unlesbares Verzeichnis war ein leeres Ergebnis, kein Fehler ([#346](https://github.com/serverkraken/reusable-workflows/issues/346)) ([04fdfb3](https://github.com/serverkraken/reusable-workflows/commit/04fdfb30d3a14e82759549b9073bc01b71ea1a9f))
* **sarif:** Artefakt-Indizes wurden nicht umgeschrieben, nur die Regel-Indizes ([#351](https://github.com/serverkraken/reusable-workflows/issues/351)) ([15e56a7](https://github.com/serverkraken/reusable-workflows/commit/15e56a7b41f41052cc08bd0c55eb9343a1021ba1))
* **setup:** ein Release-Archiv ohne Binary galt als erfolgreiche Installation ([#345](https://github.com/serverkraken/reusable-workflows/issues/345)) ([f3d0d2d](https://github.com/serverkraken/reusable-workflows/commit/f3d0d2de46a9a93cb26425e99db3491122186b37))
* **trivy:** ein Duplikat, das inhaltlich abweicht, verschwand stillschweigend ([#353](https://github.com/serverkraken/reusable-workflows/issues/353)) ([0ef8959](https://github.com/serverkraken/reusable-workflows/commit/0ef89595985f8e8081ab346ada0617c86ad46b4c))

## [4.19.0](https://github.com/serverkraken/reusable-workflows/compare/v4.18.13...v4.19.0) (2026-08-26)


### Features

* **docker-build:** Docker-Hub-Login, damit Basis-Image-Pulls nicht anonym laufen ([#344](https://github.com/serverkraken/reusable-workflows/issues/344)) ([6205a69](https://github.com/serverkraken/reusable-workflows/commit/6205a696acf8c251ced446d080c8c3d1bd5220eb))


### Bug Fixes

* **atoms:** kein Fork-Guard auf dem aufrufer-bestimmten `ref` (D-9) ([#342](https://github.com/serverkraken/reusable-workflows/issues/342)) ([763a22e](https://github.com/serverkraken/reusable-workflows/commit/763a22efe1c8b7cd1c5439a4273c670228afa428))
* **cli:** Schreibfehler auf den Vertragsausgaben wurden verworfen (C-8) ([#339](https://github.com/serverkraken/reusable-workflows/issues/339)) ([b24ce20](https://github.com/serverkraken/reusable-workflows/commit/b24ce20899c761f03ae9e032601fe5c4e45c76d5))
* **docker-build:** Manifest-Tag direkt nach dem Erzeugen nicht lesbar bricht den Release ab ([#343](https://github.com/serverkraken/reusable-workflows/issues/343)) ([abcd71d](https://github.com/serverkraken/reusable-workflows/commit/abcd71d29d67fc502f716d7c2e5937420836cad9))


### Documentation

* **readme:** ein Pin friert die Workflow-Datei ein, nicht die nachgeladenen Skripte (D-11) ([#340](https://github.com/serverkraken/reusable-workflows/issues/340)) ([38a2e71](https://github.com/serverkraken/reusable-workflows/commit/38a2e7170c4b375a87426fae7e2754cca2699d79))

## [4.18.13](https://github.com/serverkraken/reusable-workflows/compare/v4.18.12...v4.18.13) (2026-08-26)


### Bug Fixes

* **defaults:** fehlender Marker nach angewandtem Tier 2 war lautlos (H-15) ([#338](https://github.com/serverkraken/reusable-workflows/issues/338)) ([205e1fc](https://github.com/serverkraken/reusable-workflows/commit/205e1fcf917cd71fa1ad3feacf9e2316f9c012e9))
* **detect:** Komponenten drei Ebenen tief fielen in der Bash-Engine raus (B-12) ([#336](https://github.com/serverkraken/reusable-workflows/issues/336)) ([0812ca7](https://github.com/serverkraken/reusable-workflows/commit/0812ca71d495bf8c8e0a10cfa047686f95972fa8))
* **release:** ein gescheiterter Release-Lauf wurde nach dem Neustart still gruen (F-1) ([#334](https://github.com/serverkraken/reusable-workflows/issues/334)) ([14b451b](https://github.com/serverkraken/reusable-workflows/commit/14b451b1192407620e1afa42fe36f613f3b102d5))
* **templates:** Konfiguration und Manifest schluesselten dasselbe Paket verschieden (A-2) ([#337](https://github.com/serverkraken/reusable-workflows/issues/337)) ([0009e14](https://github.com/serverkraken/reusable-workflows/commit/0009e14c6c77d395eb71860676981cc5a7bda54a))

## [4.18.12](https://github.com/serverkraken/reusable-workflows/compare/v4.18.11...v4.18.12) (2026-08-26)


### Bug Fixes

* **detect:** die Chart-Version kam aus einer Abhaengigkeit (B-9) ([#333](https://github.com/serverkraken/reusable-workflows/issues/333)) ([dfcc322](https://github.com/serverkraken/reusable-workflows/commit/dfcc3221c45efc489477e019d9c41a001d5c0db8))
* **detect:** pnpm-Workspace in Flow-Schreibweise wurde nicht gelesen (H-9) ([#332](https://github.com/serverkraken/reusable-workflows/issues/332)) ([3d4ad7d](https://github.com/serverkraken/reusable-workflows/commit/3d4ad7dbd3e68cc8d3cf6ef9756b20fb87d79229))
* **release:** gebaut wurden zwei Architekturen, gescannt eine (F-2) ([#330](https://github.com/serverkraken/reusable-workflows/issues/330)) ([c9a25db](https://github.com/serverkraken/reusable-workflows/commit/c9a25db2c306ae2decc85567079f6f6316665c47))

## [4.18.11](https://github.com/serverkraken/reusable-workflows/compare/v4.18.10...v4.18.11) (2026-08-26)


### Bug Fixes

* **detect:** `keep` und `e2e.script` durften Dateien nennen, die es nicht gibt (A-3, A-4) ([#328](https://github.com/serverkraken/reusable-workflows/issues/328)) ([6fe8220](https://github.com/serverkraken/reusable-workflows/commit/6fe82202fcce26ad66fe70c5f1591f00025d0990))
* **manifest:** `context` durfte eine entfernte Build-Quelle sein (A-1) ([#325](https://github.com/serverkraken/reusable-workflows/issues/325)) ([8880201](https://github.com/serverkraken/reusable-workflows/commit/8880201d92e3878e153984c88bcf426596224875))
* **sweep:** der GH_TOKEN stand im argv von git clone (H-16) ([#329](https://github.com/serverkraken/reusable-workflows/issues/329)) ([9c5c68a](https://github.com/serverkraken/reusable-workflows/commit/9c5c68aa9e09e7ca5ad9e6694876883c6536b8ce))

## [4.18.10](https://github.com/serverkraken/reusable-workflows/compare/v4.18.9...v4.18.10) (2026-08-26)


### Bug Fixes

* **detect:** der erzwungene Release-Typ erreichte nie die gerenderte Datei (B-4, H-6) ([#322](https://github.com/serverkraken/reusable-workflows/issues/322)) ([9121f4c](https://github.com/serverkraken/reusable-workflows/commit/9121f4c2a1a214974b6f98c5efcdc30623aa7e42))
* **preview:** --out durfte in den Quell- und in den Katalogbaum schreiben (B-7) ([#324](https://github.com/serverkraken/reusable-workflows/issues/324)) ([1da960a](https://github.com/serverkraken/reusable-workflows/commit/1da960a86f228a9ab1c09c880d201d2ff5ab239f))
* **render:** der Lock ging am Symlink-Riegel vorbei (C-7) ([#323](https://github.com/serverkraken/reusable-workflows/issues/323)) ([1fff396](https://github.com/serverkraken/reusable-workflows/commit/1fff3968033b4f2d5b39016fa702541d8583d230))
* **render:** ghcr.io//charts — der Rueckfall lag eine Funktion weiter und wurde nicht angewandt ([#320](https://github.com/serverkraken/reusable-workflows/issues/320)) ([6c975eb](https://github.com/serverkraken/reusable-workflows/commit/6c975eb5fa934f942525d0a52df4d1c625634c60))

## [4.18.9](https://github.com/serverkraken/reusable-workflows/compare/v4.18.8...v4.18.9) (2026-08-26)


### Bug Fixes

* **detect:** die Regel fuer Image-Namen stand zweimal da - und nur eine wurde verschaerft ([#317](https://github.com/serverkraken/reusable-workflows/issues/317)) ([d7e79d9](https://github.com/serverkraken/reusable-workflows/commit/d7e79d96f0b11c394d8359358bb7a9f82a779906))
* **detect:** Grossbuchstaben aus Verzeichnisnamen landeten im OCI-Image-Namen ([#316](https://github.com/serverkraken/reusable-workflows/issues/316)) ([0380e3d](https://github.com/serverkraken/reusable-workflows/commit/0380e3d815b4f97934214126b15887ad27448ca9))
* **detect:** mehrdeutige Sprachsignale — unentrinnbare Absage, stilles Raten, und ein Gate dagegen ([#319](https://github.com/serverkraken/reusable-workflows/issues/319)) ([fb73364](https://github.com/serverkraken/reusable-workflows/commit/fb73364db7c67990411a9cdd767f28475d25f367))
* **detect:** unsichtbare Zeichen am Zeilenende entschieden ueber die Auslieferung ([#318](https://github.com/serverkraken/reusable-workflows/issues/318)) ([c32d595](https://github.com/serverkraken/reusable-workflows/commit/c32d5950454e3341bcf58e25e128c8c2b54bc548))
* **drift:** Ein Lock-Eintrag konnte drift aus dem Repo herausfuehren ([#314](https://github.com/serverkraken/reusable-workflows/issues/314)) ([f418c60](https://github.com/serverkraken/reusable-workflows/commit/f418c605b0bdd7e646d5e6aa5a4f37c6aa5b9bcb))

## [4.18.8](https://github.com/serverkraken/reusable-workflows/compare/v4.18.7...v4.18.8) (2026-08-26)


### Bug Fixes

* **detect:** Drei weitere Walker verwarfen Dateisystemfehler ([#310](https://github.com/serverkraken/reusable-workflows/issues/310)) ([36feed4](https://github.com/serverkraken/reusable-workflows/commit/36feed4c72b48ac370c5e4e3534a1bccec535a9a))
* **detect:** go.work-Pfade wurden doch nicht eingegrenzt ([#309](https://github.com/serverkraken/reusable-workflows/issues/309)) ([24299f7](https://github.com/serverkraken/reusable-workflows/commit/24299f7ed5cc820677dd081e37b0a74232f2af1a))
* **detect:** Zwei Komponenten teilten sich einen release-please-Paketnamen ([#313](https://github.com/serverkraken/reusable-workflows/issues/313)) ([63a29ea](https://github.com/serverkraken/reusable-workflows/commit/63a29ea4b0a34fe349635a11c43b0654dc3d4231))
* **sweep:** Ein API-Fehler sah aus wie ein Ergebnis ([#312](https://github.com/serverkraken/reusable-workflows/issues/312)) ([590b227](https://github.com/serverkraken/reusable-workflows/commit/590b22732208bef1b040fedd0a4dc51c1e0378d3))

## [4.18.7](https://github.com/serverkraken/reusable-workflows/compare/v4.18.6...v4.18.7) (2026-08-25)


### Bug Fixes

* **detect:** Ein Cargo-Glob wurde woertlich zur Komponente ([#308](https://github.com/serverkraken/reusable-workflows/issues/308)) ([ce115ca](https://github.com/serverkraken/reusable-workflows/commit/ce115caca6207eaa192c7025d67a1e29447a5f5f))
* **detect:** Zwei Komponenten leiteten denselben Image-Namen ab ([#305](https://github.com/serverkraken/reusable-workflows/issues/305)) ([db244c9](https://github.com/serverkraken/reusable-workflows/commit/db244c941c5992f8e40e0913e290bb77bd29d646))
* **install-gomplate:** Ein ausgetauschtes Release-Asset waere ungeprueft ausgefuehrt worden ([#301](https://github.com/serverkraken/reusable-workflows/issues/301)) ([6b5a388](https://github.com/serverkraken/reusable-workflows/commit/6b5a388e464e3b01b6cb3eab34c72b531ad9733a))
* **merge-sarif:** Eine abweichende Regel gleicher ID verschwand kommentarlos ([#302](https://github.com/serverkraken/reusable-workflows/issues/302)) ([0dd50f5](https://github.com/serverkraken/reusable-workflows/commit/0dd50f5623ecf1b2b585ea79183d75889a80e309))
* **render:** Ein .github-Symlink liess beide Engines ausserhalb des Checkouts schreiben ([#304](https://github.com/serverkraken/reusable-workflows/issues/304)) ([38cab3f](https://github.com/serverkraken/reusable-workflows/commit/38cab3f4ff5a66576a7798c375204db5ac179232))
* **repo-defaults:** Ein Bypass auf die erzwungenen Reviews blieb unsichtbar ([#306](https://github.com/serverkraken/reusable-workflows/issues/306)) ([cc12095](https://github.com/serverkraken/reusable-workflows/commit/cc12095cf80fc975dfcebe21c11a5b6956bf8934))


### Documentation

* H-1 und D-1 eingeordnet, plus ein Kommentar, der nicht stimmte ([#307](https://github.com/serverkraken/reusable-workflows/issues/307)) ([d5a3258](https://github.com/serverkraken/reusable-workflows/commit/d5a3258018e5a7aa70dfc6c34367bc61f53c6abc))

## [4.18.6](https://github.com/serverkraken/reusable-workflows/compare/v4.18.5...v4.18.6) (2026-08-25)


### Bug Fixes

* **catalog-version:** Ein Prerelease-Tag wurde zum Floating-Major der Adopter ([#296](https://github.com/serverkraken/reusable-workflows/issues/296)) ([b238f95](https://github.com/serverkraken/reusable-workflows/commit/b238f95c706c8e91d64f9360e9088485820c2885))
* **cleanup-images:** Ein abgelaufener Token sah aus wie ein leeres Registry ([#291](https://github.com/serverkraken/reusable-workflows/issues/291)) ([ae3672e](https://github.com/serverkraken/reusable-workflows/commit/ae3672e3a260041ce9583fbb3530177ae29b582a))
* **detect:** Ein unlesbares Verzeichnis liess eine ganze Komponente verschwinden ([#300](https://github.com/serverkraken/reusable-workflows/issues/300)) ([89ef7c6](https://github.com/serverkraken/reusable-workflows/commit/89ef7c6a799879498922b59ccfa1b8f9626a9b95))
* **detect:** Flutter-Erkennung war zwischen Bash und Go uneinig - beide lagen falsch ([#289](https://github.com/serverkraken/reusable-workflows/issues/289)) ([9c05bc5](https://github.com/serverkraken/reusable-workflows/commit/9c05bc5b1fc504c9b46d49eb9e2e9de281fd5fb7))
* **detect:** Vier API-Fehler sahen aus wie Antworten — in beiden Engines ([#297](https://github.com/serverkraken/reusable-workflows/issues/297)) ([3ab3a95](https://github.com/serverkraken/reusable-workflows/commit/3ab3a95303ba81f7beec68a36f89940079b5bd11))
* **flutter-version:** Die SemVer-Pruefung war nur am Anfang verankert ([#299](https://github.com/serverkraken/reusable-workflows/issues/299)) ([448838b](https://github.com/serverkraken/reusable-workflows/commit/448838b47d64794630207169ed6fc243c5ac5573))
* **release-assets:** Ein fremdes Archiv wurde mit gueltiger Pruefsumme veroeffentlicht ([#295](https://github.com/serverkraken/reusable-workflows/issues/295)) ([a999949](https://github.com/serverkraken/reusable-workflows/commit/a9999494bd55cabf4f62219b0171a583df25ed7f))
* **render,kube-lint:** Ein leerer Workflow und ein abgestürzter Linter galten als Erfolg ([#298](https://github.com/serverkraken/reusable-workflows/issues/298)) ([4e3c7fb](https://github.com/serverkraken/reusable-workflows/commit/4e3c7fbe1d3de273c2019f45d8afc449b70c68fd))
* **version-badges:** Zwei Wege, die README eines Adopters zu loeschen - beide gruen ([#294](https://github.com/serverkraken/reusable-workflows/issues/294)) ([b56bad4](https://github.com/serverkraken/reusable-workflows/commit/b56bad4e096dd43f9fffe90d3415b4883e7a0492))


### Documentation

* **contracts:** Warum docker-build als einziges Atom drei runs_on-Inputs hat ([#293](https://github.com/serverkraken/reusable-workflows/issues/293)) ([eecc1cd](https://github.com/serverkraken/reusable-workflows/commit/eecc1cd066633f9d408259e97e979acb01c47404))

## [4.18.5](https://github.com/serverkraken/reusable-workflows/compare/v4.18.4...v4.18.5) (2026-08-25)


### Bug Fixes

* **defaults:** Eine leere Konfigurationsdatei haette den Branch-Schutz abgeraeumt ([#286](https://github.com/serverkraken/reusable-workflows/issues/286)) ([d2350d4](https://github.com/serverkraken/reusable-workflows/commit/d2350d44542bccd701a126fe7f55c9eea7146a88))
* **docs:** Default-Spalte driftete von der Quelle weg - und kein Gate sah hin ([#288](https://github.com/serverkraken/reusable-workflows/issues/288)) ([38ed9b1](https://github.com/serverkraken/reusable-workflows/commit/38ed9b1a90fc28fd11c53beb9bda2476e05fc3b7))
* **kube-validate:** Ein Gate, das nichts geprueft hat, meldete Erfolg ([#285](https://github.com/serverkraken/reusable-workflows/issues/285)) ([b18d014](https://github.com/serverkraken/reusable-workflows/commit/b18d01476bf654d45393e833ceb2e7981dc1393c))
* **render:** Ein Golden schrieb eine Registry fest, die es nicht gibt ([#282](https://github.com/serverkraken/reusable-workflows/issues/282)) ([adf05ac](https://github.com/serverkraken/reusable-workflows/commit/adf05ac3ecafba65ab4c90ffb5a2e5f15c26eb0a))
* **templates:** Ein Punkt im Komponentenpfad machte die ganze Workflow-Datei ungueltig ([#287](https://github.com/serverkraken/reusable-workflows/issues/287)) ([0e02aa4](https://github.com/serverkraken/reusable-workflows/commit/0e02aa4d5f0ed7962a97991a7dc02c5cb535da9b))

## [4.18.4](https://github.com/serverkraken/reusable-workflows/compare/v4.18.3...v4.18.4) (2026-08-25)


### Bug Fixes

* **templates:** Prerelease pushte Images, die nie gescannt wurden ([#280](https://github.com/serverkraken/reusable-workflows/issues/280)) ([c52f051](https://github.com/serverkraken/reusable-workflows/commit/c52f051863d67dce05ec072a3b9974fa18423a22))

## [4.18.3](https://github.com/serverkraken/reusable-workflows/compare/v4.18.2...v4.18.3) (2026-08-25)


### Bug Fixes

* **onboard:** Ein verschlucktes PR-Close meldete "kein PR offen" ([#278](https://github.com/serverkraken/reusable-workflows/issues/278)) ([6bfec21](https://github.com/serverkraken/reusable-workflows/commit/6bfec21f1e9ddb10916044ab7a5a8761ff89e8da))

## [4.18.2](https://github.com/serverkraken/reusable-workflows/compare/v4.18.1...v4.18.2) (2026-08-25)


### Bug Fixes

* **semantic-release:** Der Float-Tag landete auf dem ausgecheckten HEAD, nicht auf dem Release ([#276](https://github.com/serverkraken/reusable-workflows/issues/276)) ([6bef9b5](https://github.com/serverkraken/reusable-workflows/commit/6bef9b57b506b876cf2a68199f9cc8eb99d7dd39))

## [4.18.1](https://github.com/serverkraken/reusable-workflows/compare/v4.18.0...v4.18.1) (2026-08-25)


### Bug Fixes

* **ci:** Zwei Jobs liefen ausserhalb des Required Checks ([#263](https://github.com/serverkraken/reusable-workflows/issues/263)) ([7e5533e](https://github.com/serverkraken/reusable-workflows/commit/7e5533e8c97cff77a2f4b51765547d43264b650b))
* **ci:** Zwei weitere feste Output-Delimiter ([#275](https://github.com/serverkraken/reusable-workflows/issues/275)) ([24b57da](https://github.com/serverkraken/reusable-workflows/commit/24b57dae610d1e41900517d27f9eabc14b875adc))
* **contracts:** Das Contract-Gate war fuer undokumentierte APIs blind ([#262](https://github.com/serverkraken/reusable-workflows/issues/262)) ([19b1e69](https://github.com/serverkraken/reusable-workflows/commit/19b1e694bf28b5b4f95904f8965ff03d62d9ffda))
* **docker-build:** Bewegliche Tags erst nach der Signatur, und attestiert wird der gebaute Commit ([#265](https://github.com/serverkraken/reusable-workflows/issues/265)) ([6c54d85](https://github.com/serverkraken/reusable-workflows/commit/6c54d856ccd1d915adc7f1aa8251c5b78cc42edd))
* **drift:** Der Bash-Pfad meldete "clean", wo der Go-Pfad laengst "error" sagt ([#264](https://github.com/serverkraken/reusable-workflows/issues/264)) ([e22884d](https://github.com/serverkraken/reusable-workflows/commit/e22884d660426d848b412b6415f7d9169436df69))
* **drift:** gescheiterter Vergleich meldet error statt clean, und e2e.yml wird endlich geprueft ([#259](https://github.com/serverkraken/reusable-workflows/issues/259)) ([535ecbe](https://github.com/serverkraken/reusable-workflows/commit/535ecbe4a1c777c6721809130fe29ce0b62905d8))
* **onboard:** Branch-Namen validieren, Whitespace nicht wegloeschen ([#261](https://github.com/serverkraken/reusable-workflows/issues/261)) ([5f9e4cf](https://github.com/serverkraken/reusable-workflows/commit/5f9e4cf7efba71c7b51fe1fd74aed4ebeb200d09))
* **onboard:** Dry-Run mutierte Zieleinstellungen, und Laeufe gegen dasselbe Ziel liefen parallel ([#266](https://github.com/serverkraken/reusable-workflows/issues/266)) ([434fc3f](https://github.com/serverkraken/reusable-workflows/commit/434fc3f6a03d5cbf99731024b674d8cde6745ee7))
* **onboard:** Ein blankes push -f warf Reviewer-Arbeit weg ([#271](https://github.com/serverkraken/reusable-workflows/issues/271)) ([2477c1c](https://github.com/serverkraken/reusable-workflows/commit/2477c1cfa141f458a7b80841a4ccc4b95a94fdc6))
* **onboard:** Keine Sicherheitsgrenze, nur ein gluecklicher Zufall ([#270](https://github.com/serverkraken/reusable-workflows/issues/270)) ([e55e1f0](https://github.com/serverkraken/reusable-workflows/commit/e55e1f0a057b3a2a3b66d813ae3370c273c0c80b))
* **onboard:** Output-Injection im PR-Kommentar, und Fehlerzeilen mit heutigem Datum ([#269](https://github.com/serverkraken/reusable-workflows/issues/269)) ([032889c](https://github.com/serverkraken/reusable-workflows/commit/032889c201a2bde1e08b1b3bd3c3220840021fe1))
* **onboard:** PR B loeschte nach Dateinamen, nicht nach Inhalt ([#267](https://github.com/serverkraken/reusable-workflows/issues/267)) ([1a947ed](https://github.com/serverkraken/reusable-workflows/commit/1a947ed9d46ad826e7423a8e4d342e92a52596b2))
* **prerelease-tag:** Ein Sanitizer, der still danebenliegt, ist schlimmer als keiner ([#268](https://github.com/serverkraken/reusable-workflows/issues/268)) ([c623a10](https://github.com/serverkraken/reusable-workflows/commit/c623a10f68639dcbba505fc1e3a0323182b02778))

## [4.18.0](https://github.com/serverkraken/reusable-workflows/compare/v4.17.1...v4.18.0) (2026-08-25)


### Features

* **onboard:** severity und fail_on_findings je Image im Manifest ([#249](https://github.com/serverkraken/reusable-workflows/issues/249)) ([489d1fb](https://github.com/serverkraken/reusable-workflows/commit/489d1fbc72d0626a93dc6cd2b60e407961a688ea))


### Bug Fixes

* **atoms:** Injection-Pfade ueber env statt Interpolation, plus Gate dagegen ([#252](https://github.com/serverkraken/reusable-workflows/issues/252)) ([05502cf](https://github.com/serverkraken/reusable-workflows/commit/05502cffc2a02adaf56181195ffe740c9d3c491a))
* **cleanup:** Retention zaehlt Releases statt Versionsobjekte ([#255](https://github.com/serverkraken/reusable-workflows/issues/255)) ([31bfe31](https://github.com/serverkraken/reusable-workflows/commit/31bfe31a41574311c208e7bbb330de0cc3380a7e))
* **onboard:** extra-files-Pfad ist paketrelativ, nicht repo-relativ ([#248](https://github.com/serverkraken/reusable-workflows/issues/248)) ([8cd6b21](https://github.com/serverkraken/reusable-workflows/commit/8cd6b21577af040d60de1f2a936334f66b62bf7d))
* **release:** vier Audit-Funde, die ohne Angreifer wirken ([#251](https://github.com/serverkraken/reusable-workflows/issues/251)) ([4145062](https://github.com/serverkraken/reusable-workflows/commit/4145062b26f395da983cc4bbbadcc214cf01f41b))
* SARIF-Slugs und Python-Coverage nachziehen ([#253](https://github.com/serverkraken/reusable-workflows/issues/253)/[#254](https://github.com/serverkraken/reusable-workflows/issues/254) verlorengegangen) ([#257](https://github.com/serverkraken/reusable-workflows/issues/257)) ([2e9c881](https://github.com/serverkraken/reusable-workflows/commit/2e9c88161c543d337a5d9261ab49b2e0b2f7ae85))

## [4.17.1](https://github.com/serverkraken/reusable-workflows/compare/v4.17.0...v4.17.1) (2026-08-25)


### Bug Fixes

* **drift:** Render-Vergleich lief für Manifest-Repos nie ([#244](https://github.com/serverkraken/reusable-workflows/issues/244)) ([77a7a47](https://github.com/serverkraken/reusable-workflows/commit/77a7a479ea24d100605e7ac13af58b464f6f9a15))
* **trivy:** Multi-Plattform-Scan lieferte SARIF, Report und Zählung falsch ([#247](https://github.com/serverkraken/reusable-workflows/issues/247)) ([bfb7d7a](https://github.com/serverkraken/reusable-workflows/commit/bfb7d7ac1cf3f6bcb3ce8fe5ff2c93de2cf1ad89))

## [4.17.0](https://github.com/serverkraken/reusable-workflows/compare/v4.16.1...v4.17.0) (2026-08-25)


### Features

* **onboard:** app_version haelt die appVersion eines Charts auf Stand ([#241](https://github.com/serverkraken/reusable-workflows/issues/241)) ([ca28167](https://github.com/serverkraken/reusable-workflows/commit/ca281673343b5dba5ac0c88e93f9bdff20d860e2))


### Bug Fixes

* **templates:** chart-image-pins klebt am folgenden Job ([#243](https://github.com/serverkraken/reusable-workflows/issues/243)) ([403dc08](https://github.com/serverkraken/reusable-workflows/commit/403dc081640fc03d239a60002d6f98189b09e01a))

## [4.16.1](https://github.com/serverkraken/reusable-workflows/compare/v4.16.0...v4.16.1) (2026-08-24)


### Bug Fixes

* **onboard:** Versions-Seed aus Root- bzw. Komponenten-Tags statt aus dem neuesten Release ([#238](https://github.com/serverkraken/reusable-workflows/issues/238)) ([60362cb](https://github.com/serverkraken/reusable-workflows/commit/60362cbeaa124474de31b5d3bba48395de6847ab))

## [4.16.0](https://github.com/serverkraken/reusable-workflows/compare/v4.15.3...v4.16.0) (2026-08-24)


### Features

* **onboard:** per-image scan options (scanners, upload_sarif) im Adopter-Manifest ([#236](https://github.com/serverkraken/reusable-workflows/issues/236)) ([5f0a1e2](https://github.com/serverkraken/reusable-workflows/commit/5f0a1e2f25179ac2697749734f4d2e02790113c4))

## [4.15.3](https://github.com/serverkraken/reusable-workflows/compare/v4.15.2...v4.15.3) (2026-08-24)


### Bug Fixes

* **cleanup-images:** a package that was never published is a no-op, not a failure ([#234](https://github.com/serverkraken/reusable-workflows/issues/234)) ([5fc363f](https://github.com/serverkraken/reusable-workflows/commit/5fc363f77d42638d6dd79adbc8e79ae3caa87def))

## [4.15.2](https://github.com/serverkraken/reusable-workflows/compare/v4.15.1...v4.15.2) (2026-08-23)


### Bug Fixes

* **templates:** cleanup.yml cleans every image package, not just the repo-name default ([#232](https://github.com/serverkraken/reusable-workflows/issues/232)) ([66c7fb4](https://github.com/serverkraken/reusable-workflows/commit/66c7fb4c9c5eb41d0719d3186a5deb037ab6e6cc))

## [4.15.1](https://github.com/serverkraken/reusable-workflows/compare/v4.15.0...v4.15.1) (2026-08-22)


### Bug Fixes

* **helm-publish:** optional ref input — checkout the released tag, not the event SHA ([#230](https://github.com/serverkraken/reusable-workflows/issues/230)) ([66efc76](https://github.com/serverkraken/reusable-workflows/commit/66efc76d085208fc11fdc9d02e938f33c11e0590))

## [4.15.0](https://github.com/serverkraken/reusable-workflows/compare/v4.14.1...v4.15.0) (2026-08-22)


### Features

* **version-badges:** static SVG version badges and README table per release-please package ([#228](https://github.com/serverkraken/reusable-workflows/issues/228)) ([acbcfa0](https://github.com/serverkraken/reusable-workflows/commit/acbcfa00b1def7b2d2c8d58f2330c5a06d6b1de1))


### Bug Fixes

* **templates:** e2e.yml triggers on full-semver tags only and serialises runs ([#227](https://github.com/serverkraken/reusable-workflows/issues/227)) ([7544dd0](https://github.com/serverkraken/reusable-workflows/commit/7544dd07c214cafb78228fb48141ed4d4a56a727))

## [4.14.1](https://github.com/serverkraken/reusable-workflows/compare/v4.14.0...v4.14.1) (2026-08-21)


### Bug Fixes

* **templates:** publish chart components to the org-wide ghcr.io/&lt;owner&gt;/charts namespace ([#225](https://github.com/serverkraken/reusable-workflows/issues/225)) ([e20df51](https://github.com/serverkraken/reusable-workflows/commit/e20df51cb532c564f500f3215d60a55cff9e0765))

## [4.14.0](https://github.com/serverkraken/reusable-workflows/compare/v4.13.2...v4.14.0) (2026-08-21)


### Features

* **onboard:** adopter manifest and per-component releases ([#223](https://github.com/serverkraken/reusable-workflows/issues/223)) ([c7140f6](https://github.com/serverkraken/reusable-workflows/commit/c7140f653a19658ca3c12498e0e38894fa12fb1c))


### Documentation

* **operations:** § 11 accuracy ([c7140f6](https://github.com/serverkraken/reusable-workflows/commit/c7140f653a19658ca3c12498e0e38894fa12fb1c))

## [4.13.2](https://github.com/serverkraken/reusable-workflows/compare/v4.13.1...v4.13.2) (2026-08-20)


### Bug Fixes

* **e2e-kind:** follow-up — unbreak renovate managers, doc + atom polish ([#221](https://github.com/serverkraken/reusable-workflows/issues/221)) ([78ed5b9](https://github.com/serverkraken/reusable-workflows/commit/78ed5b9911995ab01097eb891a1c32c090aa1bda))

## [4.13.1](https://github.com/serverkraken/reusable-workflows/compare/v4.13.0...v4.13.1) (2026-08-20)


### Bug Fixes

* **nightly:** grant security-events to satisfy kube-lint's permission cap ([#218](https://github.com/serverkraken/reusable-workflows/issues/218)) ([e822e8e](https://github.com/serverkraken/reusable-workflows/commit/e822e8ee3985538e0a71c8ac032c5b765e3cf87f))

## [4.13.0](https://github.com/serverkraken/reusable-workflows/compare/v4.12.0...v4.13.0) (2026-08-20)


### Features

* e2e-kind atom — kind e2e on self-hosted runners ([#216](https://github.com/serverkraken/reusable-workflows/issues/216)) ([33188ca](https://github.com/serverkraken/reusable-workflows/commit/33188ca3d3f679a5ce2a8f1dc1e3586e3928aa54))

## [4.12.0](https://github.com/serverkraken/reusable-workflows/compare/v4.11.0...v4.12.0) (2026-08-18)


### Features

* **trivy:** surface findings in step summary, annotations and code-scanning link ([#215](https://github.com/serverkraken/reusable-workflows/issues/215)) ([670408d](https://github.com/serverkraken/reusable-workflows/commit/670408dd48e540d376c18d45d7784a89b076cd77))


### Bug Fixes

* **release-flutter-android:** derive rc versions only from exact version tags ([#213](https://github.com/serverkraken/reusable-workflows/issues/213)) ([c3df8ea](https://github.com/serverkraken/reusable-workflows/commit/c3df8ea534116853210fe94d527bb705f4e01aa3))

## [4.11.0](https://github.com/serverkraken/reusable-workflows/compare/v4.10.2...v4.11.0) (2026-07-29)


### Features

* build-flutter-android PR-time compile gate + ci-android.yml onboarding ([#212](https://github.com/serverkraken/reusable-workflows/issues/212)) ([e42f3e9](https://github.com/serverkraken/reusable-workflows/commit/e42f3e9385b78d32dfe9dfcab818f7b47e451dd0))


### Documentation

* README auf Deutsch mit Architektur-Diagrammen und Repo-Logo ([ce533cc](https://github.com/serverkraken/reusable-workflows/commit/ce533cc91ae334e00630d98d3a3b63895b900027))

## [4.10.2](https://github.com/serverkraken/reusable-workflows/compare/v4.10.1...v4.10.2) (2026-07-28)


### Bug Fixes

* **trivy-fs:** honor adopter .trivyignore.yaml ([#209](https://github.com/serverkraken/reusable-workflows/issues/209)) ([a0b83e8](https://github.com/serverkraken/reusable-workflows/commit/a0b83e8fe1ea0d9a8224866c871c636ba97e23ff))

## [4.10.1](https://github.com/serverkraken/reusable-workflows/compare/v4.10.0...v4.10.1) (2026-07-26)


### Bug Fixes

* **catalog:** bats assertion hygiene + June codex-review findings ([#201](https://github.com/serverkraken/reusable-workflows/issues/201)) ([539d5c0](https://github.com/serverkraken/reusable-workflows/commit/539d5c0a0cc244cecd25c15014576f62918a319d))
* **docker-build:** never fail a build on GHA cache export errors ([#202](https://github.com/serverkraken/reusable-workflows/issues/202)) ([6afd93d](https://github.com/serverkraken/reusable-workflows/commit/6afd93d50a1512a3c3d590346f5e5afa5bfecd6d))

## [4.10.0](https://github.com/serverkraken/reusable-workflows/compare/v4.9.0...v4.10.0) (2026-07-26)


### Features

* **flutter:** fast path — emulator out, SDK cache opt-in, timeouts 30/45/45 ([#200](https://github.com/serverkraken/reusable-workflows/issues/200)) ([9d23f2b](https://github.com/serverkraken/reusable-workflows/commit/9d23f2bd0255559351d3669c704273ea3a8ee582))
* **onboard-defaults:** add Go apply-defaults command ([#176](https://github.com/serverkraken/reusable-workflows/issues/176)) ([33a1ac0](https://github.com/serverkraken/reusable-workflows/commit/33a1ac0b08f35da3f4216eb1c8504cae87fb6448))
* **onboard-drift:** add Go drift command and opt-in action path ([#174](https://github.com/serverkraken/reusable-workflows/issues/174)) ([db2bb8d](https://github.com/serverkraken/reusable-workflows/commit/db2bb8d4460e08ff02015c952822d09f09554003))
* **onboard-render:** add Go render command ([#175](https://github.com/serverkraken/reusable-workflows/issues/175)) ([b09b7eb](https://github.com/serverkraken/reusable-workflows/commit/b09b7eb80fb08bcde7c23001e65e02094a7acc5b))
* **onboard:** add Go detect CLI and opt-in workflow rollout ([#173](https://github.com/serverkraken/reusable-workflows/issues/173)) ([75cc381](https://github.com/serverkraken/reusable-workflows/commit/75cc3817362883f2c0e721e6200e202a0912b4ee))
* **sk-workflows:** add local preview command ([#181](https://github.com/serverkraken/reusable-workflows/issues/181)) ([8f807d9](https://github.com/serverkraken/reusable-workflows/commit/8f807d97a28875e3074d1eca3c7e6de3f88017bc))
* **sk-workflows:** add setup action and release assets ([#177](https://github.com/serverkraken/reusable-workflows/issues/177)) ([fb8708e](https://github.com/serverkraken/reusable-workflows/commit/fb8708efc08c9c641bac78cd4d6c4ae08940fafe))
* **sk-workflows:** default operational workflows to go ([#179](https://github.com/serverkraken/reusable-workflows/issues/179)) ([bfbff98](https://github.com/serverkraken/reusable-workflows/commit/bfbff98bda4938c1600b06a0a94e5737df7021e1))
* **sk-workflows:** roll out Go CLI migration ([67b5617](https://github.com/serverkraken/reusable-workflows/commit/67b561724befd93d6ce480ab45355d54cf097bac))
* **sk-workflows:** roll out Go CLI migration ([#189](https://github.com/serverkraken/reusable-workflows/issues/189)) ([67b5617](https://github.com/serverkraken/reusable-workflows/commit/67b561724befd93d6ce480ab45355d54cf097bac))
* **sk-workflows:** wire setup into operational go mode ([#178](https://github.com/serverkraken/reusable-workflows/issues/178)) ([3d76cf3](https://github.com/serverkraken/reusable-workflows/commit/3d76cf3ead7b91c7c2b5dced1d8818d590c14761))


### Bug Fixes

* **defaults:** abort on topics/branch-protection read errors ([df79fba](https://github.com/serverkraken/reusable-workflows/commit/df79fbacd99d0802489ab6ae38ff9fbc5de02460))
* **onboard-sweep:** derive current minor from patch tags ([#186](https://github.com/serverkraken/reusable-workflows/issues/186)) ([ef4d3be](https://github.com/serverkraken/reusable-workflows/commit/ef4d3be67b669faccc30dce4a2ef705a27924eca))
* **setup-sk-workflows:** keep release token out of curl argv ([562df9d](https://github.com/serverkraken/reusable-workflows/commit/562df9df1fcb83be14dc240f24d0021a02a748ea))


### Documentation

* **operations:** remove duplicate repo defaults section ([#185](https://github.com/serverkraken/reusable-workflows/issues/185)) ([a555036](https://github.com/serverkraken/reusable-workflows/commit/a5550362c2053aaee0c4c7041c71fde0def406f6))
* **plan:** gitops onboard detection + rendering implementation plan [skip ci] ([1a1147f](https://github.com/serverkraken/reusable-workflows/commit/1a1147f364b9a2135353515f5cc63a1dd9642a37))
* **plan:** prerelease-trigger templates implementation plan [skip ci] ([2ee0a37](https://github.com/serverkraken/reusable-workflows/commit/2ee0a37a5fbe34df46a73079987fc9c6ab7a3b60))
* **sk-workflows:** align rollout defaults ([#184](https://github.com/serverkraken/reusable-workflows/issues/184)) ([03eba34](https://github.com/serverkraken/reusable-workflows/commit/03eba342df5c7b96a00668f6fb312821680b3428))
* **sk-workflows:** document go rollout fallback ([#180](https://github.com/serverkraken/reusable-workflows/issues/180)) ([f4262ad](https://github.com/serverkraken/reusable-workflows/commit/f4262ad1797a161980be2504e45d0d9ae33ce098))
* **sk-workflows:** record cli contract decisions ([#183](https://github.com/serverkraken/reusable-workflows/issues/183)) ([2537316](https://github.com/serverkraken/reusable-workflows/commit/2537316efe5e2ba910b182feea30dd7f8d887c37))
* **spec:** prerelease-trigger templates design (Phase-2 Item 3) [skip ci] ([192aa9a](https://github.com/serverkraken/reusable-workflows/commit/192aa9a8376002a6933b279895e2c42a53c1bacc))

## [4.9.0](https://github.com/serverkraken/reusable-workflows/compare/v4.8.0...v4.9.0) (2026-05-31)


### Features

* **atoms:** kube-validate, kube-lint, secret-scan + trivy-fs files_ignore ([#169](https://github.com/serverkraken/reusable-workflows/issues/169)) ([c160f06](https://github.com/serverkraken/reusable-workflows/commit/c160f0604af2bc3e0bbc743dbc69c117dc1f14bf))


### Bug Fixes

* **onboard:** derive Branch A staged-file set from the lock, not a hardcoded array ([#168](https://github.com/serverkraken/reusable-workflows/issues/168)) ([b2deb5e](https://github.com/serverkraken/reusable-workflows/commit/b2deb5e1d6d9cacbfbae4d3a7613628d71ff0639))

## [4.8.0](https://github.com/serverkraken/reusable-workflows/compare/v4.7.1...v4.8.0) (2026-05-30)


### Features

* **onboard:** detect gitops_kubernetes and render kube-validation ci ([#166](https://github.com/serverkraken/reusable-workflows/issues/166)) ([903d56e](https://github.com/serverkraken/reusable-workflows/commit/903d56ed97b70a3fd2b1304606908ed079834cc9))

## [4.7.1](https://github.com/serverkraken/reusable-workflows/compare/v4.7.0...v4.7.1) (2026-05-30)


### Bug Fixes

* **onboard-sweep:** minor-version-aware stale-PR guard (v2) ([#163](https://github.com/serverkraken/reusable-workflows/issues/163)) ([3741d94](https://github.com/serverkraken/reusable-workflows/commit/3741d94fd5e77a2fc20ce8e108715b6cff4b786e))

## [4.7.0](https://github.com/serverkraken/reusable-workflows/compare/v4.6.0...v4.7.0) (2026-05-30)


### Features

* **onboard:** render manual + auto-on-push prerelease callers ([#161](https://github.com/serverkraken/reusable-workflows/issues/161)) ([6e73b1e](https://github.com/serverkraken/reusable-workflows/commit/6e73b1e8e4102342290a07088b1889097c373530))


### Documentation

* **superpowers:** flutter renderer detection design + plan [skip ci] ([65837c9](https://github.com/serverkraken/reusable-workflows/commit/65837c9f039051b67686057b26a23fd7a95d5dca))

## [4.6.0](https://github.com/serverkraken/reusable-workflows/compare/v4.5.1...v4.6.0) (2026-05-29)


### Features

* **onboard:** detect Flutter and render ci/release ([#157](https://github.com/serverkraken/reusable-workflows/issues/157)) ([81ba2d1](https://github.com/serverkraken/reusable-workflows/commit/81ba2d1e631f41a8de83b5ec312ded5ef2e3d398))

## [4.5.1](https://github.com/serverkraken/reusable-workflows/compare/v4.5.0...v4.5.1) (2026-05-29)


### Bug Fixes

* **onboard:** discard gh-api error body so 404 branch protection applies ([#158](https://github.com/serverkraken/reusable-workflows/issues/158)) ([0038a6e](https://github.com/serverkraken/reusable-workflows/commit/0038a6e3aacebd1d9a06d7d7e10e56d740c12c22))

## [4.5.0](https://github.com/serverkraken/reusable-workflows/compare/v4.4.2...v4.5.0) (2026-05-28)


### Features

* **flutter:** lint+test+release-android atoms + setup composite (Phase 8) ([#152](https://github.com/serverkraken/reusable-workflows/issues/152)) ([133f399](https://github.com/serverkraken/reusable-workflows/commit/133f3998a7c578d67cf93c0b8f5f4f59c2afaf46))
* **flutter:** release-flutter-android create_release + auto-rc-version for manual builds ([#156](https://github.com/serverkraken/reusable-workflows/issues/156)) ([3413d87](https://github.com/serverkraken/reusable-workflows/commit/3413d87c9eaff4090ae911a57263a4b2c91839b0))

## [4.4.2](https://github.com/serverkraken/reusable-workflows/compare/v4.4.1...v4.4.2) (2026-05-28)


### Bug Fixes

* **onboard-defaults:** default squash_merge_commit_message to BLANK ([#151](https://github.com/serverkraken/reusable-workflows/issues/151)) ([93a554a](https://github.com/serverkraken/reusable-workflows/commit/93a554a54da5b89e5f187c81a82a34fb06949798))

## [4.4.1](https://github.com/serverkraken/reusable-workflows/compare/v4.4.0...v4.4.1) (2026-05-27)


### Bug Fixes

* **drift:** derive TARGET_REPO from git origin to prevent false-positive stale-lock ([#149](https://github.com/serverkraken/reusable-workflows/issues/149)) ([a519173](https://github.com/serverkraken/reusable-workflows/commit/a519173655fac59cc187aae03bcdd61680b6e306))

## [4.4.0](https://github.com/serverkraken/reusable-workflows/compare/v4.3.0...v4.4.0) (2026-05-27)


### Features

* **self-ci:** move failure-paths to nightly cron (phase 9.5) ([#146](https://github.com/serverkraken/reusable-workflows/issues/146)) ([308a274](https://github.com/serverkraken/reusable-workflows/commit/308a274e92155e40ca7867c4b072b4f2ae85500e))


### Bug Fixes

* **ci:** rename summary jobs to match required check contexts ([#148](https://github.com/serverkraken/reusable-workflows/issues/148)) ([332e666](https://github.com/serverkraken/reusable-workflows/commit/332e66653d7b960c33e6bc9b57e4f83f1588fbdf))
* **nightly:** gate report-regressions in bash, not workflow-level if ([f580202](https://github.com/serverkraken/reusable-workflows/commit/f580202d24578150d7f7087f254d681ba29ee761))


### Documentation

* **operations:** add Repo Defaults section (phase-8 follow-up) ([cf0eb41](https://github.com/serverkraken/reusable-workflows/commit/cf0eb41e6514ded2f3a33f19983b43abcdcb41bf))
* **phase-9.5:** correct spec — phase 9b already merged in PR [#143](https://github.com/serverkraken/reusable-workflows/issues/143) ([98920a5](https://github.com/serverkraken/reusable-workflows/commit/98920a57fc56e51f6005b21e0ab9dbdab3e61a9c))
* **phase-9.5:** implementation plan ([a506f51](https://github.com/serverkraken/reusable-workflows/commit/a506f5165e6f5e129bc071a6a98027da2f6029c9))
* **phase-9.5:** spec for failure-paths nightly cron ([40d0cce](https://github.com/serverkraken/reusable-workflows/commit/40d0cce93b3e7165f8a360af951e84588274a6c2))

## [4.3.0](https://github.com/serverkraken/reusable-workflows/compare/v4.2.1...v4.3.0) (2026-05-27)


### Features

* **self-ci:** aggregate caller wrappers (phase 9) ([#143](https://github.com/serverkraken/reusable-workflows/issues/143)) ([91626c1](https://github.com/serverkraken/reusable-workflows/commit/91626c154fb96389fb6ad094252de96a08844310))

## [4.2.1](https://github.com/serverkraken/reusable-workflows/compare/v4.2.0...v4.2.1) (2026-05-27)


### Bug Fixes

* **onboard:** four bugs surfaced by today's adopter sweep ([#141](https://github.com/serverkraken/reusable-workflows/issues/141)) ([85a287c](https://github.com/serverkraken/reusable-workflows/commit/85a287c9f5d520e11a4d0cad34637069349589c5))

## [4.2.0](https://github.com/serverkraken/reusable-workflows/compare/v4.1.1...v4.2.0) (2026-05-27)


### Features

* **onboard:** apply repo defaults contract (phase 8) ([#139](https://github.com/serverkraken/reusable-workflows/issues/139)) ([a690bad](https://github.com/serverkraken/reusable-workflows/commit/a690bad6ff652b9f9f6ffbc6e9308b75d4d59494))

## [4.1.1](https://github.com/serverkraken/reusable-workflows/compare/v4.1.0...v4.1.1) (2026-05-26)


### Bug Fixes

* **onboard-sweep:** allow re-rendering over stale-version bot PRs ([#137](https://github.com/serverkraken/reusable-workflows/issues/137)) ([53a39a6](https://github.com/serverkraken/reusable-workflows/commit/53a39a665cbedd633926b46270138b147f1b6acc))

## [4.1.0](https://github.com/serverkraken/reusable-workflows/compare/v4.0.3...v4.1.0) (2026-05-26)


### Features

* step-summary convention + sweep across all atoms ([#131](https://github.com/serverkraken/reusable-workflows/issues/131)) ([918e18c](https://github.com/serverkraken/reusable-workflows/commit/918e18c3ba3e437cb63d24b38fcaa19d9f4298bb))

## [4.0.3](https://github.com/serverkraken/reusable-workflows/compare/v4.0.2...v4.0.3) (2026-05-26)


### Bug Fixes

* **onboard-sweep:** legible digest format with details + tables ([#129](https://github.com/serverkraken/reusable-workflows/issues/129)) ([1c9c1c0](https://github.com/serverkraken/reusable-workflows/commit/1c9c1c01fb76e07adbf39b2930bc249d5463c37f))

## [4.0.2](https://github.com/serverkraken/reusable-workflows/compare/v4.0.1...v4.0.2) (2026-05-26)


### Bug Fixes

* **catalog:** bump default catalog ref v3 → v4 across onboard, atoms, goldens ([#127](https://github.com/serverkraken/reusable-workflows/issues/127)) ([8f6abf4](https://github.com/serverkraken/reusable-workflows/commit/8f6abf409378b9ad9e2f05bd91891e42b638b3e5))

## [4.0.1](https://github.com/serverkraken/reusable-workflows/compare/v4.0.0...v4.0.1) (2026-05-26)


### Bug Fixes

* **summaries:** replace emoji with glyphs across step-summaries and bot comment ([#125](https://github.com/serverkraken/reusable-workflows/issues/125)) ([5bf4d0b](https://github.com/serverkraken/reusable-workflows/commit/5bf4d0b47a45876ce815c9a99a33c3c87da4224a))

## [4.0.0](https://github.com/serverkraken/reusable-workflows/compare/v3.14.2...v4.0.0) (2026-05-25)


### ⚠ BREAKING CHANGES

* `attest: true` now produces a cosign-attached SLSA v1.0 attestation stored as OCI sidecar at <image>@<digest>, replacing the GitHub Artifact Attestations API call. This makes attest work on free-tier private repos. Consumers verifying with `gh attestation verify` must switch to `cosign verify-attestation --type slsaprovenance`. Input contract is unchanged; only the implementation differs.

### Features

* switch to cosign-based SLSA provenance (free-tier compatible) ([#123](https://github.com/serverkraken/reusable-workflows/issues/123)) ([a7b5e79](https://github.com/serverkraken/reusable-workflows/commit/a7b5e7920429af773f325db6d11b86f9f473aca9))

## [3.14.2](https://github.com/serverkraken/reusable-workflows/compare/v3.14.1...v3.14.2) (2026-05-25)


### Bug Fixes

* **render:** strip trailing blank lines from rendered files ([#120](https://github.com/serverkraken/reusable-workflows/issues/120)) ([bb12576](https://github.com/serverkraken/reusable-workflows/commit/bb125767cd3e356a6c2963523e7b6834df061e54))

## [3.14.1](https://github.com/serverkraken/reusable-workflows/compare/v3.14.0...v3.14.1) (2026-05-25)


### Bug Fixes

* **onboard-detect:** map generic primary_language to simple release-type ([#118](https://github.com/serverkraken/reusable-workflows/issues/118)) ([87e969c](https://github.com/serverkraken/reusable-workflows/commit/87e969ccd3135ab04f32d7b404a92ee5afc78aff))

## [3.14.0](https://github.com/serverkraken/reusable-workflows/compare/v3.13.0...v3.14.0) (2026-05-25)


### Features

* **release:** expose trivy_fail_on_findings input (default true) ([#116](https://github.com/serverkraken/reusable-workflows/issues/116)) ([c52f6d0](https://github.com/serverkraken/reusable-workflows/commit/c52f6d0ff3739c4d9db891c21aacb17364733bae))


### Bug Fixes

* **onboard:** format warnings as markdown — they are objects, not strings ([#115](https://github.com/serverkraken/reusable-workflows/issues/115)) ([06a1e39](https://github.com/serverkraken/reusable-workflows/commit/06a1e39eaf7686c058a36262292f0031ccbe17b2))

## [3.13.0](https://github.com/serverkraken/reusable-workflows/compare/v3.12.0...v3.13.0) (2026-05-25)


### Features

* weekly onboard-sweep cron (auto-update + auto-onboard) ([#109](https://github.com/serverkraken/reusable-workflows/issues/109)) ([2fcda96](https://github.com/serverkraken/reusable-workflows/commit/2fcda9654169fbea9d9cda289b40a3c398154acb))


### Bug Fixes

* **onboard-drift:** install gomplate in composite action (closes [#66](https://github.com/serverkraken/reusable-workflows/issues/66)) ([#111](https://github.com/serverkraken/reusable-workflows/issues/111)) ([2c49983](https://github.com/serverkraken/reusable-workflows/commit/2c49983135a8db320106ec001116f957658e83fb))
* **onboard-drift:** skip .release-please-manifest.json from compare ([#112](https://github.com/serverkraken/reusable-workflows/issues/112)) ([8109e0d](https://github.com/serverkraken/reusable-workflows/commit/8109e0d51d702a2fac0e2e28094b2ea02a668e86))
* **onboard-sweep:** add actions:read + issues:write to top-level permissions ([#114](https://github.com/serverkraken/reusable-workflows/issues/114)) ([5127352](https://github.com/serverkraken/reusable-workflows/commit/5127352fe6ff108fb7c2b9bfe66040622e99f488))

## [3.12.0](https://github.com/serverkraken/reusable-workflows/compare/v3.11.3...v3.12.0) (2026-05-24)


### Features

* **drift-check:** render-and-compare for stale-lock detection ([#107](https://github.com/serverkraken/reusable-workflows/issues/107)) ([0b3ea59](https://github.com/serverkraken/reusable-workflows/commit/0b3ea59471fd8148730405161e92cbc097451678))

## [3.11.3](https://github.com/serverkraken/reusable-workflows/compare/v3.11.2...v3.11.3) (2026-05-23)


### Bug Fixes

* phase 6 production bug sweep (PR-N) ([#104](https://github.com/serverkraken/reusable-workflows/issues/104)) ([dae7cdb](https://github.com/serverkraken/reusable-workflows/commit/dae7cdba90fc6e40b0f7bdef437e1a7dedc29357))

## [3.11.2](https://github.com/serverkraken/reusable-workflows/compare/v3.11.1...v3.11.2) (2026-05-23)


### Performance

* **onboard:** phase 5 shell-script optimizations (PR-M) ([#102](https://github.com/serverkraken/reusable-workflows/issues/102)) ([cfd0b0b](https://github.com/serverkraken/reusable-workflows/commit/cfd0b0bb0207f2f6c041c14673397f01ba818238))
* **workflows:** add timeout-minutes to every job (PR-L) ([#101](https://github.com/serverkraken/reusable-workflows/issues/101)) ([0f983cb](https://github.com/serverkraken/reusable-workflows/commit/0f983cb3d95caf7e59eb8693a776d1204b2d5658))

## [3.11.1](https://github.com/serverkraken/reusable-workflows/compare/v3.11.0...v3.11.1) (2026-05-22)


### Documentation

* **plan:** phase 3 documentation drift cleanup implementation plan ([7ceeff8](https://github.com/serverkraken/reusable-workflows/commit/7ceeff8179f954105196255dbfeb876a8b704570))
* **spec:** phase 3 documentation drift cleanup design ([5797736](https://github.com/serverkraken/reusable-workflows/commit/579773651fa5051ed77a08a3492ab0352dec7eda))

## [3.11.0](https://github.com/serverkraken/reusable-workflows/compare/v3.10.2...v3.11.0) (2026-05-22)


### Features

* **semantic-release:** add dry_run input + integration coverage ([#96](https://github.com/serverkraken/reusable-workflows/issues/96)) ([45c4d7a](https://github.com/serverkraken/reusable-workflows/commit/45c4d7a853e1061bf9cd82a36a9b248ff707971a))


### Refactors

* **docs:** remove static adopter templates, pivot README to onboard.yml ([#94](https://github.com/serverkraken/reusable-workflows/issues/94)) ([46bd653](https://github.com/serverkraken/reusable-workflows/commit/46bd6530678d0d0aab49cbfb692f59bac87d41f9))


### Documentation

* phase 3 documentation drift cleanup ([#97](https://github.com/serverkraken/reusable-workflows/issues/97)) ([40d269c](https://github.com/serverkraken/reusable-workflows/commit/40d269c20fcca5c6e2d7e8bbfecb13aa75c68eb7))
* **plan:** phase 2b test coverage expansion implementation plan ([49e1803](https://github.com/serverkraken/reusable-workflows/commit/49e1803a54527a40f7403e710ee4e4a5092e40b6))
* **plan:** phase 2c adopter-template cleanup implementation plan ([c87b4ed](https://github.com/serverkraken/reusable-workflows/commit/c87b4edfb369e23166c45c18c88048f4bf6ebe1e))
* **spec:** phase 2b test coverage expansion design ([86f06a0](https://github.com/serverkraken/reusable-workflows/commit/86f06a0b2d96d693a8745e8cef3e1e296bccd603))
* **spec:** phase 2c adopter-template cleanup design ([60b8579](https://github.com/serverkraken/reusable-workflows/commit/60b8579b57b438a9ff76fdf4675905dda12e65dd))

## [3.10.2](https://github.com/serverkraken/reusable-workflows/compare/v3.10.1...v3.10.2) (2026-05-22)


### Bug Fixes

* **docker-build,trivy:** bump cross-repo catalog ref to v3 ([#90](https://github.com/serverkraken/reusable-workflows/issues/90)) ([72549dc](https://github.com/serverkraken/reusable-workflows/commit/72549dcd56780c991ffc0d96f020fc63c317f194))
* **onboard:** default pin_version to v3 (current major) ([#92](https://github.com/serverkraken/reusable-workflows/issues/92)) ([9263712](https://github.com/serverkraken/reusable-workflows/commit/92637128d97502bbe0d7e61560758e9fcb032dcc))
* **release:** add cross-repo-ready permissions and passthrough inputs ([#91](https://github.com/serverkraken/reusable-workflows/issues/91)) ([6e71fa2](https://github.com/serverkraken/reusable-workflows/commit/6e71fa230b24320f1abb6b3512ee9bb19e07dbdd))


### Documentation

* **plan:** phase 2a quick-win hardening implementation plan ([6de87c1](https://github.com/serverkraken/reusable-workflows/commit/6de87c118bcb6a93146f5199e26f8676e205053d))
* **spec:** phase 2a quick-win hardening design ([b9ec68b](https://github.com/serverkraken/reusable-workflows/commit/b9ec68b35ed19dc3746c34b4d11e6946afaf2be8))

## [3.10.1](https://github.com/serverkraken/reusable-workflows/compare/v3.10.0...v3.10.1) (2026-05-22)


### Bug Fixes

* **onboard:** harden composite-action inputs and GITHUB_OUTPUT delimiter ([#86](https://github.com/serverkraken/reusable-workflows/issues/86)) ([b50f27b](https://github.com/serverkraken/reusable-workflows/commit/b50f27b484008b8c278b95938d6ca009836631eb))
* **onboard:** treat empty gh-release-list as no-release-found ([#87](https://github.com/serverkraken/reusable-workflows/issues/87)) ([fe432da](https://github.com/serverkraken/reusable-workflows/commit/fe432dad9b59be7716db6016943d22d33e07af92))


### Refactors

* **onboard:** extract sha256_of helper, fix drift on macOS ([#88](https://github.com/serverkraken/reusable-workflows/issues/88)) ([8ae8998](https://github.com/serverkraken/reusable-workflows/commit/8ae899853cda2340b9a13594d76d8fb71f617125))


### Documentation

* **plan:** phase 1 critical fixes implementation plan ([086c721](https://github.com/serverkraken/reusable-workflows/commit/086c721cb45d0486ba1c30338f4c7cd901868f62))
* **spec:** phase 1 critical fixes design ([9e48a7f](https://github.com/serverkraken/reusable-workflows/commit/9e48a7f70b123eb54b096a28ce862d0dfecb9109))

## [3.10.0](https://github.com/serverkraken/reusable-workflows/compare/v3.9.1...v3.10.0) (2026-05-21)


### Features

* **onboard:** release-eligibility per Dockerfile + SK_SIGN/SK_ATTEST/SK_SBOM vars ([#84](https://github.com/serverkraken/reusable-workflows/issues/84)) ([ea8371d](https://github.com/serverkraken/reusable-workflows/commit/ea8371d64fa13f4a6cb010140d18245a34044cfe))

## [3.9.1](https://github.com/serverkraken/reusable-workflows/compare/v3.9.0...v3.9.1) (2026-05-21)


### Bug Fixes

* **onboard:** substitute $REPO with target_repo from profile (not target/ dir basename) ([#82](https://github.com/serverkraken/reusable-workflows/issues/82)) ([7bfe1eb](https://github.com/serverkraken/reusable-workflows/commit/7bfe1eb5eedc666be250b84d07911df490ba6486))

## [3.9.0](https://github.com/serverkraken/reusable-workflows/compare/v3.8.0...v3.9.0) (2026-05-21)


### Features

* **onboard:** per-adopter override variables (SK_*) ([#80](https://github.com/serverkraken/reusable-workflows/issues/80)) ([c020304](https://github.com/serverkraken/reusable-workflows/commit/c020304a638cc668fd6f5fb40613e8b0d29fbe27))

## [3.8.0](https://github.com/serverkraken/reusable-workflows/compare/v3.7.0...v3.8.0) (2026-05-21)


### Features

* **atom:** install gcc + libc6-dev on demand when cgo_enabled ([#78](https://github.com/serverkraken/reusable-workflows/issues/78)) ([c23abe9](https://github.com/serverkraken/reusable-workflows/commit/c23abe9c731b1e38ad933dce6e25d5e23fc609d2))

## [3.7.0](https://github.com/serverkraken/reusable-workflows/compare/v3.6.0...v3.7.0) (2026-05-21)


### Features

* **onboard:** cgo detect also scans go.mod for known transitive cgo deps ([#74](https://github.com/serverkraken/reusable-workflows/issues/74)) ([8867a54](https://github.com/serverkraken/reusable-workflows/commit/8867a545941bf92f5ba520f37e3a17af290c8b22))

## [3.6.0](https://github.com/serverkraken/reusable-workflows/compare/v3.5.0...v3.6.0) (2026-05-21)


### Features

* **onboard:** auto-detect cgo in Go components ([#72](https://github.com/serverkraken/reusable-workflows/issues/72)) ([4df8497](https://github.com/serverkraken/reusable-workflows/commit/4df84978cf31082d24d41657c401d4546afee01e))

## [3.5.0](https://github.com/serverkraken/reusable-workflows/compare/v3.4.0...v3.5.0) (2026-05-21)


### Features

* **atom:** cgo_enabled toggle for lint-go + test-go ([#69](https://github.com/serverkraken/reusable-workflows/issues/69)) ([d8a4143](https://github.com/serverkraken/reusable-workflows/commit/d8a41438dc65f961bb003da6132fac0f40435d92))
* **onboard:** auto-enable code_security on private adopters ([#70](https://github.com/serverkraken/reusable-workflows/issues/70)) ([0d64ce9](https://github.com/serverkraken/reusable-workflows/commit/0d64ce91c62e6b16e7b8bd5c02f4dd8f151a7e92))

## [3.4.0](https://github.com/serverkraken/reusable-workflows/compare/v3.3.8...v3.4.0) (2026-05-21)


### Features

* **atom:** release.yml passthrough sign/attest/sbom to docker-build ([#67](https://github.com/serverkraken/reusable-workflows/issues/67)) ([88c5213](https://github.com/serverkraken/reusable-workflows/commit/88c5213bb323790299a709385b126ef4edca9588))

## [3.3.8](https://github.com/serverkraken/reusable-workflows/compare/v3.3.7...v3.3.8) (2026-05-20)


### Bug Fixes

* **atom:** lower default coverage_threshold 90 → 80 in test atoms ([#64](https://github.com/serverkraken/reusable-workflows/issues/64)) ([9a714ea](https://github.com/serverkraken/reusable-workflows/commit/9a714eac3a1c1b724aed995ede176d5959d43fa0))

## [3.3.7](https://github.com/serverkraken/reusable-workflows/compare/v3.3.6...v3.3.7) (2026-05-20)


### Bug Fixes

* **atom:** bump golangci-lint default to v2.12.2 + replace bc with awk in test-go gate ([#62](https://github.com/serverkraken/reusable-workflows/issues/62)) ([236611d](https://github.com/serverkraken/reusable-workflows/commit/236611da202622f7be0a768b2f127f3ab9bb1100))

## [3.3.6](https://github.com/serverkraken/reusable-workflows/compare/v3.3.5...v3.3.6) (2026-05-20)


### Bug Fixes

* **atom:** widen docker-build-multi permissions to match nested docker-build.yml ([#60](https://github.com/serverkraken/reusable-workflows/issues/60)) ([be5bdf4](https://github.com/serverkraken/reusable-workflows/commit/be5bdf4e163e617dac3bf99ede8c6d9dc180f1a5))

## [3.3.5](https://github.com/serverkraken/reusable-workflows/compare/v3.3.4...v3.3.5) (2026-05-19)


### Bug Fixes

* **atom:** exclude .catalog/ from python lint/test walks ([#58](https://github.com/serverkraken/reusable-workflows/issues/58)) ([2de05a6](https://github.com/serverkraken/reusable-workflows/commit/2de05a6127fa9ab138b7895bd6406a7fcc87b9af))

## [3.3.4](https://github.com/serverkraken/reusable-workflows/compare/v3.3.3...v3.3.4) (2026-05-19)


### Bug Fixes

* **atom:** install Poetry via pip, not pipx (self-hosted runner compat) ([#56](https://github.com/serverkraken/reusable-workflows/issues/56)) ([0b7b22d](https://github.com/serverkraken/reusable-workflows/commit/0b7b22d5d3bc871b4c0c336c8b4574f62087b58f))

## [3.3.3](https://github.com/serverkraken/reusable-workflows/compare/v3.3.2...v3.3.3) (2026-05-19)


### Bug Fixes

* **atom:** detect Poetry/uv projects by pyproject.toml content, not lockfile ([#54](https://github.com/serverkraken/reusable-workflows/issues/54)) ([15bda2e](https://github.com/serverkraken/reusable-workflows/commit/15bda2eb4b22795afbfb1650a634e84ed4578ca0))

## [3.3.2](https://github.com/serverkraken/reusable-workflows/compare/v3.3.1...v3.3.2) (2026-05-19)


### Bug Fixes

* **deps:** pin astral-sh/setup-uv to v8.1.0 (no floating v8 tag) ([#52](https://github.com/serverkraken/reusable-workflows/issues/52)) ([44a996f](https://github.com/serverkraken/reusable-workflows/commit/44a996fb72b74a5f0ddd6f04b7d8060799eef2fd))

## [3.3.1](https://github.com/serverkraken/reusable-workflows/compare/v3.3.0...v3.3.1) (2026-05-19)


### Bug Fixes

* **atom:** lint-python/test-python need catalog-scoped App token for cross-repo ([#50](https://github.com/serverkraken/reusable-workflows/issues/50)) ([286912e](https://github.com/serverkraken/reusable-workflows/commit/286912ed70e7d992085f29b528ea6ef6e5ba295e))

## [3.3.0](https://github.com/serverkraken/reusable-workflows/compare/v3.2.0...v3.3.0) (2026-05-19)


### Features

* **onboard:** consume lint/test atoms from ci.yml skeleton + unsupported-language warning ([#48](https://github.com/serverkraken/reusable-workflows/issues/48)) ([c74965c](https://github.com/serverkraken/reusable-workflows/commit/c74965c51933c9afbece830ebbb3ca3074cfdfb2))

## [3.2.0](https://github.com/serverkraken/reusable-workflows/compare/v3.1.0...v3.2.0) (2026-05-19)


### Features

* **atoms:** lint-{go,python,rust,helm} and test-{go,python,rust} ([#47](https://github.com/serverkraken/reusable-workflows/issues/47)) ([fa45c39](https://github.com/serverkraken/reusable-workflows/commit/fa45c391ea0cb8fcb6270eefb717694b71a1a5e9))


### Documentation

* lint + test atoms spec and implementation plan ([#45](https://github.com/serverkraken/reusable-workflows/issues/45)) ([3e207d5](https://github.com/serverkraken/reusable-workflows/commit/3e207d5af1a119a23db29421fd96da77b26cbacf))

## [3.1.0](https://github.com/serverkraken/reusable-workflows/compare/v3.0.0...v3.1.0) (2026-05-19)


### Features

* phase 5 — drift-check (smarter onboarding) ([#43](https://github.com/serverkraken/reusable-workflows/issues/43)) ([d58cf58](https://github.com/serverkraken/reusable-workflows/commit/d58cf5825ca1b1a8fa97a4155a1d3fb8b12383d7))

## [3.0.0](https://github.com/serverkraken/reusable-workflows/compare/v2.3.0...v3.0.0) (2026-05-19)


### ⚠ BREAKING CHANGES

* Reusable workflows (docker-build, docker-build-multi, trivy-fs, trivy-image, semantic-release, release) now declare and require the org-level secret `release_please_app_client_id` instead of `release_please_app_id`. Adopters using `secrets: inherit` need the new org secret `RELEASE_PLEASE_APP_CLIENT_ID` to be present (which is the case for the serverkraken org as of 2026-05-19). Adopters on @v2 keep working — only @v3 callers see the new contract.

### Features

* migrate App-token auth to client-id (release-please-bot) ([#41](https://github.com/serverkraken/reusable-workflows/issues/41)) ([e7b2372](https://github.com/serverkraken/reusable-workflows/commit/e7b23728fdf92681df3ec24092a02553cb65f2d5))

## [2.3.0](https://github.com/serverkraken/reusable-workflows/compare/v2.2.0...v2.3.0) (2026-05-19)


### Features

* phase 4 — onboard.yml consumes profile.json (smarter onboarding) ([#39](https://github.com/serverkraken/reusable-workflows/issues/39)) ([2059918](https://github.com/serverkraken/reusable-workflows/commit/205991829e8a3ba5e576c90aff111c8d8a8ef87a))

## [2.2.0](https://github.com/serverkraken/reusable-workflows/compare/v2.1.0...v2.2.0) (2026-05-19)


### Features

* phase 3 — gomplate renderer + lock file (smarter onboarding) ([#24](https://github.com/serverkraken/reusable-workflows/issues/24)) ([be9b1a2](https://github.com/serverkraken/reusable-workflows/commit/be9b1a2bfccb7afe0ff192384d55268cf5c52fb0))

## [2.1.0](https://github.com/serverkraken/reusable-workflows/compare/v2.0.4...v2.1.0) (2026-05-18)


### Features

* phase 1 — new atoms (docker-build-multi, goreleaser, helm-publish) ([#21](https://github.com/serverkraken/reusable-workflows/issues/21)) ([94762ad](https://github.com/serverkraken/reusable-workflows/commit/94762add26520176090b129856ed53dbc8a4c335))
* phase 2 — structured profile.json detection ([#23](https://github.com/serverkraken/reusable-workflows/issues/23)) ([67010c0](https://github.com/serverkraken/reusable-workflows/commit/67010c0dfec55fd1072ceac988770f7b115f7b6b))

## [2.0.4](https://github.com/serverkraken/reusable-workflows/compare/v2.0.3...v2.0.4) (2026-05-17)


### Bug Fixes

* document job-level permissions required by adopter templates ([#19](https://github.com/serverkraken/reusable-workflows/issues/19)) ([26ac898](https://github.com/serverkraken/reusable-workflows/commit/26ac8980f86a5d78c1f56cdda89eecb076df5e00))

## [2.0.3](https://github.com/serverkraken/reusable-workflows/compare/v2.0.2...v2.0.3) (2026-05-16)


### Bug Fixes

* **trivy-atoms:** grant actions:read so SARIF upload works for adopters ([#15](https://github.com/serverkraken/reusable-workflows/issues/15)) ([c4f991b](https://github.com/serverkraken/reusable-workflows/commit/c4f991bd54bff537275093d723709da72ee5525e))

## [2.0.2](https://github.com/serverkraken/reusable-workflows/compare/v2.0.1...v2.0.2) (2026-05-16)


### Bug Fixes

* **catalog-checkout:** pin to floating v2 for cross-repo callers ([#13](https://github.com/serverkraken/reusable-workflows/issues/13)) ([298a4d1](https://github.com/serverkraken/reusable-workflows/commit/298a4d1b658c0ac4769c320ab60593b7a747408f))

## [2.0.1](https://github.com/serverkraken/reusable-workflows/compare/v2.0.0...v2.0.1) (2026-05-16)


### Bug Fixes

* **catalog-checkout:** resolve ref from github.workflow_ref, not workflow_sha ([#11](https://github.com/serverkraken/reusable-workflows/issues/11)) ([7942e48](https://github.com/serverkraken/reusable-workflows/commit/7942e4886e2935c3d6f423b5e87be5367d5d7d63))

## [2.0.0](https://github.com/serverkraken/reusable-workflows/compare/v1.1.1...v2.0.0) (2026-05-16)


### ⚠ BREAKING CHANGES

* trivy-fs.yml, trivy-image.yml, and docker-build.yml now require `secrets.release_please_app_id` and `secrets.release_please_app_private_key`. Callers must pass `secrets: inherit` or fail with "required secret missing". Adopters pinning @v1 are unaffected; @v2 callers must update their templates.

### Features

* add Level-3 onboarding workflow (two-PR adoption flow) ([#7](https://github.com/serverkraken/reusable-workflows/issues/7)) ([7531b39](https://github.com/serverkraken/reusable-workflows/commit/7531b390166080fbad17e98c0ce4065bf78b6388))
* catalog checkout via App-minted token (v2.0.0) ([#10](https://github.com/serverkraken/reusable-workflows/issues/10)) ([6b92e8e](https://github.com/serverkraken/reusable-workflows/commit/6b92e8ed3fa034e2c9a1634d42653d6566b346ef))


### Bug Fixes

* **onboard:** label dry-run skips and seed manifest with stable tags ([#9](https://github.com/serverkraken/reusable-workflows/issues/9)) ([c64a553](https://github.com/serverkraken/reusable-workflows/commit/c64a55385c53178136b75a47af2dcf6515635434))

## [1.1.1](https://github.com/serverkraken/reusable-workflows/compare/v1.1.0...v1.1.1) (2026-05-16)


### Bug Fixes

* **docker-build:** clean /tmp/digests before download on self-hosted ([b3bbf3f](https://github.com/serverkraken/reusable-workflows/commit/b3bbf3f7104aec79f561fe27d92edd2bbeb22074))
* **docker-build:** include image_name in artifact + cache names ([981423f](https://github.com/serverkraken/reusable-workflows/commit/981423f1d3fd142d513f2f838a09348012553524))
* **docker-build:** unambiguous artifact pattern (arch-first naming) ([2f440c6](https://github.com/serverkraken/reusable-workflows/commit/2f440c64ab76633e7023f090d47a3849ffc9f9fe))
* **tests:** swap with-cve fixture from alpine:3.15 to node:10-alpine ([bb4933c](https://github.com/serverkraken/reusable-workflows/commit/bb4933ca9fc9e4d95d8df2bf171893fd28785669))

## [1.1.0](https://github.com/serverkraken/reusable-workflows/compare/v1.0.1...v1.1.0) (2026-05-16)


### Features

* **trivy-fs:** add ignore_unfixed input (matches trivy-image) ([6cca320](https://github.com/serverkraken/reusable-workflows/commit/6cca320ab2b1afd86707f61891bb22cbefef9cbe))


### Bug Fixes

* **cleanup-images:** implement prerelease_age_days filtering ([0dd4f58](https://github.com/serverkraken/reusable-workflows/commit/0dd4f58d539dd9e2b769d6f108103810c362e9c7))
* **docker-build:** include image_name in concurrency group ([21a5edf](https://github.com/serverkraken/reusable-workflows/commit/21a5edf98c660575cd9b17aaf3fd7b3ad2cec4e0))
* **docker-build:** make platforms input filter the matrix ([5dc62b9](https://github.com/serverkraken/reusable-workflows/commit/5dc62b9edb76381292131913ef2a92856cf1e0d7))
* **docker-build:** truncate prerelease SHA to 7 chars ([4657987](https://github.com/serverkraken/reusable-workflows/commit/465798746557fd3b8eabab19039623a1a39395f7))
* **integration:** refactor failure-path to assert on findings_count ([532dde1](https://github.com/serverkraken/reusable-workflows/commit/532dde1bf716eb76577807f5339643e10f82b16e))


### Documentation

* add contracts.md and operations.md referenced by spec ([9a3e3aa](https://github.com/serverkraken/reusable-workflows/commit/9a3e3aa7fa2aa7b8b3b5df59c5815afcc9a94e8f))
* fix yamllint command in CONTRIBUTING.md to include tests/ ([772bc0e](https://github.com/serverkraken/reusable-workflows/commit/772bc0ebfae05fb98ea4204ea7d31f0b7bebc25a))
* **semantic-release:** document concurrency group prefix choice ([fddc1d8](https://github.com/serverkraken/reusable-workflows/commit/fddc1d89255f2cbe03d740924879b8fc6ce8f848))

## [1.0.1](https://github.com/serverkraken/reusable-workflows/compare/v1.0.0...v1.0.1) (2026-05-16)


### Bug Fixes

* **deps:** bump Trivy CLI from 0.69.3 to 0.70.0 ([80e7af6](https://github.com/serverkraken/reusable-workflows/commit/80e7af66466d9d0048bcc3f946f264f6fe8ac7ff))

## 1.0.0 (2026-05-16)


### Features

* initial reusable workflows catalog ([52e2f9e](https://github.com/serverkraken/reusable-workflows/commit/52e2f9ed63ceae78190ad533fd5c633e41896656))


### Documentation

* add adopter workflow templates ([ae42cd3](https://github.com/serverkraken/reusable-workflows/commit/ae42cd332b37ec01dfda5b58177ce35d9889030c))
* add implementation plan for reusable-workflows catalog v0.1.0 ([e8cc8cd](https://github.com/serverkraken/reusable-workflows/commit/e8cc8cd762f65914f5971fd4fa0dbcee34ae4b66))
* initial design spec for reusable-workflows catalog (horizontal slice MVP) ([4cff2a3](https://github.com/serverkraken/reusable-workflows/commit/4cff2a3313bd1d178a082ca95fb7799ef11e0f04))
* rename catalog self-release to catalog-release.yml (resolve filename collision with orchestrator) ([925a60f](https://github.com/serverkraken/reusable-workflows/commit/925a60f30b45e98afe4b7f4a7332a6031a18caba))
* switch release-please auth from PAT to GitHub App ([3182de0](https://github.com/serverkraken/reusable-workflows/commit/3182de0ee0c74b85f83a184e305d19e06265e6d1))
