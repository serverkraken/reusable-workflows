#!/usr/bin/env bash
# onboard-render.sh — render adopter templates via gomplate, write lock file.
#
# Usage:
#   onboard-render.sh <catalog-path> <target-path> <profile-json-path> <pin-version>
#
# Reads profile.json (emitted by onboard-detect --profile-json) and produces:
#   .github/workflows/{ci,release,prerelease,cleanup}.yml
#   release-please-config.json     (monorepo: from .monorepo.json.tmpl)
#   .release-please-manifest.json
#   .github/onboard.lock.json      (schema_version=1, sha256 of each file)
#
# The lock file is the contract drift-check (Phase 5) compares against.
#
# Variant: a gitops profile (.gitops present) renders `ci.yml` ONLY — no
# release-please / prerelease / cleanup — and the lock lists just ci.yml.

set -euo pipefail

# Resolve script directory so we can source siblings even when called via $PATH.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/hash-lib.sh"

if [[ $# -lt 4 ]]; then
  echo "::error::usage: $0 <catalog> <target> <profile-json-path> <pin-version>" >&2
  exit 2
fi

CATALOG="$1"
TARGET="$2"
PROFILE="$3"
PIN="$4"

if ! command -v gomplate >/dev/null 2>&1; then
  echo "::error::gomplate not installed; see scripts/install-gomplate.sh" >&2
  exit 1
fi
if ! command -v jq >/dev/null 2>&1; then
  echo "::error::jq is required" >&2
  exit 1
fi

if [[ ! -f "$PROFILE" ]]; then
  echo "::error::profile not found: $PROFILE" >&2
  exit 1
fi

# Kaputtes JSON stirbt sonst im ersten `jq -r '.monorepo'` mit dessen rc=5,
# statt mit einer Meldung und rc=1 - ein Aufrufer, der auf rc==1 prueft,
# behandelt das falsch. Deshalb steht die Pruefung VOR jedem Lesezugriff.
# Das Profil abweisen, BEVOR die erste Datei geschrieben wird.
#
# Gemessen an einem Profil mit leerem `components`: diese Engine rendert ci.yml
# erfolgreich, scheitert dann an release.yml (`map has no entry for key
# "monorepo"`) und beendet sich mit rc=1 - die ci.yml bleibt liegen. Der
# Go-Renderer prueft dasselbe vorab (readProfile, "components must not be
# empty") und schreibt nichts.
#
# Ein halb gerendertes .github/ ist nicht bloss unschoen: onboard-drift.sh
# rendert in ein Vergleichsverzeichnis, und ein Teilstand dort ergibt ein
# falsches Drift-Urteil ("Datei fehlt" statt "Render fehlgeschlagen").
if ! jq -e 'type == "object" and (.components | type == "array") and (.components | length > 0)' "$PROFILE" >/dev/null 2>&1; then
  echo "::error::invalid profile JSON: components must not be empty ($PROFILE)" >&2
  exit 1
fi

# Welche Dateien gerendert werden, entscheidet dieses Skript — nicht die
# Templates. Was diese Entscheidung beeinflusst und hier unbekannt ist, faellt
# deshalb still unter den Tisch, statt aufzufallen.
#
# `.workflows.e2e` (Audit M-5): der Go-Renderer rendert daraus zusaetzlich
# `.github/workflows/e2e.yml` und nimmt sie in den Lock auf. Diese Engine kennt
# das Feld nicht. Dasselbe Profil durch beide Engines, vor dieser Aenderung
# gemessen:
#
#   bash: rc=0, 4 Workflows   go: rc=0, 5 Workflows (… + e2e.yml)
#
# Der Lock wies anschliessend vier Dateien als den vollstaendigen Stand aus,
# und die Drift-Pruefung haette dem nie widersprochen.
#
# Abgewiesen statt nachgebaut: die Dateiauswahl in zwei Sprachen synchron zu
# halten ist genau das, woran M-5 entstanden ist. Wer e2e braucht, nimmt die
# Engine, die es kann.
#
# Geprueft wird `.workflows.e2e`, nicht `.workflows` — dieselbe Bedingung, die
# der Go-Renderer verwendet (`profile.Workflows != nil && .E2E != nil`).
# Manifest-Profile rendern regelmaessig durch diese Engine und tragen dabei ein
# leeres `"workflows": {}`; das ist keine Deklaration. Ein Guard auf blosse
# Anwesenheit hat prompt fuenf bestehende Tests abgewiesen, die voellig zu Recht
# hier rendern.
if ! jq -e '.ci.image_scope == null or .ci.image_scope == "" or
    ((.ci.image_scope == "observe" or .ci.image_scope == "enforce") and .ci.image_lab != true)' "$PROFILE" >/dev/null; then
  echo "::error::invalid ci.image_scope" >&2
  exit 1
fi

if jq -e '(.workflows.e2e // null) != null' "$PROFILE" >/dev/null 2>&1; then
  echo "::error::profile declares .workflows.e2e; the shell renderer cannot render e2e.yml. Re-run with use_go_cli: true." >&2
  exit 1
fi

# `.workflows.package`: der Go-Renderer rendert daraus package.yml, nimmt es in
# den Lock auf, laesst cleanup.yml weg und haengt das Paket-Manifest an die
# release-please-Konfiguration. Diese Engine kennt nichts davon. Wie bei e2e
# abgewiesen statt nachgebaut, damit kein Lock entsteht, der die Datei verschweigt.
if jq -e '(.workflows.package // null) != null' "$PROFILE" >/dev/null 2>&1; then
  echo "::error::profile declares .workflows.package; the shell renderer cannot render package.yml. Re-run with use_go_cli: true." >&2
  exit 1
fi

MONOREPO=$(jq -r '.monorepo' "$PROFILE")

# GitOps profiles render ci.yml ONLY — never release-please / prerelease /
# cleanup. The gitops repos use bespoke calendar-versioned release flows the
# catalog must not overwrite. `.gitops` is present iff the detector matched the
# cluster-template fingerprint.
IS_GITOPS=$(jq -r 'if (.gitops // null) != null then "true" else "false" end' "$PROFILE")

SKELETONS="$CATALOG/docs/adopter-templates/skeletons"
CONFIGS="$CATALOG/docs/adopter-templates/configs"

# Stellt sicher, dass $1 tatsaechlich UNTERHALB von $TARGET landet, nachdem
# alle Symlinks aufgeloest sind (Audit H-3).
#
# Nachgestellt: ein Adopter-Repo, in dem `.github` ein Symlink nach aussen ist.
# Beide Engines schrieben daraufhin den Lock und alle vier Workflow-Dateien
# ausserhalb des Checkouts - mit rc=0. Auf einem self-hosted Runner ist das ein
# Schreibvorgang an einen beliebigen Ort, den der Job erreichen kann; der Lock
# landet dort ebenfalls, und der anschliessende Commit im Adopter-Repo findet
# nichts.
#
# Aufgeloest wird das ELTERNVERZEICHNIS, nicht der Dateipfad: die Datei
# existiert beim ersten Rendern noch nicht. Eine bereits vorhandene Zieldatei
# wird zusaetzlich abgewiesen, wenn sie ein Symlink ist - sonst schriebe
# gomplate durch sie hindurch.
#
# Der Go-Renderer prueft dasselbe (internal/app/render/service.go,
# ensureInsideTarget); die beiden Engines duerfen sich hier nicht unterscheiden.
# Das Zielverzeichnis selbst anlegen, BEVOR es aufgeloest wird: drift rendert
# in ein frisches Temp-Verzeichnis, das an dieser Stelle noch nicht existiert.
# Frueher legte erst `` es an - und genau
# das laeuft jetzt nach der Pruefung.
mkdir -p "$TARGET"
TARGET_REAL=$(cd "$TARGET" && pwd -P)

ensure_inside_target() {
  local dst="$1" dir probe real
  dir=$(dirname "$dst")
  # Den tiefsten BEREITS EXISTIERENDEN Vorfahren aufloesen. Der Zielpfad muss
  # geprueft werden, BEVOR `mkdir -p` laeuft: ein `mkdir -p` durch einen
  # Symlink hindurch legt das Verzeichnis bereits draussen an, auch wenn danach
  # keine Datei mehr geschrieben wird. Genau das hat der erste Anlauf dieses
  # Fixes uebersehen - der Test hat es gefangen.
  probe="$dir"
  while [[ ! -d "$probe" && "$probe" != "/" && "$probe" != "." ]]; do
    probe=$(dirname "$probe")
  done
  if ! real=$(cd "$probe" 2>/dev/null && pwd -P); then
    echo "::error::output directory not resolvable: $dir" >&2
    exit 1
  fi
  case "$real/" in
    "$TARGET_REAL"/*) ;;
    *)
      echo "::error::refusing to write outside the target: $dst resolves under $real, which is not inside $TARGET_REAL" >&2
      exit 1
      ;;
  esac
  if [[ -L "$dst" ]]; then
    echo "::error::refusing to write through the symlink $dst" >&2
    exit 1
  fi
}

ensure_inside_target "$TARGET/.github/workflows/probe"
mkdir -p "$TARGET/.github/workflows"

# Build a single gomplate context: {pin, profile}. This lets templates access
# .pin and .profile.X uniformly. gomplate v5 no longer accepts inline literal
# values via -c, so we materialise the context to a temp JSON. The .json
# suffix is load-bearing — gomplate uses it to decide the parser, and
# extensionless files default to plain text (yielding "can't evaluate field
# X in type string" errors at template execution).
# Kollidierende Job-IDs abweisen, bevor gerendert wird.
#
# Die Templates bilden einen Komponentenpfad auf ein Job-ID-Suffix ab: Slashes
# und alles, was GitHub in einer Job-ID nicht erlaubt, werden zu Bindestrichen.
# Das ist nicht injektiv — `svc/x.y` und `svc/x-y` ergeben beide `svc-x-y`.
# Gerendert wird daraus zweimal derselbe Job-Key; actionlint meldet
# "key ... is duplicated in jobs section", und GitHub verwirft die Datei.
# Nachgestellt mit genau diesen beiden Pfaden. Der Go-Renderer prueft dasselbe
# (internal/app/render/service.go, checkSlugCollisions).
COLLISION=$(jq -r '
  [ .components[] | select(.path != ".") | .path ]
  | map({path: ., slug: (gsub("/"; "-") | gsub("[^A-Za-z0-9_-]"; "-"))})
  | group_by(.slug) | map(select(length > 1)) | .[0] // empty
  | "\(.[0].path) und \(.[1].path) -> \(.[0].slug)"
' "$PROFILE")
if [[ -n "$COLLISION" ]]; then
  echo "::error::Komponenten ${COLLISION} ergeben dieselbe Job-ID — GitHub wuerde den Workflow wegen doppelter Job-Keys verwerfen; eine der beiden umbenennen" >&2
  exit 1
fi

# Prerelease builds include every Dockerfile, including development images.
collision=$(jq -r '
  .components[] | [.dockerfiles[]? | .image_name |
    {name: ., key: (split("/") | last | gsub("[$]"; "") | gsub("[^A-Za-z0-9_-]"; "-") | ascii_downcase)}]
  | group_by(.key)[] | select(length > 1)
  | "\(.[0].name) and \(.[1].name) -> \(.[0].key)"
' "$PROFILE")
if [[ -n "$collision" ]]; then
  echo "::error::Duplicate prerelease job IDs: $collision" >&2
  exit 1
fi

CTX_DIR=$(mktemp -d)
CTX="$CTX_DIR/ctx.json"
trap 'rm -rf "$CTX_DIR"' EXIT

# target_repo-Fallback VOR dem Templating. Templates interpolieren den Wert
# direkt in `oci_registry: ghcr.io/{{ .profile.target_repo }}/charts`; ist er
# leer, entsteht `ghcr.io//charts` — ein syntaktisch einwandfreies YAML mit
# einer Registry, die es nicht gibt. Genau das lag als Golden im Repo
# (service-with-helm), und actionlint kann es nicht sehen, weil es ein
# gueltiger String ist.
#
# Der Go-Pfad macht das laengst so (`preview` ohne -target-repo faellt auf den
# Fixture-Basename zurueck, siehe self-ci.yml) — deshalb rendert dieselbe Sorte
# Fixture dort gueltig und hier nicht. Dieselbe Herleitung wie beim
# $REPO-Ersatz weiter unten, nur eben frueh genug.
CTX_REPO=$(jq -r '.target_repo // ""' "$PROFILE")
if [[ -z "$CTX_REPO" || "$CTX_REPO" == "null" ]]; then
  CTX_REPO="${TARGET##*/}"
  if [[ "$CTX_REPO" == "." || -z "$CTX_REPO" ]]; then
    CTX_REPO="$(basename "$(pwd)")"
  fi
fi
jq -n --slurpfile p "$PROFILE" --arg pin "$PIN" --arg repo "$CTX_REPO" \
  '{pin: $pin, profile: ($p[0] | .target_repo = $repo)}' > "$CTX"

render() {
  local src="$1" dst="$2"
  if [[ ! -f "$src" ]]; then
    echo "::error::template missing: $src" >&2
    exit 1
  fi
  ensure_inside_target "$dst"
  dst="$CTX_DIR/stage/${dst#"$TARGET"/}"
  mkdir -p "$(dirname "$dst")"
  gomplate -c ".=$CTX" -f "$src" -o "$dst"
  normalize_trailing_newline "$dst"
}

# Strip trailing blank lines; ensure exactly one trailing \n.
#
# gomplate preserves the template's EOF \n unconditionally. When a per-component
# range body emits no visible output — e.g., a Dockerfile-only repo whose
# primary_language is "generic", which matches none of the language branches
# in ci.yml.tmpl/release.yml.tmpl — the EOF \n stacks on top of the preceding
# secscan line's \n and yamllint fails the rendered file with empty-lines
# max-end > 0. The trim gymnastics required template-side are fragile across
# all language branches; normalizing the rendered output is simpler and
# template-independent.
normalize_trailing_newline() {
  local f="$1"
  [[ -f "$f" ]] || return 0
  # $(<file) strips all trailing \n; printf '%s\n' re-adds exactly one.
  local content
  content=$(<"$f")
  printf '%s\n' "$content" > "$f"
}

# ci.yml is rendered for ALL variants (conditionals inside the template decide
# which jobs appear). Everything below — the release-please machinery and the
# prerelease-on-push opt-in — is skipped entirely for gitops profiles.
render "$SKELETONS/ci.yml.tmpl"         "$TARGET/.github/workflows/ci.yml"

# RENDER_ON_PUSH is read later (lock array) under `set -u`; keep it initialised
# for every variant. Only the non-gitops branch can ever flip it to 1.
RENDER_ON_PUSH=0
RENDER_ANDROID=0
if [[ "$IS_GITOPS" != "true" ]]; then
  render "$SKELETONS/release.yml.tmpl"    "$TARGET/.github/workflows/release.yml"
  render "$SKELETONS/prerelease.yml.tmpl" "$TARGET/.github/workflows/prerelease.yml"
  render "$SKELETONS/cleanup.yml.tmpl"    "$TARGET/.github/workflows/cleanup.yml"

  # prerelease-on-push.yml — opt-in: rendered only when the repo carries the
  # `sk-prerelease-on-push` topic. Tracked in the lock + $REPO loop below only
  # when actually rendered.
  if jq -e '(.topics // []) | index("sk-prerelease-on-push")' "$PROFILE" >/dev/null 2>&1; then
    render "$SKELETONS/prerelease-on-push.yml.tmpl" "$TARGET/.github/workflows/prerelease-on-push.yml"
    RENDER_ON_PUSH=1
  fi

  # ci-android.yml — rendered only when at least one component is a Flutter
  # app with an android/ directory (release_signals.flutter_android). Gives
  # PRs a paths-filtered Android compile gate (build-flutter-android atom).
  if jq -e '[.components[].release_signals.flutter_android // false] | any' "$PROFILE" >/dev/null 2>&1; then
    render "$SKELETONS/ci-android.yml.tmpl" "$TARGET/.github/workflows/ci-android.yml"
    RENDER_ANDROID=1
  fi

  # release-please config: single vs monorepo.
  if [[ "$MONOREPO" == "true" ]]; then
    render "$CONFIGS/release-please-config.monorepo.json.tmpl" "$TARGET/release-please-config.json"
  else
    render "$CONFIGS/release-please-config.json.tmpl"          "$TARGET/release-please-config.json"
  fi
  render "$CONFIGS/release-please-manifest.json.tmpl" "$TARGET/.release-please-manifest.json"
fi

python3 -I "$CATALOG/internal/adapters/gomplate/contracts.py" "$CATALOG" "$CTX_DIR/stage"
mkdir -p "$TARGET/.github/workflows"
for staged in "$CTX_DIR"/stage/.github/workflows/*.yml "$CTX_DIR"/stage/{release-please-config,.release-please-manifest}.json; do
  [[ -f "$staged" ]] || continue
  cp "$staged" "$TARGET/${staged#"$CTX_DIR"/stage/}"
done

# Substitute $REPO placeholder in image names. Detection emits "$REPO-api"
# style names; the renderer resolves $REPO from the profile's `target_repo`
# (a full `<owner>/<name>` string) so downstream callers get a fully-qualified
# GHCR image path like `ghcr.io/serverkraken/skytrack-ui-dev`.
#
# Historical note: previously this read `${TARGET##*/}`, the basename of the
# filesystem checkout path. Under `onboard.yml` that path is literally `target`
# (see actions/checkout's `path: target` input), so every adopter ended up
# with `image_name: target-<suffix>` and any release-please-driven build
# failed at GHCR push with `400 Bad Request` on the malformed image path.
# The bug was latent until skytrack-ui shipped the first real release that
# went through docker-build-multi.
REPO_FULL=$(jq -r '.target_repo // ""' "$PROFILE")
if [[ -z "$REPO_FULL" || "$REPO_FULL" == "null" ]]; then
  # Fallback for callers that omit target_repo (e.g. local fixture runs).
  REPO_FULL="${TARGET##*/}"
  if [[ "$REPO_FULL" == "." || -z "$REPO_FULL" ]]; then
    REPO_FULL="$(basename "$(pwd)")"
  fi
fi
for f in "$TARGET/.github/workflows/release.yml" "$TARGET/.github/workflows/prerelease.yml" "$TARGET/.github/workflows/prerelease-on-push.yml"; do
  if [[ -f "$f" ]] && grep -q '\$REPO' "$f" 2>/dev/null; then
    # macOS/BSD sed -i needs an explicit backup suffix; we delete it after.
    # $REPO_FULL contains a forward-slash (`owner/name`); use a sed delimiter
    # that won't collide.
    sed -i.bak "s|\\\$REPO|${REPO_FULL}|g" "$f" && rm -f "$f.bak"
  fi
done

# Lock file — sha256 every rendered path, write schema 1.
LOCK="$TARGET/.github/onboard.lock.json"
# Der Lock geht nicht durch render(), braucht die Pruefung aber genauso: er ist
# die Datei, an der drift-check spaeter alles misst.
ensure_inside_target "$LOCK"
if [[ "$IS_GITOPS" == "true" ]]; then
  RENDERED=(
    ".github/workflows/ci.yml"
  )
else
  RENDERED=(
    ".github/workflows/ci.yml"
    ".github/workflows/release.yml"
    ".github/workflows/prerelease.yml"
    ".github/workflows/cleanup.yml"
    "release-please-config.json"
    ".release-please-manifest.json"
  )
  if [[ "$RENDER_ON_PUSH" == "1" ]]; then
    RENDERED+=(".github/workflows/prerelease-on-push.yml")
  fi
  if [[ "$RENDER_ANDROID" == "1" ]]; then
    RENDERED+=(".github/workflows/ci-android.yml")
  fi
fi

NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)

files_entries=()
for f in "${RENDERED[@]}"; do
  if [[ ! -f "$TARGET/$f" ]]; then
    echo "::error::expected rendered file missing: $f" >&2
    exit 1
  fi
  sha=$(sha256_of "$TARGET/$f")
  files_entries+=("$(jq -nc --arg k "$f" --arg v "sha256:$sha" '{($k): $v}')")
done
if [[ ${#files_entries[@]} -eq 0 ]]; then
  files_json='{}'
else
  files_json=$(printf '%s\n' "${files_entries[@]}" | jq -cs 'add')
fi

jq -n \
  --argjson schema_version 1 \
  --arg catalog_version "$PIN" \
  --arg rendered_against "${RENDERED_AGAINST:-$PIN}" \
  --arg rendered_at "$NOW" \
  --argjson files "$files_json" \
  '{schema_version: $schema_version,
    catalog_version: $catalog_version,
    rendered_against: $rendered_against,
    rendered_at: $rendered_at,
    files: $files}' \
  > "$LOCK"
