# Workflow Contracts

This file aggregates the public API (inputs / outputs / secrets) of every reusable workflow and composite action in the catalog. Any change to these shapes that adds required inputs, removes inputs, or renames outputs is a **breaking change** and requires a major version bump.

Adding optional inputs with safe defaults, adding outputs, or changing internal step ordering is non-breaking.

---

## Atomic Workflows

### `build-flutter-android.yml`

PR-time Android compile gate: runs `flutter build apk --<build_mode>` with no
release semantics — no signing, no upload, no version handling. Complements
`release-flutter-android.yml`. Typically called from the rendered
`ci-android.yml`. Its `ci-android / summary` verifies the selected builds on ready PRs and all builds on the default branch.

| Kind    | Name                 | Type    | Required | Default                                         | Description |
|---------|----------------------|---------|----------|-------------------------------------------------|-------------|
| input   | `runs_on`            | string  | no       | `'["self-hosted","Linux","X64","performance"]'` | JSON-encoded runner labels |
| input   | `working_directory`  | string  | no       | `'.'`                                           | Flutter project root, relative to repo root |
| input   | `java_version`       | string  | no       | `'17'`                                          | Java major version |
| input   | `flutter_channel`    | string  | no       | `'stable'`                                      | Flutter release channel |
| input   | `flutter_version`    | string  | no       | `''`                                            | Specific Flutter version (empty = latest on channel) |
| input   | `use_build_runner`   | boolean | no       | `true`                                          | Run `dart run build_runner build` after pub get |
| input   | `build_mode`         | string  | no       | `'debug'`                                       | `debug` \| `profile` \| `release`; debug needs no keystore |
| input   | `flavor`             | string  | no       | `''`                                            | Build flavor (empty = no `--flavor` flag) |
| input   | `sdk_cache`          | boolean | no       | `false`                                         | Cache the Flutter SDK via actions/cache (off — key rotates per Flutter release) |
| input   | `timeout_minutes`    | number  | no       | `45`                                            | Job timeout |
| secret  | `release_please_app_client_id`   | — | **yes** | — | App Client ID for the catalog-checkout token |
| secret  | `release_please_app_private_key` | — | **yes** | — | App private key for the catalog-checkout token |

---

### `chart-image-bump.yml`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `values_file` | string | yes | — | Helm values file holding the image pins. |
| input | `images` | string | yes | — | JSON map of component path → image names, e.g. {"images/postfix": ["serverkraken/mailstack/postfix"]}. Rendered from the adopter manifest. |
| input | `releases` | string | yes | — | The `releases` output of semantic-release.yml. Only components listed there are bumped, so a component that did not release keeps its pin. |
| input | `key_template` | string | no | `images.{name}.tag` | Dotted path to the tag, with {name} for the image basename. |
| input | `commit` | boolean | no | `true` | Commit and push. Set false for dry runs and self-CI. |
| input | `ref` | string | no | `''` | Branch to check out, commit onto and push to. Empty keeps the caller's ref, which is right for the normal case (release job on the default branch). On a `pull_request` that ref is a DETACHED merge commit, where `git push` cannot work at all — pass a branch name to exercise the write path. |
| input | `commit_message` | string | no | `fix(chart): Image-Pins auf die frisch gebauten Versionen` | Commit message. Keep the fix(chart) prefix or release-please will not cut a chart release. |
| input | `runs_on` | string | no | `["self-hosted","Linux","low-performance"]` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `10` | Job timeout in minutes (since v4.33.0). |
| output | `changed` | — | — | — | "true" when at least one pin moved. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID (catalog checkout + push of the pin commit). |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |

Only components present in `releases` are touched, so a component that did
not release in this run keeps its existing pin. The key is derived from the
image BASENAME; two images whose names differ only in owner or namespace
collide on the same key and the workflow fails rather than guessing.

---

### `cleanup-images.yml`

| Kind    | Name                   | Type   | Required | Default                     | Description |
|---------|------------------------|--------|----------|-----------------------------|-------------|
| input | `dry_run` | boolean | no | `false` | Preview protected tagged digests and candidates. No deletions. |
| input   | `package_name`         | string | no       | `''`                                  | GHCR package name. Empty → the workflow falls back to `${{ github.event.repository.name }}`. |
| input   | `keep_stable_versions` | number | no       | `10`                        | Min count of semver (`v*.*.*`) versions to keep |
| input   | `prerelease_age_days`  | number | no       | `14`                        | Delete non-semver tags older than N days. Never delete a version carrying latest. Stable tags with or without v rank by numeric version |
| input   | `runs_on`              | string | no       | `'["self-hosted","Linux"]'` | JSON-encoded runner labels |
| input | `timeout_minutes` | number | no | `15` | Job timeout in minutes (since v4.33.0). |

A package that does not exist is a no-op: the job logs `not published (yet)`
and succeeds. Retention on a repo that has not cut its first release yet is
not an error, and a red weekly cron there would train people to ignore it.

---

### `crowdsec-test.yml`

Spielt Beispiel-Logs durch die CrowdSec-Parser und -Szenarien des Aufrufers und prüft, welche Szenarien feuern. Je Probe `<name>.log` liegt eine `<name>.expect` daneben: ein Szenarioname je Zeile, der feuern muss (Reihenfolge egal), oder eine leere Datei für „nichts feuert“; leere Zeilen und Zeilen mit `#` am Anfang zählen nicht. Verglichen werden die in `bucket-dump.yaml` übergelaufenen Szenarien, nicht die Entscheidungen (die verfallen relativ zur Ereigniszeit). Alles läuft in einem `docker run --rm --network none` mit dem gepinnten CrowdSec-Image; es wird nichts aus dem Hub installiert (`syslog-logs`, `dateparse-enrich` und `whitelists` bringt das Image mit). Ein Verzeichnis ohne `.log` und eine Probe ohne `.expect` sind Fehler, kein grüner Lauf. Der Workflow braucht keine Secrets und keinen Katalog-Checkout; der Checkout des Aufruferrepos läuft mit `persist-credentials: false`.

Der Standard-Runner ist `["self-hosted","low-performance"]` (nie `["self-hosted","Linux"]` allein, das trifft auch ARM-Runner). Das Image wird per Tag und Digest gepinnt; Den Katalog-Default pflegt Renovate über den Marker am Input (Tag und Digest ziehen gemeinsam nach); einen überschriebenen Wert pflegt der Aufrufer selbst.

Das Atom schließt Fork-PRs vor der Runner-Zuweisung aus. Ein übersprungener Job liefert keinen Prüfnachweis. Auch der Aufrufer grenzt den Job auf interne PRs ein.

```yaml
jobs:
  crowdsec:
    if: >-
      (github.event_name != 'pull_request' && github.event_name != 'pull_request_target') ||
      github.event.pull_request.head.repo.full_name == github.repository
    uses: serverkraken/reusable-workflows/.github/workflows/crowdsec-test.yml@v5
    with:
      config_dir: deploy/crowdsec        # parsers/<stage>/*.yaml, scenarios/*.yaml
      samples_dir: deploy/crowdsec/samples   # <name>.log + <name>.expect
      log_type: gewusel
```

**Output `failure_reason`:** `invalid_config_dir`, `invalid_samples_dir`, `invalid_log_type`, `invalid_image`, `invalid_sample_name`, `no_samples`, `missing_expect`, `container_failed`, `crowdsec_failed`, `sample_mismatch`; leer, wenn alle Proben passen. `samples_total` und `samples_failed` sind leer, wenn der Lauf vor dem Vergleich endete.

| Kind   | Name              | Type    | Required | Default                                                                                                          | Description |
|--------|-------------------|---------|----------|------------------------------------------------------------------------------------------------------------------|-------------|
| input  | `config_dir`      | string  | **yes**  | —                                                                                                                | Verzeichnis im Aufruferrepo (relativ zur Repo-Wurzel) mit `parsers/<stage>/*.yaml` und `scenarios/*.yaml`. Fehlend, absolut oder mit `..` ist ein Fehler. |
| input  | `samples_dir`     | string  | **yes**  | —                                                                                                                | Verzeichnis im Aufruferrepo mit `<name>.log` und `<name>.expect`. Ohne `.log` oder mit einer Probe ohne `.expect` ist ein Fehler. |
| input  | `log_type`        | string  | **yes**  | —                                                                                                                | Acquisition-Label `type`, mit dem die Proben gelesen werden (der Wert, auf den die Parser per `evt.Line.Labels.type` filtern). |
| input  | `crowdsec_image`  | string  | no       | `'docker.io/crowdsecurity/crowdsec:v1.7.8@sha256:2f527c9bb8b367120eb08b82890aa912ce96bfa1ada93dda0721700e4b4e0dde'` | CrowdSec-Image, per Tag und Digest gepinnt. Die Docker-Mechanik ist gegen genau dieses Image gemessen. |
| input  | `runs_on`         | string  | no       | `'["self-hosted","low-performance"]'`                                                                            | JSON-encoded array of runner labels. |
| input  | `timeout_minutes` | number  | no       | `15`                                                                                                             | Job timeout in minutes. |
| output | `samples_total`   | string  | —        | —                                                                                                                | Anzahl der gelaufenen Proben (`*.log`); leer, wenn der Lauf vor dem Vergleich endete. |
| output | `samples_failed`  | string  | —        | —                                                                                                                | Anzahl der Proben, deren gefeuerte Szenarien von `.expect` abweichen; leer wie oben. |
| output | `failure_reason`  | string  | —        | —                                                                                                                | Grund, warum der Workflow selbst ablehnte oder scheiterte (siehe oben); leer, wenn alle Proben passen. |

---

### `docker-build.yml`

**Deliberate exception to the `runs_on` rule.** Every other atom takes a single
`runs_on`; this one takes three. The multi-arch build distributes across
*native* runners rather than emulating under QEMU, so the amd64 job, the arm64
job and the metadata/merge jobs run on genuinely different pools — one input
cannot express that, and collapsing them would either force emulation or pin
all three to the same pool. `docker-build-multi.yml` adds a fourth,
`runs_on_parse`, for the same reason.

The cost is that a consumer without a matching self-hosted pool overrides three
inputs instead of one:

```yaml
with:
  runs_on_amd64: '["ubuntu-latest"]'
  runs_on_arm64: '["ubuntu-24.04-arm"]'
  runs_on_merge: '["ubuntu-latest"]'
```

| Kind    | Name            | Type    | Required | Default                                        | Description |
|---------|-----------------|---------|----------|------------------------------------------------|-------------|
| input   | `tag`           | string  | no       | `''`                                           | Image tag; empty → auto-compute when `prerelease=true` |
| input   | `prerelease`    | boolean | no       | `false`                                        | Reserve latest, version and internal tags. Automatic aliases are `pr-<number>` or `preview-<slug>-<branch hash>`, with the short SHA appended to the build tag |
| input   | `image_name`    | string  | no       | `''`                                           | Image name (owner/repo). Empty → the workflow falls back to `${{ github.repository }}`. |
| input | `release_evidence` | boolean | no | `false` | Require signing, provenance and SPDX for a staged release or prerelease. Record resolved BuildKit Docker materials, the SPDX archive checksum and only validated public GIT_SHA and APT_REFRESH arguments per platform. Private build secrets and all other arguments are unsupported. |
| input   | `defer_publication` | boolean | no | `false` | Withhold the release tag and latest until promotion and return the staged digest. Direct releases also validate the staged index before assigning an immutable version. |
| input   | `dockerfile`    | string  | no       | `'./Dockerfile'`                               | Path to Dockerfile inside the checked-out repository, relative to its root |
| input   | `context`       | string  | no       | `'.'`                                          | Directory inside the source checkout, relative to the repository root |
| input   | `platforms`     | string  | no       | `'linux/amd64,linux/arm64'`                    | Distinct `linux/amd64` and/or `linux/arm64` entries. Spaces around commas are ignored. `linux/arm64/v8` is normalized to `linux/arm64`. Invalid lists fail before any build. |
| input   | `build_args`    | string  | no       | `''`                                           | Newline-separated KEY=VALUE build args |
| input   | `sign`          | boolean | no       | `true`                                         | Cosign keyless signing via OIDC |
| input   | `attest`        | boolean | no       | `true`                                         | SLSA build provenance attestation |
| input   | `sbom`          | boolean | no       | `true`                                         | SPDX-JSON SBOM via Syft |
| input   | `runs_on_amd64` | string  | no       | `'["self-hosted","Linux","X64","performance"]'`| Runner for amd64 build job |
| input   | `runs_on_arm64` | string  | no       | `'["self-hosted","Linux","ARM64"]'`            | Runner for arm64 build job |
| input   | `runs_on_merge` | string  | no       | `'["self-hosted","Linux","low-performance"]'`  | Runner for version + merge jobs |
| input   | `timeout_minutes_build` | number | no | `60` | Timeout per per-arch build job (since v4.33.0). |
| input   | `timeout_minutes_merge` | number | no | `60` | Timeout for version, merge and post-comment jobs (since v4.33.0). |
| input   | `ref`           | string  | no       | `''`                                           | Git ref (tag/branch/SHA) to check out before building. Release callers whose run creates the bump commit and tag (release-please) should pass the released tag; empty keeps the default event-SHA checkout. |
| input | `post_comment` | boolean | no | `true` | Per-image build notification after signing. Disable when using image-ci. |
| input | `daily_apt_refresh` | boolean | no | `false` | Append APT_REFRESH with the same UTC date for every architecture. |
| output | `source_sha` | string | — | — | Commit resolved once for all architectures and provenance. |
| output | `built_platforms` | string | — | — | Canonical sorted CSV of selected platforms. |
| output | `digest_ref` | string | — | — | Immutable GHCR reference for scans, smoke tests and reports, including previews. |
| output | `verified_release` | string | — | — | JSON receipt for the verified signature and provenance in this run. Empty unless release_evidence succeeds. |
| output | `signed` | string | — | — | `true` when the signature step succeeded, false or empty when unsigned. |
| input   | `catalog_ref`   | string  | no       | `''`                                           | Commit (40 Hex-Zeichen) des Katalogs für Build, Merge und Kommentar. Die Vorprüfung verwendet immer `job.workflow_sha`. Leer bedeutet den Commit des aufgerufenen Workflows (`job.workflow_sha`). `package.yml` setzt ihn auf den eigenen Katalog-Commit, damit der geschachtelte Build keinen Code von einem beweglichen Tag ausführt. Alles außer 40 Hex-Zeichen bricht den Job ab. |
| input   | `build_secret_repos` | string | no    | `''`                                           | Bare names of private org repositories (comma/newline-separated) the Dockerfile may read during the build. The build job mints a second App token restricted to `contents:read` on exactly these repos, right before the build, and passes it as BuildKit secret `github_token` (`RUN --mount=type=secret,id=github_token`). Never in a layer or the cache; revoked at job end. **Trust boundary:** any `RUN` that mounts it can print it — opting in trusts the Dockerfile with read access to those repos. Since v4.x. |
| output  | `image_ref`     | string  | —        | —                                              | `ghcr.io/<image_name>:<tag>` or `ghcr.io/<image_name>@<digest>` when publication is deferred |
| output  | `moving_ref`    | string  | —        | —                                              | `ghcr.io/<image_name>:<moving_tag>`, or empty when the run published no moving tag. Pushed only after signing (job `sign`), so it always resolves to the same digest as `image_ref` |
| output  | `digest`        | string  | —        | —                                              | Manifest-list digest `sha256:…` |
| output  | `tag`           | string  | —        | —                                              | Final tag (auto-computed if input was empty) |
| secret  | `release_please_app_client_id`  | — | **yes** | — | App Client ID for the catalog-checkout token (since v3.0.0; was `release_please_app_id` in v2.x) |
| secret  | `release_please_app_private_key`| — | **yes** | — | App private key for the catalog-checkout token (since v2.0.0) |
| secret  | `dockerhub_username`            | — | no | — | Docker Hub username. Empty skips the login and base-image pulls fall back to anonymous — rate-limited **per egress IP**, which a whole runner pool shares. |
| secret  | `dockerhub_token`               | — | no | — | Docker Hub PAT. See `dockerhub_username`. Authenticated pulls count against the **account** instead. |

**Permissions (since V10c stage B).** The workflow has no workflow-level `permissions:` block. Jobs and their rights:

| Job | Rights | Runs |
|---|---|---|
| `version` | inherits the caller | Resolves the source without running adopter code. Fails before build when `sign` or `attest` is set and the caller grants no `id-token: write` |
| `build` (per arch) | `contents: read`, `packages: write` | after `version`, generates, verifies and uploads the requested SPDX SBOM at the platform digest |
| `merge` | `contents: read`, `packages: write`, `pull-requests: read` | Checks platform coverage and requested SBOMs. With both signing options off, publishes direct releases after conflict checks. |
| `sign` | none declared, inherits the caller (needs `id-token: write`) | Signs or attests as requested before publishing direct release tags and current preview aliases. |
| `post-comment` | `contents: read`, `pull-requests: write` | prerelease on `pull_request` |

A call with `sign: false` and `attest: false` may omit `id-token: write`; every other call must grant it (gate R3, `docs/conventions/reusable-permissions.md`). The moving tags never point at an unsigned image when `sign` or `attest` is on: they are the last step of `sign`.

---

### `docker-promote.yml`

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `require_evidence` | boolean | no | `false` | Require matching verified_release receipts for every direct build from this run and catalog SHA. Requires expected_sha or explicit release SHAs per component. Not supported for batches. |
| input | `expected_sha` | string | no | `''` | Independent release commit shared by all direct builds. Any supplied per-component SHA must also match. |
| input | `expected_tag` | string | no | `''` | Independently resolved image tag for single-image recovery. Component releases use the release metadata. |
| input | `batch_tag` | string | no | `''` | For staged matrix releases, require this exact version tag and an image array in results. |
| input | `batch_platforms` | string | no | `''` | Requested platforms for the entire batch. Required with batch_tag. |
| input | `scan_jobs` | string | no | `'{}'` | Build job to scan job map for custom names. |
| input | `results` | string | **yes** | — | `toJSON(needs)` with the build and scan outcomes and immutable image references |
| input | `components` | string | no | `'{}'` | Map of build job IDs to release paths. Empty selects `docker-build` and `trivy-image` from the single-package orchestrator. |
| input | `runs_on` | string | no | `'["self-hosted","Linux","low-performance"]'` | JSON runner labels for the registry operation |
| input | `timeout_minutes` | number | no | `10` | Promotion job timeout |

Use the same catalog revision for all three jobs. Include every deferred build and
its scan in the promotion dependencies. For component releases pass the complete
release-please outputs including releases and paths_released. Manual single-image
recovery can pass expected_tag from the independent release resolver. Missing evidence, advisory scans and mismatched platform or digest outputs block promotion.
Each released component needs a successful build and scan before any
version or latest alias changes. Unreleased pairs must both be skipped.
Deferred builds check the registry index against the child digest of each
requested platform before handing it to the scanner, even with `sbom: false`.
The scan reads the manifest by digest. Promotion verifies every candidate
is still readable before writing any alias. Correct version tags are read
back without rewriting them. A retry can repair a missing `latest` alone. Only a stable, non-superseded version can advance `latest`. A registry error during a multi-image promotion can still
leave a partial update. Retry the failed promotion with the original digests.
GHCR retains the per-run staging alias on the manifest. Direct builds
keep their existing publication behavior by default.

### `docker-build-multi.yml`

| Kind    | Name              | Type    | Required | Default                                         | Description |
|---------|-------------------|---------|----------|-------------------------------------------------|-------------|
| input | `run_trivy` | boolean | no | `false` | Require clean scans of every staged digest before releasing any image. Use true for releases. Legacy false publishes directly without a scan. |
| input   | `images`          | string  | **yes**  | —                                               | JSON array of objects describing each image to build. Each entry must have `dockerfile` (path to the Dockerfile) and `image_name` (owner/repo[/suffix] passed through to docker-build.yml). Example: `'[{"dockerfile":"./Dockerfile","image_name":"acme/api"}, {"dockerfile":"./Dockerfile.worker","image_name":"acme/worker"}]'` |
| input   | `context`         | string  | no       | `'.'`                                           | Shared build context for every image (default: `.`). |
| input   | `tag`             | string  | no       | `''`                                            | Shared tag for every image. Empty → auto-compute (prerelease only). |
| input   | `prerelease`      | boolean | no       | `false`                                         | Prerelease build (no `:latest`, auto-compute tag if empty). |
| input   | `platforms`       | string  | no       | `'linux/amd64,linux/arm64'`                     | Comma-separated platform list forwarded to each nested docker-build. |
| input   | `build_secret_repos` | string | no      | `''`                                            | Private org repositories every image's Dockerfile may read during the build (forwarded to docker-build.yml; see its contract for the trust boundary). |
| input   | `build_args`      | string  | no       | `''`                                            | Newline-separated KEY=VALUE build args forwarded to each nested docker-build. |
| input   | `sign`            | boolean | no       | `true`                                          | Cosign keyless signing via OIDC (forwarded). |
| input   | `attest`          | boolean | no       | `true`                                          | SLSA build provenance attestation (forwarded). |
| input   | `sbom`            | boolean | no       | `true`                                          | SPDX-JSON SBOM via Syft (forwarded). |
| input   | `runs_on_amd64`   | string  | no       | `'["self-hosted","Linux","X64","performance"]'` | Runner for amd64 build job (forwarded). |
| input   | `runs_on_arm64`   | string  | no       | `'["self-hosted","Linux","ARM64"]'`             | Runner for arm64 build job (forwarded). |
| input   | `runs_on_merge`   | string  | no       | `'["self-hosted","Linux","low-performance"]'`   | Runner for version + merge jobs (forwarded). |
| input   | `ref`             | string  | no       | `''`                                            | Git ref to check out before building (forwarded to docker-build). Release callers should pass the released tag; empty keeps the default event-SHA checkout. |
| input   | `runs_on_parse`   | string  | no       | `'["self-hosted","Linux","low-performance"]'`   | Runner for the parse job (pure shell; low-performance is fine). |
| input   | `timeout_minutes_build` | number | no | `60` | Timeout per per-arch build job (forwarded) (since v4.33.0). |
| input   | `timeout_minutes_merge` | number | no | `60` | Timeout for version, merge and post-comment jobs (forwarded) (since v4.33.0). |
| input   | `timeout_minutes_parse` | number | no | `60` | Timeout for the parse job (since v4.33.0). |
| input   | `caller_id`       | string  | no       | `''`                                            | Optional caller identifier appended to the concurrency group for parallel callers. |
| secret  | `release_please_app_client_id`  | — | **yes** | — | GitHub App Client ID with `contents:read` on the catalog repo. Forwarded to docker-build.yml. |
| secret  | `release_please_app_private_key`| — | **yes** | — | PEM private key for the GitHub App. Forwarded to docker-build.yml. |
| output  | `matrix`          | string  | —        | —                                               | JSON matrix built from `images`: `{"include": [{dockerfile, image_name}, ...]}`. Reflects the dispatch decision, not the build results — per-image digests are deliberately not surfaced (call `docker-build.yml` directly for those). |

---

### `e2e-kind.yml`

Kubernetes e2e atom: provisions a kind toolchain (kind/kubectl/cilium-cli via
`setup-kind-toolchain`, Helm via azure/setup-helm) and runs a consumer-owned
script that owns the kind-cluster lifecycle end to end. On failure, collects
per-cluster diagnostics (nodes, pods, events, `kind export logs`) into the
`e2e-kind-diagnostics` artifact. Cleanup is unconditional and self-asserting:
every kind cluster is deleted after the job, and a leftover cluster fails the
job even on an otherwise-green run — required on the long-lived self-hosted
runner pods.

| Kind    | Name                  | Type    | Required | Default                                         | Description |
|---------|-----------------------|---------|----------|--------------------------------------------------|-------------|
| input   | `runs_on`             | string  | no       | `'["self-hosted","Linux","X64","performance"]'` | JSON-encoded array of runner labels |
| input   | `script`              | string  | **yes**  | —                                                | Consumer e2e script path (relative to `working_directory`), e.g. `test/e2e/run.sh`. Owns the kind-cluster lifecycle |
| input   | `working_directory`   | string  | no       | `'.'`                                            | Component sub-path |
| input   | `timeout_minutes`     | number  | no       | `45`                                             | Job timeout in minutes |
| input   | `kind_version`        | string  | no       | `''`                                             | kind version (leading v). Empty → `setup-kind-toolchain` pinned default |
| input   | `kubectl_version`     | string  | no       | `''`                                             | kubectl version (leading v). Empty → `setup-kind-toolchain` pinned default |
| input   | `cilium_cli_version`  | string  | no       | `''`                                             | cilium-cli version (leading v). Empty → `setup-kind-toolchain` pinned default |
| input   | `helm_version`        | string  | no       | `'v3.16.3'`                                      | Helm CLI version |
| secret  | `release_please_app_client_id`   | — | **yes** | — | App Client ID for the catalog-checkout token |
| secret  | `release_please_app_private_key` | — | **yes** | — | App private key for the catalog-checkout token |

---

### `goreleaser.yml`

| Kind    | Name                 | Type    | Required | Default                     | Description |
|---------|----------------------|---------|----------|-----------------------------|-------------|
| input   | `working_directory`  | string  | no       | `'.'`                       | Directory containing `go.mod` and `.goreleaser.yaml`. |
| input   | `goreleaser_version` | string  | no       | `'~> v2'`                   | goreleaser version constraint (e.g. `~> v2`, `v2.5.0`, `latest`). |
| input   | `snapshot`           | boolean | no       | `false`                     | Run in `--snapshot` mode (no publish). Useful for PR smoke tests. |
| input   | `ref`                | string  | no       | `''`                        | Git ref (usually the freshly created tag) to check out. Empty keeps the caller's ref. In non-snapshot mode goreleaser needs a tag AT the checked-out commit, so a caller that creates the tag in the same run must pass it here. |
| input   | `verify_project`     | string  | no       | `''`                        | GoReleaser project name for verified CLI publishing. Empty preserves ordinary GoReleaser behavior. |
| input   | `runs_on`            | string  | no       | `'["self-hosted","Linux"]'` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `30` | Job timeout in minutes (since v4.33.0). |

For a non-snapshot build, a supplied tag or the triggering tag is bound to
the checked-out commit and passed as `GORELEASER_CURRENT_TAG`. A branch or
SHA without an explicit tag requires exactly one tag at HEAD. An ambiguous
or mismatched release stops before publication. Snapshots remain unaffected.

**Verified CLI releases** require a root Release Please manifest, a stable
`vX.Y.Z` tag, Python 3, curl, gh and a clean checkout. Use `working_directory: .`
and `snapshot: false`. On every push to the default branch after successful
Release Please, pass its root `tag_name` as `ref`, including an empty result.
An unchanged root version and empty ref skip the build. A changed version
without a matching published tag and assets fails even if Release Please
returned nothing. For `workflow_dispatch` pass an existing tag as `ref`.

This mode replaces GoReleaser's publish and announce steps. It supports
exactly four default `<project>_<version>_<os>_<arch>.tar.gz` archives
(darwin/linux × amd64/arm64) and SHA-256 `checksums.txt`. A complete release
is verified and skipped. A build uploads missing archives, preserves existing
archives and reconciles the checksum file before verifying GitHub's published
assets. A manual run can also create a missing release for an existing tag.
A mismatched complete release fails for investigation. No tag is created or moved.

---

### `helm-publish.yml`

| Kind    | Name           | Type    | Required | Default                     | Description |
|---------|----------------|---------|----------|-----------------------------|-------------|
| input   | `chart_path`   | string  | **yes**  | —                           | Directory containing `Chart.yaml`. |
| input   | `oci_registry` | string  | **yes**  | —                           | OCI registry path (host + namespace) to push to, without the chart name. Example: `ghcr.io/serverkraken/charts`. |
| input   | `helm_version` | string  | no       | `'v3.16.3'`                 | Helm CLI version to install (e.g. `v3.16.3`, `latest`). |
| input   | `dry_run`      | boolean | no       | `false`                     | Lint and package only; skip registry login + push. |
| input   | `dependency_build` | boolean | no     | `false`                     | Runs `helm dependency build` for the chart before lint and package. |
| input   | `lint_values`  | string  | no       | `''`                        | Values file for `helm lint`, relative to `chart_path` (e.g. `ci/minimal-values.yaml`); needed by charts whose schema requires values. Missing file = error. Packaging does not use values. |
| input   | `runs_on`      | string  | no       | `'["self-hosted","Linux"]'` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `10` | Job timeout in minutes (since v4.33.0). |
| input   | `ref`          | string  | no       | `''`                        | Git ref (tag/branch/SHA) to check out before packaging. Callers whose release job creates the version-bump commit and tag in the same run (release-please) must pass the released tag here; empty keeps the default event-SHA checkout. |
| input   | `image_pins`   | string  | no       | `''`                        | Newline-separated `repo:tag@sha256:<64 hex>` (typically `<image_ref>@<digest>` of docker-build.yml in the same run). Before lint and package, every `repo:<tag>@sha256:<digest>` of the same repo in `<chart_path>/values.yaml` is replaced — in the checkout only, no commit. For charts that share their version with the images (a pin commit after the release would cut the next release; otherwise use chart-image-bump.yml). Malformed line or a pin that matches nothing = error. Empty = no pinning (since v5.3.0). |

---

### `helm-render.yml`

| Kind  | Name                  | Type   | Required | Default                                                          | Description |
|-------|-----------------------|--------|----------|------------------------------------------------------------------|-------------|
| input | `chart_path`          | string | **yes**  | —                                                                | Directory containing `Chart.yaml`. |
| input | `values_dir`          | string | **yes**  | —                                                                | Directory with example values files (`*.yaml`, `*.yml`); the chart is rendered once per file. |
| input | `kube_version`        | string | no       | `'1.31.0'`                                                       | Kubernetes version passed to `helm template --kube-version`. |
| input | `api_versions`        | string | no       | `'monitoring.coreos.com/v1,gateway.networking.k8s.io/v1,cilium.io/v2,gateway.networking.k8s.io/v1/HTTPRoute,monitoring.coreos.com/v1/ServiceMonitor,cilium.io/v2/CiliumNetworkPolicy'` | Comma-separated API versions passed as one `--api-versions` each (CRDs the chart may render). |
| input | `helm_version`        | string | no       | `'v3.16.3'`                                                      | Helm CLI version. |
| input | `kubeconform_version` | string | no       | `'v0.8.0'`                                                       | kubeconform version (with or without leading `v`). |
| input | `dyff_version`        | string | no       | `'1.12.0'`                                                       | dyff version (with or without leading `v`). |
| input | `runs_on`             | string | no       | `'["self-hosted","Linux"]'`                                      | JSON-encoded array of runner labels. |
| input | `timeout_minutes`     | number | no       | `15`                                                             | Job timeout in minutes (since v4.33.0). |
| output | `validate_outcome` | — | — | — | Outcome (`success`/`failure`/`skipped`) of the render + kubeconform step; empty when the step was never reached. Distinguishes "the gate rejected" from "crashed before". |
| output | `invalid_files` | — | — | — | Number of values files whose render has schema violations (kubeconform `Invalid`) or renders no document; missing schemas and other kubeconform errors do not count. Written before the step fails; empty when the step aborted before the loop. |

---

### `kube-lint.yml`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `manifests_path` | string | no | `kubernetes/apps` | Path to lint (passed to kube-linter lint). |
| input | `config_path` | string | no | `''` | Path to a .kube-linter.yaml. Empty → catalog baseline. |
| input | `kube_linter_version` | string | no | `''` | Override kube-linter version (empty → composite default). |
| input | `fail_on_findings` | boolean | no | `true` | Exit non-zero when kube-linter reports findings. |
| input | `upload_sarif` | boolean | no | `true` | Upload SARIF to GitHub code-scanning. Auto-skipped on forks and private repos (needs paid GitHub Code Security there). |
| input | `report_slug` | string | no | `''` | Suffix that makes this call's SARIF category and artifact name unique. Required when a repo calls this atom more than once in the same workflow: GitHub keeps one analysis per category, so a shared category makes the second upload REPLACE the first, and the shared artifact name fails the run outright. Empty (the default) keeps the historical names, so single-call adopters are unaffected. |
| input | `runs_on` | string | no | `["self-hosted","Linux"]` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `15` | Job timeout in minutes (since v4.33.0). |
| output | `findings_count` | — | — | — | Number of kube-linter findings. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |

---

### `kube-validate.yml`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `manifests_paths` | string | no | `kubernetes` | Newline-separated validate roots (e.g. kubernetes/apps). |
| input | `kustomize_args` | string | no | `--load-restrictor=LoadRestrictionsNone --enable-helm --enable-alpha-plugins --enable-exec` | Args passed verbatim to `kustomize build`. |
| input | `schema_locations` | string | no | `default https://kubernetes-schemas.pages.dev/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json` | Newline-separated kubeconform -schema-location values. |
| input | `skip_kinds` | string | no | `Secret` | Comma-separated kinds passed to kubeconform -skip. |
| input | `strict` | boolean | no | `true` | Pass -strict to kubeconform. |
| input | `ignore_missing_schemas` | boolean | no | `true` | Pass -ignore-missing-schemas to kubeconform. |
| input | `sops` | boolean | no | `false` | Decrypt in-tree SOPS generators via ksops during build. Requires the sops_age_key secret. |
| input | `kustomize_version` | string | no | `''` | Override kustomize version (empty → composite default). |
| input | `kubeconform_version` | string | no | `''` | Override kubeconform version (empty → composite default). |
| input | `runs_on` | string | no | `["self-hosted","Linux"]` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `20` | Job timeout in minutes (since v4.33.0). |
| secret | `sops_age_key` | — | no | — | AGE secret key for SOPS decryption (required only when sops: true). |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |

---

### `lint-flutter.yml`

Runs `dart format --set-exit-if-changed` + `flutter analyze`.

| Kind    | Name                | Type    | Required | Default                                         | Description |
|---------|---------------------|---------|----------|-------------------------------------------------|-------------|
| input   | `runs_on`           | string  | no       | `'["self-hosted","Linux","X64","performance"]'` | JSON-encoded runner labels |
| input   | `working_directory` | string  | no       | `'.'`                                           | Flutter project root, relative to repo root |
| input   | `java_version`      | string  | no       | `'17'`                                          | Java major version |
| input   | `flutter_channel`   | string  | no       | `'stable'`                                      | Flutter release channel |
| input   | `flutter_version`   | string  | no       | `''`                                            | Specific Flutter version (empty = latest on channel) |
| input   | `use_build_runner`  | boolean | no       | `true`                                          | Run `dart run build_runner build` after pub get |
| input   | `sdk_cache`         | boolean | no       | `false`                                         | Cache the Flutter SDK via actions/cache (since v4; off — key rotates per Flutter release) |
| input   | `timeout_minutes`   | number  | no       | `30`                                            | Job timeout (since v4) |
| secret  | `release_please_app_client_id`   | — | **yes** | — | App Client ID for the catalog-checkout token |
| secret  | `release_please_app_private_key` | — | **yes** | — | App private key for the catalog-checkout token |

---

### `lint-go.yml`

| Kind  | Name                    | Type    | Required | Default                                | Description |
|-------|-------------------------|---------|----------|----------------------------------------|-------------|
| input | `runs_on`               | string  | no       | `'["self-hosted","Linux","X64"]'`      | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `15` | Job timeout in minutes (since v4.33.0). |
| input | `working_directory`     | string  | no       | `'.'`                                  | Component sub-path. Atom resolves all paths relative to this. |
| input | `go_version`            | string  | no       | `''`                                   | Go toolchain version. Empty → read from `<working_directory>/go.mod`. |
| input | `golangci_lint_version` | string  | no       | `'v2.12.2'`                            | golangci-lint version (e.g. `v2.12.2`). Must be `v2.1.0+` to be compatible with golangci-lint-action@v9. |
| input | `golangci_lint_timeout` | string  | no       | `'5m'`                                 | golangci-lint `--timeout` value (Go duration, e.g. `5m`, `10m`). Keep it below `timeout_minutes`, otherwise the job is killed before golangci-lint can report (since v4.33.0). |
| input | `cgo_enabled`           | boolean | no       | `false`                                | Set `CGO_ENABLED=1` (true) or `0` (false). Mirror the value used in `test-go.yml` for cgo-dependent packages. |
| input | `private_go_repos`   | string  | no       | `'[]'`                            | JSON array of private repositories in serverkraken whose Go modules the code imports, e.g. `["arena"]`. Non-empty → a short-lived App token (contents:read on exactly these repos) and `GOPRIVATE` for them; needs the two secrets. |
| secret | `release_please_app_client_id`   | — | no | — | App Client ID; only needed with `private_go_repos`. |
| secret | `release_please_app_private_key` | — | no | — | App private key; only needed with `private_go_repos`. |

---

### `report-main.yml`

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `runs_on` | string | no | `'["ubuntu-latest"]'` | JSON array of runner labels for all jobs. Use Linux AMD64 with Bash, jq and GitHub CLI. |

Call on completion of a trusted push
workflow via `workflow_run`. Only the current default branch head and
the most recent attempt can update the issue. Grant `contents: read`,
`actions: read` and `issues: write`. Cancellation never closes an issue.

### `rescan-image.yml`

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `image` | string | **yes** | — | GHCR repository, without tag or digest. |
| input | `source` | string | **yes** | — | Consumer Dockerfiles or Kubernetes YAML files at the triggering SHA, one path per line. Each must pin the same digest. |
| input | `platforms` | string | no | `'linux/amd64,linux/arm64'` | Canonical CSV or a single supported platform. |
| secret | `release_please_app_client_id` | string | **yes** | — | App client ID for the catalog. |
| secret | `release_please_app_private_key` | string | **yes** | — | App private key. |
| secret | `rescan_ghcr_read_token` | — | no | — | Optional read-only token for private GHCR digests owned by the caller organization. Used only on default-branch schedule or workflow_dispatch. Otherwise the job token is used. |

Run on schedule or manually on the default branch. Each image gets a
separate ongoing issue in the consumer repository. A successful scan with
findings fails the reporting job. Scanner failure, missing or conflicting
pins and incomplete results fail without closing an issue. No SARIF upload.
The scan needs `packages: read`, `contents: read`, `actions: read` and
`security-events: write`. Issue handling requires `issues: write`.

### `weekly-mutation.yml`

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `runs_on` | string | no | `'["ubuntu-latest"]'` | JSON array of runner labels for all jobs. Use Linux AMD64 with Bash, jq and GitHub CLI. |
| input | `timeout_minutes` | number | no | `180` | Timeout of the mutation job in minutes. The reporting job has a fixed five-minute limit. |

Call on the weekly schedule or by manual
dispatch on the default branch. The repository needs a root Go module.
Grant `contents: read`, `actions: read` and `issues: write`. Surviving
mutations are work items, a malformed report or failed test tool fails the run.

### `image-check.yml`

Single-image calls with standard platforms skip selection and validate the
specification in each platform job. Multi-image calls share one selection
result. The same required gate checks both paths. Its summary links the
platform jobs and their build and scan times by revision. Only the small JSON
report is retained for one day. The local Docker archive and build arguments
are excluded. Missing reports cannot grant approval or change a scan result.

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `python_tests` | string | no | `'{}'` | Map from image target to the corresponding main CI job ID using test-python. Requires the same catalog revision and an independent successful base test for every entry. |
| output | `covered_tests` | string | — | — | JSON list of base test job IDs proven unaffected. Empty output means run all tests. |
| input | `images` | string | **yes** | — | Non-empty JSON array. Each entry has a unique `name`, optional `dockerfile`, `context`, `platforms`, newline-separated `build_args`, `arguments` (catalog-generated build arguments) and `paths`. |
| input | `scope_mode` | string | no | `''` | Empty preserves existing selection. `observe` compares while running all images. `enforce` requires matching base evidence for every omission (ADR 0003). |
| input | `force_full` | boolean | no | `false` | Disable all exclusions on ready PRs. |
| input | `timeout_minutes` | number | no | `60` | Timeout for the entire job on each native platform. Trivy uses the same limit. Build and scan share the job budget. |

Exact paths and directory prefixes ending in `/` describe
exclusive inputs. Shared or unknown inputs, missing declarations, renames
across components and unverified diffs expand the selection. Main builds
every image. A failing PR matrix stops remaining work and blocks the required
gate. Other events collect all platform results. Drafts skip selection,
checkout and verification. Only the
`draft` summary runs. Require `image-check / required` for merges when
the caller job is named `image-check`. A cancelled run releases its PR
concurrency group without waiting for a queued summary.
Forks use isolated GitHub-hosted runners.
Only public build dependencies are supported. The generated caller requires
a catalog pin containing this workflow. Older callers remain usable, but
rendering new image callers against earlier tags fails before any write. No registry login, push,
OIDC or signing secrets are needed. Build and blocking Trivy scan consume
the same local archive. Grant `contents: read` and `pull-requests: read`.

With a scope profile additionally grant `actions: read` for the base jobs.
Use explicit read-only caller permissions. The selector inherits these scopes.
See [profile and fallback](operations.md#prüfumfang-für-images) for both atoms.

### `image-ci.yml`

Select PR image scope and report the entire set of checked digests once.
The caller grants contents/actions read and pull-requests/statuses write.
Trigger on opened, synchronize, reopened, ready_for_review and converted_to_draft.
Pass the same `scope_mode` and `force_full` to both phases.
Call `select` as `scope`, then `finish` as `image-summary` with
`always() && !cancelled()` and every listed job as a direct dependency.
All selected images must share one checkout SHA. Pushes require the triggering
commit. PRs may verify the merge checkout or their head, consistently across images.
When selection reuses a verified base run, finish closes the existing PR report.
The context `image-ci` stays pending on drafts. Configure it as a required
status to enforce this gate. Main always requires the complete job set.

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `phase` | string | yes | — | `select`, `finish` or `comment` for a caller with an independent gate. |
| input | `images` | string | no | `'[]'` | Optional dependency declarations for select. Names must match the build IDs in pairs. |
| input | `scope_mode` | string | no | `''` | Empty preserves existing selection. `observe` compares while running all images. `enforce` requires matching base evidence for every omission (ADR 0003). |
| input | `force_full` | boolean | no | `false` | Disable all exclusions on ready PRs. |
| output | `proof` | string | — | — | JSON evidence of a reduced scope including the base run, catalog, merge, head and targets. Empty for complete verification. |
| output | `selected` | string | — | — | JSON array of selected build IDs. Empty string for legacy full selection. |
| input | `pairs` | string | yes | — | Nonempty JSON map of build IDs to unique scan IDs. Pass the same map to both phases. |
| input | `required` | string | no | `'[]'` | JSON array of always-required job IDs, including scope for finish. |
| input | `extra` | string | no | `'[]'` | JSON array of other full-scope jobs such as smoke tests. |
| input | `results` | string | no | `'{}'` | JSON from toJSON(needs) in finish or comment. |
| input | `metadata` | boolean | no | `false` | Opt in only when the images do not consume CHANGELOG.md or .release-please-manifest.json. Requires a verified two-file release bump and successful full base CI. |
| input | `runs_on` | string | no | `'["self-hosted","Linux","low-performance"]'` | Runner labels as JSON. |
| input | `timeout_minutes` | number | no | `5` | Job timeout. |
| output | `base_extra` | string | — | — | Sorted JSON list of additional jobs verified on the base push. Pass identical `extra` to select and finish for the metadata shortcut. |
| output | `base_run` | string | — | — | Verified push run ID for a metadata-only PR. |
| output | `scope` | string | — | — | `full`, `draft` or `metadata` during selection. Empty for other phases. |

### `lint-helm.yml`

| Kind  | Name                | Type    | Required | Default                     | Description |
|-------|---------------------|---------|----------|-----------------------------|-------------|
| input | `runs_on`           | string  | no       | `'["self-hosted","Linux"]'` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `15` | Job timeout in minutes (since v4.33.0). |
| input | `working_directory` | string  | no       | `'.'`                       | Repo root for `ct` (`charts_dir` is relative to this). |
| input | `charts_dir`        | string  | no       | `'charts'`                  | Directory containing one or more charts (relative to `working_directory`). |
| input | `helm_version`      | string  | no       | `'v3.16.3'`                 | Helm CLI version. |
| input | `ct_version`        | string  | no       | `'v3.11.0'`                 | chart-testing (`ct`) version. |
| input | `unittest`          | boolean | no       | `false`                     | Run helm-unittest (`tests/*_test.yaml` in each chart) after linting. |
| input | `dependency_build`  | boolean | no       | `false`                     | Runs `helm dependency build` for every detected chart before lint and unittest. |
| input | `strict` | boolean | no | `false` | Treat Helm lint warnings as errors. |
| input | `package_check` | boolean | no | `false` | Package after lint with the same dependencies and no push. |
| input | `lint_values`       | string  | no       | `''`                        | Values file for `helm lint`, relative to each chart directory (e.g. `ci/minimal-values.yaml`); needed by charts whose schema requires values. Missing in a chart = error. A file under `ci/*-values.yaml` is also read by `ct lint`. |

---

### `lint-python.yml`

| Kind   | Name                            | Type   | Required | Default                     | Description |
|--------|---------------------------------|--------|----------|-----------------------------|-------------|
| input  | `runs_on`                       | string | no       | `'["self-hosted","Linux"]'` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `15` | Job timeout in minutes (since v4.33.0). |
| input  | `working_directory`             | string | no       | `'.'`                       | Component sub-path. |
| input  | `python_version`                | string | no       | `''`                        | Python version. Empty → read from `<working_directory>/pyproject.toml`. |
| secret | `release_please_app_client_id`  | —      | no | — | Deprecated, unused. Public catalog checkout follows the workflow SHA. |
| secret | `release_please_app_private_key`| —      | no | — | Deprecated, unused. Public catalog checkout follows the workflow SHA. |

---

### `lint-rust.yml`

| Kind  | Name                | Type    | Required | Default                           | Description |
|-------|---------------------|---------|----------|-----------------------------------|-------------|
| input | `runs_on`           | string  | no       | `'["self-hosted","Linux","X64"]'` | JSON-encoded array of runner labels. |
| input | `timeout_minutes`   | number  | no       | `15`                              | Job timeout in minutes (since v4.33.0). |
| input | `working_directory` | string  | no       | `'.'`                             | Crate root directory. |
| input | `rust_toolchain`    | string  | no       | `''`                              | rustup toolchain. Empty → the channel from rust-toolchain.toml (or rust-toolchain) is installed and checked, else stable. Set, it only takes effect without a toolchain file. |
| input | `clippy_args`       | string  | no       | `'-D warnings'`                   | Extra arguments to clippy after `--`. |
| input | `workspace`         | boolean | no       | `false`                           | Pass --workspace to cargo clippy (all workspace members). |
| input | `locked`            | boolean | no       | `false`                           | Pass --locked to cargo clippy (fail if Cargo.lock is out of date). |
| input | `include_dependencies` | boolean | no | `false` | Run `cargo fmt --all --check` and omit `--no-deps` for Clippy. Set `ci.cargo_include_dependencies` to opt in on generated callers. |
| input | `all_targets`       | boolean | no       | `false`                           | Pass --all-targets to cargo clippy (tests, benches and examples too). |

---

### `lint-shell.yml`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `paths` | string | no | `**/*.sh` | Newline-separated globs to check. Matching NOTHING is an ERROR, not a pass: sonst faerbt ein driftender Glob das Gate dauerhaft gruen. |
| input | `severity` | string | no | `style` | shellcheck minimum severity: error, warning, info or style. |
| input | `shellcheck_version` | string | no | `''` | Override shellcheck version (empty → composite default). |
| input | `follow_sources` | boolean | no | `true` | Pass -x so `source lib/common.sh` is checked too. |
| input | `scan_shebangs` | boolean | no | `true` | Also check tracked files WITHOUT a .sh suffix whose first line is a shell shebang. A linter that silently skips `scripts/deploy` checks half the scripts in many repos. Scoped by the same `paths` globs with the .sh requirement dropped, so it never widens into a whole-repo scan. |
| input | `shfmt` | boolean | no | `false` | Also run `shfmt -d` (format check). |
| input | `tools_from_mise` | boolean | no | `false` | Install shellcheck (and shfmt) in the versions mise.toml pins (shellcheck_version must then be empty). |
| input | `sarif` | boolean | no | `true` | Upload SARIF to GitHub code-scanning. Auto-skipped on forks and private repos (needs paid GitHub Code Security there). |
| input | `fail_on_findings` | boolean | no | `true` | Exit non-zero when shellcheck reports findings. |
| input | `report_slug` | string | no | `''` | Suffix that makes this call's SARIF category and artifact name unique. Required when a repo calls this atom more than once in the same workflow. |
| input | `runs_on` | string | no | `["self-hosted","Linux"]` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `15` | Job timeout in minutes (since v4.33.0). |
| output | `findings_count` | — | — | — | Number of shellcheck findings — und der LEERE String, wenn shellcheck gar nicht durchlief. Ein Aufrufer muss auf `== '0'` pruefen, nicht auf `!= '0'`. |
| output | `file_count` | — | — | — | Number of files the paths globs matched, gesetzt BEVOR das Atom bei null Treffern abbricht. Damit laesst sich "am gewollten Check gescheitert" von "vorher abgestuerzt" unterscheiden: leer heisst, der Collect-Schritt lief nicht. |
| output | `failure_reason` | — | — | — | Why the job failed: `tools_exclusive`, `tool_missing`, `tool_ambiguous`, `tool_source_outside_repo` or `tool_version_mismatch`. Empty when the job passed, failed on findings (or died before the checks ran). |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |

---

### `mise-run.yml`

| Kind | Name | Type | Required | Default | Description |
|------|------|------|----------|---------|-------------|
| input | `tasks` | string | yes | — | JSON array of mise task names, run one after the other, e.g. `["lint:codegen","lint:vertrag"]`. Required; an empty array is an ERROR, not a pass. Each name must match `^[A-Za-z0-9:_][A-Za-z0-9:_-]*$` (no spaces, no leading dash). |
| input | `working_directory` | string | no | `'.'` | Directory (relative to the repository root) that holds the mise config; tasks run there. |
| input | `contract_path` | string | no | `''` | Repository-relative OpenAPI file. Requires full history, two nonempty tracked files and the exact PR merge parents or previous push commit. Exports `CONTRACT_BASE` to the repository's existing compatibility and SDK tasks. |
| input | `fetch_depth` | number | no | `0` | `fetch-depth` of the checkout. 0 = full history incl. `origin/main`, which tasks that compare against the base branch need. |
| input | `runs_on` | string | no | `'["self-hosted","Linux","X64"]'` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `30` | Job timeout in minutes. |
| output | `failure_reason` | — | — | — | Why the job failed: `invalid_tasks`, `invalid_contract_base`, `invalid_working_directory` or `task_failed`. Empty when every task passed (or the job died before the checks ran). `invalid_working_directory` also covers a directory that does not exist in the checkout. |
| output | `failed_task` | — | — | — | Name of the first task that failed. Empty when none failed. |
| output | `passed_count` | — | — | — | Number of tasks that passed. Empty when the task step never ran. A caller can compare it with the length of `tasks` to see that no task was skipped. |

---

### `npm-publish.yml`

For `workflow_run` releases, build from the exact successful same-repository push to the default branch.

Baut ein npm-Paket des aufrufenden Repos und veröffentlicht es **ausschließlich** nach GitHub Packages (`https://npm.pkg.github.com`). Eine andere Registry, `access: public` (in `package.json` oder in der wirksamen npm-Konfiguration), eine andere Registry in `publishConfig` oder in einer `.npmrc` und ein `repository`, das nicht das aufrufende Repo ist, machen den Job rot, bevor etwas hochgeladen wird. Zwei Jobs: `build` (`contents: read`, führt den Build des Aufrufers aus) und `publish` (`packages: write`, checkt nichts aus, führt keinen Code des Aufrufers aus, prüft Tarball und Manifest erneut; läuft nur ohne `dry_run`). Aufrufer brauchen `permissions: { contents: read, packages: write }` (GitHub prüft sie für die ganze Datei); Secrets sind nicht nötig (das Token ist der `github.token` des Laufs).

| Kind | Name | Type | Required | Default | Description |
|------|------|------|----------|---------|-------------|
| input | `working_directory` | string | no | `'.'` | Directory (relative to the repository root) that holds package.json and package-lock.json. |
| input | `node_version` | string | yes | — | Node version for `actions/setup-node`, e.g. `22` or `22.11.0`. Required; no default, so a caller always chooses the toolchain. |
| input | `build_script` | string | no | `'build'` | Name of the npm script that builds the package (`npm run <build_script>`). |
| input | `expected_version` | string | yes | — | Version the release must carry, with or without a leading `v` (`v1.2.3` and `1.2.3` are the same). `version` in package.json must equal it, or the job fails before anything is published. Required; an empty value is an ERROR, not a pass. |
| input | `registry` | string | no | `'https://npm.pkg.github.com'` | Target registry. Only `https://npm.pkg.github.com` is accepted; any other value is an ERROR (the package must never become public). |
| input | `dry_run` | boolean | no | `false` | When true, only run `npm pack` and list the tarball files in the summary; nothing is published and no token reaches npm. |
| input | `runs_on` | string | no | `'["self-hosted","Linux"]'` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `15` | Job timeout in minutes. |
| output | `failure_reason` | — | — | — | Why the job failed: `invalid_input`, `invalid_registry`, `invalid_working_directory`, `install_failed`, `build_failed`, `package_invalid`, `version_mismatch`, `public_access`, `public_registry`, `registry_override`, `repository_mismatch`, `pack_failed`, `artifact_mismatch` or `publish_failed`. Empty when the job passed (or died before the checks ran). |
| output | `package_name` | — | — | — | Name from package.json (e.g. `@owner/pkg`). Empty when the guard step never ran. |
| output | `package_version` | — | — | — | Version from package.json. Empty when the guard step never ran. |
| output | `published` | — | — | — | `true` when `npm publish` succeeded; `false` for a dry run. Empty when the job failed before. |

---

### `python-wheel.yml`

For `workflow_run` releases, build from the exact successful same-repository push to the default branch.

Baut ein Python-Paket des aufrufenden Repos mit `uv build --wheel` und hängt das Wheel als Asset an ein **bestehendes** GitHub-Release. Kein PyPI. Zwei Jobs: `build` (`contents: read`, führt den Build des Aufrufers aus) und `upload` (`contents: write`, führt keinen Code des Aufrufers aus, läuft nur mit `tag_name` und ohne `dry_run`). GitHub prüft die Rechte des Aufrufers für die ganze Datei, auch bei übersprungenem Job: Aufrufer gewähren `permissions: { contents: write }`. Secrets sind nicht nötig.

| Kind | Name | Type | Required | Default | Description |
|------|------|------|----------|---------|-------------|
| input | `working_directory` | string | no | `'.'` | Directory (relative to the repository root) that holds the pyproject.toml of the package. |
| input | `tag_name` | string | no | `''` | EXACT name of the existing release tag the wheel is attached to, e.g. `v1.0.0`; used verbatim for the release lookup and the upload, nothing is guessed (`1.0.0` does not find a release `v1.0.0`). Only stable `X.Y.Z`, with or without a leading `v`. The wheel file name must carry the same version (without the `v`), or the job fails. Empty = build and verify only, nothing is uploaded. |
| input | `dry_run` | boolean | no | `false` | When true, build and verify the wheel but never upload it, even with a tag_name. |
| input | `runs_on` | string | no | `'["self-hosted","Linux"]'` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `15` | Job timeout in minutes. |
| output | `failure_reason` | — | — | — | Why the run failed: `invalid_input`, `invalid_working_directory`, `build_failed`, `wheel_invalid`, `version_mismatch`, `release_missing`, `artifact_mismatch` or `upload_failed`. Empty when the run passed (or died before the checks ran). |
| output | `wheel_name` | — | — | — | File name of the built wheel. Empty when the build job did not get that far. |
| output | `wheel_version` | — | — | — | Version carried by the wheel file name. Empty when the build job did not get that far. |
| output | `uploaded` | — | — | — | `true` when the wheel was uploaded to the release. Empty otherwise (no tag_name, dry run or failure). |

---

### `osm-extract.yml`

Schneidet aus einem datierten OSM-Stand (Geofabrik-URL oder PBF im aufrufenden Repo) einen Bbox-Ausschnitt und veröffentlicht ihn als OCI-Artefakt nach `ghcr.io/<owner>/<artifact_name>:<YYMMDD>`; Ausgabe ist der Manifest-Digest. Das Artefakt hat genau einen Layer `ausschnitt.osm.pbf` (`application/vnd.serverkraken.osm-extract.pbf`, Artefakttyp `application/vnd.serverkraken.osm-extract.v1`); der PBF-Header trägt Bbox und `osmosis_replication_timestamp`. Der Cron steht im Aufrufer. Aufrufer brauchen `secrets: inherit` und `permissions: { contents: read, packages: write }`.

**Standard-Runner ist GitHub-hosted** (`ubuntu-latest`), anders als bei den übrigen Atomen: `osmium extract` braucht rund 2 GiB, der dind-Sidecar der self-hosted Runner hat 768 MiB (siehe [`docs/operations.md`](operations.md) §12). Genau eine der Eingaben `source_url` und `source_path` muss gesetzt sein.

Die Annotationen des Manifests enthalten keine Image-Digests (und keine Lauf-ID, keinen Commit, keine Uhrzeit): Ein Renovate-Bump der Werkzeug-Images soll den Digest des Artefakts nicht ändern, und die `osmium`-Version steht im Header der PBF (`generator`). Gleiche Quelle, Bbox und `osmium`-Version ergeben dieselben Bytes und damit denselben Digest.

Die Sichtbarkeit des Pakets erbt vom verknüpften Repo (Annotation `org.opencontainers.image.source`). Ist das aufrufende Repo privat, bricht das Atom ab, sobald das Paket nicht privat ist; bei einem öffentlichen Repo meldet es nur einen Hinweis. Die Abfrage nutzt `/orgs/<owner>/…` und unterstützt nur Org-Pakete (User-Accounts nicht). `source_path` darf nur `A-Z a-z 0-9 . _ / -` enthalten; `source_url` darf außer `{date}` kein `@`, `[`, `]`, `{`, `}` enthalten.

| Kind | Name | Type | Required | Default | Description |
|------|------|------|----------|---------|-------------|
| input | `source_url` | string | no | `''` | HTTPS-URL der datierten PBF; `{date}` wird durch das Datum ersetzt, z. B. `https://download.geofabrik.de/europe/germany/nordrhein-westfalen-{date}.osm.pbf`. Genau eine von `source_url` und `source_path` muss gesetzt sein. |
| input | `source_path` | string | no | `''` | PBF im aufrufenden Repo, relativ zur Wurzel (kein Symlink, Endung `.osm.pbf`). Genau eine von `source_url` und `source_path` muss gesetzt sein. |
| input | `data_date` | string | no | `''` | Stand `YYMMDD`, zugleich der Tag des Artefakts. Leer = Jahresstand `YY0101` des laufenden Jahres (UTC). |
| input | `source_sha256` | string | no | `''` | Erwartete sha256 der Quelle (Download oder Repo-Datei). Leer = keine Vorgabe; ein Download wird dann nur mit `<url>.md5` verglichen, falls vorhanden. |
| input | `bbox` | string | **yes** | — | Bounding Box `West,Süd,Ost,Nord` in Dezimalgrad. |
| input | `artifact_name` | string | **yes** | — | Paketpfad unter `ghcr.io/<owner>/`, klein geschrieben, z. B. `strassenfuchs-map-station-generator/osm-kerpen-sindorf`. |
| input | `osmium_image` | string | no | `'ghcr.io/serverkraken/openstreetmap-overpass:v0.1.0@sha256:a49865d9fd605e9577da69b2a74dff92349b28493d17fb611017d7d5fed6b128'` | Image, das `osmium` mitbringt, gepinnt als `name:tag@sha256` (Renovate pflegt Tag und Digest). |
| input | `oras_image` | string | no | `''` | Leer installiert die geprüfte ORAS-CLI. Optionales eigenes Image als `name:tag@sha256:<digest>`. |
| input | `runs_on` | string | no | `'["ubuntu-latest"]'` | JSON-Array der Runner-Labels. Standard ist GitHub-hosted (siehe oben). |
| input | `timeout_minutes` | number | no | `15` | Job-Timeout in Minuten. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |
| output | `digest` | string | — | — | Manifest-Digest des Artefakts (`sha256:…`). |
| output | `image` | string | — | — | `ghcr.io/<owner>/<artifact_name>` ohne Tag, klein geschrieben. |
| output | `tag` | string | — | — | Aufgelöstes Datum `YYMMDD`, zugleich der Tag. |
| output | `data_timestamp` | string | — | — | `osmosis_replication_timestamp` der Quelle (Datenstand). |
| output | `nodes` | string | — | — | Anzahl der Knoten im Ausschnitt. |
| output | `ways` | string | — | — | Anzahl der Wege im Ausschnitt. |

---

### `package.yml`

Baut aus einem Spiel-Repo das Spiel- und das Adapter-Image (über `docker-build.yml`, ohne Signatur und Attestation), pinnt beide per Digest in `package.yaml`, veröffentlicht das Manifest als OCI-Artefakt nach `ghcr.io/<image_prefix>/package:<Tag>` und signiert alle drei Digests selbst: `signing: keyless` (öffentliche Repos, Sigstore) oder `signing: key` (private Repos, SOPS-Schlüssel, ohne Rekor). Der Dateiname `package.yml` ist Teil der Signatur-Identität (SAN `…/package.yml@refs/tags/vX.Y.Z`) und darf nicht umbenannt werden. Der Aufrufer ruft das Atom mit dem vollen Tag des Katalogs auf (`@vX.Y.Z`, nie ein Major-Tag wie `@v5`, nie ein SHA oder Branch), sonst trägt das SAN den falschen Ref. Bei `signing: keyless` bricht `guard` in einem fremden Repo ab, wenn der Katalog-Ref kein voller Tag `refs/tags/vX.Y.Z` ist; im Schlüssel-Modus warnt er nur.

Jobs: `guard` → `plan` → `build-game` ∥ `build-adapter` → `publish` → `sign-keyless` oder `sign-key` → `summary`. Kein Rechteblock auf Workflow-Ebene; nur `guard` und `sign-keyless` tragen keinen Jobblock und erben die Rechte des Aufrufers, alle anderen Jobs tragen einen eigenen Block ohne OIDC-Recht (`plan`: `contents: read`, `packages: read`). Aufrufer gewähren daher `contents: read`, `packages: write`, `pull-requests: write`, und nur für `signing: keyless` zusätzlich `id-token: write`. Ein privater Aufrufer gewährt `id-token` nicht; `guard` bricht ab, wenn ein privates Repo `keyless` wählt oder ein öffentliches das Recht nicht gewährt.

**Herkunft von Skripten und Build:** Jeder Job von `package.yml` checkt den Katalog (`scripts/package-*.sh`, `configs/sigstore/signing-config-key.json`) am Commit des aufgerufenen `package.yml` aus, nie an einem beweglichen Tag. Der Schritt `catalog-ref` im Job `guard` liest ihn aus dem Kontextwert `job.workflow_sha` (der Wert nennt im aufgerufenen Workflow dessen Commit; `job.workflow_ref` nennt die Datei samt Ref) und gibt ihn als `catalog_sha` aus. Ein leerer oder fremder Wert bricht mit „Katalog-Ref nicht bestimmbar“ ab, es gibt keinen Rückfall. Alle Jobs prüfen `git rev-parse HEAD` gegen `catalog_sha`; `sign-keyless` gleicht ihn zusätzlich mit dem OIDC-Claim `job_workflow_sha` ab. Auch die geschachtelten Builds laufen am selben Commit: `package.yml` reicht `catalog_sha` als Eingabe `catalog_ref` an `docker-build.yml` weiter, dessen Katalog-Checkouts sonst den beweglichen Major-Tag nutzen. Jedes Skript verlangt `PACKAGE_API=1` (setzt das Atom auf Workflow-Ebene); eine unpassende Skript-Schnittstelle bricht laut statt still. Die Signing-Config für den Schlüssel-Modus stammt aus demselben Katalog-Checkout, nicht aus dem Aufrufer-Repo. ORAS erhält das Registry-Token über stdin und startet standardmäßig mit eigener Umgebung ohne die OIDC- und Signierschlüsselvariablen. Für `yq_image`, `sops_image` und einen optionalen `oras_image`-Override verantwortet der Aufrufer die Auswahl vertrauenswürdiger Images.

**Vorprüfung im Schlüssel-Modus:** Bei `signing: key` prüft `plan` vor jedem Build, dass das Secret `sops_age_key` gesetzt ist und die Datei `key_file` im aufrufenden Repo existiert; sonst bliebe ein veröffentlichtes, unsigniertes Paket zurück.

**Vorprüfung der Sichtbarkeit:** In einem privaten Repo prüft `plan` vor jedem Build die Pakete `game`, `adapter` und `package` unter `ghcr.io/<image_prefix>`. Ist eines davon öffentlich, bricht `plan` ab (ein Push ändert die Sichtbarkeit eines bestehenden Pakets nicht); ein noch nicht vorhandenes Paket (404) ist in Ordnung. Unterstützt werden nur Org-Pakete (`/orgs/<owner>/…`).

Die Zusammenfassung ist einheitlich englisch wie die übrigen Katalog-Zusammenfassungen. Sie nennt die drei Pins (Paket, Spiel, Adapter), den Modus, die erwartete Signer-Identität und einen Schnipsel für eine `PackageVersion` (mit `workloadKind` aus `identity.workloadKind` des Manifests; `plan` bricht ab, wenn das Feld fehlt). Maßgeblich sind diese Pins; ein Wiederholungslauf desselben Tags erzeugt einen neuen Paket-Digest. Bei `signing: keyless` steht dort eine Warnung, wenn das Paket `serverkraken-public` nicht besteht (kein `push`, Ref kein Tag `vX.Y.Z`, Eingabe `tag` weicht vom gepushten Tag ab, oder der Katalog-Ref des Aufrufers ist kein voller Tag); der Schnipsel lässt dann `trustPolicy` weg.

| Kind | Name | Type | Required | Default | Description |
|------|------|------|----------|---------|-------------|
| input | `run_trivy` | boolean | no | `false` | Require clean scans of every staged digest before releasing any image. Use true for releases. Legacy false publishes directly without a scan. |
| input | `game` | string | **yes** | — | Spielidentität; muss `identity.game` im Manifest entsprechen. Erlaubt sind Kleinbuchstaben, Ziffern und `-`, höchstens 63 Zeichen, Anfang ein Buchstabe, Ende ein Buchstabe oder eine Ziffer (`^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$`, dieselbe Regel wie `workflows.package.game` im Onboarding); `plan` bricht sonst ab. |
| input | `signing` | string | **yes** | — | Signatur-Modus: `keyless` (nur öffentliche Repos) oder `key` (private Repos, SOPS-Schlüssel). Kein Standard. |
| input | `tag` | string | no | `''` | Release-Tag `vX.Y.Z`. Leer = Ref-Name des aufrufenden Laufs. |
| input | `manifest` | string | no | `'package.yaml'` | Pfad der Manifest-Vorlage (mit Platzhaltern `<GAME_DIGEST>` und `<ADAPTER_DIGEST>`) im aufrufenden Repo. |
| input | `image_prefix` | string | no | `''` | Image-Pfad unter `ghcr.io`. Leer = aufrufendes Repo (`owner/name`), klein geschrieben. |
| input | `game_dockerfile` | string | **yes** | — | Dockerfile des Spiel-Images. |
| input | `game_context` | string | no | `'.'` | Build-Kontext des Spiel-Images. |
| input | `adapter_dockerfile` | string | **yes** | — | Dockerfile des Adapter-Images. |
| input | `adapter_context` | string | no | `'.'` | Build-Kontext des Adapter-Images. |
| input | `adapter_build_secret_repos` | string | no | `''` | Private Repos der Org, die das Adapter-Dockerfile beim Bauen lesen darf (Modulzugang); als `build_secret_repos` an `docker-build.yml` durchgereicht, dort steht die Vertrauensgrenze. Leer = keine. |
| input | `platforms` | string | no | `'linux/amd64,linux/arm64'` | Plattformen beider Images. |
| input | `sbom` | boolean | no | `true` | An `docker-build.yml` durchgereicht: SBOM-Artefakt je Image. |
| input | `key_file` | string | no | `'.cosign/cosign.key.sops'` | SOPS-verschlüsselter cosign-Schlüssel im aufrufenden Repo (`signing: key`). Nur die Zeichen `A-Za-z0-9._/-`; die Datei muss existieren, sonst bricht `plan` vor dem Build ab. |
| input | `yq_image` | string | no | `'mikefarah/yq:4.54.3@sha256:7834187596ad56fd5a81436114e0b0b9dd54c91bb43946d1f7145b2be5f9c3d2'` | Image, das `yq` mitbringt (liest das Manifest), gepinnt als `name:tag@sha256` (Renovate pflegt Tag und Digest). |
| input | `oras_image` | string | no | `''` | Leer installiert die geprüfte ORAS-CLI. Optionales eigenes Image als `name:tag@sha256:<digest>`. |
| input | `sops_image` | string | no | `'ghcr.io/getsops/sops:v3.13.3@sha256:857f5a151ac0b2bfc55c1e4e5581d66fb8e268e4d106b38e74191f3bac9d58ea'` | Image, das `sops` mitbringt (entschlüsselt den Schlüssel), gepinnt als `name:tag@sha256`. |
| input | `runs_on` | string | no | `'["self-hosted","Linux","low-performance"]'` | JSON-Array der Runner-Labels für die Jobs dieses Workflows. |
| input | `runs_on_amd64` | string | no | `'["self-hosted","Linux","X64","performance"]'` | An `docker-build.yml` durchgereicht: Runner des amd64-Builds. |
| input | `runs_on_arm64` | string | no | `'["self-hosted","Linux","ARM64"]'` | An `docker-build.yml` durchgereicht: Runner des arm64-Builds. |
| input | `runs_on_merge` | string | no | `'["self-hosted","Linux","low-performance"]'` | An `docker-build.yml` durchgereicht: Runner der Merge-Jobs. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |
| secret | `sops_age_key` | — | no | — | age private key that decrypts `key_file`. Required for signing: key. |
| secret | `dockerhub_username` | — | no | — | Docker Hub username, forwarded to docker-build. Optional. |
| secret | `dockerhub_token` | — | no | — | Docker Hub PAT, forwarded to docker-build. Optional. |
| output | `package_ref` | string | — | — | Signiertes Paket-Artefakt `ghcr.io/<prefix>/package@sha256:…`. Leer, solange das Signieren nicht gelang. |
| output | `package_digest` | string | — | — | Manifest-Digest des Paket-Artefakts (`sha256:…`). Leer, solange das Signieren nicht gelang. |
| output | `game_image` | string | — | — | Signiertes Spiel-Image `ghcr.io/<prefix>/game@sha256:…`. Leer, solange das Signieren nicht gelang. |
| output | `adapter_image` | string | — | — | Signiertes Adapter-Image `ghcr.io/<prefix>/adapter@sha256:…`. Leer, solange das Signieren nicht gelang. |
| output | `signing` | string | — | — | Modus, der gelaufen ist (`keyless` oder `key`). Leer, solange das Signieren nicht gelang. |

---

### `release-flutter-android.yml`

An existing tag must resolve to the checked-out commit. Existing assets must have the same digest. The workflow never overwrites an asset or changes the release status on retry.

Builds a signed Android APK and/or AAB and attaches it to a GitHub Release.

| Kind    | Name                       | Type    | Required | Default                                         | Description |
|---------|----------------------------|---------|----------|-------------------------------------------------|-------------|
| input   | `runs_on`                  | string  | no       | `'["self-hosted","Linux","X64","performance"]'` | JSON-encoded runner labels |
| input   | `working_directory`        | string  | no       | `'.'`                                           | Flutter project root, relative to repo root |
| input   | `version`                  | string  | no       | `''`                                            | Semver (leading v optional). Empty only with `create_release=true` → derives `<latest>-rc.<run_number>` from the newest exact `vX.Y.Z` tag (none → `0.0.0`) |
| input   | `release_tag`              | string  | no       | `''` | Existing release tag for checkout and upload, e.g. `mobile-v1.2.3`. Requires matching `version` and `create_release=false`. Empty keeps the event checkout and derived tag. |
| input   | `create_release`           | boolean | no       | `false`                                         | Create the Release at the resolved tag before upload (manual/ad-hoc builds) |
| input | `create_tag_prefix` | string | no | `''` | Optional prefix for `create_release=true`, e.g. `mobile-` creates `mobile-v1.2.3`. Must start with an alphanumeric character, contain only letters, digits, underscores or dashes, and end with a dash. Cannot be combined with `release_tag`. |
| input   | `java_version`             | string  | no       | `'17'`                                          | Java major version |
| input   | `flutter_channel`          | string  | no       | `'stable'`                                      | Flutter release channel |
| input   | `flutter_version`          | string  | no       | `''`                                            | Specific Flutter version (empty = latest on channel) |
| input   | `use_build_runner`         | boolean | no       | `true`                                          | Run `dart run build_runner build` after pub get |
| input   | `build_apk`                | boolean | no       | `true`                                          | Build a release APK |
| input   | `build_aab`                | boolean | no       | `false`                                         | Build a release AAB |
| input   | `flavor`                   | string  | no       | `''`                                            | Build flavor (empty = no `--flavor`) |
| input   | `prerelease`               | boolean | no       | `false`                                         | Mark the GitHub Release as prerelease |
| input   | `dart_define_secret_names` | string  | no       | `''`                                            | Comma-separated secret names forwarded as `--dart-define=NAME=$VALUE` |
| input   | `artefact_name_prefix`     | string  | no       | `''`                                            | Prefix for renamed artefacts (empty = repo name) |
| input   | `sdk_cache`                | boolean | no       | `false`                                         | Cache the Flutter SDK via actions/cache (since v4; off — key rotates per Flutter release) |
| input   | `timeout_minutes`          | number  | no       | `45`                                            | Job timeout (since v4) |
| secret  | `release_please_app_client_id`   | — | **yes** | — | App Client ID for the catalog-checkout token |
| secret  | `release_please_app_private_key` | — | **yes** | — | App private key for the catalog-checkout token |
| secret  | `ANDROID_KEYSTORE_BASE64`        | — | **yes** | — | Base64-encoded release keystore |
| secret  | `ANDROID_STORE_PASSWORD`         | — | **yes** | — | Keystore store password |
| secret  | `ANDROID_KEY_ALIAS`              | — | **yes** | — | Key alias inside the keystore |
| secret  | `ANDROID_KEY_PASSWORD`           | — | **yes** | — | Key password |

---

### `secret-scan.yml`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `config_path` | string | no | `''` | Path to a .gitleaks.toml. Empty → gitleaks built-in ruleset. |
| input | `gitleaks_version` | string | no | `''` | Override gitleaks version (empty → composite default). |
| input | `fail_on_findings` | boolean | no | `true` | Exit non-zero when gitleaks reports findings. |
| input | `upload_sarif` | boolean | no | `true` | Upload SARIF to GitHub code-scanning. Auto-skipped on forks and private repos (needs paid GitHub Code Security there). |
| input | `report_slug` | string | no | `''` | Suffix that makes this call's SARIF category and artifact name unique. Required when a repo calls this atom more than once in the same workflow: GitHub keeps one analysis per category, so a shared category makes the second upload REPLACE the first, and the shared artifact name fails the run outright. Empty (the default) keeps the historical names, so single-call adopters are unaffected. |
| input | `fetch_depth` | number | no | `0` | Checkout fetch-depth (0 = full history; needed for PR-diff/full scans). |
| input | `no_git` | boolean | no | `false` | Scan files under scan_path without git history (gitleaks --no-git). |
| input | `scan_path` | string | no | `.` | Directory to scan when no_git: true. |
| input | `runs_on` | string | no | `["self-hosted","Linux"]` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `15` | Job timeout in minutes (since v4.33.0). |
| output | `findings_count` | — | — | — | Number of gitleaks findings. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |

`report_slug` is required when a repo calls this atom more than once in the
same run: GitHub's code-scanning API refuses two SARIF uploads under one
category, and two artifacts of the same name are equally ambiguous.

---

### `semantic-release.yml`

A successful same-repository push to the default branch may finish late.
Only its exact merged release PR is eligible. A different push waits for
that commit. Changed release configuration or a moved tag blocks promotion.

| Kind    | Name                            | Type    | Required | Default                                   | Description |
|---------|---------------------------------|---------|----------|-------------------------------------------|-------------|
| input   | `runs_on`                       | string  | no       | `'["self-hosted","Linux","low-performance"]'` | JSON-encoded runner labels |
| input | `timeout_minutes` | number | no | `15` | Job timeout in minutes (since v4.33.0). |
| input | `defer_floating_tags` | boolean | no | `false` | Do not move major and minor tags. The caller promotes them after its artifact checks. |
| input | `image_scan_severity` | string | no | `''` | Validate HIGH and CRITICAL coverage before releasing an image. Empty for other releases. |
| input | `release_pr_only` | boolean | no | `false` | Maintain the release PR without creating releases or tags. |
| input   | `release_please_config`         | string  | no       | `'release-please-config.json'`            | Path to release-please config |
| input   | `release_please_manifest`       | string  | no       | `'.release-please-manifest.json'`         | Path to release-please manifest |
| input   | `dry_run`                       | boolean | no       | `false`                                   | When true, run release-please without creating PRs/releases or moving floating tags (integration-test use only) |
| input   | `submodule_tag_prefixes`        | string  | no       | `'[]'`                                    | JSON array of Go submodule directories (e.g. `'["sdk/go"]'`). Per prefix: `<prefix>/go.mod` must exist as a regular file, hold no `replace`, and its `module` line must end in `/<prefix>` (from major 2 on `/<prefix>/vN`, N from `tag_name`). Checked against HEAD **before** release-please runs (no release or floating tag without a valid submodule; a violation turns every run on the default branch red) and again against the release commit. Then `<prefix>/<tag_name>` (e.g. `sdk/go/v1.0.0`) is tagged on the release commit and pushed with the App token, with a read-back. Tags are never moved; an existing tag on another commit is an error. Entries match `^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$` (no `..`), max 10. With `dry_run` only the checks run, against HEAD. |
| secret  | `release_please_app_client_id`  | —       | **yes**  | —                                         | GitHub App Client ID (e.g. `Iv23li…`) |
| secret  | `release_please_app_private_key`| —       | **yes**  | —                                         | PEM-formatted App private key |
| output  | `release_created`               | string  | —        | —                                         | `'true'` when a release was created |
| output  | `tag_name`                      | string  | —        | —                                         | e.g. `'v1.2.3'` |
| output  | `major_tag`                     | string  | —        | —                                         | e.g. `'v1'` |
| output  | `minor_tag`                     | string  | —        | —                                         | e.g. `'v1.2'` |
| output  | `paths_released`                | string  | —        | —                                         | JSON array of released package paths, e.g. `'["."]'`; `'[]'` when idle |
| output  | `releases`                      | string  | —        | —                                         | JSON object `{"<path>":{"tag_name","version","major","minor"}}`; `'{}'` when idle |
| output  | `submodule_tags`                | string  | —        | —                                         | JSON array of the submodule tags created or verified in this run, e.g. `'["sdk/go/v1.0.0"]'`; `'[]'` when none (also in a dry run) |

---

### `test-bats.yml`

Führt bats-core-Suiten mit gepinntem bats aus (`actions/install-bats`, nie apt). Optional installiert es die Systempakete des Testobjekts (`apt_packages`, pinnbar als `name=version`), setzt `LC_ALL` und zählt die Tests aus dem JUnit-Bericht. Eine leere Pfadliste, ein nicht vorhandener Pfad und eine Suite ohne Tests sind Fehler, kein grüner Lauf. Aufrufer müssen `secrets: inherit` übergeben (Katalog-Checkout). Der App-Token wird nur mit `contents: read` gemintet, und beide Checkouts laufen mit `persist-credentials: false`: im Workspace bleibt kein Token liegen, den Suite-Code (Adopter-Code) lesen könnte.

**Fork-PRs haben keine Secrets**, der Token lässt sich dort nicht minten. Der Aufrufer schließt sie am Job aus:

```yaml
jobs:
  bats:
    if: github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository
    uses: serverkraken/reusable-workflows/.github/workflows/test-bats.yml@v5
    secrets: inherit
    with:
      paths: |-          # eine Zeile je Eintrag, Block-Scalar `|-`
        tests/unit
        tests/integration
      recursive: true
      apt_packages: tmux=3.4-1ubuntu0.1 zsh   # durch Leerraum getrennt
```

**Zwei Listenformate:** `paths` ist **zeilengetrennt** (ein Eintrag je Zeile, `|-`; Leerzeichen trennen nichts), `apt_packages` ist **durch Leerraum getrennt** (Leerzeichen oder Zeilen). Beide werden ohne Globbing zerlegt.

**Exakte apt-Pins brechen.** `name=version` ist exakt: Ubuntu ersetzt die Version im Index, sobald ein Update erscheint, und die Installation schlägt dann fehl, statt still zu driften. Das ist gewollt (die Suite beweist etwas über genau diese Version), verlangt aber Pflege beim Aufrufer. Beispiel für einen Renovate-customManager mit `datasource=deb` im Aufruferrepo (`renovate.json5`):

```json5
customManagers: [{
  customType: 'regex',
  fileMatch: ['^\\.github/workflows/.+\\.ya?ml$'],
  matchStrings: ['#\\s*renovate:\\s*datasource=(?<datasource>\\S+)\\s+depName=(?<depName>\\S+)\\s+registryUrl=(?<registryUrl>\\S+)\\n\\s*[A-Z_]+_VERSION:\\s*[\'"]?(?<currentValue>\\S+?)[\'"]?\\s'],
}]
```

```yaml
env:
  # renovate: datasource=deb depName=tmux registryUrl=https://archive.ubuntu.com/ubuntu?suite=noble-updates&components=main&binaryArch=amd64
  TMUX_VERSION: 3.4-1ubuntu0.1
```

Der Workflow-Job übergibt dann `apt_packages: tmux=${{ env.TMUX_VERSION }}`.

**Output `failure_reason`:** setzt das Atom, bevor es selbst abbricht (`invalid_formatter`, `invalid_locale`, `invalid_path`, `empty_paths`, `invalid_apt_package`, `invalid_env`, `path_missing`, `no_report`, `no_tests`); sonst leer, auch bei gewöhnlich roten Tests (dafür `tests_failed`). Damit lässt sich die beabsichtigte Ablehnung von einem Absturz an anderer Stelle unterscheiden; `failure-paths-nightly.yml` stützt sich darauf.

| Kind   | Name                            | Type    | Required | Default                     | Description |
|--------|---------------------------------|---------|----------|-----------------------------|-------------|
| input  | `paths`                         | string  | **yes**  | —                           | **Newline-separated** (one entry per line, `|-` block scalar) bats test files or directories, relative to the repo root. Empty, a missing path or a suite without tests is an error. `.` (repo root) is rejected. |
| input  | `recursive`                     | boolean | no       | `false`                     | Pass `--recursive` so `.bats` files in subdirectories of a directory path are run too. |
| input  | `bats_version`                  | string  | no       | `''`                        | Override bats-core version (empty → composite default, commit-pinned). A different version without `bats_sha` is fetched by tag and logs a warning. |
| input  | `bats_sha`                      | string  | no       | `''`                        | Full 40-character commit SHA of the `bats_version` tag; pins an overridden version. Only valid together with `bats_version`. |
| input  | `apt_packages`                  | string  | no       | `''`                        | **Whitespace-separated** (spaces or newlines) apt packages the system under test needs. Pin with `name=version` (exact; breaks when Ubuntu replaces the version, see above); an unpinned entry is installed at the runner image's version and the run says so. Empty → nothing installed. |
| input  | `locale`                        | string  | no       | `'C.UTF-8'`                 | Value exported as `LC_ALL` for the test run. Empty → left as the runner has it. |
| input  | `env`                           | string  | no       | `''`                        | Newline-separated `KEY=VALUE` pairs exported for the test run. `PATH`, `BASH_ENV`, `ENV`, `LD_*`, `GITHUB_*` and `RUNNER_*` are rejected. |
| input  | `formatter`                     | string  | no       | `'tap'`                     | bats console formatter: `tap`, `tap13`, `pretty` or `junit`. The JUnit report used for the counts is written regardless. |
| input  | `junit`                         | boolean | no       | `false`                     | Upload the JUnit report (`report.xml`) as workflow artifact `bats-junit[-<report_slug>]`. |
| input  | `report_slug`                   | string  | no       | `''`                        | Suffix that makes the JUnit artifact name unique. Required with `junit: true` when a repo calls this atom more than once in the same workflow. |
| input  | `runs_on`                       | string  | no       | `'["self-hosted","Linux"]'` | JSON-encoded array of runner labels. |
| input  | `timeout_minutes`               | number  | no       | `30`                        | Job timeout in minutes. |
| output | `tests_total`                   | string  | —        | —                           | Number of test cases bats ran (from its JUnit report); empty when no report was written. |
| output | `tests_failed`                  | string  | —        | —                           | Number of failed test cases (failures + errors); empty when no report was written. |
| output | `tests_skipped`                 | string  | —        | —                           | Number of skipped test cases; empty when no report was written. |
| output | `failure_reason`                | string  | —        | —                           | Why the atom itself rejected the run (`empty_paths`, `path_missing`, `no_tests`, …); empty otherwise. |
| secret | `release_please_app_client_id`  | —       | **yes**  | —                           | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key`| —       | **yes**  | —                           | PEM private key for the GitHub App. |

---

### `test-flutter.yml`

Runs `flutter test --coverage` and enforces a line-coverage threshold.

| Kind    | Name                 | Type    | Required | Default                                         | Description |
|---------|----------------------|---------|----------|-------------------------------------------------|-------------|
| input   | `runs_on`            | string  | no       | `'["self-hosted","Linux","X64","performance"]'` | JSON-encoded runner labels |
| input   | `working_directory`  | string  | no       | `'.'`                                           | Flutter project root, relative to repo root |
| input   | `java_version`       | string  | no       | `'17'`                                          | Java major version |
| input   | `flutter_channel`    | string  | no       | `'stable'`                                      | Flutter release channel |
| input   | `flutter_version`    | string  | no       | `''`                                            | Specific Flutter version (empty = latest on channel) |
| input   | `use_build_runner`   | boolean | no       | `true`                                          | Run `dart run build_runner build` after pub get |
| input   | `coverage_threshold` | number  | no       | `80`                                            | Minimum line coverage percentage (0-100) |
| input   | `sdk_cache`          | boolean | no       | `false`                                         | Cache the Flutter SDK via actions/cache (since v4; off — key rotates per Flutter release) |
| input   | `timeout_minutes`    | number  | no       | `45`                                            | Job timeout (since v4) |
| secret  | `release_please_app_client_id`   | — | **yes** | — | App Client ID for the catalog-checkout token |
| secret  | `release_please_app_private_key` | — | **yes** | — | App private key for the catalog-checkout token |

---

### `test-go.yml`

| Kind  | Name                 | Type    | Required | Default                           | Description |
|-------|----------------------|---------|----------|-----------------------------------|-------------|
| input | `runs_on`            | string  | no       | `'["self-hosted","Linux","X64"]'` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `30` | Job timeout in minutes (since v4.33.0). |
| input | `working_directory`  | string  | no       | `'.'`                             | Component sub-path. |
| input | `go_version`         | string  | no       | `''`                              | Go toolchain version. Empty → read from `<working_directory>/go.mod`. |
| input | `coverage_threshold` | number  | no       | `80`                              | Minimum line coverage percentage (integer 0-100). |
| input | `cgo_enabled`        | boolean | no       | `false`                           | Set `CGO_ENABLED=1` (true) or `0` (false). Required true for cgo-dependent packages like `go-sqlite3`. |
| input | `private_go_repos`   | string  | no       | `'[]'`                            | JSON array of private repositories in serverkraken whose Go modules the code imports, e.g. `["arena"]`. Non-empty → a short-lived App token (contents:read on exactly these repos) and `GOPRIVATE` for them; needs the two secrets. |
| secret | `release_please_app_client_id`   | — | no | — | App Client ID; only needed with `private_go_repos`. |
| secret | `release_please_app_private_key` | — | no | — | App private key; only needed with `private_go_repos`. |

---

### `test-python.yml`

| Kind   | Name                            | Type   | Required | Default                     | Description |
|--------|---------------------------------|--------|----------|-----------------------------|-------------|
| input  | `runs_on`                       | string | no       | `'["self-hosted","Linux"]'` | JSON-encoded array of runner labels. |
| input  | `working_directory`             | string | no       | `'.'`                       | Component sub-path. |
| input  | `python_version`                | string | no       | `''`                        | Python version. Empty → read from `<working_directory>/pyproject.toml`. |
| input  | `coverage_threshold`            | number | no       | `80`                        | Minimum line coverage percentage (integer 0-100). |
| input  | `coverage_source`               | string | no       | `''`                        | Package or path passed to pytest-cov. Leave empty only with pytest addopts enabling coverage. The source setting alone does not activate the plugin. |
| input | `timing_report` | boolean | no | `false` | Write slowest setup, call and teardown phases, test count and participating xdist workers to the step summary. |
| input  | `timeout_minutes`               | number | no       | `30`                        | Job timeout in minutes. |
| output | `coverage_pct`                  | string | —        | —                           | Measured line coverage, or `N/A` when no report was produced. |
| secret | `release_please_app_client_id`  | —      | no | — | Deprecated, unused. Public catalog checkout follows the workflow SHA. |
| secret | `release_please_app_private_key`| —      | no | — | Deprecated, unused. Public catalog checkout follows the workflow SHA. |

---

### `test-rust.yml`

| Kind   | Name                             | Type    | Required | Default                           | Description |
|--------|----------------------------------|---------|----------|-----------------------------------|-------------|
| input  | `runs_on`                        | string  | no       | `'["self-hosted","Linux","X64"]'` | JSON-encoded array of runner labels. |
| input  | `working_directory`              | string  | no       | `'.'`                             | Crate root directory. |
| input  | `rust_toolchain`                 | string  | no       | `''`                              | rustup toolchain. Empty → the channel from rust-toolchain.toml (or rust-toolchain) is installed and checked, else stable. Set, it only takes effect without a toolchain file. |
| input  | `coverage_threshold`             | number  | no       | `80`                              | Minimum line coverage percentage (integer 0-100). |
| input  | `cargo_llvm_cov_version`         | string  | no       | `'0.9.1'`                         | cargo-llvm-cov release version (bare semver — `taiki-e/install-action` rejects a leading `v`). |
| input  | `timeout_minutes`                | number  | no       | `30`                              | Job timeout in minutes. |
| input  | `workspace`                      | boolean | no       | `false`                           | Pass --workspace to cargo llvm-cov (all workspace members). |
| input  | `locked`                         | boolean | no       | `false`                           | Pass --locked to cargo llvm-cov (fail if Cargo.lock is out of date). |
| input  | `tools_from_mise`                | boolean | no       | `false`                           | Install cargo-llvm-cov in the version mise.toml pins (needs the two secrets; cargo_llvm_cov_version is then ignored). |
| secret | `release_please_app_client_id`   | —       | no       | —                                 | GitHub App Client ID; only needed with tools_from_mise. |
| secret | `release_please_app_private_key` | —       | no       | —                                 | PEM private key for the GitHub App; only needed with tools_from_mise. |
| output | `failure_reason`                 | —       | —        | —                                 | Why the job failed: `secrets_missing`, `unsupported_toolchain_file`, `toolchain_mismatch`, `tool_missing`, `tool_ambiguous`, `tool_source_outside_repo`, `tool_version_mismatch` or `rust_not_from_toolchain_file`. Empty when the job passed, failed on tests or coverage (or died before the checks ran). |

---

### `tofu-apply.yml`

**Der Riegel ist der Dispatch, nicht ein Environment.** Ein Mensch liest den Plan im
PR-Kommentar und loest dieses Atom von Hand mit der Run-ID genau dieses Plans aus. Das
urspruenglich geplante GitHub-Environment mit Required Reviewer traegt nicht: die
Protection Rule gibt es auf dem Team-Plan in **privaten** Repos nicht — die API
antwortet mit `HTTP 422` und legt das Environment trotzdem an, mit leerer
`protection_rules`-Liste.

**Vier Vorpruefungen, alle fail-closed,** bevor `tofu` startet: Stack, State-Identitaet,
Katalog-Revision und Planalter. Die fuenfte macht OpenTofu selbst — `tofu apply <saved
plan>` verweigert mit „Saved plan is stale", wenn sich der State bewegt hat.

**Was dieses Atom NICHT loest:** die Vertrauensgrenze aus `tofu-plan.yml`. Der
*Plan*-Lauf fuehrt Adopter-Konfiguration mit Credentials aus, und zwar vor jeder
Freigabe. Dem Plan gehoeren deshalb nur **lesende** Backend-Credentials, die
schreibenden allein diesem Atom.

**`runs_on` muss mit dem Plan-Lauf uebereinstimmen.** Ein gespeicherter Plan uebersteht
keinen Wechsel zwischen amd64 und arm64, und `[self-hosted, Linux]` pinnt die
Architektur nicht.

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input  | `plan_run_id` | string | yes | — | Run-ID des Laufs, der den Plan erzeugt hat (tofu-plan mit emit_plan: true). Aus genau diesem Lauf wird das Artefakt geholt. |
| input  | `working_directory` | string | no | `tofu` | OpenTofu stack directory. |
| input  | `concurrency_key` | string | no | `''` | Identitaet des States fuers Scheduling. Leer → working_directory. Muss mit dem Wert des Plan-Laufs uebereinstimmen. |
| input  | `max_plan_age_minutes` | number | no | `120` | Wie alt der Plan hoechstens sein darf. Deckt den Fall ab, den der eingebaute Stale-Schutz NICHT sieht: Ressourcen, die ausserhalb des States veraendert wurden. |
| input  | `tofu_version` | string | no | `''` | Override OpenTofu version (empty → composite default). |
| input  | `backend_config` | string | no | `''` | Newline-separated `-backend-config=` arguments (bucket, endpoint, region). Credentials do NOT belong here — use the secrets. |
| input  | `lock_timeout` | string | no | `60s` | Value for -lock-timeout. Einen `lock`-Schalter gibt es hier bewusst NICHT: ein lesender Plan darf auf die Sperre verzichten, ein schreibender Lauf nie. |
| input  | `outputs_allowlist` | string | no | `''` | Newline-separated Namen der Outputs, die als outputs_json exportiert werden. Leer → keine. Es wird NICHT allein auf das sensitive-Flag vertraut: ein Provider oder ein Adopter kann es falsch setzen. |
| input  | `backup_retention_days` | number | no | `7` | Retention des State-Backups in Tagen. |
| input  | `backend_type` | string | no | `s3` | `s3` \| `pg` \| `other`. Steuert NUR, worauf die Warnung zum Wiederherstellungspunkt schaut. Bei `pg` sichert das Atom bewusst nichts selbst — der Wiederherstellungspfad ist das Backup der Datenbank. |
| input  | `state_bucket` | string | no | `''` | Bucket des State-Objekts. Leer → kein Backup, mit sichtbarer Warnung in der Summary. |
| input  | `state_key` | string | no | `''` | Key des State-Objekts im Bucket. |
| input  | `state_workspace_key_prefix` | string | no | `env:` | Praefix fuer Nicht-Default-Workspaces. Der echte Objektpfad lautet dann `<prefix>/<workspace>/<key>`. |
| input  | `state_workspace` | string | no | `default` | OpenTofu-Workspace des States. |
| input  | `state_endpoint` | string | no | `''` | Endpoint-URL fuer S3-kompatible Backends (leer → AWS). |
| input  | `runs_on` | string | no | `["self-hosted","Linux"]` | JSON-encoded array of runner labels. MUSS dieselben Labels tragen wie der Plan-Lauf. |
| input | `timeout_minutes` | number | no | `60` | Job timeout in minutes (since v4.33.0). |
| output | `applied` | string | — | — | `true`, wenn der Apply durchlief. LEER, wenn er nicht startete — `== 'true'` pruefen, nicht `!= 'false'`. |
| output | `summary_line` | string | — | — | Die Apply-Zusammenfassung. |
| output | `apply_status` | string | — | — | `success`, `failed`, oder LEER wenn der Apply-Schritt nicht startete. |
| output | `outputs_json` | string | — | — | JSON-Objekt der in outputs_allowlist genannten, nicht-sensitiven Outputs. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |
| secret | `tf_encryption_passphrase` | — | yes | — | Passphrase fuer OpenTofus native Plan- und State-Verschluesselung. Muss dieselbe sein wie im Plan-Lauf. |
| secret | `backend_conn_str` | — | no | — | Verbindungsstring fuer den `pg`-Backend (PG_CONN_STR). Gehoert NIE in backend_config — der ist ein Input und stuende im Klartext in der Workflow-Datei. |
| secret | `backend_access_key` | — | no | — | S3-compatible backend access key → AWS_ACCESS_KEY_ID. |
| secret | `backend_secret_key` | — | no | — | S3-compatible backend secret key → AWS_SECRET_ACCESS_KEY. |
| secret | `tf_vars` | — | no | — | Newline-separated KEY=VALUE pairs, exported as TF_VAR_key. Provider-Credentials aus Umgebungsvariablen frieren NICHT im Plan ein und muessen dem Apply erneut uebergeben werden. |

### `tofu-plan-apply.yml`

**Die Freigabe ist der Merge, nicht ein Knopf.** `tofu-apply.yml` verlangt nach dem
Merge noch eine Handlung: Run-ID des gelesenen Plans, Dispatch, Frist. Das passt, wo ein
Apply Server ersetzen kann. Fuer Konfiguration, die sich mit einem Revert-PR
zuruecknehmen laesst (WAF-Regeln, DNS, Zone-Einstellungen), prueft der zweite Knopf
nichts, was der PR-Plan nicht schon gezeigt hat. Dieses Atom plant deshalb **frisch und
wendet im selben Lauf an**, sobald ein Merge dahintersteht: kein Artefakt, keine Frist,
kein Architekturzwang zwischen Plan- und Apply-Lauf.

**Zwei Betriebsarten** ueber `require_tag`: `true` (Default) wendet nur auf einem Tag
oder Release an, etwa nach dem Merge eines release-please-PRs, dessen eigener
`tofu-plan`-Kommentar die Vorschau ist. `false` wendet bei jedem Push auf den
aufrufenden Branch an — der Merge selbst ist die Freigabe. Nie unter `pull_request`,
`pull_request_target`, `workflow_run` oder `schedule`; `scripts/tofu-plan-apply-gate.sh`
entscheidet das und ist je Ereignis in `tests/shell/tofu-plan-apply-gate.bats`
abgedeckt.

**Was dieses Atom NICHT loest:** die Vertrauensgrenze aus `tofu-plan.yml`, hier mit
**schreibenden** Credentials. Der aufrufende Branch bzw. die Tags muessen durch
Branch-Protection und Reviews geschuetzt sein — das Atom kann das `on:` des Aufrufers
nicht pruefen, nur das Ereignis ablehnen.

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input  | `working_directory` | string | no | `tofu` | OpenTofu stack directory. |
| input  | `concurrency_key` | string | no | `''` | Identitaet des States fuers Scheduling. Leer → working_directory. Muss mit dem Wert der anderen tofu-Atome desselben Stacks uebereinstimmen. |
| input  | `require_tag` | boolean | no | `true` | `true` → anwenden nur auf einem Tag oder Release (sowie per workflow_dispatch). `false` → auch auf jedem Branch-Push: der Merge ist die Freigabe. |
| input  | `tofu_version` | string | no | `''` | Override OpenTofu version (empty → composite default). |
| input  | `backend_config` | string | no | `''` | Newline-separated `-backend-config=` arguments (bucket, endpoint, region). Credentials do NOT belong here — use the secrets. |
| input  | `lock_timeout` | string | no | `60s` | Value for -lock-timeout. Einen `lock`-Schalter gibt es hier bewusst NICHT: ein schreibender Lauf verzichtet nie auf die Sperre. |
| input  | `outputs_allowlist` | string | no | `''` | Newline-separated Namen der Outputs, die als outputs_json exportiert werden. Leer → keine. Es wird NICHT allein auf das sensitive-Flag vertraut. |
| input  | `backup_retention_days` | number | no | `7` | Retention des State-Backups in Tagen. |
| input  | `backend_type` | string | no | `s3` | `s3` \| `pg` \| `other`. Steuert NUR, worauf die Warnung zum Wiederherstellungspunkt schaut. Bei `pg` sichert das Atom bewusst nichts (CNPG barmanObjectStore, WAL-Archiving, PITR). |
| input  | `state_bucket` | string | no | `''` | Bucket des State-Objekts. Leer → kein Backup, mit sichtbarer Warnung in der Summary. |
| input  | `state_key` | string | no | `''` | Key des State-Objekts im Bucket. |
| input  | `state_workspace_key_prefix` | string | no | `env:` | Praefix fuer Nicht-Default-Workspaces. Der echte Objektpfad lautet dann `<prefix>/<workspace>/<key>`. |
| input  | `state_workspace` | string | no | `default` | OpenTofu-Workspace des States. |
| input  | `state_endpoint` | string | no | `''` | Endpoint-URL fuer S3-kompatible Backends (leer → AWS). |
| input  | `runs_on` | string | no | `["self-hosted","Linux"]` | JSON-encoded array of runner labels. Plan und Apply laufen im selben Job; die Labels muessen nur das Backend erreichen. |
| input | `timeout_minutes` | number | no | `60` | Job timeout in minutes (since v4.33.0). |
| output | `applied` | string | — | — | `true`, wenn der Apply durchlief. LEER, wenn er nicht startete (keine Aenderungen, Plan gescheitert, Gatter) — `== 'true'` pruefen, nicht `!= 'false'`. |
| output | `has_changes` | string | — | — | `true`/`false` nach erfolgreichem Plan, LEER wenn der Plan nicht durchlief. |
| output | `plan_summary_line` | string | — | — | Die Plan-Zusammenfassung, z. B. "Plan: 2 to add, 1 to change, 0 to destroy". |
| output | `summary_line` | string | — | — | Die Apply-Zusammenfassung. |
| output | `apply_status` | string | — | — | `success`, `failed`, oder LEER wenn der Apply-Schritt nicht startete. |
| output | `outputs_json` | string | — | — | JSON-Objekt der in outputs_allowlist genannten, nicht-sensitiven Outputs. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |
| secret | `tf_encryption_passphrase` | — | yes | — | Passphrase fuer OpenTofus native Plan- und State-Verschluesselung. Dieselbe wie in tofu-plan und tofu-apply desselben Stacks. |
| secret | `backend_conn_str` | — | no | — | Verbindungsstring fuer den `pg`-Backend (PG_CONN_STR). Gehoert NIE in backend_config. |
| secret | `backend_access_key` | — | no | — | S3-compatible backend access key → AWS_ACCESS_KEY_ID. |
| secret | `backend_secret_key` | — | no | — | S3-compatible backend secret key → AWS_SECRET_ACCESS_KEY. |
| secret | `tf_vars` | — | no | — | Newline-separated KEY=VALUE pairs, exported as TF_VAR_key. |

### `tofu-destroy.yml`

**Zwei Dispatches, ein Atom.** Der erste Aufruf (ohne `plan_run_id`) erzeugt den
Destroy-Plan, legt ihn verschluesselt ab und **haelt an** — es wird nichts
zerstoert, und der Lauf ist gruen, denn Anhalten ist hier der Erfolgsfall. Der
zweite Aufruf (mit `plan_run_id` und `confirm`) wendet genau diesen Plan an.

**Kein `tofu destroy -auto-approve`:** es wird immer der gespeicherte Plan
angewandt, sonst fuehrte der zweite Dispatch einen neu berechneten Vorgang aus
statt des freigegebenen.

**Drei Riegel, die `tofu-apply.yml` so nicht hat:** nur `workflow_dispatch`;
`allowed_refs` (Default nur der Default-Branch); und `confirm` muss woertlich
`DESTROY <owner/repo> <concurrency_key>` lauten — die erste Stufe nennt den
exakten Text in ihrer Summary.

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input  | `plan_run_id` | string | no | `''` | Leer → erste Stufe: Destroy-Plan erzeugen und anhalten. Gesetzt → zweite Stufe: den Plan aus jenem Lauf anwenden. |
| input  | `confirm` | string | no | `''` | In der zweiten Stufe Pflicht. Muss woertlich `DESTROY <owner/repo> <concurrency_key>` lauten. |
| input  | `allowed_refs` | string | no | `refs/heads/main` | Newline-separated Liste erlaubter `github.ref`-Werte. |
| input  | `working_directory` | string | no | `tofu` | OpenTofu stack directory. |
| input  | `concurrency_key` | string | no | `''` | Identitaet des States. Leer → working_directory. |
| input  | `max_plan_age_minutes` | number | no | `120` | Wie alt der Destroy-Plan hoechstens sein darf. |
| input  | `tofu_version` | string | no | `''` | Override OpenTofu version (empty → composite default). |
| input  | `backend_config` | string | no | `''` | Newline-separated `-backend-config=` arguments. Credentials do NOT belong here — use the secrets. |
| input  | `lock_timeout` | string | no | `60s` | Value for -lock-timeout. Einen `lock`-Schalter gibt es hier bewusst NICHT. |
| input  | `plan_retention_days` | number | no | `3` | Retention des Destroy-Plan-Artefakts in Tagen. |
| input  | `backup_retention_days` | number | no | `7` | Retention des State-Backups in Tagen. |
| input  | `backend_type` | string | no | `s3` | `s3` \| `pg` \| `other`. Steuert NUR, worauf die Warnung zum Wiederherstellungspunkt schaut. Bei `pg` sichert das Atom bewusst nichts selbst — der Wiederherstellungspfad ist das Backup der Datenbank. |
| input  | `state_bucket` | string | no | `''` | Bucket des State-Objekts. Leer → kein Backup, mit Warnung. |
| input  | `state_key` | string | no | `''` | Key des State-Objekts im Bucket. |
| input  | `state_workspace_key_prefix` | string | no | `env:` | Praefix fuer Nicht-Default-Workspaces (`<prefix>/<workspace>/<key>`). |
| input  | `state_workspace` | string | no | `default` | OpenTofu-Workspace des States. |
| input  | `state_endpoint` | string | no | `''` | Endpoint-URL fuer S3-kompatible Backends (leer → AWS). |
| input  | `runs_on` | string | no | `["self-hosted","Linux"]` | JSON-encoded array of runner labels. MUSS in beiden Stufen dieselben Labels tragen. |
| input | `timeout_minutes` | number | no | `60` | Job timeout in minutes (since v4.33.0). |
| output | `destroyed` | string | — | — | `true`, wenn die zweite Stufe durchlief. LEER nach der ersten Stufe und bei jedem Abbruch. |
| output | `summary_line` | string | — | — | Die Zusammenfassungszeile von Plan bzw. Apply. |
| output | `destroy_status` | string | — | — | `planned`, `success`, `failed`, oder LEER bei einem Abbruch davor. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |
| secret | `tf_encryption_passphrase` | — | yes | — | Passphrase fuer die native Plan- und State-Verschluesselung. In beiden Stufen dieselbe. |
| secret | `backend_conn_str` | — | no | — | Verbindungsstring fuer den `pg`-Backend (PG_CONN_STR). Gehoert NIE in backend_config — der ist ein Input und stuende im Klartext in der Workflow-Datei. |
| secret | `backend_access_key` | — | no | — | S3-compatible backend access key → AWS_ACCESS_KEY_ID. |
| secret | `backend_secret_key` | — | no | — | S3-compatible backend secret key → AWS_SECRET_ACCESS_KEY. |
| secret | `tf_vars` | — | no | — | Newline-separated KEY=VALUE pairs, exported as TF_VAR_key. |

### `tofu-unlock.yml`

**Wofuer es existiert:** ein gekillter Runner, ein Reboot oder ein abgebrochener
Lauf laesst den State-Lock im Backend liegen. Danach steht nicht nur die CI,
sondern auch der Apply am Laptop.

**Warum es gefaehrlich ist:** `force-unlock` fragt nicht nach, ob der Halter tot
ist — die Lock-ID ist ein Nonce, kein Lebenszeichen. Waehrend eines laufenden
Applys geloest, schreiben zwei Prozesse denselben State. Deshalb steht die
Lock-ID auch in der Bestaetigung, und das Atom laeuft in derselben
`mutate`-Concurrency-Gruppe wie Apply und Destroy.

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input  | `lock_id` | string | yes | — | Die Lock-ID aus der Fehlermeldung des blockierten Laufs. |
| input  | `confirm` | string | yes | — | Muss woertlich `UNLOCK <owner/repo> <concurrency_key> <lock_id>` lauten. |
| input  | `allowed_refs` | string | no | `refs/heads/main` | Newline-separated Liste erlaubter `github.ref`-Werte. |
| input  | `working_directory` | string | no | `tofu` | OpenTofu stack directory. |
| input  | `concurrency_key` | string | no | `''` | Identitaet des States. Leer → working_directory. |
| input  | `tofu_version` | string | no | `''` | Override OpenTofu version (empty → composite default). |
| input  | `backend_config` | string | no | `''` | Newline-separated `-backend-config=` arguments. |
| input  | `runs_on` | string | no | `["self-hosted","Linux"]` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `15` | Job timeout in minutes (since v4.33.0). |
| output | `unlocked` | string | — | — | `true`, wenn der Lock geloest wurde. LEER bei jedem Abbruch. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |
| secret | `backend_conn_str` | — | no | — | Verbindungsstring fuer den `pg`-Backend (PG_CONN_STR). Gehoert NIE in backend_config — der ist ein Input und stuende im Klartext in der Workflow-Datei. |
| secret | `backend_access_key` | — | no | — | S3-compatible backend access key → AWS_ACCESS_KEY_ID. |
| secret | `backend_secret_key` | — | no | — | S3-compatible backend secret key → AWS_SECRET_ACCESS_KEY. |

### `tofu-drift.yml`

**Was es findet, das ein PR-Plan nicht findet:** Aenderungen, die niemand ueber
den Code gemacht hat — ein von Hand vergroesserter Server, eine „kurz mal"
angepasste Firewall-Regel. Ohne geplanten Lauf faellt das erst im naechsten PR
auf, als Ueberraschung mitten in einem unbeteiligten Review.

**Nicht zu verwechseln mit `drift-check.yml`** im Katalog: das prueft, ob
Adopter auf einer veralteten Katalogversion stehen. Dieses Atom prueft die
Infrastruktur eines Adopters gegen seinen eigenen Code.

**Kein eigenes `schedule:`.** Ein Cron in der Atom-Datei liefe im Katalog-Repo,
nicht beim Adopter — der Zeitplan gehoert in den aufrufenden Workflow.

**Das rollende Issue wird auch wieder geschlossen,** sobald der Drift
verschwunden ist. Ohne diesen Rueckweg bliebe ein Issue offen, dessen Ursache
laengst behoben ist — und ein Issue, das immer offen steht, liest irgendwann
niemand mehr. Der Titel `<issue_title_prefix>: <concurrency_key>` ist der
Schluessel; ihn nachtraeglich zu aendern erzeugt ein ZWEITES Issue.

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input  | `working_directory` | string | no | `tofu` | OpenTofu stack directory. |
| input  | `concurrency_key` | string | no | `''` | Identitaet des States. Leer → working_directory. Geht auch in den Issue-Titel. |
| input  | `tofu_version` | string | no | `''` | Override OpenTofu version (empty → composite default). |
| input  | `backend_config` | string | no | `''` | Newline-separated `-backend-config=` arguments. |
| input  | `lock_timeout` | string | no | `60s` | Value for -lock-timeout. Der Drift-Lauf nimmt den Lock, um kein Zwischenbild zu melden. |
| input  | `issue_label` | string | no | `tofu-drift` | Label des rollenden Issues. |
| input  | `issue_title_prefix` | string | no | `OpenTofu-Drift` | Titelpraefix; der Titel dient als Schluessel. |
| input  | `fail_on_drift` | boolean | no | `false` | Den Job rot faerben, wenn Drift besteht. Default aus: ein nightly, das dauerhaft rot steht, liest niemand mehr. |
| input  | `runs_on` | string | no | `["self-hosted","Linux"]` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `30` | Job timeout in minutes (since v4.33.0). |
| output | `has_changes` | string | — | — | `true` bei Drift, `false` ohne, LEER wenn der Plan nicht durchlief. |
| output | `summary_line` | string | — | — | Die Plan-Zusammenfassung. |
| output | `issue_number` | string | — | — | Nummer des offenen Drift-Issues; LEER ohne Drift. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |
| secret | `tf_encryption_passphrase` | — | no | — | Faktisch Pflicht, sobald der Adopter seinen State verschluesselt. |
| secret | `backend_conn_str` | — | no | — | Verbindungsstring fuer den `pg`-Backend (PG_CONN_STR). Gehoert NIE in backend_config — der ist ein Input und stuende im Klartext in der Workflow-Datei. |
| secret | `backend_access_key` | — | no | — | S3-compatible backend access key → AWS_ACCESS_KEY_ID. |
| secret | `backend_secret_key` | — | no | — | S3-compatible backend secret key → AWS_SECRET_ACCESS_KEY. |
| secret | `tf_vars` | — | no | — | Newline-separated KEY=VALUE pairs, exported as TF_VAR_key. |

### `tofu-plan.yml`

**Vertrauensgrenze — vor dem Einbau lesen.** Dieses Atom fuehrt die
OpenTofu-Konfiguration des Adopters mit echten Credentials aus. `tofu plan` ist
nicht rein deklarativ: der offizielle `external`-Provider startet waehrend des
Plans ein beliebiges Programm, und dieser Kindprozess erbt die komplette
Umgebung des Schritts — die Backend-Credentials und die `TF_VAR_*`
eingeschlossen. Daraus folgt: **jeder Pull Request, der eine `.tf`-Datei aendern
kann, kann die an dieses Atom uebergebenen Secrets lesen.** Das gilt auch fuer
einen PR aus demselben Repository; der eingebaute Riegel gegen
`pull_request_target` und `workflow_run` haelt fremde Forks und die falsche
Revision fern, nicht Leute mit Branch-Zugriff.

Das Atom kann diese Grenze nicht selbst ziehen — es kennt weder das `on:` des
Aufrufers noch dessen Branch-Schutz. Ziehen muss sie der Adopter: dem Plan nur
**lesende** Backend-Credentials geben und das Schreiben `tofu-apply.yml`
ueberlassen, das per `workflow_dispatch` laeuft — dort ist die bewusste
Dispatch-Aktion eines Menschen der Riegel. Alternativ kurzlebige, nur lesende
Credentials uebergeben, deren Diebstahl nichts wert ist.

**Nicht moeglich** ist der Weg, der hier frueher stand — den aufrufenden Job an
ein geschuetztes `environment` mit Required Reviewers zu haengen. Ein Job, der
per `jobs.<id>.uses:` einen reusable workflow aufruft, darf kein `environment:`
tragen; erlaubt sind dort nur `uses`, `with`, `secrets`, `needs`, `if`,
`permissions`, `concurrency` und `strategy`. Und Required Reviewers stehen auf
dem Team-Plan in **privaten** Repos ohnehin nicht zur Verfuegung: die API
antwortet mit `HTTP 422` ("Please ensure the billing plan supports the required
reviewers protection rule") — und legt das Environment trotzdem an, mit leerer
`protection_rules`-Liste. Ein Tippfehler im Namen erzeugt so ein Gate, das
keines ist.

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input  | `working_directory` | string | no | `tofu` | OpenTofu stack directory. |
| input  | `tofu_version` | string | no | `''` | Override OpenTofu version (empty → composite default). |
| input  | `backend_config` | string | no | `''` | Newline-separated `-backend-config=` arguments (bucket, endpoint, region). Credentials do NOT belong here — use the secrets. |
| input  | `comment_on_pr` | boolean | no | `true` | Post the plan as a sticky PR comment. |
| input  | `plan_json` | boolean | no | `false` | Upload `tofu show -json` as an artifact. OFF by default: unlike the human-readable output, the JSON does NOT redact values marked sensitive, so anyone who can download the artifact reads them in clear text. |
| input  | `lock` | boolean | no | `true` | Take a state lock during plan. |
| input  | `lock_timeout` | string | no | `60s` | Value for -lock-timeout. |
| input  | `emit_plan` | boolean | no | `false` | Den gespeicherten Plan als Artefakt hinterlegen, damit tofu-apply ihn spaeter anwenden kann. Verlangt das Secret tf_encryption_passphrase — ohne Verschluesselung wird der Upload VERWEIGERT, weil die tfplan dieselben sensitive-Werte im Klartext traegt wie das JSON. |
| input  | `plan_retention_days` | number | no | `3` | Retention des Plan-Artefakts in Tagen. |
| input  | `concurrency_key` | string | no | `''` | Identitaet des States fuers Scheduling. Leer → working_directory. Ein Pfad ist aber keine belastbare State-Identitaet: ihn umzubenennen aendert die Gruppe, obwohl derselbe State weiterbenutzt wird, und zwei Verzeichnisse koennen denselben Backend-Key ansprechen. |
| input  | `runs_on` | string | no | `["self-hosted","Linux"]` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `30` | Job timeout in minutes (since v4.33.0). |
| output | `has_changes` | — | — | — | true when the plan contains changes, false when it does not — und der LEERE String, wenn der Plan nicht durchlief: Fork-PR (das Atom ueberspringt sich) ODER Plan-Fehler. Ein Aufrufer muss `== 'true'` pruefen, nicht `!= 'false'`. Wer "keine Aenderungen" von "nicht gelaufen" unterscheiden will, liest `plan_status`. |
| output | `summary_line` | — | — | — | The plan summary line, e.g. "2 to add, 1 to change, 0 to destroy". |
| output | `plan_status` | — | — | — | `success`, wenn `tofu plan` durchlief (mit oder ohne Aenderungen), `failed` bei einem unerwarteten Exit-Code, und der LEERE String, wenn der Plan-Schritt gar nicht erst startete (Fork-PR, Abbruch im Backend-Init). Fuer Aufrufer mit `always()` oder `continue-on-error` ist das der einzige Weg, einen Fehlschlag von "es gibt nichts zu tun" zu unterscheiden. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |
| secret | `backend_conn_str` | — | no | — | Verbindungsstring fuer den `pg`-Backend (PG_CONN_STR). Gehoert NIE in backend_config — der ist ein Input und stuende im Klartext in der Workflow-Datei. |
| secret | `backend_access_key` | — | no | — | S3-compatible backend access key → AWS_ACCESS_KEY_ID. |
| secret | `backend_secret_key` | — | no | — | S3-compatible backend secret key → AWS_SECRET_ACCESS_KEY. |
| secret | `tf_vars` | — | no | — | Newline-separated KEY=VALUE pairs, exported as TF_VAR_key. |
| secret | `tf_encryption_passphrase` | — | no | — | Passphrase fuer OpenTofus native Plan- und State-Verschluesselung. Ohne sie laeuft der Plan normal, kann aber nicht als Artefakt hinterlegt werden (emit_plan bricht dann ab). |

---

### `tofu-validate.yml`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `working_directories` | string | no | `tofu` | Newline-separated OpenTofu stack directories. |
| input | `tofu_version` | string | no | `''` | Override OpenTofu version (empty → composite default). |
| input | `tflint` | boolean | no | `true` | Also run tflint in each directory. |
| input | `lockfile_readonly` | boolean | no | `true` | Pass -lockfile=readonly to `tofu init`, so a PR that would silently change .terraform.lock.hcl fails instead of drifting the provider pins unnoticed. |
| input | `runs_on` | string | no | `["self-hosted","Linux"]` | JSON-encoded array of runner labels. |
| input | `timeout_minutes` | number | no | `20` | Job timeout in minutes (since v4.33.0). |
| output | `checked_directories` | — | — | — | Number of directories validated. |
| secret | `release_please_app_client_id` | — | yes | — | GitHub App Client ID with contents:read on the catalog repo. |
| secret | `release_please_app_private_key` | — | yes | — | PEM private key for the GitHub App. |

---

### `trivy-fs.yml`

| Kind    | Name              | Type    | Required | Default                      | Description |
|---------|-------------------|---------|----------|------------------------------|-------------|
| input   | `scanners`        | string  | no       | `'vuln,secret,misconfig'`    | Trivy scanner list |
| input   | `severity`        | string  | no       | `'HIGH,CRITICAL'`            | Severity levels to report |
| input   | `scan_path` | string | no | `.` | Directory inside the checkout. SARIF paths are relative to it. |
| input   | `paths_ignore`    | string  | no       | `''`                         | Newline-separated paths to skip |
| input   | `files_ignore`    | string  | no       | `''`                         | Newline-separated files to skip |
| input   | `upload_sarif`    | boolean | no       | `true`                       | Upload SARIF to code-scanning (auto-skipped on forks and private repos) |
| input   | `report_slug`     | string  | no       | `''`                         | Suffix making the SARIF category and artifact name unique; set it when calling this atom more than once per workflow |
| input   | `trivy_version`   | string  | no       | `''`                         | Override Trivy version |
| input   | `ignore_unfixed`  | boolean | no       | `true`                       | Pass `--ignore-unfixed` to Trivy |
| input   | `fail_on_findings`| boolean | no       | `true`                       | Exit non-zero when findings exist |
| input   | `runs_on`         | string  | no       | `'["self-hosted","Linux"]'`  | JSON-encoded runner labels |
| input | `timeout_minutes` | number | no | `20` | Job timeout in minutes (since v4.33.0). |
| output  | `findings_count`  | string  | —        | —                            | Number of severity-matching findings |
| secret  | `release_please_app_client_id`  | — | no | — | Deprecated, unused. Public catalog checkout follows the workflow SHA. |
| secret  | `release_please_app_private_key`| — | no | — | Deprecated, unused. Public catalog checkout follows the workflow SHA. |

---

### `trivy-image.yml`

A transient read failure on an immutable sha256 reference permits one retry per
platform. Tags, conversion errors and vulnerability decisions are never retried.
Each Trivy invocation receives the configured timeout. The GitHub job still
enforces a single total budget for setup, all platforms, retries and reporting.
An analysis timeout fails the scan and does not trigger a retry.

| Kind    | Name              | Type    | Required | Default                      | Description |
|---------|-------------------|---------|----------|------------------------------|-------------|
| input   | `image_ref`       | string  | **yes**  | —                            | Full image reference, e.g. `ghcr.io/org/repo:v1.2.3` |
| input   | `scanners`        | string  | no       | `'vuln,secret,misconfig'`    | Trivy scanner list |
| input   | `severity`        | string  | no       | `'HIGH,CRITICAL'`            | Severity levels to report |
| input   | `ignore_unfixed`  | boolean | no       | `true`                       | Pass `--ignore-unfixed` to Trivy |
| input   | `fail_on_findings`| boolean | no       | `true`                       | Exit non-zero when findings exist |
| input   | `paths_ignore`    | string  | no       | `''`                         | One exclusion per line, passed literally to both `--skip-dirs` and `--skip-files` on every architecture |
| input   | `upload_sarif`    | boolean | no       | `true`                       | Upload SARIF to code-scanning (auto-skipped on forks and private repos) |
| input   | `platforms`       | string  | no       | `''`                         | Comma-separated platforms to scan; empty scans only the one Trivy picks (`linux/amd64`) |
| input   | `trivy_version`   | string  | no       | `''`                         | Override Trivy version |
| input   | `runs_on`         | string  | no       | `'["self-hosted","Linux"]'`  | JSON-encoded runner labels |
| input | `timeout_minutes` | number | no | `20` | Job timeout in minutes (since v4.33.0). |
| output | `scanned_ref` | string | — | — | Explicitly scanned digest reference. |
| output | `scanned_platforms` | string | — | — | Completed platforms, canonical sorted CSV. |
| output | `policy_reason` | string | — | — | Scan verdict code (passed, advisory, severity, scanners, excluded-paths, findings or missing-digest-or-platform). Does not replace the required policy check. |
| output | `policy_passed` | string | — | — | True only for a blocking clean digest scan covering vulnerabilities and secrets at HIGH and CRITICAL without excluded paths. |
| output  | `findings_count`  | string  | —        | —                            | Number of severity-matching findings |
| secret  | `release_please_app_client_id`  | — | **yes** | — | App Client ID for the catalog-checkout token (since v3.0.0; was `release_please_app_id` in v2.x) |
| secret  | `release_please_app_private_key`| — | **yes** | — | App private key for the catalog-checkout token (since v2.0.0) |
| secret | `rescan_ghcr_read_token` | — | no | — | Optional read-only token for private GHCR digests owned by the caller organization. Used only on default-branch schedule or workflow_dispatch. Otherwise the job token is used. |

The SARIF `category` and the SARIF artifact name carry a slug derived from
`image_ref` (`ghcr.io/org/repo/postfix:v1` → `repo-postfix`), so several scans
in one run stay separable. A shared category would make each upload replace the
previous image's code-scanning results; a shared artifact name leaves reports
nobody can attribute to an image. `docker-build.yml` suffixes its SBOM artifact
the same way.

---

### `verified-release-ref.yml`

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `tag` | string | **yes** | — | Existing stable vX.Y.Z or requested component-vX.Y.Z tag. |
| input | `component` | string | no | `''` | Fixed component name required before -vX.Y.Z. Empty accepts only unprefixed tags. |
| output | `sha` | string | — | — | Verified commit on the default branch. |

Requires a unique successful CI push for the exact tag commit. A missing or
expired run blocks recovery. Use the SHA for checkout. Grant `actions: read`
and `contents: read`.

### `version-badges.yml`

| Kind    | Name                             | Type    | Required | Default                                        | Description |
|---------|----------------------------------|---------|----------|------------------------------------------------|-------------|
| input   | `runs_on`                        | string  | no       | `'["self-hosted","Linux","low-performance"]'`  | JSON-encoded runner labels |
| input | `timeout_minutes` | number | no | `10` | Job timeout in minutes (since v4.33.0). |
| input   | `manifest_path`                  | string  | no       | `'.release-please-manifest.json'`              | release-please manifest (package path → version) |
| input   | `config_path`                    | string  | no       | `'release-please-config.json'`                 | release-please config (optional; release-type, package-name, include-component-in-tag) |
| input   | `readme_path`                    | string  | no       | `'README.md'`                                  | README carrying the `<!-- version-badges:start/end -->` markers |
| input   | `badges_dir`                     | string  | no       | `'docs/badges'`                                | Output directory for the SVG files |
| input   | `commit`                         | boolean | no       | `true`                                         | Commit + push the result (false for dry runs / self-CI) |
| input   | `ref`                            | string  | no       | `''`                                           | Branch to check out, commit onto and push to. Empty keeps the caller's ref, which is right for the normal case (release job on the default branch). On a `pull_request` that ref is a DETACHED merge commit, where `git push` cannot work at all — pass a branch name to exercise the write path. |
| input   | `commit_message`                 | string  | no       | `'chore(badges): update version badges [skip ci]'` | Commit message |
| secret  | `release_please_app_client_id`   | —       | **yes**  | —                                              | App Client ID (catalog checkout + badge commit) |
| secret  | `release_please_app_private_key` | —       | **yes**  | —                                              | App private key |
| output  | `changed`                        | string  | —        | —                                              | `'true'` when README or a badge file changed |
| output  | `badges`                         | string  | —        | —                                              | Number of badges rendered |

---

## Orchestrator

### `release.yml`

| Kind    | Name                            | Type    | Required | Default                                         | Description |
|---------|---------------------------------|---------|----------|-------------------------------------------------|-------------|
| input   | `dry_run`                       | boolean | no       | `false`                                         | Trockenlauf: reicht `dry_run` an semantic-release durch. Weil die nachgelagerten Jobs an `release_created == 'true'` haengen und release-please im Trockenlauf gar keine Ausgabe setzt, entfallen Build und Scan von selbst — kein Tag, kein Image, kein Release. |
| input   | `runs_on_release`               | string  | no       | `'["self-hosted","Linux","low-performance"]'` | Runner-Labels fuer den semantic-release-Schritt und den Job `assert-single-package` (braucht `jq`, since v4.33.0; vorher fest `ubuntu-latest`), als JSON-Array. Durchgereicht. |
| input   | `build_image`                   | boolean | no       | `true`                                          | `false` → release-only (library repos) |
| input   | `run_trivy`                     | boolean | no       | `true`                                          | Run trivy-image after build (only when `build_image`) |
| input   | `dockerfile`                    | string  | no       | `'./Dockerfile'`                                | Pass-through to docker-build |
| input   | `context`                       | string  | no       | `'.'`                                           | Pass-through to docker-build |
| input   | `platforms`                     | string  | no       | `'linux/amd64,linux/arm64'`                     | Pass-through to docker-build |
| input   | `sign`                          | boolean | no       | `true`                                          | Pass-through to docker-build (Cosign keyless signing via OIDC) |
| input   | `attest`                        | boolean | no       | `true`                                          | Pass-through to docker-build (SLSA build provenance attestation) |
| input   | `sbom`                          | boolean | no       | `true`                                          | Pass-through to docker-build (SPDX-JSON SBOM via Syft) |
| input   | `trivy_severity`                | string  | no       | `'HIGH,CRITICAL'`                               | Pass-through to trivy-image |
| input   | `trivy_fail_on_findings`        | boolean | no       | `true`                                          | A scanned image release requires a blocking scan. False fails preflight for these releases |
| input   | `image_name`                    | string  | no       | `''`                                            | Pass-through to docker-build (default: caller repo) |
| input   | `runs_on_amd64`                 | string  | no       | `'["self-hosted","Linux","X64","performance"]'` | Pass-through to docker-build (amd64 build job) |
| input   | `runs_on_arm64`                 | string  | no       | `'["self-hosted","Linux","ARM64"]'`             | Pass-through to docker-build (arm64 build job) |
| input   | `runs_on_merge`                 | string  | no       | `'["self-hosted","Linux","low-performance"]'`   | Pass-through to docker-build (version + merge jobs) |
| input   | `timeout_minutes_release` | number | no | `15` | Timeout for the semantic-release job (forwarded) (since v4.33.0). |
| input   | `timeout_minutes_build` | number | no | `60` | Pass-through to docker-build (per-arch build jobs) (since v4.33.0). |
| input   | `timeout_minutes_merge` | number | no | `60` | Pass-through to docker-build (version, merge, post-comment) (since v4.33.0). |
| secret  | `release_please_app_client_id`  | —       | **yes**  | —                                               | Pass-through to semantic-release |
| secret  | `release_please_app_private_key`| —       | **yes**  | —                                               | Pass-through to semantic-release |

---

## Operational Workflows

`onboard.yml` is an operational tool, not an atom adopters compose into their
CI. It is listed here because it does expose a `workflow_call` surface, and an
undocumented callable surface is exactly what the contract gate exists to
catch. Its inputs are **not** semver-protected — they may change without a
major bump.

**Cross-repo `workflow_call` is refused.** The `guard-caller` job fails the run
unless `github.repository` is `serverkraken/reusable-workflows`. The workflow
mints repo-admin tokens for whatever `target_repos` names and pushes to the
catalog's own `main`, so accepting a call from elsewhere would hand both to the
caller. A fork driving its own org has to change that constant.

### `onboard.yml`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `target_repos` | string | yes | — | Comma-separated owner/repo list (e.g. serverkraken/blupod-ui,serverkraken/flow) |
| input | `language` | string | no | `auto` | auto = detect, otherwise force release-type (go, python, rust, helm, node, flutter, gitops, simple) |
| input | `dry_run` | boolean | no | `true` | Render + log diff; do NOT push or open PRs. Defaults to true here (unlike the dispatch form) so a programmatic caller has to opt IN to mutating adopter repos. |
| input | `cli_artifact_id` | string | no | `''` | ID of the CLI artifact built by the current sweep in this run. Empty builds from source in the target job. |
| input | `use_go_cli` | boolean | no | `true` | Use sk-workflows for detect, render, and repo-default application. Set false to use the Bash fallback. |
| input | `pin_version` | string | no | `v5` | Catalog @version that rendered templates pin to |
| input | `rendered_against` | string | no | `''` | Full catalog tag for the lock file. Empty → fall back to pin_version. |
| input | `add_branch_name` | string | no | `chore/onboard-reusable-workflows` | Branch for PR A (add new workflows) |
| input | `cleanup_branch_name` | string | no | `chore/remove-legacy-workflows` | Branch for PR B (remove legacy workflows) |

---

## Composite Actions

The binary installers for Trivy, ShellCheck/shfmt, Gitleaks, kube-linter,
Kustomize/kubeconform/SOPS/ksops and OpenTofu/TFLint install under
`RUNNER_TEMP` and prepend a private directory via `GITHUB_PATH`. Each
installation verifies the selected archive before extraction. A repeated
download within a job may reuse the verified bytes by SHA-256. No root
permissions or writable system paths are required. The runner needs the
archive utilities for the selected formats, including `xz` for ShellCheck.

### `actions/arc-secret-scan`

Private Study ARC scan for the direct `ci-artifacts` CI on protected main.
Requires `contents: read`, `id-token: write` and a full checkout of the exact
event commit. The action restores the pinned Gitleaks archive through the
repository-specific tool cache, checks the digest and scans the complete push
range. Missing bases and manual runs scan all history reachable from HEAD.
Findings, invalid reports and scanner errors fail the check. Reports are
redacted and local. No inputs or long-lived credentials. See Study ADR 0024.

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| output | `findings_count` | string | — | — | Count from the validated report. Empty if the scan did not complete. |

### `actions/arc-tools`

Install the validation tools from the private Study cache for the direct
`actions-runner-image` validate job on protected main, on `sk-ci-low-w4` only.
Requires `contents: read` and `id-token: write`. No inputs or secrets.
A cache miss downloads the exact pinned release or wheel over HTTPS. Every
file is checked locally. A rejected request, storage failure or digest
mismatch fails the job. See Study ADR 0023 and catalog ADR 0006.

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| output | `bin` | string | — | — | Absolute job-local directory containing actionlint, hadolint and yamllint. |

### `actions/artifact-upload`

Upload exactly one nonempty regular file. Names are scoped to the current run,
attempt and architecture. GitHub retains the opaque payload for one day.
Study requires an explicitly authorized self-hosted job on protected main,
`id-token: write`, the internal TLS endpoint and a file no larger than 1 GiB.
Study retains temporary objects for up to six hours. No automatic fallback.
Use GitHub for release evidence, diagnostics and SPDX reports.

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `backend` | string | no | `github` | `github` or `study`, chosen once for both actions. |
| input | `name` | string | yes | — | Lowercase logical name, up to 81 ASCII characters. |
| input | `platform` | string | yes | — | `amd64` or `arm64`. |
| input | `path` | string | yes | — | Source file under the workspace or runner temp. |
| output | `sha256` | string | — | — | Lowercase SHA-256, to be passed through a job output. |

### `actions/artifact-download`

Use the same backend, name and platform as the producer. The destination
is created only after verification, without extraction or overwriting.
Study requires the same authorization as the upload. A partially re-run
workflow cannot read an earlier attempt's payload.

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `backend` | string | no | `github` | `github` or `study`. |
| input | `name` | string | yes | — | Logical name of the uploaded file. |
| input | `platform` | string | yes | — | `amd64` or `arm64`. |
| input | `path` | string | yes | — | New file in an existing workspace or runner temp directory. |
| input | `sha256` | string | yes | — | Independent producer digest, never read from the payload. |

### `actions/install-oras`

| Kind   | Name      | Type   | Required | Default | Description |
|--------|-----------|--------|----------|---------|-------------|
| output | `binary`  | string | —        | —       | Absoluter Pfad zur geprüften ORAS-CLI im temporären Verzeichnis des Jobs. |
| output | `version` | string | —        | —       | Paketversion einschliesslich Wolfi-Revision. |

### `actions/install-trivy`

| Kind  | Name      | Type   | Required | Default | Description |
|-------|-----------|--------|----------|---------|-------------|
| input | `version` | string | no       | `''`    | Trivy version to install; empty → uses pinned default |

### `actions/npm-check`

Invoke in a read-only job after checking out the source. Use an exact Node
patch to pin its bundled npm. Existing projects can retain their Node major.
A single clean installation serves the whole sequence. Each script must
exist and pass, including the repository's configured coverage thresholds.
The npm download cache never replaces `npm ci`.

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `node_version` | string | yes | — | Node major or exact version |
| input | `directory` | string | no | `'.'` | Relative workspace root with package-lock.json |
| input | `scripts` | string | no | `'["lint","typecheck","test","build"]'` | Ordered JSON array of npm script names. Empty only for Chromium setup. |
| input | `ignore_scripts` | string | no | `'true'` | Suppress lifecycle scripts during installation |
| input | `chromium` | string | no | `'false'` | Install Chromium and OS dependencies via the locked Playwright CLI |

### `actions/browser-test`

Use once per job after `npm-check` with `chromium: 'true'` and service setup.
Keep teardown in a caller step with `if: always()`. Failed tests retain only
the commit, duration, exit code and up to 100 failed Playwright IDs for two
days. No traces, screenshots, environment, URLs or browser storage are uploaded.
Tests run once. Configure Playwright retries in the repository.

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `directory` | string | no | `'.'` | Relative npm workspace root |
| input | `script` | string | no | `'test'` | npm script name |
| input | `results` | string | no | `'test-results'` | Relative Playwright output directory under the workspace root |

### `actions/scan-local-image`

Run `actions/install-trivy` first. Supply the immutable ID from a local Docker build and pass the successful output to subsequent tests. The action checks the ID and platform with Docker. It scans only that local image, without loading scanner settings or ignore files from the checkout. Findings at HIGH or CRITICAL with the catalog's `--ignore-unfixed` policy and all scanner errors block the job.

| Kind | Name | Type | Required | Default | Description |
|------|------|------|----------|---------|-------------|
| input | `image_id` | string | yes | — | Full local Docker ID with sha256 prefix |
| input | `platform` | string | yes | — | Expected `linux/amd64` or `linux/arm64` |
| input | `timeout_minutes` | string | no | `60` | Positive whole minutes for the scan |
| output | `image_id` | string | — | — | Verified local ID, available only on success |

### `actions/install-gitleaks`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `version` | string | no | `''` | gitleaks version (with or without leading v). Empty → pinned default. |

### `actions/install-kube-linter`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `version` | string | no | `''` | kube-linter version (with or without leading v). Empty → pinned default. |

### `actions/install-shellcheck`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `version` | string | no | `''` | shellcheck version (no leading v). Empty → pinned default. |
| input | `shfmt` | string | no | `'false'` | When "true", also install shfmt. |
| input | `shfmt_version` | string | no | `''` | shfmt version (no leading v). Empty → pinned default. |

### `actions/setup-render-preview`

Pass two JSON arrays of rendered Kubernetes objects to
`python3 -I "$PREVIEW" base.json head.json`. Read the script path from
the output below. Only counts, fixed resource kinds, operations and a
fixed list of top-level field groups can appear in the report. An empty
report means equal manifests. Parsing errors fail with a fixed message.
Keep the inputs private, use temporary files and remove them on exit.
The action performs no cluster access or deployment.

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| output | `command` | string | — | — | Absolute path to the value-free comparison script |

### `actions/setup-mise-tools`

Richtet mise mit dem gepinnten Stand ein (wie `mise-run.yml`, Isolation unter `$RUNNER_TEMP`) und installiert die in der `mise.toml` des Aufrufers gepinnten Binaries (`shellcheck`, `shfmt`, `cargo-llvm-cov`) über `scripts/mise-tools.sh`. Die Action prüft die installierte Version und legt die Werkzeuge auf `$GITHUB_PATH`.

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `tools` | string | yes | — | Space-separated binary names: `shellcheck`, `shfmt`, `cargo-llvm-cov`. |
| input | `working_directory` | string | no | `'.'` | Directory holding the `mise.toml` of the caller. |
| input | `check_rust_source` | string | no | `'false'` | When `"true"`, also require that a `rust` entry comes from `rust-toolchain.toml` or `rust-toolchain`. |
| output | `summary` | string | — | — | Summary of the installed tools (from the install step). |
| output | `failure_reason` | string | — | — | Failure code from the install step; empty on success. |

### `actions/install-bats`

bats-core wird aus dem GitHub-Quellarchiv installiert (`install.sh` nach `$RUNNER_TEMP/bats`, `bin/` auf `$GITHUB_PATH`; kein sudo). bats-core veröffentlicht weder Release-Assets noch eine Prüfsummendatei. Der Standard ist deshalb auf den **Commit-SHA** des signierten, annotierten Tags `v1.14.0` gepinnt (`eb7f42f8…`); das Archiv wird als `archive/<sha>.tar.gz` geladen. Ein Tag lässt sich verschieben, ein Commit-SHA nicht: der Download ist an genau diesen Quellbaum gebunden. Der Abgleich mit `bats --version` ist **kein Integritätsnachweis** (das installierte Skript meldet, was es will), er fängt nur ein nicht zusammenpassendes Version/SHA-Paar. Renovate pflegt Version und SHA gemeinsam (eigener customManager mit `currentDigest` in `.github/renovate.json5`).

Eine abweichende `version` **ohne** `sha` wird über den Tag geladen und mit `::warning::` gekennzeichnet; dieser Lauf ist nicht commit-gepinnt. Mit `sha` bleibt er es. `sha` ohne `version` ist ein Fehler.

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `version` | string | no | `''` | bats-core version (with or without leading v). Empty → pinned default (commit-pinned). A different version without `sha` is fetched by tag, with a warning. |
| input | `sha` | string | no | `''` | Full 40-character commit SHA of the `version` tag. Only valid together with `version`. |
| output | `version` | string | — | — | Installed bats-core version, as reported by `bats --version` (a consistency check, not an integrity proof). |
| output | `path` | string | — | — | Directory holding the bats binary (also prepended to PATH). |

### `actions/setup-sk-workflows`

Floating version tags require git. The installer resolves the alias to exactly one stable full tag at the same commit, including annotated tags. Missing or ambiguous targets and missing assets stop the installation. Explicit full versions do not follow aliases.


| Kind   | Name                | Type   | Required | Default                          | Description |
|--------|---------------------|--------|----------|----------------------------------|-------------|
| input  | `version`           | string | no       | `''`                             | Catalog release tag to install, e.g. `v5.0.0`. Empty uses the action ref when it is a `v*` tag |
| input  | `repository`        | string | no       | `serverkraken/reusable-workflows` | Repository containing `sk-workflows` release assets |
| input  | `github_token`      | string | no       | `''`                             | Optional token for downloading release assets from private repositories |
| input  | `install_dir`       | string | no       | `''`                             | Install directory. Empty uses `${RUNNER_TEMP}/sk-workflows/bin` |
| input  | `build_from_source` | string | no       | `'false'`                        | `true` builds from the checked-out catalog source instead of downloading a release asset |
| output | `path`              | string | —        | —                                | Full path to the installed binary |
| output | `version`           | string | —        | —                                | Resolved release tag, or `source` when built from source |
| output | `source`            | string | —        | —                                | Installation source: `release` or `source` |

### `sk-workflows` CLI

`actions/setup-sk-workflows` is part of the documented composite-action surface. The installed `sk-workflows` binary is an operational helper used by onboarding and drift workflows, but its subcommands and stdout keys are not semver-protected public catalog contracts yet. External automation should call the reusable workflows or composite actions above; local operator use such as `sk-workflows preview` is supported as a rollout tool and may evolve with `next`.

### `actions/ghcr-login`

Logs in to `ghcr.io` using the workflow actor and `GITHUB_TOKEN` by default.

| Kind  | Name       | Type   | Required | Default              | Description |
|-------|------------|--------|----------|----------------------|-------------|
| input | `username` | string | no       | `${{ github.actor }}` | GHCR username |
| input | `token`    | string | no       | `${{ github.token }}` | GHCR token |

### `actions/dockerhub-login`

Optional login to `docker.io`, so base-image pulls count against an account
instead of the runner's shared egress IP. Does nothing when either input is
empty — repos without the credentials stay unaffected.

| Kind  | Name       | Type   | Required | Default | Description |
|-------|------------|--------|----------|---------|-------------|
| input | `username` | string | no       | `''`    | Docker Hub username. Empty = skip login. |
| input | `token`    | string | no       | `''`    | Docker Hub PAT. Empty = skip login. |

### `actions/compute-prerelease-tag`

| Kind   | Name           | Type   | Required | Default | Description |
|--------|----------------|--------|----------|---------|-------------|
| input  | `branch`       | string | yes      | —       | Branch name (sanitized to OCI-valid slug) |
| input  | `short_sha`    | string | yes      | —       | 7-char short SHA |
| output | `tag_with_sha` | string | —        | —       | e.g. `feat-my-branch-a1b2c3d` |
| output | `moving_tag`   | string | —        | —       | e.g. `feat-my-branch` (moving tag for the branch) |

### `actions/post-prerelease-comment`

| Kind  | Name        | Type   | Required | Default | Description |
|-------|-------------|--------|----------|---------|-------------|
| input | `image_ref` | string | yes      | —       | Full image reference for the pull command |
| input | `pr_number` | string | yes      | —       | PR number to comment on |
| input | `trivy_status` | string | no    | `''`    | Optional Trivy result line appended to the comment |
| input | `commit_sha` | string | no      | `''`    | Optional commit SHA; empty derives a short SHA from the image tag |
| input | `github_token` | string | no    | `${{ github.token }}` | Token with `pull-requests:write` permission |

### `actions/setup-flutter-toolchain`

Shared by the lint-flutter, test-flutter, build-flutter-android, and release-flutter-android atoms:
setup-java → setup-android (`platform-tools` only) → subosito/flutter-action
→ `flutter pub get` → optional build_runner.

| Kind  | Name                | Type   | Required | Default     | Description |
|-------|---------------------|--------|----------|-------------|-------------|
| input | `java-version`      | string | no       | `'17'`      | Java major version |
| input | `java-distribution` | string | no       | `'temurin'` | Distribution slug for actions/setup-java |
| input | `flutter-channel`   | string | no       | `'stable'`  | Flutter release channel |
| input | `flutter-version`   | string | no       | `''`        | Specific Flutter version (empty = latest on channel) |
| input | `use-build-runner`  | string | no       | `'true'`    | Run build_runner after pub get |
| input | `working-directory` | string | no       | `'.'`       | Flutter project root |
| input | `gradle-cache`       | string | no       | `'false'`   | Android builds cache Gradle dependencies and wrapper distributions per toolchain and dependency files. |
| input | `sdk-cache`         | string | no       | `'false'`   | Cache the Flutter SDK via actions/cache (off: key rotates per Flutter stable) |

### `actions/setup-kind-toolchain`

Installs kind + kubectl + cilium-cli for kind-based e2e jobs (direct pinned
binary installs, mirroring `setup-kube-toolchain`). Each tool is skipped when
the requested version already answers on PATH — the actions-runner-image
bakes all three into `/usr/local/bin`; otherwise it downloads to a
job-private dir prepended onto PATH.

| Kind  | Name                 | Type   | Required | Default | Description |
|-------|----------------------|--------|----------|---------|-------------|
| input | `kind_version`       | string | no       | `''`    | kind version (leading v). Empty → pinned default |
| input | `kubectl_version`    | string | no       | `''`    | kubectl version (leading v). Empty → pinned default |
| input | `cilium_cli_version` | string | no       | `''`    | cilium-cli version (leading v). Empty → pinned default |

---

### `actions/setup-kube-toolchain`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `kustomize_version` | string | no | `''` | kustomize version (no leading v). Empty → pinned default. |
| input | `kubeconform_version` | string | no | `''` | kubeconform version (no leading v). Empty → pinned default. |
| input | `sops` | string | no | `false` | When "true", also install sops + ksops for SOPS decryption. |

### `actions/setup-tofu-toolchain`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `tofu_version` | string | no | `''` | OpenTofu version (no leading v). Empty → pinned default. |
| input | `tflint` | string | no | `'false'` | When "true", also install tflint. |
| input | `tflint_version` | string | no | `''` | tflint version (no leading v). Empty → pinned default. |

### `actions/tofu-stack-exec`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `command` | string | yes | — | plan \| plan-destroy \| apply \| unlock |
| input | `working_directory` | string | yes | — | OpenTofu stack directory. |
| input | `backend_config` | string | no | `''` | Newline-separated -backend-config= arguments. |
| input | `plan_file` | string | no | `'tfplan'` | Pfad der tfplan (Ausgabe bei plan, Eingabe bei apply). |
| input | `lock` | string | no | `'true'` | State-Lock nehmen. |
| input | `lock_timeout` | string | no | `'60s'` | Wert fuer -lock-timeout. |
| input | `lock_id` | string | no | `''` | Lock-ID fuer command=unlock. |
| input | `tf_vars` | string | no | `''` | Newline-separated KEY=VALUE, wird zu TF_VAR_key. |
| input | `encryption_passphrase` | string | no | `''` | Passphrase fuer die native Plan- und State-Verschluesselung. |
| input | `allow_unencrypted_fallback` | string | no | `'false'` | Einmalige Migration; danach abschalten. |
| input | `backend_conn_str` | string | no | `''` | Verbindungsstring fuer den `pg`-Backend, wird als PG_CONN_STR gesetzt. |
| input | `backend_access_key` | string | no | `''` | S3-kompatibler Access Key. |
| input | `backend_secret_key` | string | no | `''` | S3-kompatibler Secret Key. |
| output | `has_changes` | string | — | — | true\|false bei plan/plan-destroy, sonst leer. |
| output | `summary_line` | string | — | — | Die Zusammenfassungszeile des Laufs. |
| output | `exec_status` | string | — | — | success\|failed, leer wenn der Schritt nicht startete. |

**Verschlüsselung.** Die Composite baut `TF_ENCRYPTION` selbst — der Adopter liefert
nur `encryption_passphrase`, kein HCL. Erzeugt wird `pbkdf2` + `aes_gcm` mit
`enforced = true` für `state` und `plan`; OpenTofu lehnt danach jeden
unverschlüsselten Zustand selbst ab. Das ist der Nachweis, nicht ein Test auf den
Metadaten-Präfix: `encrypted_metadata_alias` kann den Schlüssel umbenennen, und ein
Klartext-JSON kann den Präfix fälschen.

`command=plan` ohne Passphrase ist erlaubt (der Plan wird dann nicht gespeichert
weitergereicht) und meldet eine `::notice::`. `apply` und `plan-destroy` **verlangen**
sie und brechen sonst ab.

**Migration eines vorhandenen Klartext-States.** `enforced = true` verweigert das
Lesen. Der erste Lauf meldet dann:

```
failed to write backup file: encountered unencrypted payload
without unencrypted method configured
```

Dafür — und nur dafür — gibt es `allow_unencrypted_fallback: 'true'`. Genau einen
Lauf lang; der Schalter setzt eine `::warning::`, weil er den Schutz aufhebt, ohne
dass etwas rot wird.

### `actions/tofu-plan-artifact`

Legt einen gespeicherten Plan als Artefakt ab — mit dem Riegel, dass er
verschluesselt sein MUSS. Genutzt von `tofu-plan.yml` (`emit_plan`) und
`tofu-destroy.yml` (erste Stufe).

Der Nachweis ist das **fehlschlagende Lesen ohne Schluessel**, nicht ein Test auf
den Metadaten-Praefix: `encrypted_metadata_alias` kann ihn umbenennen, und ein
Klartext-JSON kann ihn nachbauen.

Der Artefaktname wird normalisiert (alles ausserhalb von `[A-Za-z0-9._-]` wird zu
`-`), weil Artefaktnamen keinen Schraegstrich enthalten duerfen, ein Stack-Pfad
aber im Normalfall einen traegt. Die Apply-Seite muss dieselbe Regel anwenden.

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `working_directory` | string | yes | — | Stack-Verzeichnis; dort liegt die tfplan. |
| input | `concurrency_key` | string | yes | — | State-Identitaet; geht in Artefaktnamen und Metadaten. |
| input | `catalog_ref` | string | yes | — | Ausgecheckte Katalog-Revision; der Apply vergleicht sie. |
| input | `artifact_prefix` | string | no | `'tofu-plan'` | Praefix des Artefaktnamens (tofu-plan \| tofu-destroy). |
| input | `retention_days` | string | no | `'3'` | Retention des Artefakts in Tagen. |
| input | `encryption_passphrase` | string | yes | — | Muss gesetzt sein; ohne Verschluesselung wird der Upload verweigert. |
| output | `artifact_name` | string | — | — | Name des hochgeladenen Artefakts. |

### `actions/setup-python-deps`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `working_directory` | string | no | `.` | Project directory containing the lockfile or pyproject.toml. |
| input | `python_version` | string | no | `''` | Python version. Empty → read from <working_directory>/pyproject.toml. |
| input | `install_test_extras` | string | no | `false` | When true, install pytest + pytest-cov on the pip-bare path. |
| output | `pm` | — | — | — | Detected package manager. |
| output | `run_prefix` | — | — | — | Prefix to invoke tools. |

## Internal Composite Actions

These are not intended for external consumption — they exist to factor `onboard.yml`. Their inputs/outputs are not part of the catalog's semver-protected surface.

### `actions/onboard-detect`

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `repo_path` | string | yes | — | Path to checked-out target repo on the runner |
| input | `language_override` | string | no | `'auto'` | `auto` runs file-signal detection; otherwise forces the value |
| input | `target_repo` | string | yes | — | `owner/repo` of target (for `gh` API lookups) |
| input | `github_token` | string | yes | — | Token with read access to `target_repo` |
| input | `use_go_cli` | string | no | `'false'` | `true` runs `sk-workflows detect`; the wrapper prefers an installed `sk-workflows` binary on `PATH` |
| output | `language` | string | — | — | Detected language |
| output | `release_type` | string | — | — | release-please release-type (1:1 with language for V1) |
| output | `current_version` | string | — | — | Current version (no leading `v`); `0.0.0` if no release found |
| output | `default_branch` | string | — | — | Default branch of `target_repo` |
| output | `profile_json` | string | — | — | Full structured detection profile (JSON-encoded) |

### `actions/onboard-render`

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `catalog_path` | string | yes | — | Path to checked-out catalog repo |
| input | `target_path` | string | yes | — | Path to checked-out target repo (rendered files written here) |
| input | `profile_json` | string | yes | — | Detection profile JSON from `onboard-detect` (forwarded as multi-line input) |
| input | `pin_version` | string | no | `'v5'` | Verify workflow files, inputs and permissions against the selected tag or full commit before writing. Requires git, Python 3 and yq v4. |
| input | `rendered_against` | string | no | `''` | Full catalog tag recorded in `.github/onboard.lock.json`; empty falls back to `pin_version` |
| input | `use_go_cli` | string | no | `'false'` | `true` runs `sk-workflows render`; the wrapper prefers an installed `sk-workflows` binary on `PATH` |

### `actions/onboard-drift`

| Kind | Name | Type | Required | Default | Description |
|---|---|---|---|---|---|
| input | `target_path` | string | yes | — | Path to checked-out adopter repo (contains `.github/onboard.lock.json`) |
| input | `current_version` | string | yes | — | Current catalog major (e.g. `v3`) used to compute `behind`/`clean` |
| input | `use_go_cli` | string | no | `'false'` | `true` runs `sk-workflows drift`; the wrapper prefers an installed `sk-workflows` binary on `PATH` |
| output | `status` | string | — | — | One of `clean` / `modified` / `behind` / `behind+modified` / `no-lock` |
| output | `modified` | string | — | — | Comma-separated list of paths whose hash differs from lock (or has the `(missing)` suffix) |
| output | `lock_version` | string | — | — | `catalog_version` field from `.github/onboard.lock.json` (empty when `no-lock`) |
| output | `render_error` | string | — | — | Render-and-compare failure reason when stale-lock detection could not run |

### `actions/onboard-apply-defaults`

| Kind   | Name | Type | Required | Default | Description |
|--------|------|------|----------|---------|-------------|
| input | `token` | string | yes | — | GitHub token with administration:write on the target repo |
| input | `target_repo` | string | yes | — | owner/repo of the target adopter |
| input | `target_path` | string | yes | — | Path to the checked-out adopter repo on the runner |
| input | `prev_defaults_applied_at` | string | no | `''` | Snapshot of the target lock's defaults_applied_at field BEFORE render. Empty string means first-onboard or re-baseline. |
| input | `dry_run` | string | no | `false` | When true, no API mutations and no lock write — only diff summary. |
| input | `use_go_cli` | string | no | `false` | When true, run sk-workflows apply-defaults (Go) instead of scripts/apply-repo-defaults.sh (Bash). |
| output | `defaults_applied` | — | — | — | true if script ran end-to-end in live mode; false in dry-run |
| output | `tier_2_applied` | — | — | — | true if Tier 2 (comfort) fields were processed this run (live mode only) |
| output | `modified` | — | — | — | Live mode only: csv of mutated field-categories (branch_protection,delete_branch_on_merge,topics,tag_ruleset,merge_hygiene,repo_settings) |
| output | `would_change` | — | — | — | Dry-run only: csv of field-categories that would be mutated |
