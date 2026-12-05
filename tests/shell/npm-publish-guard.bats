#!/usr/bin/env bats
# Tests fuer die Pruefschritte von .github/workflows/npm-publish.yml
# ("Validate inputs" und "Verify private publish target").
#
# Wie bei semantic-release-float-tags.bats liegt die Logik inline im Atom: das
# Atom checkt zur Laufzeit das ADOPTER-Repo aus, ein Katalog-Skript waere dort
# nicht erreichbar. Dieser Test zieht die run-Koerper mit awk aus dem YAML und
# fuehrt sie gegen echte Fixture-Pakete aus. Das ist die PR-Zeit-Abdeckung der
# Fehlerpfade: failure-paths-nightly.yml laeuft nur nachts.
#
# Die Sperre gegen eine oeffentliche Veroeffentlichung ist der Zweck des Atoms;
# jeder Weg, auf dem ein Paket oeffentlich werden koennte, hat hier einen Test,
# der ROT wird, wenn die Sperre fehlt.

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  WORKFLOW="$REPO_ROOT/.github/workflows/npm-publish.yml"
  FIXTURES="$REPO_ROOT/tests/fixtures"
  TMP="$(mktemp -d)"
  export RUNNER_TEMP="$TMP/runner"
  mkdir -p "$RUNNER_TEMP"
  export GITHUB_OUTPUT="$TMP/out"
  : > "$GITHUB_OUTPUT"
  extract_step "Validate inputs" > "$TMP/validate.sh"
  extract_step "Verify private publish target" > "$TMP/guard.sh"

  # Grundwerte wie im Atom
  export NODE_VERSION=22 BUILD_SCRIPT=build EXPECTED=v1.2.3 WORKDIR=.
  export REGISTRY=https://npm.pkg.github.com
  export REPOSITORY=serverkraken/reusable-workflows OWNER=serverkraken
  export NODE_AUTH_TOKEN=placeholder-not-a-token
  export NPM_CONFIG_USERCONFIG="$RUNNER_TEMP/npm-publish/publish.npmrc"
  # Keine Konfiguration des Entwicklerrechners durchlassen.
  export NPM_CONFIG_GLOBALCONFIG="$TMP/empty.npmrc"
  : > "$NPM_CONFIG_GLOBALCONFIG"
  unset npm_config_registry npm_config_access NPM_CONFIG_REGISTRY NPM_CONFIG_ACCESS
}

teardown() {
  cd /
  rm -rf "$TMP"
}

# Zieht den `run: |`-Koerper des Schritts `<name>` aus dem Workflow-YAML und
# entfernt die gemeinsame Einrueckung.
extract_step() {
  awk -v name="$1" '
    $0 == "      - name: " name { instep = 1; next }
    instep && /^      - / { exit }
    instep && /^        run: \|$/ { inrun = 1; next }
    inrun {
      if ($0 !~ /^          / && $0 !~ /^[[:space:]]*$/) { exit }
      sub(/^          /, "")
      print
    }
  ' "$WORKFLOW"
}

# Kopie eines Fixture-Pakets, damit Aenderungen das Repo nicht beruehren.
package() {
  PKG="$TMP/pkg"
  rm -rf "$PKG"
  cp -R "$FIXTURES/$1" "$PKG"
  cd "$PKG"
}

# jq-Aenderung an package.json
edit_package() {
  jq "$1" package.json > package.json.new
  mv package.json.new package.json
}

reason() { sed -n 's/^failure_reason=//p' "$GITHUB_OUTPUT"; }

@test "the steps could be extracted at all" {
  # Schlaegt die Extraktion fehl, sind alle folgenden Tests wertlos gruen.
  [ "$(wc -l < "$TMP/validate.sh")" -gt 15 ]
  [ "$(wc -l < "$TMP/guard.sh")" -gt 40 ]
  grep -q 'invalid_registry' "$TMP/validate.sh"
  grep -q 'public_access' "$TMP/guard.sh"
}

# ----- Validate inputs -----

@test "isolate: the env it exports lets npm run (user and global config are different files)" {
  # Der Fehler, den erst der erste echte Lauf zeigte: dieselbe Datei als
  # Benutzer- und globale Konfiguration lehnt npm mit "double-loading config"
  # ab.
  extract_step "Isolate npm state" > "$TMP/isolate.sh"
  export NPM_STATE="$RUNNER_TEMP/npm-publish" GITHUB_ENV="$TMP/env"
  : > "$GITHUB_ENV"
  cd "$TMP"
  run bash "$TMP/isolate.sh"
  [ "$status" -eq 0 ]
  package npm-publish
  while IFS='=' read -r k v; do export "$k=$v"; done < "$GITHUB_ENV"
  [ "$NPM_CONFIG_USERCONFIG" != "$NPM_CONFIG_GLOBALCONFIG" ]
  run npm ci --ignore-scripts
  [ "$status" -eq 0 ]
}

@test "validate: the default registry passes, also with slash, upper case and a leading v on the version" {
  cd "$TMP"
  run bash "$TMP/validate.sh"
  [ "$status" -eq 0 ]
  REGISTRY=HTTPS://NPM.PKG.GITHUB.COM/ EXPECTED=1.2.3 run bash "$TMP/validate.sh"
  [ "$status" -eq 0 ]
  EXPECTED=v1.2.3-rc.1 run bash "$TMP/validate.sh"
  [ "$status" -eq 0 ]
}

@test "validate: npmjs.org is rejected as invalid_registry" {
  cd "$TMP"
  REGISTRY=https://registry.npmjs.org run bash "$TMP/validate.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "invalid_registry" ]
}

@test "validate: lookalike and foreign registries are rejected" {
  cd "$TMP"
  for r in https://npm.pkg.github.com.evil.example http://npm.pkg.github.com https://evil.example/npm.pkg.github.com https://registry.npmjs.org/ '' ; do
    : > "$GITHUB_OUTPUT"
    REGISTRY="$r" run bash "$TMP/validate.sh"
    [ "$status" -ne 0 ]
    [ "$(reason)" = "invalid_registry" ]
  done
}

@test "validate: an empty or malformed expected_version is invalid_input" {
  cd "$TMP"
  for v in '' v 1.2 latest 'v1.2.3;id' '1.2.3 '; do
    : > "$GITHUB_OUTPUT"
    EXPECTED="$v" run bash "$TMP/validate.sh"
    [ "$status" -ne 0 ]
    [ "$(reason)" = "invalid_input" ]
  done
}

@test "validate: node_version and build_script with shell metacharacters or a leading dash are rejected" {
  cd "$TMP"
  for v in '' '22; id' '-1' '$(id)'; do
    : > "$GITHUB_OUTPUT"
    NODE_VERSION="$v" run bash "$TMP/validate.sh"
    [ "$status" -ne 0 ]
    [ "$(reason)" = "invalid_input" ]
  done
  for v in '' '--version' 'a b' 'build;id'; do
    : > "$GITHUB_OUTPUT"
    BUILD_SCRIPT="$v" run bash "$TMP/validate.sh"
    [ "$status" -ne 0 ]
    [ "$(reason)" = "invalid_input" ]
  done
}

@test "validate: absolute and escaping working directories are rejected" {
  cd "$TMP"
  for w in '' /etc ../draussen a/../../b 'a b'; do
    : > "$GITHUB_OUTPUT"
    WORKDIR="$w" run bash "$TMP/validate.sh"
    [ "$status" -ne 0 ]
    [ "$(reason)" = "invalid_working_directory" ]
  done
}

# ----- Verify private publish target -----

@test "guard: the good fixture passes and reports name and version" {
  package npm-publish
  run bash "$TMP/guard.sh"
  [ "$status" -eq 0 ]
  grep -qx 'package_name=@serverkraken/npm-publish-fixture' "$GITHUB_OUTPUT"
  grep -qx 'package_version=1.2.3' "$GITHUB_OUTPUT"
  [ -z "$(reason)" ]
}

@test "guard: the token is never written into the npmrc, only the placeholder" {
  package npm-publish
  run bash "$TMP/guard.sh"
  [ "$status" -eq 0 ]
  ! grep -q 'placeholder-not-a-token' "$NPM_CONFIG_USERCONFIG"
  grep -qF '//npm.pkg.github.com/:_authToken=${NODE_AUTH_TOKEN}' "$NPM_CONFIG_USERCONFIG"
  grep -qx 'registry=https://npm.pkg.github.com/' "$NPM_CONFIG_USERCONFIG"
  # 0600: nur der Runner-Benutzer liest die Datei
  perm="$(stat -c '%a' "$NPM_CONFIG_USERCONFIG" 2>/dev/null || stat -f '%Lp' "$NPM_CONFIG_USERCONFIG")"
  [ "$perm" = "600" ]
}

@test "guard: a version other than expected_version is version_mismatch" {
  package npm-publish
  EXPECTED=v9.9.9 run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "version_mismatch" ]
}

@test "guard: expected_version with and without v are the same" {
  package npm-publish
  EXPECTED=1.2.3 run bash "$TMP/guard.sh"
  [ "$status" -eq 0 ]
}

@test "guard: publishConfig.access public is public_access" {
  package npm-publish-public-access
  run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "public_access" ]
}

@test "guard: publishConfig.registry on npmjs.org is public_registry" {
  package npm-publish-public-registry
  run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "public_registry" ]
}

@test "guard: a scope registry key in publishConfig is checked as well" {
  package npm-publish
  edit_package '.publishConfig = {"@serverkraken:registry": "https://registry.npmjs.org/"}'
  run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "public_registry" ]
}

@test "guard: publishConfig with the GitHub registry and restricted access passes" {
  package npm-publish
  edit_package '.publishConfig = {"registry": "https://npm.pkg.github.com", "access": "restricted"}'
  run bash "$TMP/guard.sh"
  [ "$status" -eq 0 ]
}

@test "guard: a project .npmrc that moves the scope to npmjs.org is registry_override" {
  package npm-publish-npmrc-override
  run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "registry_override" ]
}

@test "guard: a project .npmrc that moves the default registry is registry_override" {
  package npm-publish
  printf 'registry=https://registry.npmjs.org/\n' > .npmrc
  run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "registry_override" ]
}

@test "guard: an environment override of the registry is registry_override" {
  package npm-publish
  NPM_CONFIG_REGISTRY=https://registry.npmjs.org/ run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "registry_override" ]
}

@test "guard: access=public from a project .npmrc is public_access" {
  package npm-publish
  printf 'access=public\n' > .npmrc
  run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "public_access" ]
}

@test "guard: a repository other than the calling one is repository_mismatch" {
  package npm-publish-wrong-repo
  run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "repository_mismatch" ]
}

@test "guard: a missing repository field is repository_mismatch" {
  package npm-publish
  edit_package 'del(.repository)'
  run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "repository_mismatch" ]
}

@test "guard: a lookalike repository (suffix or prefix) is repository_mismatch" {
  package npm-publish
  for u in 'git+https://github.com/serverkraken/reusable-workflows-evil.git' \
           'git+https://github.com/evil-serverkraken/reusable-workflows.git' \
           'git+https://example.com/serverkraken/reusable-workflows.git'; do
    : > "$GITHUB_OUTPUT"
    edit_package ".repository.url = \"$u\""
    run bash "$TMP/guard.sh"
    [ "$status" -ne 0 ]
    [ "$(reason)" = "repository_mismatch" ]
  done
}

@test "guard: common spellings of the calling repository pass" {
  package npm-publish
  for u in 'serverkraken/reusable-workflows' 'github:serverkraken/reusable-workflows' \
           'https://github.com/serverkraken/reusable-workflows' \
           'git@github.com:serverkraken/reusable-workflows.git' \
           'git://github.com/serverkraken/reusable-workflows.git' \
           'git+ssh://git@github.com/serverkraken/reusable-workflows.git'; do
    : > "$GITHUB_OUTPUT"
    edit_package ".repository = \"$u\""
    run bash "$TMP/guard.sh"
    [ "$status" -eq 0 ]
  done
}

@test "guard: a package scope other than the repository owner is package_invalid" {
  package npm-publish
  OWNER=anderer-eigentuemer run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "package_invalid" ]
}

@test "guard: an unscoped package name is package_invalid" {
  package npm-publish
  edit_package '.name = "ungescopt"'
  run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "package_invalid" ]
}

@test "guard: a missing package.json is package_invalid" {
  mkdir -p "$TMP/leer"
  cd "$TMP/leer"
  run bash "$TMP/guard.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "package_invalid" ]
}

# ----- Job publish: Verify tarball -----
# Der Job publish checkt nichts aus und prueft das Artefakt des Build-Jobs
# erneut: SHA-256 und das Manifest AUS dem Tarball. Diese Tests bauen echte
# Tarballs aus den Fixtures und manipulieren sie wie ein veraendertes Artefakt.

# make_tarball <fixture> [jq-Ausdruck fuer package/package.json]
# Setzt WANT_NAME und WANT_SHA passend zum fertigen Tarball (so wie der
# Build-Job sie meldet) und legt ihn nach $NPM_STATE/in.
make_tarball() {
  local src="$TMP/tb-src" ; rm -rf "$src"; mkdir -p "$src"
  cp -R "$FIXTURES/$1/." "$src/"
  ( cd "$src" && npm pack --ignore-scripts --pack-destination "$TMP/tb-out" >/dev/null 2>&1 ) || ( mkdir -p "$TMP/tb-out" && cd "$src" && mkdir -p dist && echo x > dist/index.js && npm pack --ignore-scripts --pack-destination "$TMP/tb-out" >/dev/null )
  local tgz; tgz="$(ls "$TMP"/tb-out/*.tgz)"
  if [ -n "${2:-}" ]; then
    local x="$TMP/tb-x"; rm -rf "$x"; mkdir -p "$x"
    tar -xzf "$tgz" -C "$x"
    jq "$2" "$x/package/package.json" > "$x/p.json" && mv "$x/p.json" "$x/package/package.json"
    rm "$tgz"; tar -czf "$tgz" -C "$x" package
  fi
  mkdir -p "$NPM_STATE/in"; rm -f "$NPM_STATE"/in/*
  cp "$tgz" "$NPM_STATE/in/"
  WANT_NAME="$(basename "$tgz")"
  WANT_SHA="$(sha256sum "$tgz" | cut -d' ' -f1)"
  rm -rf "$TMP/tb-out"
  export WANT_NAME WANT_SHA
}

verify_setup() {
  export NPM_STATE="$RUNNER_TEMP/npm-publish"
  mkdir -p "$NPM_STATE"
  extract_step "Verify tarball" > "$TMP/verify.sh"
  cd "$NPM_STATE"
}

@test "publish: the step could be extracted at all" {
  verify_setup
  [ "$(wc -l < "$TMP/verify.sh")" -gt 50 ]
  grep -q 'artifact_mismatch' "$TMP/verify.sh"
}

@test "publish: an untouched tarball passes and names the file to publish" {
  verify_setup
  make_tarball npm-publish
  run bash "$TMP/verify.sh"
  [ "$status" -eq 0 ]
  grep -q "^tarball=$NPM_STATE/in/$WANT_NAME\$" "$GITHUB_OUTPUT"
}

@test "publish: a tarball whose content differs from the build job's sha256 is artifact_mismatch" {
  verify_setup
  make_tarball npm-publish
  printf 'tampered' >> "$NPM_STATE/in/$WANT_NAME"
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "artifact_mismatch" ]
}

@test "publish: another file name, a second file or no file is artifact_mismatch" {
  verify_setup
  make_tarball npm-publish
  WANT_NAME=other.tgz run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]; [ "$(reason)" = "artifact_mismatch" ]
  : > "$GITHUB_OUTPUT"
  : > "$NPM_STATE/in/extra.tgz"
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]; [ "$(reason)" = "artifact_mismatch" ]
  : > "$GITHUB_OUTPUT"
  rm -f "$NPM_STATE"/in/*
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]; [ "$(reason)" = "artifact_mismatch" ]
}

@test "publish: a manifest swapped inside the tarball is caught even when the sha matches (build job lied or was bypassed)" {
  verify_setup
  # sha passt zum manipulierten Tarball: nur die Manifest-Pruefung kann ihn ablehnen
  make_tarball npm-publish '.publishConfig = {"access": "public"}'
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]; [ "$(reason)" = "public_access" ]
  : > "$GITHUB_OUTPUT"
  make_tarball npm-publish '.publishConfig = {"registry": "https://registry.npmjs.org/"}'
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]; [ "$(reason)" = "public_registry" ]
  : > "$GITHUB_OUTPUT"
  make_tarball npm-publish '.version = "9.9.9"'
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]; [ "$(reason)" = "version_mismatch" ]
  : > "$GITHUB_OUTPUT"
  make_tarball npm-publish '.repository = "serverkraken/anderes-repo"'
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]; [ "$(reason)" = "repository_mismatch" ]
  : > "$GITHUB_OUTPUT"
  make_tarball npm-publish '.name = "@fremd/paket"'
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]; [ "$(reason)" = "package_invalid" ]
}

@test "publish: a tarball without package/package.json is package_invalid" {
  verify_setup
  mkdir -p "$TMP/leer/x" && echo hi > "$TMP/leer/x/a"
  tar -czf "$TMP/leer.tgz" -C "$TMP/leer" x
  mkdir -p "$NPM_STATE/in"; cp "$TMP/leer.tgz" "$NPM_STATE/in/leer.tgz"
  WANT_NAME=leer.tgz WANT_SHA="$(sha256sum "$TMP/leer.tgz" | cut -d' ' -f1)" run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]; [ "$(reason)" = "package_invalid" ]
}

@test "publish: an environment override of the registry is registry_override (no project files in this job)" {
  verify_setup
  make_tarball npm-publish
  NPM_CONFIG_REGISTRY=https://registry.npmjs.org/ run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]; [ "$(reason)" = "registry_override" ]
  : > "$GITHUB_OUTPUT"
  NPM_CONFIG_ACCESS=public run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]; [ "$(reason)" = "public_access" ]
}

# ----- Summary: Werte aus Eingaben und Paket werden gesaeubert -----

@test "summary: registry, working dir, package and version are reduced to a safe character set" {
  extract_step "Summary" > "$TMP/summary.sh"
  export NPM_STATE="$RUNNER_TEMP/npm-publish" GITHUB_STEP_SUMMARY="$TMP/summary.md"
  : > "$GITHUB_STEP_SUMMARY"
  cd "$TMP"
  WORKDIR='a`b|c' REGISTRY=$'https://x\n## injected `$(id)`' DRY_RUN=true \
    PKG='@o/p`|x' VERSION='1.0.0`|' REASON_VALIDATE='bad`reason' run bash "$TMP/summary.sh"
  [ "$status" -eq 0 ]
  ! grep -q '`[^`]*[`|$(][^`]*`.*injected' "$GITHUB_STEP_SUMMARY"
  ! grep -q '^## injected' "$GITHUB_STEP_SUMMARY"
  ! grep -q 'a`b' "$GITHUB_STEP_SUMMARY"
  grep -q 'Working dir:\*\* `a?b?c`' "$GITHUB_STEP_SUMMARY"
}
