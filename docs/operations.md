# Operations Runbook

Operational setup and maintenance procedures for the `serverkraken/reusable-workflows` catalog.

## ARC-Werkzeugcache in Study

`actions/arc-secret-scan` nutzt einen eigenen Schlüsselraum für den
Gitleaks-Scan von ci-artifacts (Study-ADR 0024). Der manuelle Abnahmelauf
verlangt zuerst die Ablehnung eines anonymen Leseversuchs. Der reguläre
Push prüft den vollständigen Commit-Bereich. Aktualisierung über
`bash scripts/refresh-arc-tools.sh actions/arc-secret-scan/tools.lock`.
Bei einer Störung `ARC_SECRETS_ENABLED` im Dienst-Repo deaktivieren
und die CI vollständig mit dem bisherigen Scan neu starten.

`actions/arc-tools` nutzt den Cache auf stor-2 ausschließlich im freigegebenen
Validate-Job von actions-runner-image. Der Jobstart prüft die Isolation.
Der Client fordert für jede Operation eine eigene kurzlebige Identität an.
Höchstens drei parallele Anfragen dieses Jobs, alle Quellen aus
`actions/arc-tools/tools.lock`. Nur ein bestätigter Miss erlaubt den Bezug
von der hinterlegten öffentlichen Quelle. Der Client prüft SHA-256 vor der
Verwendung und installiert die Python-Pakete offline. Bei einer Kollision
liest und verifiziert er den Gewinner erneut. Die Arbeitsartefakte anderer
Jobs bleiben davon unabhängig.

Renovate meldet Versionsänderungen im Lockfile. Im Update-Zweig
`bash scripts/refresh-arc-tools.sh` ausführen und URLs sowie Prüfsummen
gemeinsam prüfen. Das Skript bezieht die veröffentlichten Digests direkt
von GitHub und PyPI. Nach einem Python-Wechsel die ABI der Wheels prüfen.
Eine abweichende Versionsangabe blockiert die Tests. Die Freigabe auf
main und der Rückweg stehen beim Caller. Treffer und Fehler sind in
der Job-Zusammenfassung und in der Study-Verwaltung sichtbar.

---

## 1. One-time GitHub App Setup

The catalog uses the `serverkraken-release-bot` GitHub App for release authentication. No PAT required; ephemeral 1-hour tokens are minted at runtime.

### 1.1 Create the App

1. Navigate to `https://github.com/organizations/serverkraken/settings/apps` and click **New GitHub App**.
2. Set the following permissions:
   - Contents: Read and write
   - Pull requests: Read and write
   - Issues: Read and write
   - Metadata: Read-only
3. Disable webhooks.
4. Set installation scope to "Only on this account".
5. Note the numeric **App ID** from the app settings page.

### 1.2 Install the App

1. From the app settings page, click **Install App**.
2. Install on the `serverkraken` org with access to **All repositories**.

### 1.3 Configure Org Secrets

Add both secrets as org-level secrets with **Repository access = All private repositories**, so downstream consumers reach them via `secrets: inherit`:

| Secret name                       | Value |
|-----------------------------------|-------|
| `RELEASE_PLEASE_APP_CLIENT_ID`    | GitHub App **Client ID** from the App's settings page (e.g. `Iv23li…`). Since v3.0.0 — older catalog versions used `RELEASE_PLEASE_APP_ID` (numeric). |
| `RELEASE_PLEASE_APP_PRIVATE_KEY`  | Full PEM contents (including `-----BEGIN RSA PRIVATE KEY-----` header/footer) |

---

## 2. Actions Access Policy

The catalog repo must allow other private repos in the org to call its reusable workflows:

```bash
gh api -X PUT \
  /repos/serverkraken/reusable-workflows/actions/permissions/access \
  -f access_level=organization
```

Equivalent UI path: **Settings → Actions → General → Access → "Accessible from repositories in the 'serverkraken' organization"**.

---

## 3. Private-Key Rotation

Private keys are rotated **on suspicion of compromise**, not on a fixed schedule. Multiple keys can coexist on a GitHub App, enabling zero-downtime rotation.

### Rotation procedure

1. Go to the App settings page → **Private keys** → **Generate a private key**.
2. Download the new PEM file.
3. Update the `RELEASE_PLEASE_APP_PRIVATE_KEY` org secret with the new PEM contents.
4. Trigger a release run (or wait for the next natural push to main) and confirm it succeeds.
5. Once one successful run is confirmed, return to **Private keys** and delete the old key.

No PAT-style 90-day calendar reminder is needed — key material doesn't weaken with elapsed time.

---

## 4. Renovate Dashboard

The catalog uses Renovate for dependency updates. Expect:

- **Weekly PRs** (before 6 AM Monday, Europe/Berlin): minor + patch updates for GitHub Actions, grouped.
- **Auto-merge**: minor and patch action updates auto-merge when the integration workflow passes.
- **Major updates**: never auto-merged; require manual review.
- **Fixture paths excluded**: `tests/fixtures/**` is excluded so intentionally outdated CVE/secret fixtures are not updated by Renovate.
- **Trivy CLI**: bumped via a `# renovate: datasource=...` annotation in the workflow YAML; the `customManagers` block in `.github/renovate.json5` handles this.

The Renovate Dependency Dashboard issue is created in this repo and lists pending/blocked updates.

---

## 5. Onboarding Workflow

`onboard.yml` (workflow_dispatch + workflow_call) adopts the catalog into other `serverkraken/*` repos. Reuses the existing `serverkraken-release-bot` App — **no new App setup, permissions, or org secrets required**.

### 5.1 Prerequisites

- `docs/onboarding-status.md` must exist. Initial seed (one-time): `scripts/seed-onboarding-status.sh` (requires local `gh` CLI authenticated against `serverkraken`).
- `serverkraken-release-bot` App is already installed org-wide (see §1.2).
- Catalog `main` branch protection must allow the App actor to push directly (already required by `catalog-release.yml`).

### 5.2 Dispatching an onboarding run

UI: **Actions → onboard → Run workflow**.

| Input | Notes |
|---|---|
| `target_repos` | Comma-separated `serverkraken/<name>` list. Validated against `^serverkraken/[A-Za-z0-9._-]+$`. |
| `language` | `auto` runs detection. Set explicitly to break detection ambiguity. |
| `dry_run` | `true` renders + logs diff, no PRs opened. Use for first-time verification. |
| `pin_version` | What `@version` the rendered templates pin to. Default `v5` on `next`. |
| `use_go_cli` | Default `true`. Uses `sk-workflows` for detection, rendering, and repo defaults. Set `false` only as Bash rollback during a suspected Go regression. |
| `add_branch_name` / `cleanup_branch_name` | Escape hatches. Default branch names are bot-owned and force-pushed each run. |
| `target_repo` | The repo to onboard. **The same expression feeds both `actions/checkout` and `TARGET_REPO`** (`onboard.yml:271` and `:445`), so the identity the scripts render *for* is always the checkout they render *from* — they cannot diverge through this workflow. Invoking `scripts/onboard-*.sh` by hand with mismatched values is outside that contract (audit H-1). |
| `rendered_against` | Full catalog tag recorded in the lock (e.g. `v4.18.4`). Empty → falls back to `pin_version`. The weekly sweep compares this field against `git describe --tags --abbrev=0` to spot stale bot PRs. |

### 5.3 What it produces

Per target, up to two PRs:

- **PR A** on `chore/onboard-reusable-workflows`: adds `ci.yml`, `release.yml`, `prerelease.yml`, `cleanup.yml`, `release-please-config.json`, `.release-please-manifest.json` — plus `ci-android.yml` for Flutter apps with an `android/` directory. Always opened when the rendered diff is non-empty.
- **PR B** on `chore/remove-legacy-workflows`: deletes a curated list of legacy workflow names (`semantic-release.yml`, `docker-build.yml`, `trivy.yml`, `trivy.yaml`, `build.yml`, `publish.yml`). Only opened when at least one matches in the target.

`ci.yml` gets a `mise-ci` job (calls `mise-run.yml` with `tasks: '["ci"]'`) only when all four conditions hold: the repo root has a regular file `mise.toml`; the repo has a mise task `ci` (a regular file `mise-tasks/ci`, or a line `[tasks.ci]` / `[tasks."ci"]` in `mise.toml`); the profile is not GitOps; and no component has a rendered lint/test atom, i.e. the same case in which detection warns `no_lint_test_atom` and `ci.yml` would otherwise consist of `secscan` alone. With a `ci` block in the manifest, only the atoms listed in `ci.atoms` count as rendered. Atoms exist for `go`, `python`, `rust`, `helm` and `flutter`; every other `primary_language` has none, so `generic` and `node` both count. Without `ci.mise_task`, repos with rendered lint/test atoms do not get the job, because `lint-*` and `test-*` already run there. Symlinks do not count as files, and `mise-tasks/ci.sh`, `.mise.toml` or tasks in included files are not recognised. Without `ci.mise_task` there is no opt-out switch: a repo without a mise task named `ci` gets no job. With `ci.mise_task` (see [§11.2](#112-schema-v1)), the job calls that task instead, is rendered next to lint and test atoms too, and conditions 1 and 2 only produce the warning `declared_task_missing`. See [§13](#13-mise-tasks-in-der-pr-ci).

### 5.4 Idempotency

Branches are bot-owned and force-reset to `default_branch` HEAD on every run. Empty-diff cases close any open PR on that branch. Re-running on a fully-onboarded repo is a no-op.

### 5.5 Manual acceptance flow (first run after a change to the workflow)

1. Pick one low-risk target (recommend a fresh throwaway repo first, then one of the smallest production repos).
2. Dispatch with `dry_run: true` — verify the step summary's diff matches expectations.
3. Re-dispatch with `dry_run: false` — review PR A in the target repo, merge it, push one `feat:` / `fix:` commit, verify the release-please PR opens and a release runs end-to-end.
4. Merge PR B once a release has run green.
5. Move to bulk: dispatch with a comma-separated list of all candidate repos.

### 5.6 Failure handling

`fail-fast: false` ensures one target's failure doesn't abort the rest. Each target's status is in the run's step summary and `docs/onboarding-status.md`. Re-running with the same inputs is safe and skips already-applied changes.

### 5.7 Go engine and rollback

On `next`, onboarding uses the Go `sk-workflows` CLI by default for detect, render, and repo-default application. The workflow installs the CLI once per target job via `actions/setup-sk-workflows`; the composite actions still keep Bash implementations as fallback during the v4 rollout window.

If a Go-specific regression is suspected, re-run the same dispatch with `use_go_cli: false`. Keep the failed Go run URL and the Bash rerun URL in the incident or PR so the parity gap can be fixed before rollout continues. Do not remove Bash fallback during v4; removal needs a separate major-version plan.

Repos with `.github/onboard.yml` require `use_go_cli: true` — see § 11.4.

---

## 6. v2.0.0 — App-Token Catalog Checkout

Adopters pinning `@v2` (or `pin_version: v2` at onboard time) must pass `secrets: inherit` on every atom call. The atoms `trivy-fs.yml`, `trivy-image.yml`, `docker-build.yml`, and `e2e-kind.yml` mint a catalog-scoped App token from the org-level App credentials (see §1.3) and use it to clone the private catalog repo. Without `secrets: inherit`, the call fails immediately with "required secret missing". (Since v3.0.0 the secret name is `RELEASE_PLEASE_APP_CLIENT_ID`; `@v2.x` callers still use the older `RELEASE_PLEASE_APP_ID`.)

### 6.1 Why this exists

GitHub's "Allow other repos to call this workflow" setting governs `uses:` resolution but **not** `actions/checkout` of a private third repo. Before v2.0.0, atoms used the caller's `GITHUB_TOKEN` for the catalog-checkout step, which works only when caller and catalog are the same repo (self-CI) or both are public. Private-to-private adoption required minting a token with read access to the catalog.

### 6.2 What the App private key reaches, and why

`secrets: inherit` hands the **App private key** — not just a minted token — to
every atom that declares those secrets, and each mints its own scoped token.
The minted tokens are correctly scoped; the key is not. Anyone who can move the
`v5` tag can therefore exfiltrate the key and mint tokens for every repo the
App is installed on.

This is the generic shape of any *App + `secrets: inherit`* architecture, and
it presupposes that the catalog itself is compromised. Two things already
narrow it:

- `v5` moves only through `semantic-release.yml`, which tags the released
  commit (verified read-back since v4.18.2, not the checked-out HEAD).
- Adding a new consumer of the key is a deliberate decision. `cleanup-images.yml`
  was left **without** a catalog checkout for exactly this reason — the fix for
  its probe (audit D-12) stayed inline rather than gaining an App-token mint.

Gemessen am 2026-12-11 (gezaehlt aus den `workflow_call.secrets` der Atome,
Aufrufstellen in Orchestratoren nicht mitgerechnet): **32 Atome** deklarieren
den Key. Davon minten 30 selbst, und zwei (`release.yml`,
`docker-build-multi.yml`) reichen ihn nur weiter. Wichtiger noch — **27 der 30
minten keinen adopter-gescopten Schreibtoken**; nur drei brauchen einen:
`semantic-release`, `chart-image-bump`, `version-badges`. (Stand 2026-08-27
waren es 18 und 16; seither sind die Tofu-, Paket- und weitere Atome dazu
gekommen.)

`test-rust` ist seit der Einfuehrung von `tools_from_mise` ein neuer, optionaler
Verbraucher des Keys: Secrets `required: false`, Token-Mint und Katalog-Checkout
nur bei `tools_from_mise: true`. Die Tokens in `lint-shell` und `test-rust`
tragen nur `contents: read` (`permission-contents: read`). Beide Checkouts in
`lint-shell` laufen mit `persist-credentials: false`; in `test-rust` gilt das
fuer den Katalog-Checkout immer und fuer den Adopter-Checkout genau dann, wenn
`tools_from_mise` gesetzt ist (danach laeuft Adopter-Code im Job).

Das ist der Hebel: der ueberwiegende Teil der Key-Verbraucher braucht gar keine
Schreibrechte irgendwo. Die Aufloesung ist deshalb in
[`docs/superpowers/specs/2026-08-27-v5-token-contract-design.md`](superpowers/specs/2026-08-27-v5-token-contract-design.md)
als **v5** entworfen: zwei getrennte Secrets statt eines Keys, und keins davon
so maechtig wie der Key. Tracked als audit **D-1**.

### 6.2a App permissions

The catalog-scoped token needs `contents: read`. The existing `serverkraken-release-bot` App already has it. **Additionally**, the App needs `workflows: write` so it can push `.github/workflows/*.yml` into target repos via the onboarding workflow's PR-A flow — verify this is granted on the App settings page if you skipped it during the original v1.0 setup.

### 6.3 Migration

Adopters on `@v1` are unaffected (those atoms don't declare the secrets). To move to `@v2`:

1. Re-dispatch `onboard.yml` against the target with `pin_version: v2`. The rendered templates pin `@v2` and include `secrets: inherit` on every job that calls a catalog atom.
2. Merge the refreshed PR A.
3. The cleanup PR (if applicable) is unchanged — it only deletes files.

### 6.4 What templates ship with `secrets: inherit`

| Template | Calls | `secrets: inherit` |
|---|---|---|
| `ci.yml` | `trivy-fs.yml` | yes (since v2.0.0) |
| `release.yml` | `release.yml` (orchestrator) | yes (always) |
| `prerelease.yml` | `docker-build.yml`, `trivy-image.yml` | yes (since v2.0.0) |
| `cleanup.yml` | `cleanup-images.yml` (no catalog-checkout) | no (not needed) |

### 6.5 Job-level permissions required by adopter templates (since v2.0.4)

The atom callers in `ci.yml`, `prerelease.yml`, and `release.yml` ship with explicit `permissions:` blocks at the job level. This is needed because the workflow_call permission cap is the intersection of caller-grant and called-workflow declaration — without an explicit grant the called workflow can't access scopes like `actions: read` (used by `codeql-action/upload-sarif@v4` for run-metadata telemetry).

| Adopter template job | Permissions granted |
|---|---|
| `ci.yml :: secscan` | `contents: read`, `security-events: write`, `actions: read` |
| `prerelease.yml :: build` | `contents: read`, `packages: write`, `id-token: write`, `pull-requests: write` |
| `release.yml :: docker-build*` | `contents: read`, `packages: write`, `id-token: write`, `pull-requests: write` |
| `prerelease.yml :: scan` | `contents: read`, `security-events: write`, `packages: read`, `actions: read` |
| `release.yml :: release` | union of all of the above (orchestrator runs every sub-atom) |

Every job that calls `docker-build.yml` carries its own block. The gate `check-reusable-permissions.py` rejects a call without `permissions:` (R2). A call may omit `id-token: write` only when `sign` and `attest` are literal `false` (R3). `docker-build.yml` has no workflow-level block since V10c stage B: `build`, `merge` and `post-comment` carry their own, while `version` and `sign` carry none and inherit the calling job's rights. A call that signs without `id-token: write` therefore starts, and `version` stops it before anything is published (`sign/attest verlangt id-token: write im aufrufenden Job`).

**Ceiling (gate R4).** `sign` and `version` inherit the calling job's rights uncapped, so the gate limits a caller block to the four rights above; a broader block (`contents: write`, any other scope) fails the gate in this repo and the goldens, but reaches `sign` unchanged in a hand-written adopter caller.

**Residual risk of hand-written callers.** The gate reads callers in this repo and the rendered goldens. A caller written by hand in an adopter repo that sets `sign: ${{ … }}` or leaves the default and omits `id-token: write` is only caught at run time, by `version`. A failed check prevents platform builds and publication. `docker-build.yml` needs neither `attestations` nor `artifact-metadata` (signing and attestation run through cosign).

**Gate KS2 for v5 callers (V10c, stage B).** The release with `package.yml` and `docker-build.yml` stage B is major **v5**, not v4. Callers on `@v4` stay untouched. Before the v5 release every `docker-build.yml@` call in the default branch of every org repo is checked: each job must carry a `permissions:` block within `contents: read`, `packages: write`, `id-token: write`, `pull-requests: write`; the list goes into the release PR. The list does not block the v5 release: callers on `@v4` stay untouched, and repos with a call lacking such a block stay on v4. Existing callers are raised either by the Monday sweep drift PR (onboarded repos; the rendered template carries the job permissions block) or by a Renovate PR; the sweep does not merge automatically and skips repos with local changes (`behind+modified`), which stay on v4. Hand-written `docker-build` callers need the job permissions block before they move to v5, and nothing enforces it: gates R2 and R4 run only in this catalog. The residual risk: a caller raised to v5 **without** such a block in its job hands the broad rights of its workflow to `sign` and `version`.

These are the maxima the atoms ever request; if you tighten any of them, the corresponding feature breaks (e.g. dropping `security-events: write` silently disables SARIF upload).

---

## 7. Drift Audit
Der Bericht vergleicht die statisch erkennbaren Paketnamen aller Image-Builds
mit den Cleanup-Aufrufen im Hauptzweig. Er weist fehlende Ziele und reine
Vorschauen separat aus. Dynamisch zusammengesetzte Namen benötigen eine
manuelle Zuordnung. Vor der ersten Bereinigung eines Pakets mit
`dry_run: true` die geschützten Digests und Löschkandidaten prüfen.
Die Vorschau selbst löscht keine Versionen.

Bei festen SHA-Referenzen zeigt die letzte Spalte die aufgerufenen Atome,
deren Workflow sich seit der verwendeten Revision bis zum veröffentlichten
Major-Tag geändert hat. Bei Änderungen gemeinsamer Skripte oder Actions
erscheinen vorsorglich alle so gepinnten Atome des Repos. Ein fehlender
Vergleichsstand führt zu einem sichtbaren Fehler.


Weekly central audit that flags adopters whose rendered onboarding files have either fallen behind the current catalog major or been hand-edited away from what we'd render today.

### 7.1 What it does

`.github/workflows/drift-check.yml` runs every Monday at 06:00 UTC (plus `workflow_dispatch` for ad-hoc runs). For each adopter listed as onboarded in `docs/onboarding-status.md`:

1. Mint an App token scoped to that target repo, check it out.
2. Run `actions/onboard-drift` which compares the SHA-256 hashes recorded in `target/.github/onboard.lock.json` against the working-tree files at the same paths.
3. Also compare the lock's `catalog_version` against the catalog's current major (derived from `git describe --tags --abbrev=0`).

All results land in a single rolling Issue in this repo titled exactly `Onboarding Drift Report`. The Issue body is overwritten on each run — no Issue list spam from a weekly cron.

### 7.2 Status taxonomy

| Status | Meaning | Remediation |
|---|---|---|
| `clean` | Hashes match + lock version equals current major | None |
| `modified` | At least one rendered file's hash differs (hand-edited or hand-deleted) | Re-dispatch `onboard.yml` against the target to refresh, then review the diff |
| `behind` | Lock's `catalog_version` is older than current major (e.g. lock `v2`, catalog `v3`) | Re-dispatch `onboard.yml` with `pin_version: v3` (or current major) |
| `behind+modified` | Both | Re-dispatch `onboard.yml`; the bot PR will reset hand-edits and bump the pin in one shot |
| `no-lock` | `.github/onboard.lock.json` is missing — adopter was onboarded before Phase 3 added the lock file | Re-dispatch `onboard.yml` once to write the lock |
| `stale-lock` | Hashes match, but a re-render at current catalog HEAD would produce different files — also when `.github/onboard.yml` changed since the last render | Re-dispatch `onboard.yml` to pick up the template (or manifest) change |
| `error` | Drift could not be evaluated: the drift action failed (target inaccessible, malformed lock), or the re-render itself broke (detect or render exited non-zero — `render_error` names the phase). Not a clean bill of health, and never reported as `clean` | Read `render_error` in the report row; click through to the matrix job for the failing target |

### 7.3 Manual dispatch

```bash
gh workflow run drift-check.yml --repo serverkraken/reusable-workflows
# or, to scope to specific repos without touching the status doc:
gh workflow run drift-check.yml \
  --repo serverkraken/reusable-workflows \
  -f target_repos=serverkraken/blupod-ui,serverkraken/flow

# force Bash fallback for a suspected Go drift regression:
gh workflow run drift-check.yml \
  --repo serverkraken/reusable-workflows \
  -f target_repos=serverkraken/blupod-ui \
  -f use_go_cli=false
```

### 7.4 What it does NOT do

- No auto-update PRs. Drift is read-only audit; remediation is always a manual `onboard.yml` dispatch — that keeps the human in the loop for renames, image-name overrides, and component-shape changes that detection might re-classify.
- No comparison against a hypothetical re-render at catalog HEAD ("what would change if we re-rendered today?"). That's effectively what `onboard.yml` dispatch does, so duplicating it in drift-check would be redundant.

### 7.5 Reproducibility guarantee

`scripts/onboard-drift.sh`'s comparison only works because the renderer (`scripts/onboard-render.sh` + gomplate templates) is deterministic for any given `(profile.json, pin)` tuple. A bats test (`tests/shell/onboard-drift.bats :: byte-reproducible`) guards this — re-rendering the fixture twice produces byte-identical files, hash-matching the lock. If a future change to the renderer ever breaks this guarantee, drift-check would flag every adopter as `modified` until they re-onboard.

---

## Onboard sweep (weekly auto-update + auto-onboard)

`.github/workflows/onboard-sweep.yml` runs every Monday at 07:00 UTC (1h after
drift-check) and:

1. **Re-onboards** adopters with `status=behind` or `status=stale-lock` against
   the current catalog major (opens an Onboarding PR on the adopter).
2. **Fresh-onboards** `serverkraken/*` repositories not yet present in
   `docs/onboarding-status.md` (opens an Onboarding PR on the adopter).
3. **Skips** any repo with the GitHub topic `no-serverkraken-onboard`, plus any
   repo where the bot already has an open onboarding PR (`chore/onboard-reusable-workflows`
   or `chore/remove-legacy-workflows` branch).

Adopters with `status=modified` or `status=behind+modified` are NOT touched —
the sweep avoids overwriting hand-edits. Re-onboard those manually after
reviewing the diff in the drift report.

A summary comment is posted on the rolling "Onboarding Drift Report" Issue
after each live run. If that Issue doesn't exist, the sweep opens its own
standalone Issue.

### Opting out

Add the GitHub topic **`no-serverkraken-onboard`** to any repository's
Settings → "Topics" field. The next sweep run will skip the repo. Existing
rows in `docs/onboarding-status.md` are left intact for history.

### Dry-run mode

Trigger via `workflow_dispatch` with `dry_run: true` to see what would be
rendered without applying repository defaults, opening PRs or posting to
the drift issue. Check the digest in the job summary and the rendered artifacts
before the first scheduled run after a major catalog change.

Sweep dispatches `onboard.yml`, which defaults to the Go CLI on `next`. For
rollback testing, run the sweep manually with `use_go_cli: false`; scheduled
runs should stay on Go unless the current release is under incident rollback.

### `no-lock` semantics

When sweep enumerate computes a drift status of `no-lock` for a repo listed in `docs/onboarding-status.md`, the repo is bucketed as **update**, not skipped. Background: a repo lands in the status-doc once the onboard atom runs against it, but the actual lock file (`.github/onboard.lock.json`) only lands on the default branch when the atom's PR-A is merged. If PR-A is never merged — common across a catalog major bump where the initial PR's version pin became stale — the repo stays in `no-lock` indefinitely. The sweep's atom is idempotent: it re-renders templates at the current catalog version, force-pushes the existing bot branch, and edits the existing PR (if any) to the current pin. Bucketing `no-lock` as update unblocks that flow.

The `behind+modified` status remains skipped: those repos have local modifications on top of an older lock, and the sweep must not silently overwrite hand edits. Owners of `behind+modified` repos must re-onboard manually or accept the modifications first.

### gomplate is installed in enumerate

The `enumerate` job installs gomplate before the bucketing loop. Gomplate is required by the `stale-lock` render-and-compare detection path inside `scripts/onboard-drift.sh`. Without it, the re-render fails and the target reports `error` with the phase in `render_error`; the sweep buckets it as skipped, visibly and with the reason attached. That used to be a silent `clean`, which classified stale-lock adopters as healthy and dropped them from the report entirely — the installation is what keeps the check meaningful rather than what keeps it quiet. Installation is idempotent and shared by all per-repo drift-status calls in the same enumerate step.

---

## Repo Defaults

Every onboard run applies a tier of repository-level defaults beyond the rendered workflow files. Source of truth: `catalog/onboard-defaults.json`.

### What gets applied

**Tier 1 — always-overwrite, every sweep:**

- Branch protection on the default branch — PR-gate (0 approvers required), no force-push, no delete, linear history, enforce_admins=false.
- `delete_branch_on_merge=true`.
- Topic `serverkraken-onboarded` added (additive; other topics preserved).

**Tier 2 — first-onboard-only, gated by lock marker:**

- Merge-strategy flags: `allow_squash_merge=true`, `allow_merge_commit=false`, `allow_rebase_merge=false`, `allow_auto_merge=true`.
- Squash-commit title/message format set to `PR_TITLE` / `BLANK`. (`PR_BODY` was the original default; it caused release-please's conventional-commits parser to fail on Renovate PRs whose body contained markdown code blocks with unbalanced parens.)
- Repository toggles: `has_wiki=false`, `has_projects=false`, `has_issues=true`, `has_discussions=false`.

### Marker mechanic

The onboard lock file (`.github/onboard.lock.json`) gains a `defaults_applied_at` field once Tier 2 has been applied. Subsequent sweeps see the marker and skip Tier 2 — owner overrides to comfort fields are respected after the first onboard. Tier 1 ignores the marker and is always reconciled.

To re-baseline Tier 2 on an adopter: clear `defaults_applied_at` from the lock (or delete the field), commit to the default branch, and trigger an onboard. The next sweep will apply Tier 2 fresh and set a new marker.

### Required status checks gap

The catalog default `required_status_checks=null` delegates status checks to the repository owner. A new protection rule starts without required checks. Subsequent runs preserve the owner's checks, strict mode and GitHub App bindings, including on a full PUT for unrelated drift. A failed protection read aborts the update. The catalog cannot infer check names for every profile before its first run.

**Owner action recommended after first green CI run:**
1. Open the adopter's first PR after onboarding.
2. Wait for `ci.yml` to complete with a green run.
3. Settings → Branches → main → Edit → Require status checks → add the contexts the CI run produced (e.g., `ci / secscan / scan`, `ci / lint-go-root`, `ci / test-go-root`).
4. Save.

This makes "merge without CI" structurally impossible.

### Opt-out

Topic `no-serverkraken-onboard` on the adopter repo skips both the rendered-files contract and the defaults contract — they go together. There is no separate defaults-only opt-out.

---

## 8. Lint and test atoms

Per-language lint and test atoms callable via `workflow_call`. Each atom accepts a `runs_on` input. Build-heavy atoms (`lint-go`, `test-go`, `lint-rust`, `test-rust`) default to `[self-hosted, Linux, X64]`; the lighter atoms (`lint-python`, `test-python`, `lint-helm`) default to `[self-hosted, Linux]`. Callers without a matching runner pool can override to `ubuntu-latest`. `e2e-kind` (below) is the heaviest atom in this set — it defaults to `[self-hosted, Linux, X64, performance]`, since it runs a full kind cluster plus CNI inside the runner pod's dind sidecar.

| Atom                  | Purpose                                            |
|-----------------------|----------------------------------------------------|
| `lint-go.yml`         | `go vet` + golangci-lint                           |
| `test-go.yml`         | `go test` + coverage gate (default ≥ 80 %)         |
| `lint-python.yml`     | ruff check + format + mypy (poetry/uv/pip auto)    |
| `test-python.yml`     | pytest + coverage gate ≥ 80 % (poetry/uv/pip auto) |
| `lint-rust.yml`       | `cargo fmt --check` + `cargo clippy -D warnings` (Schalter `workspace`, `locked`, `all_targets`; Toolchain aus `rust-toolchain.toml`) |
| `test-rust.yml`       | `cargo test` + `cargo-llvm-cov` coverage gate (Schalter `workspace`, `locked`, `tools_from_mise`) |
| `lint-helm.yml`       | `helm lint` + `ct lint` (`dependency_build: true` baut vorher die Chart-Abhängigkeiten, z. B. OCI-Library-Charts; `lint_values: ci/minimal-values.yaml` gibt `helm lint` eine Werte-Datei je Chart, wenn das Schema Werte verlangt, und dient unter `ci/` auch `ct lint`) |
| `e2e-kind.yml`        | Consumer-owned kind e2e script; diagnostics artifact on failure; guaranteed cluster cleanup |
| `helm-publish.yml`    | `helm lint` + `helm package` + OCI push (`dependency_build: true` baut vorher die Chart-Abhängigkeiten, z. B. OCI-Library-Charts; `lint_values` gibt `helm lint` eine Werte-Datei, wenn das Schema Werte verlangt) |
| `helm-render.yml`     | `helm template` je Beispiel-Values-Datei + kubeconform `-strict` gegen CRD-Schemata (kein `-ignore-missing-schemas`); dyff-Vergleich zum Basisstand nur in der Job-Zusammenfassung |
| `version-badges.yml`  | Static SVG version badges + Component/Version/Tag table from the release-please manifest, committed to the repo (no external services) |

Python components optionally accept `coverage_source` (package or repository-relative path within the component), `coverage_threshold` (0–100, overrides the global threshold) and `test_timeout_minutes` (1–360). Setting the coverage.py source alone does not enable pytest-cov. Set `coverage_source` unless pytest already enables coverage with `--cov=<package>` via addopts. For a test timing report set `timing_report` on the test-python call. A long setup or teardown points to fixture costs. Reported worker counts include only workers that returned test reports.

The test atoms expose a `coverage_threshold` input (default `80`) so consumers can tighten or loosen the gate per repo. The Python atoms reuse the `actions/setup-python-deps` composite to auto-detect Poetry / uv / pip-bare project layouts.

### Cargo switches (`lint-rust`, `test-rust`)

Three optional boolean inputs, all `false` by default, so existing callers keep
their command lines:

| Input | `lint-rust` (clippy) | `test-rust` (`cargo llvm-cov`) |
|---|---|---|
| `workspace` | `--workspace` | `--workspace` (tests and coverage of all members; without it only the root package runs) |
| `locked` | `--locked` | `--locked` |
| `all_targets` | `--all-targets` | — (`test-rust` has no such input) |

`lint-rust` runs `cargo clippy --no-deps [--workspace] [--all-targets] [--locked] -- $CLIPPY_ARGS`;
the step summary lists the command actually run. `cargo fmt --check` runs
**without `--all`**: at a workspace root it already checks every member, and
`--all` would only add local path dependencies outside the workspace. Doctests
are **not** run by `test-rust` (`cargo llvm-cov --doctests` needs a nightly
toolchain); a repo that wants them keeps a `cargo test --doc` step in its own
task.

### Toolchain from `rust-toolchain.toml` (`lint-rust`, `test-rust`)

With an empty `rust_toolchain` both Rust atoms look for `rust-toolchain.toml`,
then `rust-toolchain`, in `working_directory` and upwards to the checkout root
(the direction rustup searches). The channel is installed explicitly, with the
file's `components` added to the atom's own, and then checked against
`rustc --version`. Without a file and without `rust_toolchain` the atoms stay on
`stable`.

Readable forms: in `[toolchain]` a line `channel = "<name>"` (double quotes,
channel `^[A-Za-z0-9._-]+$`) and a `components = [ "<name>", … ]` list, on one
line or on several (name `^[A-Za-z0-9_-]+$`). The legacy file `rust-toolchain`
is read as TOML when its first non-comment line is `[toolchain]`, otherwise its
first line is the channel name. `profile` and `targets` from the file are not
passed on (always `--profile minimal`, no targets). Everything else stops the
run with `failure_reason: unsupported_toolchain_file`. The reason for not using
a TOML parser: the values reach `dtolnay/rust-toolchain`, which interpolates
them into its own `run:` script, so a half-read file would be a silent
deviation and a free-form value a shell-injection path.

A numeric channel (`1.100`, `1.100.1`) is verified: the version `rustc` reports
in `working_directory` must equal the channel or start with it plus `.`
(`1.100` matches `1.100.1`, `1.10` does not), else `failure_reason:
toolchain_mismatch`. This catches a `RUSTUP_TOOLCHAIN` on the runner and an
ignored file. `stable`, `beta`, `nightly[-date]` are only printed in the step
summary (`**Toolchain:** 1.100.1 (rust-toolchain.toml)`). Set `rust_toolchain`
(or `SK_RUST_TOOLCHAIN`) **only** for repos without a toolchain file: the file
keeps precedence, as it does for rustup.

### Tools from `mise.toml` (`tools_from_mise`)

`test-rust` and `lint-shell` accept `tools_from_mise` (boolean, default
`false`). When `true`, they replace `taiki-e/install-action` (cargo-llvm-cov)
and `install-shellcheck` with the composite action `actions/setup-mise-tools`,
which installs the versions **the caller's `mise.toml` pins**:

- mise itself is installed at the catalog's pinned version into an isolated
  state tree under `$RUNNER_TEMP/mise` (as `mise-run.yml` does).
- `mise.toml` must pin each needed tool under one of a **fixed set of keys**;
  there is **no fallback** to the catalog pin.

| Binary | Accepted keys in `[tools]` | Needed by |
|---|---|---|
| `shellcheck` | `shellcheck`, `aqua:koalaman/shellcheck`, `github:koalaman/shellcheck` | `lint-shell` |
| `shfmt` | `shfmt`, `aqua:mvdan/sh`, `github:mvdan/sh` | `lint-shell` with `shfmt: true` |
| `cargo-llvm-cov` | `aqua:taiki-e/cargo-llvm-cov`, `github:taiki-e/cargo-llvm-cov` | `test-rust` |

The short name `cargo-llvm-cov` is not in the mise registry and is therefore
not accepted. After the install the installed binary must report exactly the
pinned version, and only then does its directory go on `$GITHUB_PATH` (first).
`test-rust` then calls `cargo-llvm-cov llvm-cov …` as its own program rather than
`cargo llvm-cov`, so that a different version in `~/.cargo/bin` cannot win.

Also with `tools_from_mise`:

- `lint-shell`: `shellcheck_version` must stay empty (`tools_exclusive`),
  `shfmt: true` takes shfmt from `mise.toml` too.
- `test-rust`: `cargo_llvm_cov_version` is ignored (the summary says so), and
  the atom needs the secrets `release_please_app_client_id` and
  `release_please_app_private_key` (`secrets: inherit`) for the catalog checkout.
  If `mise` reports `rust` from anywhere but `rust-toolchain.toml` /
  `rust-toolchain`, the run stops: the toolchain pin must be one file.
- Both atoms mint their token with `contents: read` and check out with
  `persist-credentials: false` where Adopter code runs afterwards (see § 6.2).

Failure reasons (output `failure_reason`; empty when the job passed or failed on
findings, tests or coverage):

| Code | Atom | Cause |
|---|---|---|
| `secrets_missing` | `test-rust` | `tools_from_mise` without the two App secrets |
| `tools_exclusive` | `lint-shell` | `shellcheck_version` and `tools_from_mise` both set |
| `unsupported_toolchain_file` | `test-rust` | toolchain file in a form the reader rejects, a name outside the patterns, or both files in one directory |
| `toolchain_mismatch` | `test-rust` | `rustc` reports a version other than the file's numeric channel |
| `tool_missing` | both | the tool is not pinned under an accepted key (the message names the line to add) |
| `tool_ambiguous` | both | the tool is pinned under more than one accepted key |
| `tool_source_outside_repo` | both | the pin comes from a file outside the checkout (e.g. a global mise config) |
| `tool_version_mismatch` | both | the installed binary reports another version than the pin |
| `rust_not_from_toolchain_file` | `test-rust` | `rust` is pinned in `mise.toml` instead of the toolchain file |

`lint-rust` writes `unsupported_toolchain_file` and `toolchain_mismatch` to its
step summary and log only; it declares no `failure_reason` workflow output.

### Release note: Rust atoms now read the toolchain file

Since this change `lint-rust` and `test-rust` **read and validate**
`rust-toolchain.toml` (or `rust-toolchain`) instead of leaving it to rustup's
auto-install. A repo whose file the atoms cannot read, or whose installed
`rustc` does not match the file's numeric channel, turns red where it was green
before. Newly rejected forms (`unsupported_toolchain_file`):

- single quotes (`channel = 'stable'`; only double quotes are read),
- a trailing comment after a value (`channel = "1.100.1" # pinned`); this
  rejection is deliberate (decision 2026-12-12): the simple form stays narrow,
  the run fails loudly and names the file,
- the legacy `rust-toolchain` with a comment or blank line before the channel
  name (its first line must be the channel name, or `[toolchain]`),
- inline tables, `path = …`, or a missing `channel`,
- `rust-toolchain.toml` and `rust-toolchain` in the same directory,
- component or channel names outside the patterns above (`^[A-Za-z0-9_-]+$`
  for components, `^[A-Za-z0-9._-]+$` for the channel).

**Behaviour change, not only new rejections:** a repo whose runs used to build
silently with `stable` (rustup 1.28.0, or auto-install switched off)
now builds with the toolchain pinned in its file. It can turn red without any
change of its own, for example through different Clippy lints or an older
language version. Check the pinned channel before upgrading; this note is the
release note for that risk.

Multi-line `components` arrays in double quotes are accepted. With
`rust_toolchain` set, the atom neither reads nor checks the file: no
`unsupported_toolchain_file`, no `toolchain_mismatch`. The input does **not**
override the file at build time, though (rustup precedence: a file in the
working directory still wins when `cargo` runs); it only picks the toolchain
that gets installed. Fix: bring the file into the simple form above, or remove
the conflicting duplicate.

## Per-Adopter Overrides via Repository Variables

The rendered `ci.yml` (and `prerelease.yml`) in every onboarded adopter pulls a small set of tunable inputs from **GitHub repository variables**. Adopters set them at `Settings → Secrets and variables → Actions → Variables tab → New repository variable`. The override is picked up at the next CI run — no code change, no PR, no re-onboarding.

> **Variables, not Secrets.** GitHub's Settings UI has two adjacent tabs. The override mechanism reads from the *Variables* tab. A value created in *Secrets* will not resolve via `vars.*` and the template default will silently apply.

| Variable | Atom Input | Atoms Affected | Default | Type |
|---|---|---|---|---|
| `SK_COVERAGE_THRESHOLD` | `coverage_threshold` | test-go, test-python, test-rust, test-flutter | `80` | number |
| `SK_CGO_ENABLED` | `cgo_enabled` | lint-go, test-go | profile auto-detect | boolean |
| `SK_GO_VERSION` | `go_version` | lint-go, test-go | (read from `go.mod`) | string |
| `SK_PYTHON_VERSION` | `python_version` | lint-python, test-python | (read from `pyproject.toml`) | string |
| `SK_RUST_TOOLCHAIN` | `rust_toolchain` | lint-rust, test-rust | (channel from `rust-toolchain.toml`, else stable); only effective without a toolchain file | string |
| `SK_GOLANGCI_LINT_VERSION` | `golangci_lint_version` | lint-go | `v2.12.2` | string |
| `SK_CLIPPY_ARGS` | `clippy_args` | lint-rust | `-D warnings` | string |
| `SK_CARGO_LLVM_COV_VERSION` | `cargo_llvm_cov_version` | test-rust (no effect with `tools_from_mise`) | `0.9.1`  | string |
| `SK_SHELLCHECK_VERSION` | `shellcheck_version` | lint-shell (no effect with `tools_from_mise`) | (install-shellcheck default) | string |
| `SK_SIGN` | `sign` | docker-build, docker-build-multi (release + prerelease) | `true` | boolean |
| `SK_ATTEST` | `attest` | docker-build, docker-build-multi (release + prerelease) | `true` | boolean |
| `SK_SBOM` | `sbom` | docker-build, docker-build-multi (release + prerelease) | `true` | boolean |
| `SK_TRIVY_SEVERITY` | `severity` | trivy-fs (ci.yml secscan), trivy-image (prerelease scan) | `HIGH,CRITICAL` | string |
| `SK_TRIVY_VERSION` | `trivy_version` | trivy-fs, trivy-image | (install-trivy default) | string |
| `SK_KUSTOMIZE_VERSION` | `kustomize_version` | kube-validate | (composite default) | string |
| `SK_KUBECONFORM_VERSION` | `kubeconform_version` | kube-validate | (composite default) | string |
| `SK_KUBE_LINTER_VERSION` | `kube_linter_version` | kube-lint | (composite default) | string |
| `SK_GITLEAKS_VERSION` | `gitleaks_version` | secret-scan | (composite default) | string |
| `SK_FLUTTER_DART_DEFINE_SECRETS` | `dart_define_secret_names` | release-flutter-android (release.yml, prerelease.yml, prerelease-on-push.yml) | (empty) | string (comma-list of secret names) |

**Org-level layering** (catalog maintainers): set a variable at the organization level (`https://github.com/organizations/serverkraken/settings/variables/actions`) to provide an org-wide default. Repo-level values override org-level. A change to the org var propagates to every non-overriding adopter on the next CI run, no re-rendering required.

**Manifest values win over these variables:** `ci.coverage_threshold` in `.github/onboard.yml` renders as a literal in every rendered `test-*` atom that takes the threshold and overrides `SK_COVERAGE_THRESHOLD` at repo and org level (see § 11.2). Without the key the variable applies as before.

**`SK_CGO_ENABLED` override-wins semantic:** the onboard render uses an auto-detected boolean from the adopter's Go source / `go.mod` as the template default. Setting `SK_CGO_ENABLED = true` forces cgo on (auto-detect missed a transitive dep); setting `= false` forces it off (false-positive). Either value wins over the profile-derived default.

**`tools_from_mise` and the version variables:** once `ci.tools_from_mise` is set, the rendered `ci.yml` no longer carries the `cargo_llvm_cov_version` and `shellcheck_version` lines, so `SK_CARGO_LLVM_COV_VERSION` and `SK_SHELLCHECK_VERSION` have no effect; the pin is the one in `mise.toml` (see § 8, "Tools from `mise.toml`"). **`SK_RUST_TOOLCHAIN`** applies only to repos without `rust-toolchain.toml` / `rust-toolchain`: the file takes precedence, as it does for rustup (risk 10.6 of the spec).

**`SK_FLUTTER_DART_DEFINE_SECRETS`:** a comma-separated list of *secret names* (not values) that the rendered `release.yml` forwards to `release-flutter-android`'s `dart_define_secret_names`, which injects each as `--dart-define=NAME=$VALUE` at build time. The secrets themselves must exist at org or repo level; `secrets: inherit` makes them available. Example value: `SUPABASE_URL,SUPABASE_ANON_KEY`. Empty (default) means no dart-defines.

**What's not in this list and why:**

- `fail_on_findings`, `ignore_unfixed` — change CI semantics, belong in code review.
- `runs_on` — catalog-side global, not adopter-tunable.
- `working_directory`, `image_name`, `dockerfile`, `tag`, `prerelease` — per-component or build-derived.
- `paths_ignore` — multi-line strings, awkward in Variables UI.

## Private Image-Digests erneut prüfen

Bei `rescan-image.yml` genügt `packages: read`, wenn das verwendende
Repository auf das Paket zugreifen darf. Für private Pakete eines anderen
Repos derselben Organisation lässt sich das dort bereits verwaltete
Nur-Lese-Secret ausdrücklich zuordnen. In den Block `secrets` des
Nachscan-Jobs kommt zusätzlich `rescan_ghcr_read_token: ${{ secrets.GHCR_READ_TOKEN }}`.
Das Secret gehört weder in Build-Argumente noch in Ausgaben.

Die Anmeldung verwendet diesen Zugang nur für einen vollständigen
GHCR-Digest der eigenen Organisation bei einem Zeitplan oder manuellen
Start auf dem Standardbranch. Alle anderen Aufrufe verwenden weiterhin
das Job-Token. Bei `MANIFEST_UNKNOWN` zunächst den Pin und den Lesezugriff
des Verbrauchers prüfen. Ein gescheiterter Abruf schließt keine Meldung.

## Image-Veröffentlichung nach einem Fehler fortsetzen

Für einen Release mit `defer_publication: true` und `docker-promote.yml`
den fehlgeschlagenen Job samt abhängigen Jobs im ursprünglichen Lauf
erneut starten. Bei einem vorübergehenden Scannerfehler verwendet der
erneute Scan die unveränderte Digest-Referenz des erfolgreichen Builds.
Ein Sicherheitsbefund bleibt blockierend. Für geänderte Quellen oder
Abhängigkeiten gelten die normalen Build- und Freigabeprüfungen.

Der Build vergleicht jeden Laufzeit-Digest im Registry-Index mit dem
Plattformbeleg. Bei aktivierter SBOM gehört der SPDX-Nachweis zum selben
Digest. Die Cosign-Provenance enthält bei aktivierter Attestierung
Commit, Quell-Ref, Workflow- und Katalog-SHA, Tag, Dockerfile, Kontext,
Plattformen, Lauf sowie die Versuche für Index und Attestierung. Sie
verzeichnet die geprüften Plattform-Digests bei gestaffelter Veröffentlichung
oder aktivierter SBOM.

Für den strengeren Modus `release_evidence: true` am Build und
`require_evidence: true` an der Promotion setzen. Beide Jobs müssen
denselben Katalog-Commit verwenden. `verified-release-ref.yml` kann
zusätzlich einen festen Komponentennamen wie `controller` prüfen.
Für ein einzelnes Image oder mehrere direkt gebaute Komponenten desselben
Releases die unabhängig geprüfte SHA als `expected_sha` übergeben. Bei einem
verifizierten Push ist das `github.event.workflow_run.head_sha`. Die Prüfung
gilt für jedes ausgewählte Image. Für Komponenten aus unterschiedlichen
Commits die jeweils geprüfte SHA in jedem Eintrag der Release-Matrix
angeben und `expected_sha` leer lassen. Liegen beide Angaben vor, müssen
sie übereinstimmen. Einen Neubau-Tag einmal bei der
Auflösung festlegen. Beim Wiederholen einzelner Jobs darf sich seine
Versuchsnummer nicht ändern.

Der strenge Modus verlangt pro Plattform die aufgelösten Docker-Digests
aus BuildKit, die Prüfsumme und ID des SPDX-Archivs sowie die Nummer des
Build-Versuchs. Er erlaubt für diese Piloten ausschließlich das Standardziel
und die öffentlichen Argumente `GIT_SHA` und `APT_REFRESH` in geprüften
Formaten. Private Build-Quellen, unbekannte Argumente und fehlende Belege
sperren die Übernahme. Cosign prüft die Signatur und die attestierte
Zuordnung vor Ausgabe der Quittung. Die Promotion vergleicht diese mit
Lauf, Quelle, Katalog, Tag, Plattformen und Scan-Digest. Bei fehlendem
unveröffentlichtem Kandidaten einen vollständigen Neubau mit allen Belegen
starten. Kein Import über frei wählbare Digests oder fremde Läufe.
[ADR 0004](adr/0004-wiederaufnahme-von-image-releases.md) gilt für die
Prüfung und für die Trennung von Wiederholung und Neubau.

Vor dem ersten Schreibzugriff prüft die Promotion, ob alle Kandidaten
erreichbar und die Versionstags konfliktfrei sind. Ein korrekter Tag
bleibt unberührt und wird erneut gelesen. Ein fehlendes `latest` kann
unabhängig ergänzt werden, solange keine neuere Version existiert.
Registry-Schreibvorgänge über mehrere Images sind nicht atomar.
Bei abweichendem Versionstag die Veröffentlichung stoppen. Keinen
Versions-Digest ersetzen. Ein Neubau einer bereits veröffentlichten
Komponente braucht eine neue Version. Nachgelagerte Tests bleiben Pflicht.

## Release-Eligibility per Dockerfile

By default, `release.yml` ships **only the bare `Dockerfile` (or `Containerfile`)** to GHCR on release-please-driven releases. Any `Dockerfile.*` / `Containerfile.*` variant (e.g. `Dockerfile.dev`, `Dockerfile.debug`) is **excluded** from release builds and only ships via the manual `prerelease.yml` workflow_dispatch path.

**Prerelease callers (stack-aware).** The renderer emits up to two prerelease workflows:

- `prerelease.yml` — **manual** (`workflow_dispatch`). For docker components it builds a prerelease image (+ trivy scan). For a Flutter app it calls `release-flutter-android` with `create_release: true` and `workflow_dispatch` inputs `version` (empty → auto `<latest>-rc.<run_number>`) and `prerelease` (default `true`); dart-defines come from `vars.SK_FLUTTER_DART_DEFINE_SECRETS`. A Flutter package (no `android/`) renders a no-op.
- `prerelease-on-push.yml` — **automatic** on push to `develop`. Rendered **only** when the repo carries the `sk-prerelease-on-push` topic. Same stack-aware build jobs as `prerelease.yml`, with no manual inputs (Flutter uses the auto-rc version). The trigger branch is baked at render time (`develop`) because GitHub does not evaluate expressions in `on:`.
- `ci-android.yml` builds Android apps on ready PRs and the default branch. The CI scope selects apps when every change is an addition or modification inside exactly one known app directory. A root app, shared files, unknown paths, deletions, renames and an incomplete comparison select all apps. Drafts have a separate status name. Require `ci-android / summary` after merging the generated caller.

### Convention

| File matches | `release_eligible` default |
|---|---|
| `Dockerfile` / `Containerfile` (exact) | `true` |
| `Dockerfile.*` / `Containerfile.*` (any extension) | `false` |

### Per-file override

To opt a variant IN for release (e.g. `Dockerfile.worker` for a worker image that ships alongside the main service):

```dockerfile
# Dockerfile.worker
# onboard:release=true
FROM alpine:3.19
...
```

To opt the bare `Dockerfile` OUT of release (e.g. a dev-only repo with no production Dockerfile):

```dockerfile
# Dockerfile
# onboard:release=false
FROM alpine:3.19
...
```

Only the first 5 lines of the file are scanned. Override wins over convention. The annotation extends the existing `# onboard:image=<name>` convention from `read_image_override`.

### If no Dockerfile is release-eligible

The rendered `release.yml` simply omits the docker-build job. release-please + any other release-signal jobs (goreleaser, helm-publish) continue to run. `onboard-detect` emits a `no_release_eligible` warning into the onboard run's step summary so this isn't a silent surprise.

---

## 9. Flutter Atom Set (v4.x+)

Four Flutter `workflow_call` atoms plus a shared composite action:

| Reusable workflow | Purpose |
|---|---|
| `lint-flutter.yml`            | `dart format --set-exit-if-changed` (over `lib test bin integration_test tool`) + `flutter analyze` |
| `test-flutter.yml`            | `flutter test --coverage` + LCOV line-coverage gate (default 80) |
| `build-flutter-android.yml`   | PR-time Android compile gate: `flutter build apk --<build_mode>` (default `debug`, unsigned) — no release semantics |
| `release-flutter-android.yml` | pubspec-version sync → APK and/or AAB build → keystore sign → attach to existing GitHub Release |

The shared toolchain (Java + Android SDK + Flutter + `pub get` + optional `build_runner`) lives in `actions/setup-flutter-toolchain/action.yml`. Because that composite is catalog-local, all four atoms mint a catalog-scoped App token and check the catalog out into `.catalog/` first — the same pattern as `lint-python.yml`. Callers therefore MUST pass `secrets: inherit`.

### 9.1 Adopter integration

The onboard renderer auto-detects Flutter components (a `pubspec.yaml` declaring the Flutter SDK) and emits `lint-flutter` + `test-flutter` in `ci.yml`; when the component also has an `android/` dir it emits `release-flutter-android` in `release.yml` and sets release-please `release-type: dart`. It also renders a component-aware `ci-android.yml` calling `build-flutter-android` for PR-time Android compile gates (see the `ci-android.yml` bullet in the Prerelease callers section above). Adopters thread dart-defines by setting the `SK_FLUTTER_DART_DEFINE_SECRETS` repo variable (comma-list of secret names — see §Per-Adopter Overrides). The rendered `release.yml` looks like the block below, which also serves as the reference for hand-wiring a repo the renderer has not onboarded:

```yaml
jobs:
  release-please:
    uses: serverkraken/reusable-workflows/.github/workflows/semantic-release.yml@v5
    secrets: inherit

  android-build:
    needs: [release-please]
    if: needs.release-please.outputs.release_created == 'true'
    uses: serverkraken/reusable-workflows/.github/workflows/release-flutter-android.yml@v5
    with:
      version: ${{ needs.release-please.outputs.tag_name }}    # vX.Y.Z; atom strips the leading v
      dart_define_secret_names: "SUPABASE_URL,SUPABASE_ANON_KEY"
      prerelease: true
    secrets: inherit
```

The adopter sets the four keystore secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) at org or repo level. `dart_define_secret_names` is a comma-list of secret names forwarded as `--dart-define=NAME=$VALUE`; the values must be free of shell-splitting whitespace (URLs, tokens, JWTs are fine).

### 9.2 Manual / ad-hoc (pre)release builds

The `release-flutter-android.yml` atom carries a `create_release` input. When `true`, the atom creates the GitHub Release at the resolved tag itself (instead of expecting release-please to have made it) and marks it prerelease when `prerelease: true`. With an empty `version`, the atom derives `<latest>-rc.<run_number>`, where `<latest>` is the newest exact `vX.Y.Z` tag (rolling `vX`/`vX.Y` and non-version tags are ignored; without a usable tag it falls back to `0.0.0`). A `workflow_call` atom can't be triggered by `workflow_dispatch` directly, so adopters add a thin manual caller:

```yaml
# .github/workflows/manual-release.yml
name: manual-release
on:
  workflow_dispatch:
    inputs:
      version:
        description: 'Tag to build (empty → auto <latest>-rc.<run_number>)'
        required: false
        type: string
        default: ''
      prerelease:
        type: boolean
        default: true
permissions:
  contents: write
jobs:
  build:
    uses: serverkraken/reusable-workflows/.github/workflows/release-flutter-android.yml@v5
    with:
      version: ${{ inputs.version }}
      create_release: true
      prerelease: ${{ inputs.prerelease }}
      dart_define_secret_names: "SUPABASE_URL,SUPABASE_ANON_KEY"
    secrets: inherit
```

This replaces the per-adopter hand-rolled `manual-apk-build.yml` pattern. Available since v4.x (additive input — `create_release` defaults `false`, so existing release-please callers are unaffected).

For a manual release, set `create_tag_prefix: mobile-` to create a
component tag such as `mobile-v1.2.3`. The version in the app stays `1.2.3`.
Keep `release_tag` for uploads to an existing release.

### 9.3 Self-CI

The integration test uses `ci-flutter-v0.0.1-fixture-<run>-<attempt>`.
The nightly GoReleaser draft uses `0.0.0-selftest.<run>.<attempt>`.
Both are outside the protected `v*.*.*` release namespace. The checks
report cleanup failures. For a real Go release always pass the intended
tag, especially when more than one ref points to the same commit.

`self-ci.yml` runs `lint-flutter-happy` + `test-flutter-happy` against `tests/fixtures/flutter-app`. `integration.yml` runs `test-release-flutter-android` (with `create_release: true` + an explicit fixture tag) → `cleanup-flutter-release`: the atom self-creates a throwaway prerelease on the catalog repo, builds+signs the fixture APK, attaches it, then cleanup deletes the release (`--cleanup-tag`). An explicit fixture version is passed so CI never touches the catalog's real `vX` tag namespace; the auto-derive path is exercised by real adopters. The fixture's `android/release.keystore.b64` is a throwaway keystore; the catalog repo holds matching `ANDROID_*` + `GREETING` secrets (alias `catalogtest`, store/key password `catalog-fixture-storepw` — JDK PKCS12 keystores use the store password as the key password).

### 9.4 Out of scope (Phase-2)

- iOS build.
- Play-Store upload — atom gains `upload_to_play_store` + `play_store_track` inputs; the renderer gains a repo-topic-detection branch so adopters opt in via a topic.
- pubspec.yaml commit-back — adopters wire release-please `extra-files` if they want the bump persisted on `main`.

## 10. GitOps Atom Set (v4.x+)

Three reusable atoms validate a GitOps repository's Kubernetes manifests and scan for leaked secrets. They install their CLIs as pinned, Renovate-managed binaries (`setup-kube-toolchain`, `install-kube-linter`, `install-gitleaks`), so no third-party setup actions are involved. Version pins are overridable via the `SK_KUSTOMIZE_VERSION` / `SK_KUBECONFORM_VERSION` / `SK_KUBE_LINTER_VERSION` / `SK_GITLEAKS_VERSION` repository variables (each: version pin for the corresponding tool; empty → catalog composite default).

| Atom | Does | Key inputs | Output |
|---|---|---|---|
| `kube-validate` | `kustomize build` every kustomization tree + `kubeconform` every standalone manifest under each root. Optional in-tree SOPS decryption via ksops (`sops: true`, requires the `sops_age_key` secret). | `manifests_paths`, `kustomize_args`, `schema_locations`, `skip_kinds`, `strict`, `sops` | pass/fail |
| `kube-lint` | `kube-linter lint → SARIF`; counts findings, uploads to code-scanning, gates on count. Empty `config_path` → catalog baseline (`configs/kube-linter.yaml`, upstream defaults). | `manifests_path`, `config_path`, `fail_on_findings`, `upload_sarif` | `findings_count` |
| `secret-scan` | `gitleaks detect → SARIF`; counts findings, uploads to code-scanning, gates on count. | `config_path`, `fail_on_findings`, `upload_sarif`, `fetch_depth`, `no_git`, `scan_path` | `findings_count` |

**`secret-scan` is general-purpose** — callable by any adopter, not just GitOps repos. By default it is git-history-aware: a `pull_request` event scans the PR diff (`base..head`), a `push` event scans `before..head` (all history reachable from the head when the previous commit is unknown), and a manual/scheduled run scans full history (so `fetch_depth: 0` is the default). Setting `no_git: true` switches it to a filesystem scan of `scan_path` (gitleaks `--no-git`), used for one-off directory scans and deterministic fixture tests where git history is irrelevant.

All three mint a catalog-scoped App token (`secrets: inherit` covers it) to check out the catalog's composite actions, exactly like the existing security atoms. SARIF upload is auto-skipped on forks and on private repos (code-scanning there would need the paid GitHub Code Security SKU, which the org leaves disabled).

> **ksops decryption is not exercised in catalog self-CI** — committing a decryptable age key to the catalog would itself be a secret leak. The happy integration path runs `kube-validate` with `sops: false` against plaintext fixtures; the real ksops path is validated at adopter-onboard time against repos that hold the real `SOPS_AGE_KEY` and encrypted trees.

---

## 11. Adopter Manifest

Detection can infer language, Dockerfiles, and chart presence from the file
system, but not everything an adopter needs to declare. Some repos —
mailstack is the reference case — carry a shape detection cannot express on
its own: a root Go module with images built from sub-directories, image
names that don't follow the `$REPO-<dir>` convention, a chart that lives
next to code instead of alone, an e2e suite, or a list of who consumes the
repo's images. For those repos, drop an adopter manifest (`.github/onboard.yml`)
into the target repo before dispatching onboarding.

### 11.1 When you need it

Reach for the adopter manifest (`.github/onboard.yml`) when any of the following apply:

- **Root language marker + sub-directory Dockerfiles.** A `go.mod` (or
  equivalent) at the repo root plus `images/<name>/Dockerfile` sub-directories
  is exactly the shape detection cannot resolve on its own — see § 11.4.
- **Non-default image names or build contexts.** The derived name is
  `$REPO-<dir>`; if the org's GHCR package is named differently (e.g.
  `serverkraken/mailstack/postfix`), or a Dockerfile needs a build context
  other than its component directory (e.g. `COPY images/<name>/…` from the
  repo root), declare it explicitly.
- **A Helm chart next to application code.** Without a manifest, `type: helm`
  (or a component-level marker) is how a chart directory that shares a repo
  with Go/Python/Rust/Flutter code gets recognized and gets its own
  `lint-helm` + dry-run `helm-publish` jobs and release-please package.
- **An e2e suite.** There is no file-system signal for "run this kind-based
  e2e script on a schedule" — `workflows.e2e` is the only way in. The
  rendered `e2e.yml` runs on the optional schedule, on `workflow_dispatch`
  and on full-semver tag pushes (`v*.*.*`) only — the floating `v1`/`v1.2`
  tags and component tags (`postfix-v1.2.0`) do not trigger it — and it is
  serialised through one `concurrency` group (`e2e-kind`, no
  cancel-in-progress): a kind run claims the performance pool exclusively
  enough that parallel runs starve each other.
- **Declaring GitOps consumers.** Repos that other repos deploy from (via
  Renovate-managed image references) can inventory those consumers so they
  show up in the onboarding PR body and `docs/onboarding-status.md`.
- **Lint and test atoms only on approval, and an own task for `mise-ci`.** Without a
  `ci` block every detected lint/test atom renders. A `ci` block (see § 11.2) lists the
  atoms that may render, and `ci.mise_task` names the task the `mise-ci` job runs.
- **Release type independent of language.** A component whose release-please type must
  differ from what its `language` implies (for example a Rust crate that stays `simple`)
  sets `release_type` (see § 11.2).

A repo with none of the above onboards exactly as before — the manifest is
opt-in and entirely absent from every non-monorepo adopter today.

### 11.2 Schema v1

```yaml
schema: 1
components:                      # optional; absent → auto-detect as today
  - path: .
    language: go                 # optional; overrides detection
    release_type: go             # optional; release-please type, default derived from language
    dockerfiles:                 # optional; in addition to those found in `path`
      - path: images/tools/Dockerfile
        image: serverkraken/mailstack/tools
        context: .                           # optional, repo-relative; default = component path
        platforms: linux/amd64,linux/arm64   # optional; default = atom default
        scanners: vuln,secret                # optional; default = trivy-image default
        severity: HIGH,CRITICAL              # minimum for release images
        upload_sarif: false                  # optional; default = trivy-image default
        fail_on_findings: true               # required for release images
        release: true                        # optional; default by file name
  - path: images/postfix
    image: serverkraken/mailstack/postfix    # shorthand when `path` holds exactly one Dockerfile
    context: .                               # shorthand form of the same field
  - path: images/dovecot
    image: serverkraken/mailstack/dovecot
    context: .
  - path: images/unbound
    image: serverkraken/mailstack/unbound
    context: .
  - path: images/fangfrisch
    image: serverkraken/mailstack/fangfrisch
    context: .
  - path: images/olefy
    image: serverkraken/mailstack/olefy
    context: .
  - path: charts/mailstack
    type: helm
    unittest: true
    app_version: true            # optional; keep Chart.yaml's appVersion in step
workflows:                       # optional
  keep:                          # workflow files the adopter maintains itself
    - quality.yml
  e2e:
    script: test/e2e/run.sh
    schedule: "0 3 * * *"        # optional; dispatch + full-semver tag push (v*.*.*) are always on
release:                         # optional
  dispatch_trigger: true         # adds `workflow_dispatch: {}` to release.yml
  badges: true                   # version-badges job after each release (README markers required)
  prerelease_branch: develop     # optional; branch that triggers prerelease-on-push.yml (default develop)
  chart_pins:                    # optional; pin the repo's own images in its chart
    values: charts/app/values.yaml
    key: images.{name}.tag       # optional; {name} = image basename
gitops:                          # optional; list of consuming repos
  - repo: serverkraken/homelab-mail-nue
    scope:                       # optional file globs; default = whole repo
      - kubernetes/apps/mailstack/**
      - bootstrap/templates/kubernetes/apps/mailstack/**
    mode: renovate               # default; `push` reserved, rejected in v1
ci:                              # optional; absent → lint/test atoms as detected today
  atoms: [lint-go, test-go]      # required once `ci` is set; `[]` renders no atom
  mise_task: ci-eigen            # mandatory checks on each revision
  integration_task: journey      # optional extra integration on ready PRs and main
  coverage_threshold: 85         # optional; 0–100; overrides vars.SK_COVERAGE_THRESHOLD
  shell_paths:                   # optional; replaces the detected shell globs
    - "mise-tasks/*"
    - ".claude/hooks/*.sh"
  tools_from_mise: true          # optional; test-rust, lint-shell: tools from mise.toml (default false)
  cargo_workspace: true          # optional; lint-rust, test-rust: --workspace (default false)
  cargo_locked: true             # optional; lint-rust, test-rust: --locked (default false)
  cargo_all_targets: true        # optional; lint-rust: --all-targets (default false)
```

Semantics:

- **`components:` present ⇒ authoritative and complete.** No mixing with
  auto-detected components (otherwise nobody can tell where a component
  came from). Inside a component, absent fields are still detected:
  languages, Dockerfiles in `path` itself, `release_signals` (goreleaser,
  nested `Chart.yaml`, Flutter), `cgo`.
- **Build context defaults to the component path** and can be overridden
  per component (`context`, shorthand) or per Dockerfile
  (`dockerfiles[].context`), repo-relative. All Dockerfiles of one
  component must resolve to the same context — `docker-build-multi` has a
  single shared `context` — and detect rejects mixed contexts. mailstack
  sets `context: .` on every image component because its Dockerfiles
  `COPY images/<name>/…` from the repo root.
- **`platforms` is per component, not per image.** It may be written on the
  component (shorthand) or on individual `dockerfiles[]` entries, but all
  Dockerfiles of one component must end up with the same value — the
  `docker-build-multi` atom takes a single `platforms` input and forwards it
  to every image it builds. Detect rejects a mismatch (including "explicit
  list on one file, atom default on another") with
  `Dockerfiles of component <path> must share one platforms value`. The
  value must list `linux/amd64` or `linux/arm64` at most once each. The alias `linux/arm64/v8` is normalized to `linux/arm64`
  (`linux/amd64,linux/arm64/v8`); leave it out to take the atom's default,
  which is what nearly every adopter wants.
- **`scanners` / `upload_sarif` configure the per-image scan job** and are
  forwarded verbatim to `trivy-image`. Both are per Dockerfile (component
  shorthand available) and both are emitted **only when set**, so an adopter
  that takes the atom's defaults keeps rendering byte-identically. `scanners`
  must be a comma-separated subset of `vuln`, `secret`, `misconfig`,
  `license`, without repeats. Every release-eligible Dockerfile gets its own
  build and its own scan job, so the fields apply on any component. (Through
  v4.16.x a component with several images rendered as a single
  `docker-build-multi` call, which exposes no per-image outputs and therefore
  carried no scan job at all — those images shipped unscanned.) Real case:
  wartung's ansible image ships the
  `kubernetes` Ansible collection, whose bundled example manifests produce 41
  unfixable HIGH `misconfig` findings (KSV-0014, KSV-0118); `scanners:
  vuln,secret` is what keeps that image scannable at all.
- **Release-Scans** müssen blockierend sein. Für jedes zur Veröffentlichung
  bestimmte Image müssen mindestens HIGH und CRITICAL sowie die Scanner
  vuln und secret aktiv sein. Die gemeinsame Vorlage lehnt unvereinbare
  Manifestwerte beim Rendern ab. Für dynamische Vorgaben prüft der
  Release-Workflow den Schweregrad vor der Veröffentlichung.
  Die explizite Vorgabe je Image hat Vorrang vor SK_TRIVY_SEVERITY.
  Reine Berichtsläufe ohne Freigabe dürfen weiterhin informativ sein.
- **`build_args`** accepts a comma-separated list of distinct names per
  component or Dockerfile. `VERSION` uses the release tag or `v0.0.0` for
  checks. `GIT_SHA` uses the tested commit. `APT_REFRESH`, `APK_REFRESH` and
  `APT_FRISCH` refresh packaging layers on each release attempt. Local image
  checks use the UTC date. Published previews use daily APT refresh for
  `APT_REFRESH`. Values, credentials and expressions are rejected.
- **`app_version: true` keeps a chart's `appVersion` in step with its chart
  version.** release-please's `helm` strategy rewrites only `version:` —
  mailstack's chart reached 1.10.0 while its `appVersion` still read `v1.6.5`,
  and that stale value is what every resource's `app.kubernetes.io/version`
  label and the install notes show. The flag renders an `extra-files` entry so
  the generic updater picks up the `x-release-please-version` marker on the
  `appVersion` line; the marker has to be there, which is why this is opt-in
  rather than the default for every chart component.
- **`workflows.keep` protects hand-maintained workflows from the legacy scan.**
  The scan treats every workflow file it did not render as legacy, and its
  signatures misfire: wartung's `quality.yml` was proposed for deletion as
  "go test pipeline; replaced by test-go.yml" because it contains
  `go test -race`, although it also runs ansible-lint, yamllint, shellcheck
  and an Ansible test suite the catalog has no atom for. Deleting it would
  have been worse than noise — the file is a required status check, so its
  removal would have blocked every future merge. List such files here.
- **`release.chart_pins` moves the chart's own image pins after a release.**
  A repo whose chart deploys images built in the same repo has to bump those
  pins on every image release. Renovate cannot: its `helm-values` manager only
  recognises an `image:` key, so an `images.<name>.{repository,tag}` layout is
  invisible to it — mailstack accumulated three "Image-Pins nachziehen"
  commits by hand in one day before this existed. The rendered
  `chart-image-pins` job `needs:` every build job, so a pin can only move once
  the image is actually pushed; a pin bumped ahead of a ~25 min multi-arch
  build is what once left the cluster in ImagePullBackOff behind an Argo hook
  finalizer. The commit is a `fix(chart):` **without** `[skip ci]`, so
  release-please cuts the chart release that publishes the new pins. A key
  that does not exist in the values file fails the job rather than silently
  leaving a stale pin.
- **`type: helm`** marks a chart component; `unittest: true` renders the
  `helm-unittest` step (via the new `lint-helm` input). `type` is only
  needed when the directory has no language marker; a `Chart.yaml` at
  `path` implies it. Chart CI jobs (`lint-helm`, `helm-publish` dry-run) are
  driven purely by that component's own resolved `primary_language ==
  helm` — set by `type: helm` or by an auto-detected `Chart.yaml` inside
  the component's own directory — never by a `release_signals.chart_yaml`
  hit on some other component in the same repo. A chart directory that is
  declared as its own component is also **removed from the parent
  component's `release_signals.chart_yaml`**
  (`internal/app/detect/service.go`, `componentsFromManifest`), so the
  chart renders exactly one `helm-publish` job — from its own component —
  instead of a duplicate under the parent.
- **Chart components publish to the org-wide OCI namespace
  `ghcr.io/<owner>/charts`** (the chart name from `Chart.yaml` becomes the
  final segment, e.g. `ghcr.io/serverkraken/charts/mailstack`). This is the
  path mailstack already published to by hand; it is intentionally *not*
  `ghcr.io/<owner>/<repo>/charts`. The legacy block for a chart that is only
  a *signal* on a non-chart component (`release_signals.chart_yaml`, no
  manifest) keeps its pre-v4.14 `ghcr.io/<owner>/<repo>/charts` target for
  byte identity.
- **Chart-component CI and publish jobs are a manifest feature.** The
  `charts_dir` form of `lint-helm`, the `helm-publish` dry-run in `ci.yml`
  and the per-component `helm-publish` job in `release.yml` are rendered
  only when the profile carries a manifest. A chart repo whose `Chart.yaml`
  merely *sits* in a sub-directory (`calert/Chart.yaml`,
  `chart/Chart.yaml`) is detected as a non-root helm component but has no
  manifest, and keeps its previous rendering: a single `lint-helm` job with
  `working_directory: <chart path>` and no publish job. Adding a manifest is
  the deliberate step that opts such a repo into publishing its chart.
- **A manifest component with no detected language and at least one
  declared Dockerfile** (an image-only component — a plain build context
  with no source of its own, e.g. `images/postfix` in the mailstack
  example above) is exempt from the `no_lint_test_atom` warning: there is
  nothing to lint or test, only an image to build.
- **Dockerfile annotations stay valid;** the manifest wins on conflict.
  Their deprecation is a separate major-version step.
- **Unknown keys are errors,** not warnings. A typo must not silently fall
  back to a default. Unknown `schema` values are errors too.
- **`gitops[]`** is an inventory in v1: validated, copied into the profile,
  and surfaced in the onboarding PR body and `docs/onboarding-status.md`
  ("consumed by"). It is **not** written into the lock — the lock records
  `inputs.manifest_sha256`, so editing the `gitops` block already makes the
  lock stale; copying the list in as well would be a second place to keep in
  step for no gain. `mode: renovate` means the
  catalog does nothing active — rollout latency is governed by the
  consumer repo's Renovate preset. `mode: push` is reserved; v1 rejects it
  with "gitops mode push is not yet supported". `scope` is expressed in
  **file globs, never image references**; it documents both the template
  and the rendered copy on purpose.
- **`ci` present ⇒ it decides which lint and test atoms render.** Only the atoms in
  `ci.atoms` render, and `atoms: []` renders none; without the block every detected
  atom renders as before. `atoms` is required whenever `ci` is set, so a forgotten key
  cannot silently release every atom (fail-open). The entries are the atom names from
  `uses:`: `lint-go`, `test-go`, `lint-python`, `test-python`, `lint-rust`,
  `test-rust`, `lint-helm`, `lint-flutter`, `test-flutter`, `lint-shell`. A name applies
  to every component of the repo, and an atom that is not listed is left out, not
  commented out.
- **Ein einziges lokales Image-Labor.** `ci.image_lab: true` setzt ein
  Release-Dockerfile im Wurzelverzeichnis sowie eine reguläre, unter
  `workflows.keep` geschützte `checks.yml` voraus. Diese lokale
  `workflow_call`-Datei führt pro Architektur den blockierenden Scan aus
  `actions/scan-local-image` und den Test an derselben Docker-ID aus.
  Sie muss `required` bei vollständiger Prüfung und `draft` im Entwurf
  melden. Die erzeugte CI ruft das Labor als `image-check` auf. Die
  `Freigabe` verlangt auch alle übrigen Prüfungen. Bei der Einführung
  beide Checknamen und deren Produzenten am PR überprüfen. Ohne diese
  Option bleibt das eigenständige `image-check.yml` aktiv.
- **`mise-ci` next to atoms only with `ci.mise_task`.** The job appears alongside
  rendered lint and test atoms only when `ci.mise_task` is set. Without it, `mise-ci`
  needs the conditions from § 13 (no rendered atom, task `ci`), and the job never
  renders for a GitOps repo, with or without `ci.mise_task`.
- **Manifest values beat repository variables.** `ci.coverage_threshold` renders as a
  literal in every rendered `test-go`, `test-python`, `test-rust` and `test-flutter`
  and overrides `vars.SK_COVERAGE_THRESHOLD`, repo and org level alike. `ci.shell_paths`
  replaces the detected globs of `shellcheck`, also when no `.sh` file exists. Without
  these keys the variable expression stays byte-identical.
- **Quote every `ci.shell_paths` entry,** in block form as in the example and in flow
  form: `- "*.sh"`. Unquoted `- *.sh` is a YAML alias and is rejected. `[*.sh]` is read
  as a plain scalar by this reader but not by a standard YAML parser, so the quote rule
  has no exception.
- **Four cargo and tool switches, repo-wide.** `tools_from_mise`, `cargo_workspace`,
  `cargo_locked` and `cargo_all_targets` are booleans; absent and `false` mean the
  same. They apply to **every** rendered Rust component (a repo with several
  Rust components cannot set them per component):

  | Key | Atoms | Renders |
  |---|---|---|
  | `cargo_workspace` | `lint-rust`, `test-rust` | `workspace: true` |
  | `cargo_locked` | `lint-rust`, `test-rust` | `locked: true` |
  | `cargo_all_targets` | `lint-rust` | `all_targets: true` |
  | `tools_from_mise` | `test-rust`, `lint-shell` | `tools_from_mise: true` **instead of** the `cargo_llvm_cov_version` / `shellcheck_version` line |

  `tools_from_mise` presupposes a `mise.toml` that pins the tools under fixed keys
  (`aqua:taiki-e/cargo-llvm-cov` for `test-rust`, `aqua:koalaman/shellcheck` for
  `lint-shell`, `aqua:mvdan/sh` for `shfmt`), see § 8, "Tools from `mise.toml`". There
  is no fallback to the catalog pin: a missing key fails the atom with `tool_missing`
  (`tool_ambiguous`, `tool_source_outside_repo` and `tool_version_mismatch` are the
  other reasons). `onboard` does not read `mise.toml` (no TOML parser) and cannot
  check the keys; the atom does at run time. Without these four keys the rendered
  files stay byte-identical.
- **Warnings; none aborts the run.** `declared_task_missing`: `ci.mise_task`
  names a task that `mise.toml` (a `[tasks.<name>]` table) or `mise-tasks/<name>` does
  not define; the `mise-ci` job is rendered anyway and fails on its first run.
  `ci_declared_unused`: an allowed atom that no component provides (`lint-shell`
  without a shell signal), or a value that reaches no rendered job (`shell_paths`
  without `lint-shell`, `coverage_threshold` without a test atom, `ci.mise_task` in a
  GitOps repo, where `mise-ci` is never rendered; `cargo_workspace` or `cargo_locked`
  without a rendered `lint-rust` or `test-rust`, `cargo_all_targets` without
  `lint-rust`, `tools_from_mise` with neither `test-rust` nor `lint-shell`).
  A third warning, `declared_file_missing` (path `mise.toml`), fires when
  `tools_from_mise` is set but the repo has no regular `mise.toml` at its root; the
  job is rendered anyway and fails on its first run with `tool_missing`. The same code also covers a `ci`
  block that leaves no lint, test or `mise-ci` job to render, so the PR CI consists of
  `secscan` only; set `ci.mise_task` or list atoms in `ci.atoms`. The warnings carry
  the path `.github/onboard.yml`.
- **`release_type` on a component** overrides the release-please type that `language`
  implies. It does not change `language` or the atoms, and a `language` override from
  the dispatch input still wins over it.
- The manifest is a **render input**: its SHA-256 is recorded in the lock
  (`inputs.manifest_sha256`). See § 11.5.

A component's `dockerfiles[]` only lists Dockerfiles *in addition to* those
already found under `path` — a Dockerfile that the component directory
already contains is an error if also listed there ("already inventoried …
use the component-level shorthand"). The component-level `image`/`context`/
`platforms`/`release` shorthand (as used on `images/postfix` above) is only
valid when the component directory holds exactly one Dockerfile.

Every validation error is prefixed `.github/onboard.yml: line N:` — schema
must be `1` (unsupported schema values fail with the offending number
named); booleans are strictly `true`/`false` (`yes`/`1`/etc. fail; a quoted
`"true"` still parses, since quoting doesn't change the underlying value);
`language` must be one of `go`, `python`, `rust`, `helm`, `flutter`, `node`,
`generic`; `type` must be `helm`; `image` must match `^[A-Za-z0-9._/-]+$`;
`platforms` accepts distinct `linux/amd64` and `linux/arm64` entries separated by commas. Spaces surrounding entries are ignored. The alias `linux/arm64/v8` counts as `linux/arm64`.
`workflows.e2e.script` must be a repo-relative path matching
`^[A-Za-z0-9._/-]+$`; `workflows.e2e.schedule` must be five cron fields made
of digits, `*`, `,`, `-`, `/` and names (no quotes or other punctuation);
`gitops[].repo` must be `owner/name`; component paths must be unique and
stay inside the repository, and two non-root components must not share a
directory basename — release-please derives the `package-name` (and hence
the tag prefix) from it, so `images/svc` and `charts/svc` would collide.
`ci.atoms` entries must be names from the list under Semantics and unique; `ci.mise_task` must match
`^[A-Za-z0-9:_][A-Za-z0-9:_-]*$`; `ci.coverage_threshold` is an integer from 0 to 100;
`ci.shell_paths` is a non-empty list whose entries match `^[A-Za-z0-9._/*-]+$`, do not
start with `/` and have no `..` segment; `ci.tools_from_mise`, `ci.cargo_workspace`,
`ci.cargo_locked` and `ci.cargo_all_targets` must be booleans (`true`/`false`, a
non-boolean is an error with a line number); `release_type` is one of `simple`, `go`,
`python`, `rust`, `helm`, `node`, `dart`.

**The YAML the reader accepts.** `internal/manifest` implements the small
subset the schema needs rather than pulling in a YAML dependency, and
rejects the rest with a line number instead of guessing:

| Accepted | Rejected |
|---|---|
| block mappings (`key: value`, two-space indent) | tabs, odd indentation |
| block sequences, including `- key: value` items with **exactly one space** after the dash | nested sequences (`- - x`) |
| flow scalar lists (`scope: [a, b]`) | flow mappings (`{a: 1}`) |
| single- and double-quoted scalars (verbatim — no escape processing) | block scalars (`|`, `>`) |
| `#` comments, whole-line and trailing | anchors, aliases, tags (`&x`, `*x`, `!x`) |

Quoting changes nothing about a value: `dispatch_trigger: "true"` and
`dispatch_trigger: true` parse identically, and `"a\nb"` is the four
characters `a\nb`. Keep the manifest boring.

#### `release.prerelease_branch`

`prerelease-on-push.yml` builds a prerelease on every push to one branch. That
branch has to be fixed at RENDER time — GitHub does not evaluate expressions in
`on:` — so it cannot come from a repo variable. It was baked to `develop`, which
meant the workflow was simply dead for any adopter whose dev branch is called
something else, without anything saying so.

Default stays `develop`. The value is validated against
`^[A-Za-z0-9._/-]+$` plus the usual branch-name rules (no leading `-` or `/`,
no trailing `/`, no `..`, no `//`), because it is rendered into a YAML **flow
sequence**:

```yaml
on:
  push:
    branches: ["develop"]
```

`x,y` would otherwise be **two** branches and `a]b` would break the file — the
same hazard `default_branch` hit in `release.yml`. The template quotes the value
as well; quoting repairs the damage, the check names it.

### 11.3 Per-component releases

When `components:` describes more than one path, release-please runs in
monorepo mode: one package per component, one combined release PR
(`separate-pull-requests: false`). Tags follow release-please's default
package-name prefix:

- The root component (`path: .`) keeps `include-component-in-tag: false` —
  its tag is plain `vX.Y.Z`.
- Sub-directory components get `include-component-in-tag: true` and a
  `package-name` set to the directory basename — `postfix-v1.2.0`,
  `demo-v0.3.0`.
- Chart components render with `release-type: helm` (release-please bumps
  `Chart.yaml`'s `version` directly); the chart's package name and prefix
  follow the same directory-basename rule as any sub-directory component.

**What the `helm` release strategy touches.** On each release of the chart
package, release-please rewrites `version:` in `Chart.yaml` through the YAML
document API — comments and formatting survive — and **never touches
`appVersion`**. The chart version itself is carried forward correctly: the
current value is seeded into `.release-please-manifest.json` at onboarding, so
the first release continues from where the chart already is.

**`appVersion` stays behind, and that is not a neutral state.** The value ends
up in every resource's `app.kubernetes.io/version` label and in the install
notes; a stale `appVersion` claims a version that runs nowhere (mailstack's
chart reached 1.10.0 while its `appVersion` still read `v1.6.5`). Opt out of
that with `app_version: true` in the manifest — see above; the chart then needs
the `x-release-please-version` marker on the `appVersion` line.

The second half of the earlier rationale — that image tags are bumped by
Renovate — only holds for charts with a **single** image. Renovate's
`helm-values` manager recognises exactly one `image:` key, which is precisely
why `chart_pins` exists: it sets the tags from the release itself.

Adopters migrating from a **root package with `Chart.yaml` in
`extra-files`** — which only rewrote the `appVersion` marker line — should
drop that `extra-files` entry (and the `x-release-please-version` marker
comment in `Chart.yaml`) when the chart becomes its own component. Leaving
it in place makes the root package keep editing a file the chart package now
owns.

**The root package excludes every sub-component path.** Release-please
feeds each package the commits that touch its path — and the root package's
path is `.`, which matches *every* commit in the repo. Without a guard a
`fix(postfix): …` commit under `images/postfix` would bump the root version
too, on top of the component's own release. The rendered
`release-please-config.json` therefore gives the root package

```json
    ".": {
      "release-type": "go",
      "exclude-paths": ["images/postfix", "charts/mailstack"],
      "include-component-in-tag": false
    }
```

listing every non-root component path (the key is omitted when the manifest
declares no non-root component). A commit that touches only a sub-component
now releases only that component; the root releases when something outside
every component path changes.

> **Re-onboarding a repo rendered from the monorepo template before
> v4.14:** the package naming changed. Sub-directory packages now use the
> directory **basename** as `package-name` (`postfix-v1.2.0`, not
> `images/postfix-v1.2.0`), and the root package carries no component in its
> tag at all. Before merging the re-onboarding PR, reconcile
> `.release-please-manifest.json` (its keys are paths — the values must be
> the versions actually released under the *new* tag names) and, if
> necessary, push the corresponding tags. Getting this wrong makes
> release-please re-release from `0.1.0`.

Each release job in the rendered `release.yml` is gated on whether its path
was actually released:

```yaml
if: contains(fromJSON(needs.release-please.outputs.paths_released), '<path>')
```

and tags its image with the version release-please assigned to that
specific path:

```yaml
tag: v${{ fromJSON(needs.release-please.outputs.releases)['<path>'].version }}
```

The practical effect: **a `fix(postfix): …` commit builds only postfix.**
Release-please still opens one combined PR covering every component that
changed, but the release job (and its Trivy scan, and its chart publish, if
any) only fires for the paths release-please actually released — an
unrelated component's image is never rebuilt just because something else in
the repo shipped a release.

Prerelease (`prerelease.yml`, manual `workflow_dispatch`) has no such
gating — it loops every release-eligible component and builds all of them,
since a prerelease is a manual, PR-scoped action rather than a
release-please decision.

`release.badges: true` renders a `version-badges` job after `release-please`
(gated on `paths_released != '[]'`). It calls `version-badges.yml`, which
writes one static SVG per package into `docs/badges/` and rewrites the README
block between `<!-- version-badges:start -->` and `<!-- version-badges:end -->`
with a badge line plus a Component | Version | Tag table, then commits with
`[skip ci]` via the release-bot App. Add the two markers to the README once —
the job fails loudly instead of touching a README without them. No external
services are involved, so the badges render in private repos.

**The catalog uses this on itself.** `catalog-release.yml` calls
`./.github/workflows/version-badges.yml` — the same file adopters get — so the
workflow runs on every catalog release instead of only in the one adopter repo
that had opted in. Before that, the catalog shipped the mechanism without using
it, and its own README pulled `shields.io` images.

Alongside it, `scripts/repo-badges.sh` renders the badges that are **facts
rather than versions**: the `go` directive from `go.mod` and the licence from
`LICENSE`, in the same palette and with the same kraken glyph (both scripts
share `scripts/lib/badge-svg.sh`). These are generated files, so
`tests/conventions/check-repo-badges.sh` re-renders and diffs them — a `go`
bump that leaves the badge behind fails the gate rather than shipping a badge
that claims the wrong version. The gate deliberately skips the per-package
version badges: those follow the release-please manifest, whose bump arrives in
the release PR, and gating on them would block every release.

**Workflow-status badges stay with GitHub** (`…/actions/workflows/x.yml/badge.svg`).
Those are live state, not facts. Rebuilt as static SVGs they would keep showing
green after a red build — a badge that can lie is worse than one in a foreign
design.

`release.dispatch_trigger: true` adds `workflow_dispatch: {}` to the
rendered `release.yml` so a monorepo release can be re-run by hand.

### 11.4 Engines

The adopter manifest is parsed **only by the Go CLI** (`internal/manifest`).
The Bash detector (`scripts/onboard-detect.sh`) gets no parser — deliberately;
a second hand-rolled YAML-schema implementation would be a second bug class
for a rollback path the Go engine hasn't needed since 2026-07-26. If the
Bash engine finds `.github/onboard.yml` it fails loud instead of silently
ignoring the file or mis-detecting the repo:

```
::error::<repo>/.github/onboard.yml: adopter manifest present — the Bash detector does not support manifests; dispatch with use_go_cli=true (sk-workflows detect)
```

| Operation | Go (default) | Bash (explicit rollback) |
|---|---|---|
| Detect, render, compare locks without manifest | Yes | Yes, parity fixtures cover shared profiles |
| Parse and validate `.github/onboard.yml` | Yes | Detection fails, drift returns `error` |
| Sweep preselection and target jobs | Same CLI artifact per run | Both use the Bash scripts |
| Scheduled audit or sweep | Go | Manual dispatch with `use_go_cli: false` only |

A manual dispatch without the toggle uses Go. The enumerator builds the CLI once
from the catalog checkout. The target jobs download it by artifact ID from the
same run. Standalone onboarding builds locally when no ID is supplied. Inspect
the sweep summary for drift errors before retrying. A failed comparison is
counted separately and fails the sweep. Local edits still prevent automatic updates.

Generated PR workflows use separate concurrency groups for regular CI and
Android builds. A new revision cancels the previous run of that workflow on
the same PR. The stable `ci / summary` requires all selected jobs. Existing
repositories receive it when their caller changes are merged. Owners choose
when to require it in branch protection.

Related: a repo with a root language marker *and* sub-directory Dockerfiles
but **no manifest** no longer silently mis-detects as an all-`generic`
monorepo (the fallback bug this feature also fixes). Instead it yields the
root component plus a `subdir_dockerfiles_unassigned` warning listing the
orphaned Dockerfiles and pointing at the manifest — honest instead of wrong.

**`path_unreadable`.** Detection walks the repo to find components and
Dockerfiles. If a directory cannot be read — a root-owned artifact tree left
behind on a self-hosted runner is the realistic case — everything below it is
missing from the profile. Detection does **not** abort: one unreadable
directory should not make onboarding impossible. It emits a `path_unreadable`
warning naming the path instead, because the alternative is worse: a component
silently absent from the profile renders no lint, test, scan or cleanup job,
and nothing says so. The warning appears in the onboarding PR body and the
run's step summary.

### 11.5 Lock and drift

`.github/onboard.lock.json` gains `inputs.manifest_sha256` (`sha256:<hex>`),
written only when a manifest exists. `drift-check` treats a changed,
added, or removed manifest as **`stale-lock`** (re-render required, not a
hand-edit) — the drift report's `Modified` column for that status lists
`.github/onboard.yml`.

A broken manifest shows up in one of two ways, and the difference matters
when reading a drift report:

- **Parse or validation failure** (unknown key, bad `platforms`, duplicate
  package name, …): the file is readable, so its SHA-256 is computed and
  compared — and it differs from the locked hash, because the last
  successful render used a different byte sequence. The target reports
  **`stale-lock`**, not `error`. The real message (`.github/onboard.yml:
  line N: …`) appears when the re-render is attempted, in `render_error`.
- **Read failure** (`EISDIR` because someone made `.github/onboard.yml` a
  directory, `EPERM`, an I/O error): there is nothing to hash, so drift
  cannot be evaluated at all — `sk-workflows drift` fails and the target is
  bucketed as **`error`**, never silently as `clean`. The same bucket
  covers the Bash engine meeting a manifest it cannot parse (§ 11.4), and
  any re-render that breaks in either engine — a missing gomplate, an
  unreadable scratch dir, a detector that exits non-zero.

### 11.6 GitOps consumers

`gitops[]` is an **inventory only** in v1 — nothing dispatches on it yet.
Each entry gets copied into the profile and the lock, and shown:

- In the onboarding PR body, under "Consumed by".
- In the `Consumers` column of `docs/onboarding-status.md`.

`mode: renovate` (the default, and the only value v1 accepts) means the
catalog does nothing active for the entry — rollout latency into that
consumer is governed entirely by the consumer repo's own Renovate preset.
`mode: push` is reserved for a future release-triggered dispatch and is
rejected today with "gitops mode push is not yet supported".

`scope` is expressed in **file globs, never image references** — it
documents which paths in the consumer repo reference this adopter's
images, not which image strings to match. This matters because of a rule
for GitOps repos that the manifest's `scope` relies on: **image references
in `bootstrap/templates/**/*.j2` must stay literal.** The moment a tag
becomes a template variable, Renovate's file-based managers stop matching
it, and the version has to move into a config file instead — a third copy
of the same value. Keep both the template and its rendered copy holding
the literal image reference so Renovate matches both.

### 11.7 Relation to Dockerfile annotations

The `# onboard:image=<name>` and `# onboard:release=<bool>` Dockerfile
comment annotations (see § Release-Eligibility per Dockerfile) are still
fully valid and unaffected by the manifest. Precedence when both are
present: **manifest wins**. The profile records which source produced the
image name via `image_name_source`: `manifest` > `override` (the
annotation) > `derived` (the `$REPO-<dir>` convention). Release eligibility
follows the same order — the annotation applies over the file-name
convention, and a manifest `release:` value overrides both. Deprecating the
annotations in favor of the manifest is a separate, future major-version
step; it is not part of this feature.

## 10. OpenTofu: Apply, Destroy, Zwischenfälle

Die Atome `tofu-apply.yml`, `tofu-destroy.yml` und `tofu-unlock.yml` verweisen
im Fehlerfall auf diesen Abschnitt.

### Der Riegel vor dem Apply

Es gibt **kein** GitHub-Environment mit Required Reviewer. Die Protection Rule
ist auf dem Team-Plan in privaten Repos nicht verfügbar — die API antwortet mit
`HTTP 422` und legt das Environment trotzdem an, mit leerer
`protection_rules`-Liste. Ein Tippfehler im Namen erzeugte damit ein Gate, das
keines ist.

Stattdessen ist die **Dispatch-Aktion** der Riegel:

1. Der PR läuft mit `tofu-plan` und `emit_plan: true`. Der Plan steht als
   Sticky-Kommentar am PR.
2. Ein Mensch liest ihn und entscheidet.
3. `tofu-apply` wird von Hand ausgelöst, mit der **Run-ID genau dieses Plans**.
   Das Atom prüft vier Dinge, bevor `tofu` startet — Stack, State-Identität,
   Katalog-Revision und Planalter — und OpenTofu prüft die fünfte selbst
   (`Saved plan is stale`, sobald sich der State bewegt hat).

### `errored.tfstate` liegt vor

**Was passiert ist:** Der Apply hat Ressourcen bereits verändert, konnte den
neuen State aber nicht ins Backend zurückschreiben. OpenTofu legt ihn als
letzte Rettung lokal ab. Die Datei wird vom Atom **nicht** gelöscht — sie kann
die einzige aktuelle State-Kopie sein.

**Nicht tun:** erneut applien. Der Backend-State beschreibt jetzt eine Realität,
die es nicht mehr gibt; ein zweiter Apply würde auf dieser falschen Grundlage
planen.

**Reihenfolge:**

1. Die Runner-Datei sichern, bevor irgendetwas anderes läuft.
2. Das State-Backup-Artefakt des Laufs herunterladen (`tofu-state-backup-<run-id>`).
   Es ist Chiffrat und mit `TF_ENCRYPTION` lesbar.
3. Entscheiden, welcher der beiden Stände aktueller ist — `errored.tfstate`
   trägt in aller Regel die höhere `serial`.
4. Den richtigen Stand gezielt ins Backend zurückspielen.
5. Erst danach neu planen und den Plan lesen, bevor wieder appliet wird.

### State-Lock gelöst

**Vor** jedem `tofu-unlock`:

1. Die Lock-Meldung nennt den Halter — Lauf, Zeitpunkt, Operation. Diesen Lauf
   in der Actions-Oberfläche aufsuchen.
2. Prüfen, ob er wirklich tot ist. Ein laufender Job, der gerade appliet, ist
   der Fall, gegen den das Locking existiert.
3. Erst dann `tofu-unlock` auslösen, mit der Lock-ID aus der Meldung — sie
   gehört auch in die Bestätigung, damit niemand blind einen fremden Lock löst.

Wurde versehentlich ein aktiver Lock gelöst, schreiben womöglich zwei Prozesse
denselben State. Dann gilt der Ablauf aus dem vorigen Abschnitt: nichts
weiterlaufen lassen, Backup ziehen, Stände vergleichen.

### Migration eines unverschlüsselten States

Die Atome erzwingen die Verschlüsselung (`enforced = true`). Trifft das auf
einen bestehenden Klartext-State, lautet der Fehler wörtlich:

```
failed to write backup file: encountered unencrypted payload
without unencrypted method configured
```

Dafür — und nur dafür — gibt es `allow_unencrypted_fallback: 'true'` in
`actions/tofu-stack-exec`. **Genau einen Lauf lang.** Danach abschalten: der
Schalter hebt den Schutz auf, ohne dass irgendetwas rot wird. Der Lauf mit
Fallback schreibt den State verschlüsselt zurück; ab dem nächsten Lauf greift
`enforced` wieder.

### Backend-Wahl

Zwei Fragen entscheiden: **sperrt es**, und **gibt es einen
Wiederherstellungspunkt**. Ein Backend, das beides nicht kann, frisst früher
oder später eine State-Datei — zwei Schreiber (CI und Laptop) ohne Sperre,
ohne Weg zurück.

| Backend | Locking | Wiederherstellung | Urteil |
|---|---|---|---|
| **`pg`** (CloudNativePG) | Advisory Locks, nativ | `barmanObjectStore`: WAL-Archiving + PITR | **erste Wahl** |
| Hetzner Object Storage | `use_lockfile` — ungeprüft | Bucket-Versionierung dokumentiert | brauchbar, Lock-Frage offen |
| Garage | **nein** | **nein** | ungeeignet |

#### `pg` — was der Adopter mitbringen muss

- Der `conn_str` kommt als **Secret** `backend_conn_str` (→ `PG_CONN_STR`),
  **niemals** über `backend_config`: das ist ein Input und stünde im Klartext
  in der Workflow-Datei. Ein `conn_str` enthält das Passwort.
- In der `versions.tf` genügt `backend "pg" {}` — die Verbindung kommt aus der
  Umgebung.
- `backend_type: pg` an `tofu-apply`/`tofu-destroy` setzen. Sonst warnen sie
  über einen fehlenden `state_bucket`, was hier grundlos wäre.
- **Das Atom sichert bei `pg` nichts selbst.** Der Wiederherstellungspfad ist
  das Backup der Datenbank. Bei CNPG heißt das `barmanObjectStore` mit
  Retention — kontinuierlich und mit Point-in-Time-Recovery, also einem
  Artefakt pro Lauf überlegen. Ohne dieses Backup gibt es keinen Weg zurück.
- **Die Datenbank muss vom Runner erreichbar sein.** Läuft sie im selben
  Cluster wie die self-hosted Runner, fallen bei dessen Ausfall Runner und
  State-Zugriff gemeinsam aus — wiederherstellbar aus dem Backup, aber eine
  Abhängigkeit, die man kennen sollte.
- **Nicht in den Cluster legen, den der State beschreibt.** Das ist die
  Zirkularität aus Decision 0002: geht der Cluster kaputt, braucht man den
  State, um ihn wiederherzustellen — und kommt nicht an ihn heran.

#### S3-kompatibel

- **Locking.** Ohne DynamoDB braucht es `use_lockfile = true`
  (OpenTofu ≥ 1.10), das auf Conditional Writes beruht. Ob das Backend sie
  unterstützt, gehört **vor** der Adoption mit zwei konkurrierenden Prozessen
  getestet.
- **Versionierung.** Ohne sie ist das Artefakt-Backup des Atoms der einzige
  Wiederherstellungspunkt. `state_bucket` und `state_key` deshalb setzen.

## 12. OSM-Ausschnitt als OCI-Artefakt

Das Atom `osm-extract.yml` schneidet aus einem datierten OSM-Stand (Geofabrik-URL oder PBF im aufrufenden Repo) einen Bbox-Ausschnitt und veröffentlicht ihn als privates OCI-Artefakt `ghcr.io/<owner>/<artifact_name>:<YYMMDD>`. Vertrag: [`contracts.md`](contracts.md#osm-extractyml). Der Cron steht im Aufrufer (wie bei `cleanup-images`).

### Runner

**Abweichung von der Konvention:** Standard ist `["ubuntu-latest"]`, nicht der self-hosted Pool. `osmium extract` braucht 1,2 bis 2,1 GiB, unabhängig von der Eingabegröße (gemessen 2026-12-05: auch bei einer 673-KB-Quelle 2,1 GiB mit `complete_ways`, 1,2 GiB mit `simple`; OOM bei 1,5 GiB und weniger, läuft bei 2 GiB). Die Container dieses Atoms laufen auf den self-hosted Pods im dind-Sidecar mit 768 MiB und werden dort OOM-gekillt (Exit 137; das Atom meldet dann „needs about 2 GiB“). Der Eintrag `runs_on` bleibt überschreibbar, etwa für einen self-hosted Pool mit größerem Sidecar.

Das Arbeitsverzeichnis liegt unter `$RUNNER_TEMP` und wird am Ende entfernt. Auf einem self-hosted Runner ist nur `_work` auch im dind-Container sichtbar; Bind-Mounts aus `/tmp` wären dort leer.

### Voraussetzungen

- Aufrufer: `secrets: inherit` und `permissions: { contents: read, packages: write }`. Das Paket legt das aufrufende Repo mit seinem `GITHUB_TOKEN` beim ersten Push selbst an; dafür ist keine Freigabe nötig.
- Die Sichtbarkeitsprüfung fragt `/orgs/<owner>/packages/…` ab und unterstützt damit nur Pakete von Organisationen; für ein Repo in einem User-Account bricht das Atom bei einem privaten Repo ab („could not read package visibility").
- Download: die Quelle wird vorab per HEAD geprüft (404 scheitert sofort), `curl` läuft ohne URL-Globbing, die md5-Datei ist auf 4 KiB und 60 s begrenzt. Ohne `source_sha256` prüft das Atom nur die md5 desselben Servers und sagt das als Hinweis; für einen unabhängigen Pin `source_sha256` setzen. Die osmium-Container laufen ohne Netz, ohne Capabilities und ohne Rechte-Erweiterung.
- Das öffentliche Osmium-Image `ghcr.io/serverkraken/openstreetmap-overpass` lässt sich ohne Anmeldung laden. ORAS kommt standardmäßig aus dem [geprüften Wolfi-Paket](#oras-prüfen-und-aktualisieren).
- Das neue Paket erbt die Sichtbarkeit des Repos, das über die Annotation `org.opencontainers.image.source` verknüpft wird. Ist das Repo privat, ist das Paket privat; das Atom bricht ab, wenn das nicht stimmt. Ein weiteres Repo, das das Artefakt lesen soll (z. B. ein Aufrufer in einem anderen Repo), braucht Lesezugriff in den Package-Settings des Pakets (Actions-Zugriff **read**); das richtet ein Mensch nach dem ersten Push ein und nur, wenn er fehlt.

### Datum und Tag

- Der Tag ist `YYMMDD`. Ohne `data_date` gilt der Jahresstand `YY0101` des laufenden Jahres (UTC).
- Geofabrik hält Jahresstände `YY0101` dauerhaft (seit 2014), Monatsersten rund drei Monate und Tagesstände rund eine Woche; `.md5`-Dateien gibt es erst ab 2026. Ein abgelaufener Stand endet mit „source not found“ und dem Hinweis auf die Jahresstände. Am 1. Januar selbst liegt der neue Jahresstand noch nicht bereit: den Cron nicht auf die ersten Januartage legen.
- Gleiche Eingaben ergeben denselben Digest (Annotationen ohne Lauf-ID, Commit, Uhrzeit und Image-Digest; der Ausschnitt ist auf amd64 und arm64 bitgleich). Ein wiederholter Lauf pusht dieselben Bytes; der Tag bleibt, wo er ist.
- `source_sha256` pinnt die Quelle (Download wie Repo-Datei); ohne sie prüft das Atom einen Download nur gegen `<url>.md5`, falls es eine gibt.

### Aufbewahrung

Das Artefakt-Paket gehört **nicht** in den `cleanup-images`-Aufruf des Repos: Verbraucher pinnen den Digest, und ein gelöschter Stand ließe diesen Pin ins Leere laufen.

## 13. mise-Tasks in der PR-CI

Das Atom `mise-run.yml` führt beliebige mise-Tasks des aufrufenden Repos nacheinander aus, damit Drift- und Bruch-Prüfungen (`lint:codegen`, `lint:vertrag`, `lint:vertragsbruch`, `lint:pins`, `sdk:check`) in der PR-CI blockieren statt nur lokal. Vertrag: [`contracts.md`](contracts.md#mise-runyml).

### Vom Onboarding gerenderter Job `mise-ci`

Das Onboarding rendert einen Job `mise-ci` (`tasks: '["ci"]'`, sonst die Standardwerte des Atoms) in die `ci.yml`, wenn alle vier Bedingungen gelten. Setzt das Manifest `ci.mise_task` (§ 11.2), ruft der Job diese Task, Bedingung 4 entfällt, Bedingung 3 bleibt, und die Bedingungen 1 und 2 werden zur Warnung `declared_task_missing` statt zur Voraussetzung:

1. Im Wurzelverzeichnis liegt eine reguläre Datei `mise.toml`.
2. Es gibt eine mise-Task `ci`: eine reguläre Datei `mise-tasks/ci` (genau dieser Name, ohne Endung) oder in `mise.toml` eine Zeile `[tasks.ci]` bzw. `[tasks."ci"]`.
3. Das Profil ist kein GitOps-Profil.
4. Keine Komponente hat ein gerendertes Lint- oder Test-Atom (mit `ci`-Block nur die in `ci.atoms` freigegebenen; derselbe Fall wie die Warnung `no_lint_test_atom`: die `ci.yml` bestünde sonst nur aus `secscan`). Atome gibt es für `go`, `python`, `rust`, `helm` und `flutter`; jede andere `primary_language` hat keines, neben `generic` zählt also auch `node`. Ein Profil ohne Komponenten erfüllt das ebenfalls.

Ohne `ci.mise_task` bekommen Repos mit gerenderten Lint-/Test-Atomen den Job nicht: Dort laufen `lint-*` und `test-*`, und `mise run ci` würde dieselben Prüfungen ein zweites Mal ausführen. Die Erkennung ist bewusst grob (kein TOML-Parser, in beiden Engines gleich); Symlinks zählen nicht, ebenso wenig `mise-tasks/ci.sh`, `.mise.toml` oder Tasks aus eingebundenen Dateien. Freigaben und eine eigene Task steuert der `ci`-Block in `.github/onboard.yml`, siehe § 11.2.

Bekannte Grenzen des Zeilenmusters: Die Tabellenform `[tasks]` mit einer Zeile `ci = "…"` darunter wird nicht erkannt. Eine Kopfzeile mit Kommentar dahinter (`[tasks.ci] # …`) oder mit führendem Leerraum wird nicht erkannt. Steht `[tasks.ci]` allein auf einer Zeile innerhalb eines mehrzeiligen Strings, wird das Signal fälschlich gesetzt. Abhilfe in allen drei Fällen: die Task als Datei `mise-tasks/ci` anlegen.

Risiken im Betrieb:

- Ruft ein Adopter `mise-run.yml` mit der Task `ci` schon in einer eigenen Workflow-Datei auf, läuft `mise run ci` zweimal; die Concurrency-Gruppe des Atoms hängt am Workflow-Namen und fängt das nicht ab.
- Der self-hosted Runner muss alles installieren können, was die `mise.toml` des Adopters verlangt.

Bei einem bestehenden Adopter mit sauberem Lock meldet der Drift-Check `stale-lock`, und der Sweep öffnet einen Re-Onboarding-PR mit dem neuen Job. Adopter im Status `modified` bleiben unangetastet und brauchen ein von Hand ausgelöstes Re-Onboarding.

### Aufruf

```yaml
jobs:
  mise-stufe2:
    permissions:
      contents: read
    uses: serverkraken/reusable-workflows/.github/workflows/mise-run.yml@v5
    with:
      tasks: '["lint:codegen","lint:vertrag","lint:vertragsbruch","lint:pins","sdk:check"]'
```

### Verhalten

- Ablauf: Eingaben prüfen, Checkout (`persist-credentials: false`, `fetch_depth` Standard 0, damit `origin/main` für Vergleiche da ist), gepinntes mise (`jdx/mise-action` per SHA, mise-Version als `MISE_VERSION` mit Renovate-Marker, kein Action-Cache), `mise trust --all`, `mise install`, dann die Tasks in der angegebenen Reihenfolge. Der erste Fehlschlag macht den Job rot; die übrigen Tasks laufen nicht und stehen in der Summary als `skipped`.
- Die Summary zeigt je Task den Status und die letzten Zeilen der Ausgabe; die Ausgaben `failure_reason` und `failed_task` nennen den Grund.
- Eine leere Liste oder ein Name außerhalb von `^[A-Za-z0-9:_][A-Za-z0-9:_-]*$` ist ein Fehler vor jedem Checkout. Die Namen werden nie in den Skripttext interpoliert, sondern über `env:` gelesen und mit `jq` zerlegt.
- Rechte: `permissions: {}` auf Workflow-Ebene, im Job nur `contents: read`; keine Secrets. Der `github.token` (nur `contents: read`) geht als `MISE_GITHUB_TOKEN` nur an `mise install` (Rate-Limit der GitHub-API beim Laden der Werkzeuge), nicht an die Tasks. Während `mise install` ist er in der Umgebung und damit auch für alles erreichbar, was mise dort aus der `mise.toml` des Aufrufers ausführt (Hooks, `_.source`, Plugins).
- Zustand: `MISE_DATA_DIR`, `MISE_CACHE_DIR` und `MISE_STATE_DIR` liegen unter `$RUNNER_TEMP/mise` und werden am Ende entfernt; auf persistenten self-hosted Runnern bleibt nichts für den nächsten Lauf liegen.
- Die Tasks lesen kein stdin (`</dev/null`), und die Namen werden vorab eingelesen; `passed_count` nennt die Zahl bestandener Tasks, damit ein Aufrufer prüfen kann, dass keiner übersprungen wurde.
- Das Atom führt Code des aufrufenden Repos aus (seine Tasks, seine mise-Konfiguration). Es gehört deshalb in Workflows, die nur Repo-eigene oder geprüfte Branches bauen; Fork-PRs bekommen ohnehin nur ein lesendes Token ohne Secrets.
- Runner-Standard ist der self-hosted Pool `["self-hosted","Linux","X64"]` (wie `lint-go`/`test-go`); überschreibbar über `runs_on`.

## 14. npm-Pakete nach GitHub Packages

Das Atom `npm-publish.yml` baut ein npm-Paket des aufrufenden Repos und veröffentlicht es **nur** nach GitHub Packages der Org (`https://npm.pkg.github.com`). Es veröffentlicht nie nach npmjs.org. Vertrag: [`contracts.md`](contracts.md#npm-publishyml).

### Aufruf

```yaml
jobs:
  npm:
    needs: release          # Aufruf des Atoms semantic-release
    if: needs.release.outputs.release_created == 'true'
    permissions:
      contents: read
      packages: write
    uses: serverkraken/reusable-workflows/.github/workflows/npm-publish.yml@v5
    with:
      working_directory: sdk/typescript
      node_version: '22'
      expected_version: ${{ needs.release.outputs.tag_name }}   # mit oder ohne v
```

Zum Trockenlauf (`dry_run: true`) gelten dieselben Rechte; der Lauf packt nur und listet die Dateien des Tarballs in der Zusammenfassung.

### Verhalten

- Zwei Jobs. `build` (`contents: read`): Eingaben prüfen (vor jedem Checkout), Checkout (`persist-credentials: false`), `actions/setup-node` ohne Cache und ohne `registry-url`, `npm ci --ignore-scripts`, `npm run <build_script>` (Code des Aufrufers), Prüfung des Veröffentlichungsziels, `npm pack --ignore-scripts`; Tarball und SHA-256 gehen als Artefakt (1 Tag) weiter. `publish` (`packages: write`, nur ohne `dry_run`): **checkt nichts aus** und führt keinen Code des Aufrufers aus; es lädt das Artefakt, gleicht Name und SHA-256 mit dem Build-Job ab (`artifact_mismatch`), prüft das Manifest AUS dem Tarball (`package/package.json`: Scope, Version, `repository`, `publishConfig`) und die wirksame npm-Konfiguration erneut und ruft `npm publish <Tarball> --ignore-scripts` auf. Veröffentlicht wird derselbe Tarball, dessen Dateiliste die Zusammenfassung zeigt.
- **Nichts wird öffentlich.** Rot (und nichts hochgeladen) wird der Lauf bei: `registry` ungleich `https://npm.pkg.github.com` (`invalid_registry`, vor dem Checkout), `publishConfig.access` oder wirksamem `access` ungleich `restricted` (`public_access`), einer Registry in `publishConfig` (`public_registry`) oder in der wirksamen npm-Konfiguration (`.npmrc` des Projekts, Umgebung; `registry_override`), einem Paketnamen ohne Scope oder mit fremdem Scope (`package_invalid`) und einem `repository` in `package.json`, das nicht das aufrufende Repo ist (`repository_mismatch`; so bleibt das Paket an das Repo gebunden und erbt dessen Sichtbarkeit). Geprüft wird nach dem Build (der Build ist Code des Aufrufers) und im Job `publish` erneut am Tarball.
- Die Version in `package.json` muss `expected_version` entsprechen (`version_mismatch`). Eine bereits veröffentlichte Version lehnt die Registry ab (`publish_failed`); es gibt kein Überschreiben.
- Rechte: `permissions: {}` auf Workflow-Ebene, Job `build` nur `contents: read`, Job `publish` nur `packages: write`; keine Secrets. GitHub prüft die Rechte des Aufrufers für die ganze Datei, der Aufrufer gewährt beide (auch bei `dry_run`). Das Schreibrecht und der `github.token` existieren nur im Job `publish`, neben dem weder Aufruferecode noch ein Checkout liegt; dort steht das Token nur im Schritt `Publish` in der Umgebung, als `NODE_AUTH_TOKEN`. Die Benutzer-`.npmrc` unter `$RUNNER_TEMP` enthält den Platzhalter `${NODE_AUTH_TOKEN}` statt des Tokens und bindet ihn an den Host `npm.pkg.github.com`.
- Zustand: Benutzer- und globale npm-Konfiguration sind leere Dateien unter `$RUNNER_TEMP/npm-publish`, der npm-Cache liegt dort ebenfalls, alles wird am Ende entfernt. Eine `~/.npmrc` des Runners ist für Build und Skripte des Aufrufers nicht sichtbar, und nichts bleibt für den nächsten Lauf liegen.
- Abhängigkeiten kommen aus der Standard-Registry; ein Paket, das Abhängigkeiten aus GitHub Packages braucht, ist hier nicht vorgesehen (das Token existiert im Build-Job nicht).
- Das Atom führt Code des aufrufenden Repos aus (sein Build-Skript). Es gehört in Workflows, die nur Repo-eigene oder geprüfte Stände bauen, typisch nach einem Release.

## 15. Python-Wheel als Release-Asset

Das Atom `python-wheel.yml` baut ein Python-Paket des aufrufenden Repos mit `uv build --wheel` und hängt das Wheel als Asset an ein **bestehendes** GitHub-Release. Es gibt kein PyPI: das Wheel erscheint nur am Release des (privaten) Repos und erbt dessen Sichtbarkeit. Vertrag: [`contracts.md`](contracts.md#python-wheelyml).

### Aufruf

```yaml
jobs:
  wheel:
    needs: release          # Aufruf des Atoms semantic-release
    if: needs.release.outputs.release_created == 'true'
    permissions:
      contents: write       # nur der Job `upload` des Atoms nutzt es
    uses: serverkraken/reusable-workflows/.github/workflows/python-wheel.yml@v5
    with:
      working_directory: sdk/python
      tag_name: ${{ needs.release.outputs.tag_name }}
```

Ohne `tag_name` baut und prüft der Lauf nur (für die PR-CI); mit `dry_run: true` auch mit `tag_name`.

### Verhalten

- Zwei Jobs. `build` hat nur `contents: read`, führt den Build-Backend-Code des Aufrufers aus und hat kein Token in der Umgebung. `upload` hat `contents: write`, checkt nichts aus und führt keinen Code des Aufrufers aus; er lädt das Wheel als Workflow-Artefakt (1 Tag Aufbewahrung), prüft Name und SHA-256 gegen die Angaben des Build-Jobs und lädt es hoch. Wegen der Prüfung der Rechte durch GitHub muss der Aufrufer `contents: write` auch bei `dry_run` gewähren; der Schreibzugriff existiert trotzdem nur im Job `upload`.
- Ablauf `build`: Eingaben prüfen (vor dem Checkout), Checkout (`persist-credentials: false`), `astral-sh/setup-uv` (gleicher Pin wie `setup-python-deps`, ohne Action-Cache), `uv build --wheel`. Es muss genau ein `.whl` entstehen, dessen Dateiname (PEP 427) die Version von `tag_name` trägt (`version_mismatch`). Nur stabile Versionen `X.Y.Z`: ein Wheel trägt die PEP-440-Form, nicht die SemVer-Form eines Prerelease-Tags.
- `tag_name` ist der **exakte** Name des bestehenden Release-Tags (`v1.0.0`) und wird wörtlich für Release-Suche und Upload benutzt; es wird nichts geraten (`1.0.0` findet kein Release `v1.0.0`, `release_missing`). Der Versionsvergleich mit dem Wheel-Dateinamen lässt ein führendes `v` weg.
- Der Upload läuft **ohne `--clobber`**: ein Asset wird nie überschrieben. Existiert ein Asset gleichen Namens mit **gleichem sha256** (Feld `digest` der Release-API), ist das eine Wiederholung nach einem frühen Fehlschlag: der Lauf ist ein grüner No-op mit Hinweis (`uploaded=true`, nichts hochgeladen). Anderer oder unbekannter Digest, ein fehlgeschlagener Upload und ein fehlendes Asset in der Rückprobe sind `upload_failed`; ohne Release ist es `release_missing`.
- Zustand: uv-Cache, Python-Installationen und Werkzeuge liegen unter `$RUNNER_TEMP/python-wheel` und werden am Ende entfernt; `UV_LINK_MODE=copy` umgeht den reflink-Fehler von uv auf dem arm64-Pool.

## 16. Go-Untermodule taggen (`submodule_tag_prefixes`)

Ein Go-Modul in einem Unterverzeichnis (etwa `sdk/go` mit eigener `go.mod`) wird von Go nur über ein Tag `<verzeichnis>/vX.Y.Z` gefunden, das auf den Commit mit `<verzeichnis>/go.mod` zeigt. Das Atom `semantic-release.yml` setzt dieses Tag nach einem erzeugten Release auf denselben Commit wie das Release-Tag. Vertrag: [`contracts.md`](contracts.md#semantic-releaseyml).

### Aufruf

```yaml
jobs:
  release:
    uses: serverkraken/reusable-workflows/.github/workflows/semantic-release.yml@v5
    secrets: inherit
    with:
      submodule_tag_prefixes: '["sdk/go"]'
```

Die Ausgabe `submodule_tags` nennt die gesetzten Tags (`["sdk/go/v1.0.0"]`).

### Verhalten

- Die Liste wird **vor** dem Release geprüft (Muster `^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$`, kein `..`, keine Duplikate, höchstens 10); eine fehlerhafte Eingabe fällt so nicht erst nach Release und Tag auf.
- Das Ziel ist der Release-Commit, ermittelt aus dem Release-Tag (nicht der ausgecheckte HEAD), wie beim Float-Schritt. Der Schritt läuft nach dem Float-Schritt und stört `v1`/`v1.0` nicht.
- Die Prüfung läuft **zweimal**: im Schritt `Pre-check Go submodules` gegen den ausgecheckten HEAD **vor** release-please (ohne gültiges Untermodul entsteht kein Release und kein Float-Tag; Folge: eine verletzte Regel macht jeden Lauf auf dem Default-Branch rot, bis sie behoben ist) und nach dem Release gegen den Release-Commit (zwischen Laufbeginn und Release kann ein weiterer Commit landen). Beide Schritte tragen denselben Text der Funktion `check_prefix` (ein bats-Test prüft die Gleichheit).
- Geprüft wird je Präfix: `<präfix>/go.mod` existiert als normale Datei, enthält kein `replace` (Go wertet `replace` nur im Hauptmodul aus; im Untermodul verriete es einen lokalen Pfad) und seine `module`-Zeile endet auf `/<präfix>`, ab Major 2 auf `/<präfix>/vN` (N aus `tag_name`; vor dem Release, ohne Tag, ist `/vN` mit N ≥ 2 erlaubt). Sonst findet Go das Tag nicht. Erst werden **alle** Präfixe geprüft, dann getaggt (kein halbes Ergebnis).
- Die Tags sind Versionen und werden nie verschoben (kein `--force`): ein vorhandenes Tag auf demselben Commit ist ein No-op, auf einem anderen Commit ein Fehler. Nach dem Push folgt eine Rückprobe wie beim Float-Schritt. Prerelease-Tags (`v1.0.0-rc.1`) werden mitgetaggt.
- Das Tag wird mit dem vorhandenen App-Token des Atoms gepusht; es braucht keine weiteren Secrets oder Rechte.
- Mit `dry_run: true` laufen nur die `go.mod`-Prüfungen (gegen den ausgecheckten HEAD); es entsteht kein Tag.
- **Grenze:** Scheitert der Schritt nach dem Release (etwa beim Push), überspringt ein erneuter Lauf desselben Commits ihn, weil `release_created` dann `false` ist. Die Fehlermeldung nennt die Befehle zum Nachholen von Hand (`git tag <präfix>/vX.Y.Z <commit> && git push origin refs/tags/<präfix>/vX.Y.Z`).
- Verbraucher brauchen für ein privates Repo `GOPRIVATE=github.com/<org>/*` und Zugriff auf das Repo.

## 17. Arena-Pakete (`package.yml`)

Das Atom `package.yml` baut aus einem Spiel-Repo das Spiel- und das Adapter-Image, veröffentlicht `package.yaml` als OCI-Artefakt und signiert alle drei Digests selbst. Vertrag: [`contracts.md`](contracts.md#packageyml). Es erscheint mit dem Katalog-Major **v5**; v4-Aufrufer bleiben unberührt. Der Aufrufer entsteht beim Onboarding aus `workflows.package`.

### Aufrufer

Die Vorlage `package.yml.tmpl` rendert `on: push: tags: ['v*.*.*']` und einen Job `package`:

- **keyless** (öffentliches Repo): Rechte `contents: read`, `packages: write`, `pull-requests: write`, `id-token: write`; `secrets: inherit`.
- **key** (privates Repo): dieselben Rechte **ohne** `id-token`; die drei Secrets stehen einzeln (`release_please_app_client_id`, `release_please_app_private_key`, `sops_age_key: ${{ secrets.SOPS_AGE_KEY }}`). Ein privater Aufrufer, der `id-token` nicht gewähren darf, würde sonst mit `startup_failure` enden.

**Voller Tag, nie SHA, nie Major-Tag.** Die Zeile heißt `…/package.yml@vX.Y.Z`, nie `@v5`, nie ein SHA oder Branch: Das SAN der keyless-Signatur trägt diesen Ref (Kern-ADR-0123), ein anderer Ref bricht die Prüfkette der Abnehmer. Der Drift-Vergleich ignoriert in dieser einen Zeile nur den Tag und erkennt ausschließlich `…package.yml@vX.Y.Z` am Zeilenende. Ein angehängter Kommentar (etwa `# v5.1.0`) macht die Zeile zu `modified`, also zu einer lauten Meldung.

**Renovate (Voraussetzung):** Renovate hebt die Zeile auf den nächsten vollen Tag, ohne Automerge. Dafür braucht das Org-Preset eine Regel für `serverkraken/reusable-workflows` in `.github/workflows/package.yml` mit `pinDigests: false` und `automerge: false`. Ohne sie pinnt Renovate die Zeile auf `@<sha> # vX.Y.Z`, und das SAN bräche. Die Regel steht **nach** der Automerge-Regel für `github-actions`, damit sie gewinnt.

### Secrets

| Secret | Wo | Zweck |
|--------|----|-------|
| `RELEASE_PLEASE_APP_CLIENT_ID`, `RELEASE_PLEASE_APP_PRIVATE_KEY` | Aufrufer-Repo; keyless-Vorlage über `secrets: inherit`, key-Vorlage einzeln weitergegeben | App-Token für den Katalog-Checkout |
| `SOPS_AGE_KEY` | nur Repos mit `signing: key` | age-Schlüssel, der `key_file` entschlüsselt |
| `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN` | optional, nur keyless-Vorlage (über `secrets: inherit`) | an `docker-build.yml` durchgereicht; die key-Vorlage gibt nur die drei Secrets `release_please_app_client_id`, `release_please_app_private_key` und `sops_age_key` weiter |

`key_file` (Standard `.cosign/cosign.key.sops`) ist eine SOPS-JSON-Datei mit dem cosign-Schlüssel als Binärinhalt, mit age verschlüsselt, ohne cosign-Passwort. Der Schlüssel liegt nur im Speicher: `sign-key` entschlüsselt ihn in eine Shell-Variable (`COSIGN_PRIVATE_KEY`), cosign liest ihn über `env://`, danach wird sie gelöscht. Es entsteht nie eine Schlüsseldatei. `plan` prüft vor jedem Build, dass `SOPS_AGE_KEY` gesetzt ist und `key_file` existiert, damit kein unsigniertes Paket bleibt. Außerdem prüft `plan` in privaten Repos vor jedem Build, dass keines der Pakete `game`, `adapter`, `package` öffentlich ist; wurde ein öffentliches Repo privat, muss ein Mensch die alten Pakete zuerst auf privat stellen. Der Dateiname darf nur `A-Za-z0-9._/-` enthalten.

### Runner

Standard ist der self-hosted Pool (`["self-hosted","Linux","low-performance"]` für die Jobs, `X64`/`performance` und `ARM64` für die Builds), überschreibbar über `runs_on*`. Die Runner-Gruppe `Default` gilt heute für alle Repos der Org und erlaubt öffentliche Repos (gelesen 2026-12-06). Ein neues Paket-Repo braucht daher keine eigene Freigabe; ändert sich die Gruppe, vorher prüfen.

### Ruleset `release-tags`

Beim Onboarding legt die Go-Engine in Repos mit `workflows.package` das Ruleset `release-tags` an (Muster `refs/tags/v*.*.*`, Regeln `deletion`, `update`, `non_fast_forward`, keine Umgehung). Ein Release-Tag ist damit unbeweglich und nicht löschbar; ein verschobener Tag würde ein Paket tragen, dessen Signatur den alten Commit nennt. Im Katalog selbst setzt der Projektverantwortliche es von Hand (`jq '.tag_ruleset | del(._doc)' catalog/onboard-defaults.json | gh api -X POST repos/serverkraken/reusable-workflows/rulesets --input -`), bevor Release B erscheint. Bewegliche Tags wie `v5` passen nicht auf das Muster. Verweigert die Org-Plan-Stufe Rulesets in privaten Repos (HTTP 403), meldet das Onboarding es als Warnung und scheitert nicht. In öffentlichen Repos bricht ein 403 das Onboarding ab: dort hängt die Unbeweglichkeit der Tags hinter der keyless-Signatur am Ruleset.

### Kein Cleanup

Paket-Repos bekommen kein `cleanup.yml`. Die Images sind per Digest gepinnt, und ein gelöschtes Signatur-Bundle fehlt endgültig (`NoBundle`). Entsprechend gilt für Paket-Images, Referrer und Fallback-Tags `sha256-<hex>`: nie von Hand löschen. `cleanup-images.yml` behält Fallback-Tags, solange ihr Subjekt existiert, und entfernt nie unmarkierte Referrer.

### Zusammenfassung ist maßgeblich

Die Step Summary nennt die drei Pins (Paket, Spiel, Adapter) und einen `PackageVersion`-Schnipsel samt `workloadKind` aus dem Manifest. Nur diese Pins gelten: Ein Wiederholungslauf desselben Tags erzeugt einen **neuen** Paket-Digest. `latest` der Paket-Images zeigt zwischen Bauen und Signieren kurz auf ein noch unsigniertes Image; Abnehmer pinnen per Digest, nie per `latest`. Bei `keyless` steht eine Warnung, wenn das Paket `serverkraken-public` nicht besteht (kein `push`, Ref kein Tag `vX.Y.Z`, Eingabe `tag` weicht ab, Katalog-Ref kein voller Tag); der Schnipsel lässt `trustPolicy` dann weg.

### Skripte vom Commit des aufgerufenen Workflows

Alle Jobs checken `scripts/package-*.sh` am Commit des aufgerufenen `package.yml` aus (`catalog_sha`, bestimmt im Schritt `catalog-ref` des Jobs `guard`), nie an einem beweglichen Tag. Ein leerer oder fremder Wert bricht ab, einen Rückfall gibt es nicht. Jedes Skript verlangt `PACKAGE_API=1` (setzt das Atom); Workflow und Skripte desselben Commits passen so immer zusammen, und eine unpassende Schnittstelle bricht laut.

### Betriebshinweis: Concurrency

Die Gruppe verwendet den effektiven Image-Präfix (standardmäßig das Repository) und den Tag aus der Eingabe oder aus `github.ref_name`. So landen ein Tag-Push und ein manueller Lauf für denselben Tag und Präfix in derselben Warteschlange. Die Einstellung `queue: max` erhält weitere wartende Aufträge bis zur Kapazitätsgrenze. Laufende Veröffentlichungen bleiben geschützt.

## ORAS prüfen und aktualisieren

`package.yml` und `osm-extract.yml` verwenden bei leerem `oras_image` die
statische Linux-CLI aus dem [Wolfi-Paket](https://github.com/wolfi-dev/os/blob/main/oras.yaml).
`actions/install-oras` prüft das Paket vor dem Entpacken anhand der im
Katalog festgelegten SHA-256 und extrahiert nur `usr/bin/oras`. Dazu muss
`packages.wolfi.dev` erreichbar sein. Fehlt der Pin oder weichen die Bytes
ab, scheitert der Job. Ein explizites `oras_image` in der Form
`name:tag@sha256:<digest>` behält den Containerbetrieb bei. Wer diese
Option nutzt, prüft das eigene Image einschließlich seiner Systempakete.

1. Bei Renovate-Updates den Upstream-Commit mit dem Wolfi-Rezept vergleichen.
   Paketrevision und Version in `actions/install-oras/action.yml` prüfen.
2. Für `x86_64` und `aarch64` die Signatur des Wolfi-Paketindex gegen den
   vertrauenswürdigen Wolfi-Schlüssel und die jeweilige APK gegen den Index
   prüfen. Beide SHA-256-Werte in `scripts/tool-downloads.sha256` aktualisieren.
3. Je Architektur die ausführbare Datei mit `go version -m` kontrollieren
   und alleine in einem Verzeichnis mit `trivy rootfs --scanners vuln
   --severity HIGH,CRITICAL --exit-code 1 <Verzeichnis>` prüfen. Im Bericht
   muss das Go-Binary erkannt sein. Anschließend die Integrationsläufe für
   Paket-Signaturen und beide OSM-Architekturen prüfen.

## Trivy verification and reports

For a default version update, check the upstream GitHub release metadata for
`trivy_<version>_Linux-64bit.tar.gz` and `trivy_<version>_Linux-ARM64.tar.gz`.
Review both SHA-256 values and update the versioned pair in
`actions/install-trivy/action.yml` with the Renovate change. An override must
have a matching release asset with a GitHub SHA-256 digest. Missing metadata
or a mismatch stops installation before extraction.

Filesystem and image jobs run one JSON scan per target and use `trivy convert`
for SARIF. Ignore patterns are separate arguments. The JSON report drives
the findings gate. A conversion or merge error fails the job even when
findings are advisory. Both operations log elapsed time separately.

## Catalog release gate

Every PR revision runs Validate, the CLI's lint, unit and coverage checks,
engine parity, filesystem and secret checks. On drafts the fast results use
separate names. The required self-ci and integration summaries appear when
the PR becomes ready, including without another commit. Returning to draft
cancels the older run. A check skipped outside the selected scope fails
the summary.

On a ready PR the only metadata shortcut requires the full tree diff against
the base, exactly two modified regular files, a valid single-package version
increment and a matching new changelog heading with the prior content intact.
An unknown base or an additional change runs the full regression. The actor
and branch name never grant this shortcut.

Every push to main runs all three workflows. The last completion can release
only when the API confirms three successful push workflows from the same
repository for the current main SHA. The catalog release workflow ignores PR
artifacts and reads only trusted main code. For ordinary changes it maintains
the release PR. For a release metadata commit it creates the versioned release,
checks out the tag, verifies its target against the tested SHA, builds and
uploads the CLI archives, then installs and exercises the released CLI.
Only then can the major and minor aliases move together, followed by badges.

After a transient CI failure, rerun failed jobs of the affected push workflow.
After an asset failure, rerun the failed release jobs. A full rerun can also
reconcile an existing immutable release with missing assets or aliases.
For releases triggered by a successful push workflow, only merged PRs with
the `autorelease: pending` label targeting the verified default branch count.
PRs targeting other branches retain their labels. With no candidate the job
only maintains the release PR. Ambiguous candidates or failed lookups stop
the job. The candidate must still match its verified SHA. A later main commit with
the same manifest allows recovery. A superseding manifest preserves the
older assets and prevents that candidate from moving the aliases. Both
aliases use leases and cannot move backwards.

## Laufzeiten und Regressionen auswerten

Die generierte `ci.yml` prüft PRs und den im Profil angegebenen Standardbranch.
Ein weiterer Push auf denselben PR beendet den überholten Lauf. Ein Push auf
den Standardbranch hat eine eigene Gruppe. Der Wechsel wird im Adopter mit
dem Merge der neu gerenderten Dateien wirksam. Die schnellen Komponentenchecks
laufen auch im Entwurf. Die Änderungsauswahl der Android-Builds ist oben beschrieben.

Für Vergleiche nur gleiche Workflows mit gleichem Prüfumfang und gleichem
Auslöser zusammenfassen. Das Skript benötigt Python 3 und eine angemeldete
GitHub CLI mit Leserecht für Actions. Die Namen in `--needs` müssen alle
direkten Vorgänger des betreffenden Jobs aus dem jeweiligen Workflow nennen.

```bash
python3 scripts/ci-timing.py 51555417686 51557962786
python3 scripts/ci-timing.py --repo serverkraken/reusable-workflows \
  --needs '{"selfhosted-docker-build / merge manifest list":["selfhosted-docker-build / build amd64","selfhosted-docker-build / build arm64","selfhosted-docker-build / check id-token"]}' \
  50733369429
```

Pro Run zählt der erste Versuch inklusive aller Seiten der Jobs-API. Median
und P90 (nächster Rang) beziehen sich nur auf erfolgreiche und vollständig
zeitlich erfasste Versuche. Fehlversuche, Abbrüche und übersprungene Jobs
bleiben separat sichtbar. Jobminuten summieren die Ausführungszeit ohne
übersprungene Jobs, inklusive der parallel laufenden. Das ist keine
Abrechnungsgröße. `after_dependencies_s` misst den Abstand vom Ende der
letzten genannten Voraussetzung bis zum Start. Darin können mehrere
Warteursachen stecken. Fehlende Daten und widersprüchliche Zeiten bleiben
`null`. `package_gap_s` misst den Startabstand beider Package-Guards.

Für einen fehlgeschlagenen Lauf der Katalogprüfungen am aktuellen Stand von
main führt `catalog-release` je Workflow ein Issue mit `ci-nightly`. Ein
erfolgreicher Folgelauf schließt es. Alte Commits und fremde Repositories
ändern den aktuellen Status nicht. Beim Nachholen eines Releases zählt ausschließlich
der Commit des geprüften Release-PRs aus dem eigenen Hauptbranch. Der Katalog
prüft dessen drei Push-Ergebnisse und die Herkunft erneut. Ein Wiederanlauf
unterscheidet fehlende Assets, offene Aliase und eine abgeschlossene Freigabe.
Eine inzwischen höhere Manifestversion behält ihre Aliase.

`weekly-mutation` führt sonntags um 01:37 UTC oder manuell auf main
Gremlins über die Go-Pakete aus. Der vollständige JSON-Bericht und die
Checkliste liegen im Artefakt `mutation-report`. Das Wochen-Issue trägt
`mutation`. Überlebende Mutationen mit Tests absichern oder die
Gleichwertigkeit am konkreten Beispiel begründen. Der Bericht ist
beratend. Bei einem Gremlins-Update auch den SHA256-Wert des
`linux_amd64`-Archivs aus den offiziellen Release-Assets aktualisieren.

### Abgleich bei der Migration

Mit `python3 scripts/adopter-checks.py serverkraken/flow-api` die aktiven
Branch-Regeln, Workflows und die tatsächlich gemeldeten Checks für den jüngsten
eigenen PR-Head zusammen lesen. Jeder Datensatz nennt die untersuchte SHA.
Ein auf diesem Stand fehlender Name kann auch von einem bedingten Job stammen.
Commit-Status ohne belegte App-ID erscheinen unter `app_unknown`. Bei einem
API-Fehler endet die Abfrage mit Fehlerstatus. Das Werkzeug schreibt keine Regeln.

Beispiel für einen schreibgeschützten Soll-Ist-Abgleich mit GitHub Actions
als erwarteter App. `--expect` lässt sich pro Repo und Status wiederholen.

```bash
python3 scripts/adopter-checks.py serverkraken/authentik-theme serverkraken/wartung \
  --expect 'serverkraken/authentik-theme:15368:Freigabe' \
  --expect 'serverkraken/authentik-theme:15368:image-check / required' \
  --expect 'serverkraken/wartung:15368:image-check / required'
```

`observed` verlangt die passende App, `passed` genau ein erfolgreiches
Ergebnis dieser App. `required` prüft den Namen, `bound` zusätzlich die
App-Bindung. Eine Regel ohne Bindung genügt dafür nicht. Das Werkzeug
diagnostiziert Unterschiede und erteilt keine Freigabe.

Die neue Prüfung zuerst als optionalen Check auf demselben PR im Entwurf und
nach Bereit-Markierung erproben. Bei Rückkehr zum Entwurf muss der Status für
die vollständige Freigabe wieder offen sein. Vorhandene App-Bindungen und
bestehende Checks beim Ergänzen erhalten. Ein übersprungener Actions-Job kann
keinen offenen Freigabestatus ersetzen.

Ein Abschlussjob mit einem unbedingten `always()` kann noch nach dem Abbruch
in der Warteschlange bleiben und die nächste Revision derselben PR-Gruppe
aufhalten. Deshalb laufen die Berichtsjobs auch nach einem Fehler, aber
nur solange der Workflow nicht abgebrochen wurde. Bei abgebrochenen
Voraussetzungen trägt der Abschluss einen eigenen Namen mit `/ cancelled`.
So kann ein übersprungener Abschluss den erforderlichen Namen mit
`/ summary` nicht erfüllen. Aufräumjobs behalten ihre bisherigen Bedingungen.

Die Prüf-Atome unterscheiden auf PRs zusätzlich zum Auftrag den Workflow und
die PR-Nummer. Für andere Ereignisse erhalten sie pro Lauf eine eigene
Gruppe. So verdrängt bei drei schnellen Pushes auf main der dritte Lauf
keinen noch wartenden zweiten. Die Sperren für Veröffentlichungen und
Änderungen an gemeinsamem Zustand richten sich weiterhin nach dem Ziel.

Für einen Laufzeitvergleich `scripts/ci-timing.py` mit `--phase draft`,
`--scope full-v1` und `--cohort before` oder `--cohort after` aufrufen. Die
Phase bezieht sich auf den Auslösezeitpunkt. Für jede Gruppe die einzelnen
Läufe einschließlich Fehlversuchen, Wartezeiten und Wiederholungen aufheben.
Unter 20 Beobachtungen ist die Gruppe als kleine Stichprobe markiert.
Ein anderer Prüfumfang erfordert eine eigene Gruppe.

Mit `--gate 'validate / summary'` den verbindlichen Job benennen. Für mehrere
Pflichten `--gate` je Job wiederholen. `decision_s` reicht vom Anlegen des
Laufs bis zum ersten gescheiterten Pflichtjob oder zum letzten Erfolg aller
Pflichten. Ohne vollständigen Erfolgsbeleg oder verbindlichen Fehler bleibt
der Wert offen. `first_failure_s` nutzt das erste gemeldete Ende eines
fehlgeschlagenen Schritts oder Jobs. `last_job_s` endet mit dem letzten
gestarteten Job. Nicht gestartete und abgebrochene Jobs sind getrennt
ausgewiesen und können sich überschneiden. Ein abgebrochener Job mit
`runner_id` 0 oder `null` und leerer Schrittliste zählt auch dann als
nicht gestartet, wenn GitHub eine Startzeit liefert. Seine Wartezeit
erhöht die Laufzeit des Workflows, er verbraucht dabei keine aktiven
Jobminuten. Der Vergleich gruppiert nach
aufgelöster Katalog-SHA und Pflichtjobs. Unbekannte Versionen und kleine
Gruppen sind kein Nachweis einer Beschleunigung.

Der öffentliche Render-Schritt erwartet Git, Python 3, yq v4 und Zugriff
auf das Katalog-Remote. Er liest die angeforderte Version vor dem ersten
Schreibzugriff auf Caller-Dateien und prüft Aufrufe, Eingaben und Rechte.
Beim lokalen Entwickeln steht `v5` für den aktuellen Katalog-Arbeitsbaum.
Für die Kontrolle des veröffentlichten Tags `SK_VERIFY_PINS=true` setzen.
Andere Tags und vollständige Commit-IDs müssen lokal vorhanden sein oder
ebenfalls mit dieser Einstellung aufgelöst werden.


### Prüfumfang für Images

Das optionale Profil `.github/image-scope.json` verwendet exakte relative
Pfade oder Verzeichnisse mit abschließendem Schrägstrich. Ein Beispiel für
zwei Images, die beide denselben Quellbaum einlesen, sieht so aus.

```json
{
  "schema": 1,
  "targets": {
    "web": ["Dockerfile.web", "frontend/", "docker/web/"],
    "admin": ["Dockerfile.admin", "frontend/", "docker/admin/"]
  },
  "shared": ["package-lock.json"],
  "irrelevant": ["README.md", "docs/"]
}
```

Die Schlüssel entsprechen exakt den Namen im Input `images`. Bei generierten
Callern ist das der Dockerfile-Pfad. Nimm das Dockerfile und alle bestehenden
`paths` auf. Prüfe vor jedem Ausschluss COPY, ADD, Kontext, Build-Argumente
und gemeinsame Dateien. Produktive Pfade haben Vorrang. Unbekannte Dateien,
`.github/` und Dockerignore-Dateien lösen die Vollprüfung aus. Bei einem
Umzug zählen alter und neuer Name.

1. Führe im Repo `sk-workflows plan --base origin/main` aus. Git und Python
   ab 3.9 genügen. `--repo-path` wählt die Wurzel, `--format json` liefert
   Basis, Head, Pfade, Schema und Gründe. Auch Änderungen im Arbeitsbaum und
   neue, nicht ignorierte Dateien zählen. Ohne Profil gilt Vollumfang.
2. Beginne mit `ci.image_scope: observe` im Onboarding-Manifest oder
   `scope_mode: observe` im Caller. Bei `image-ci` gilt derselbe Wert für
   `select` und `finish`. Die Auswahl protokolliert Vorschlag und Ausführung.
   Alle Images werden geprüft. Bei `image-check` dem Aufruf nur `contents: read`,
   `pull-requests: read` und `actions: read` geben. Ohne Profil bleibt der
   direkte Einzelbau erhalten. `image_lab` hat einen eigenen Prüfpfad.
3. Vergleiche mit kontrollierten Änderungen und bisherigen PRs. Wenn kein
   erforderliches Ziel fehlt, wechsle für dieses Repo auf `enforce`.
   Erst nach erfolgreichem Push auf den Standardbranch kann der nächste
   bereite PR Arbeit einsparen. Nur der aktuelle Merge mit beiden richtigen
   Eltern, unverändertem Basisprofil und komplett erfolgreichem `ci.yml`-Push
   mit denselben Plattformjobs und derselben Katalog-SHA genügt.
   Fehlt ein Beleg, laufen alle Images. Fehler des Auswahljobs blockieren.
   Das gilt auch bei leerer Auswahl. Leichte Prüfungen bleiben Pflicht.
4. Zum Erzwingen aller Prüfungen `force_full: true` setzen oder das Label
   `ci:full` vor der nächsten Revision setzen. Das Label allein startet
   keinen Lauf. Zum Aussetzen einer Auswahl auf `observe` zurückstellen.
   Auf main wird stets vollständig geprüft.

### Abhängigkeiten der Katalogtests

`catalog/regression-stacks.json` ordnet isolierte Änderungen an Actions,
Skripten und Fixtures den Tests der Flutter-, Helm-, Python- und Rust-Atome
in Self-CI und Integration zu. Nur die dort ausdrücklich aufgeführten
unabhängigen Jobs dürfen entfallen. Die Summary nennt die ausgelassenen
Jobs und ihren Grund. Die drei vollständigen Push-Suites auf der exakten
Basis müssen grün sein. Änderungen an Workflows, zentralen Vorlagen, der
Auswahl selbst und unbekannten Pfaden erfordern die Vollsuite. Die enge
bestehende Ausnahme für Release-Metadaten wird separat geprüft.

### Getrennte Freigabe für langsame Integrationstests

Mit `ci.integration_task` benennt ein Repo eine zusätzliche mise-Task für
Integrationstests. Das ist eine bewusste Aufteilung im Repo. Unit-, Architektur-,
Vertrags- und Coverage-Prüfungen bleiben in den immer ausgeführten Atomen oder
in `ci.mise_task`. Beide Tasks müssen verschiedene Namen haben. Das lokale
Kommando für die vollständige Prüfung bleibt erhalten. Der erzeugte Caller
ergänzt die Secret-Prüfung neben dem Dateisystem-Scan.

| Ereignis | Umfang | Status `ci-integration` |
|---|---|---|
| Entwurf, auch nach Rückkehr aus einem bereiten PR | `draft-v1` mit allen Pflichtprüfungen der Revision | offen |
| Bereiter PR, einschließlich Bereit-Markierung ohne Push | `full-v1` mit der zusätzlichen Integration | Ergebnis aller erwarteten Jobs |
| Bereiter PR mit belegten Release-Metadaten | `metadata-v1` mit allen Pflichtprüfungen der Revision | nur der Integrationsjob darf übersprungen sein |
| Push auf den Standardbranch | immer `full-v1` | Freigabe nur durch den vollständigen Push-Lauf zur selben SHA |

Der Umfang `metadata-v1` verlangt den ersten Parent des Merge-Commits als
Basis und genau zwei geänderte reguläre Dateien. Das Manifest enthält allein
die Wurzelversion mit einem einfachen SemVer-Schritt. Im Changelog muss der
neue Vergleich auf Repo und beide Versionen zeigen und die bisherige Historie
erhalten bleiben. Zusätzlich muss es für diese Basis genau einen erfolgreichen
eigenen CI-Push geben, inklusive erfolgreicher Jobs `mise-integration / run`
und `ci / summary`. Fehlende oder gekürzte Daten, ein geändertes Lockfile,
ein weiterer Schlüssel oder ein Fehler der API führen zum vollen Umfang.
Der erste Push läuft daher ebenfalls vollständig.

Der neue Commit-Status setzt Schreibrechte für Statusmeldungen voraus.
Die dafür zuständigen Jobs führen keinen Code aus dem Checkout aus. Erst an
internen PRs erproben und die App-Bindung prüfen, bevor der Owner den Status
ergänzt. Auf Forks mit schreibgeschütztem Token kann der Caller keine solche
Freigabe erteilen. Ohne `integration_task` ändert sich das Prüfprogramm nicht.


### Handgepflegte CI-Aufrufer umstellen

Für einen vorhandenen dünnen Caller erzeugt das folgende Kommando im
Katalog einen lokalen Änderungsvorschlag. Es benötigt Python 3 und yq v4.
Automatisch erzeugte Dateien weiter über Onboarding aktualisieren.

```bash
python3 scripts/migrate-adopter-ci.py ../mein-projekt --branch main > /tmp/ci.patch
git -C ../mein-projekt apply --check /tmp/ci.patch
```

Das Skript schreibt nur auf stdout. Beim Einsatz unveränderlicher Pins
`--release-sha` mit der geprüften vollständigen Commit-ID des stabilen
Katalog-Releases angeben. Die Versionsfreigabe und den Pin vor Übernahme
abgleichen. Die Formatprüfung allein bestätigt keine Freigabe. Ein zweiter
Aufruf nach der Übernahme erzeugt für denselben Stand keinen weiteren Patch.

Der Vorschlag trennt PR-Revisionen von Push-Läufen. Er koppelt die Plattformen
je Image über YAML-Anker, verschiebt Release-Builds vor die gemeinsame
Freigabe und aktiviert blockierende Scans. Ein vorhandener optionaler
Release-Scan wird dabei verpflichtend. Registry-Tests, abweichende
Release-Bedingungen, zusätzliche SDK-Publikationen, separate E2E-Workflows
und zeitgesteuerte Rebuilds brauchen eine Prüfung im Zielrepo. Bei einer
unbekannten Zuordnung von Build und Scan bricht der Generator ab.

Vor dem Merge den vollständigen Diff einschließlich der Rechte prüfen,
`actionlint` und `python3 tests/conventions/check-scan-covers-build.py ../mein-projekt`
ausführen und den realen PR im Entwurf und nach Bereit-Markierung prüfen.
Schutzregeln bleiben unangetastet.

### Veröffentlichung und Badge-Pflege

Im Katalog meldet der Job `promote` den Zeitpunkt in UTC, sobald beide
beweglichen Tags nach dem CLI-Smoke-Test auf dem Remote den geprüften
Commit bestätigen. Erst dann startet `version-badges`. Seine Zusammenfassung
nennt den Abschlusszeitpunkt und das tatsächliche Ergebnis eines Pushs.
Ein Fehler in der Badge-Pflege verlangt eine Korrektur der Anzeige.
Er ist kein Grund, den bereits verifizierten Release neu zu bauen.

Bei `semantic-release` werden die Aliase gemeinsam mit den zuvor gelesenen
Referenzen als Schreibbedingung aktualisiert. Ein verspäteter Patch darf
seine eigene Minor-Reihe fortschreiben. Existiert schon eine neuere Version
derselben Major-Reihe, bleibt ihr Major-Alias unverändert. Kann der Workflow
die Referenzen anschließend nicht auf dem Remote bestätigen, schlägt er fehl.

Für OpenTofu teilen sich Plan und Drift je State eine Warteschlange mit
`queue: max`. Schreibende Aufträge behalten ihre eigene Sperre. Gegen
gleichzeitiges Lesen und Schreiben schützt der Backend-Lock. Bei
`kube-validate` gehört die Liste der Manifestpfade zum Prüfauftrag.

## Release-Quellen und Prüfumfang ab v5.17

- Beim Ereignis `workflow_run` verwenden Docker-Builds die SHA des geprüften Pushs als `ref`. Die Promotion vergleicht jeden Build mit dieser SHA. Manuelle Wiederaufnahmen benötigen eine unabhängige Auflösung über `verified-release-ref` oder den Nachweis der Komponente.
- Auch direkte Releases prüfen den Index und die angeforderten Signaturen vor Vergabe des Versionstags. Ein vorhandener Versionstag mit abweichendem Digest sperrt den Lauf. Der Alias eines PRs gehört dem aktuellen Head. Bei veralteten Läufen bleibt `moving_ref` leer.
- `image-ci` verlangt denselben Katalogstand für Auswahl, Build und Scan. Zusätzliche Pflichtjobs wie `smoke` gehören bei beiden Phasen in `extra`. Fehlende Nachweise führen zur Vollprüfung.
- `image-check` kann über `python_tests` einen teuren, separat geprüften Python-Integrationsjob einem Image zuordnen. Das Profil muss sämtliche Testeingaben und geteilten Abhängigkeiten enthalten. Nur bei erfolgreichem Image-Gate auf einem bereiten PR darf der Caller einen in `covered_tests` genannten Job auslassen. Auf main müssen alle Tests laufen. Ein fehlgeschlagenes Gate sperrt den Merge.
- Der Katalog aktualisiert die Versionsanzeige im Release-PR. Die verkürzte Metadatenprüfung akzeptiert README und SVG nur bei bytegenauer Übereinstimmung mit der Neuberechnung. Die vollständige Push-CI gilt damit auch für den veröffentlichten Stand.
