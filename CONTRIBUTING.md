# Contributing

Architektur, Vertragsregeln und Gates im Überblick (auch für KI-Agenten): [`AGENTS.md`](AGENTS.md).

## Local validation

Before pushing a PR, run the static checks the CI will run:

```bash
# Lint workflows
docker run --rm -v "$PWD:/repo" -w /repo rhysd/actionlint:latest

# Lint YAML
pipx run yamllint .github/ actions/ tests/
```

For the integration tests, use `act`:

```bash
act pull_request -W .github/workflows/integration.yml --container-architecture linux/amd64
```

> **`act` limitations.** `act` cannot exercise the self-hosted runner labels
> (defaults to ubuntu-latest images), cannot perform cosign keyless signing
> (no OIDC token in `act`'s runner identity), and cannot push to GHCR without
> a manually-mounted token. For end-to-end validation of those paths, rely
> on the catalog's `integration.yml` self-CI.

## Commit messages

This repo uses [Conventional Commits](https://www.conventionalcommits.org/). release-please reads the log to decide the next version:

- `feat: …` → minor bump (or major if `feat!:`)
- `fix: …` → patch bump
- `chore: …`, `docs: …`, `test: …`, `ci: …` → no version bump
- `feat!:` or `BREAKING CHANGE:` in body → major bump

## Backwards compatibility contract

The `inputs:` / `outputs:` / `secrets:` of every reusable workflow are the public API. Any change to those shapes — adding required inputs, removing inputs, renaming outputs — is a **breaking change** and requires `feat!:` or `BREAKING CHANGE:`.

Adding optional inputs (with safe defaults), adding outputs, or changing internal step ordering is **non-breaking**.

## Onboarding workflow — acceptance procedure

Whenever `onboard.yml`, `actions/onboard-*`, or `scripts/onboard-*` change:

1. Bats unit tests pass: `bats tests/shell/`.
2. Static lint passes: the `validate` workflow on PR.
3. Self dry-run passes: the `test-onboard-dry-run` job inside `integration` runs the workflow against the catalog itself with `dry_run: true`.
4. Manual smoke: from a release of the catalog, dispatch `onboard.yml` against one low-risk repo with `dry_run: true`. Verify the rendered diff in the step summary. Re-run with `dry_run: false` and merge PR A. Push a `feat:` commit. Verify `release.yml` end-to-end runs green. Merge PR B.

Document any new gotcha in `CLAUDE-troubleshooting.md` so the next session benefits.

## Atom-Konventionen

- [Concurrency](docs/conventions/concurrency.md) regelt Sperren und die Trennung unabhängiger Prüfungen.

Reusable workflows ("Atoms") follow shared conventions enforced by `.github/workflows/validate.yml`. When adding or modifying an atom, consult:

- [`docs/conventions/step-summary.md`](docs/conventions/step-summary.md) — required Markdown block written to `$GITHUB_STEP_SUMMARY`.
- [`docs/conventions/runs-on-guard.md`](docs/conventions/runs-on-guard.md) — every job resolving its runner from a `runs_on*` input must reject an empty value as its first step.
- [`docs/conventions/reusable-permissions.md`](docs/conventions/reusable-permissions.md) — a caller granting `permissions:` to a reusable-workflow job must cover what that workflow declares, or the whole run aborts at startup.

New conventions land in `docs/conventions/`. Each must be linked from this section and (where automatable) gated in `validate.yml`.

## Action Pinning

All GitHub Actions in `.github/workflows/` and `actions/*/action.yml` are pinned to
SHA digests with a `# v<version>` trailer comment, e.g.:

    uses: actions/checkout@8e5e7e5ab8b370d6c329ec480221332ada57f0ab # v3.5.2

Renovate is configured with `helpers:pinGitHubActionDigests` and maintains the
pins automatically — both initial pinning and ongoing updates. Manual edits
should follow the same format; Renovate will re-pin any tag-only references on
its next run.

Background: defense-in-depth against tag-injection (tj-actions/changed-files
incident, March 2025).

## Image Pinning

Für ORAS aktualisieren wir mit der Version in `actions/install-oras/action.yml` auch die beiden Wolfi-Prüfsummen in `scripts/tool-downloads.sha256`. Die [Anleitung zur Prüfung](docs/operations.md#oras-prüfen-und-aktualisieren) beschreibt Herkunft und Scan.

Container-Images in Workflows (z. B. die Eingabe `osmium_image` in `osm-extract.yml`) stehen als `name:tag@sha256:<digest>` unter einem Marker `# renovate: datasource=docker depName=<name>`; ein Image ohne Digest oder mit `latest` ist nicht erlaubt. Der dritte `customManager` in `.github/renovate.json5` zieht Tag und Digest gemeinsam nach, `tests/conventions/check-renovate-markers.py` stellt sicher, dass jeder Marker gegriffen wird.

Fremde Images müssen beim Einführen mindestens 14 Tage alt sein. Eigene Images `ghcr.io/serverkraken/*` sind davon ausgenommen (signiert, attestiert und gescannt durch den Katalog selbst; Entscheidung Soenne, 2026-12-05), bleiben aber per Digest gepinnt.
