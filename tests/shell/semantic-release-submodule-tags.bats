#!/usr/bin/env bats
# Tests fuer die Untermodul-Tags in .github/workflows/semantic-release.yml
# (Schritte "Validate submodule_tag_prefixes" und "Tag Go submodules").
#
# Wie semantic-release-float-tags.bats ziehen sie die run-Koerper mit awk aus
# dem YAML und fuehren sie gegen ein echtes bare-Repo aus: das Atom checkt zur
# Laufzeit das ADOPTER-Repo aus. Ein echter Release laesst sich in der PR-CI
# nicht ausloesen; failure-paths-nightly.yml und integration.yml decken nur den
# Trockenlauf ab, hier liegt die Abdeckung des echten Taggens.

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  WORKFLOW="$REPO_ROOT/.github/workflows/semantic-release.yml"
  TMP="$(mktemp -d)"
  extract_step "Validate submodule_tag_prefixes" > "$TMP/validate.sh"
  extract_step "Tag Go submodules" > "$TMP/tag.sh"
  extract_step "Pre-check Go submodules" > "$TMP/pre.sh"
  extract_step_float > "$TMP/float.sh"

  ORIGIN="$TMP/origin.git"
  WORK="$TMP/work"
  git init -q --bare "$ORIGIN"
  git init -q "$WORK"
  cd "$WORK"
  git config user.name ci
  git config user.email ci@example.com
  git remote add origin "$ORIGIN"
  mkdir -p sdk/go sdk/other
  echo "root" > file.txt
  printf 'module example.com/r/sdk/go\n\ngo 1.22\n' > sdk/go/go.mod
  printf 'module example.com/r/sdk/other\n\ngo 1.22\n' > sdk/other/go.mod
  git add -A && git commit -qm "release commit"
  git branch -M main
  echo "later" >> file.txt && git commit -qam "after the release"
  git push -q origin main
  RELEASE="$(git rev-parse HEAD~1)"
  HEAD_C="$(git rev-parse HEAD)"
  git tag v1.0.0 "$RELEASE"
  git push -q origin v1.0.0
  git tag -d v1.0.0 >/dev/null
  git checkout -q "$HEAD_C"        # der Lauf steht NICHT auf dem Release-Commit
  export GITHUB_OUTPUT="$TMP/out"
  : > "$GITHUB_OUTPUT"
  export NEW_TAG=v1.0.0 DRY_RUN=false PREFIXES='["sdk/go"]'
}

teardown() {
  cd /
  rm -rf "$TMP"
}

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

extract_step_float() { extract_step "Move floating major/minor tags"; }

remote_tag() { git -C "$ORIGIN" rev-list -n1 "$1" 2>/dev/null; }
commit_files() {  # Aenderungen als Release-Commit nachlegen und v1.0.0 darauf setzen
  git add -A && git commit -qm "$1"
  RELEASE="$(git rev-parse HEAD)"
  git tag -f v1.0.0 "$RELEASE" >/dev/null
  git push -q -f origin v1.0.0
  git tag -d v1.0.0 >/dev/null
}

@test "the steps could be extracted at all" {
  [ "$(wc -l < "$TMP/validate.sh")" -gt 8 ]
  [ "$(wc -l < "$TMP/tag.sh")" -gt 40 ]
  grep -q 'replace' "$TMP/tag.sh"
  grep -q 'refs/tags/\${sub}' "$TMP/tag.sh"
}

# ----- Validate submodule_tag_prefixes -----

@test "validate: empty and plain lists pass" {
  for v in '[]' '["sdk/go"]' '["sdk/go","tools/cli.v2","a_b"]'; do
    PREFIXES="$v" run bash "$TMP/validate.sh"
    [ "$status" -eq 0 ]
  done
}

@test "validate: malformed, escaping or hostile lists fail" {
  for v in '' 'sdk/go' '{}' '"sdk/go"' '[1]' '[""]' '["/abs"]' '["a/../b"]' '[".."]' '["./a"]' '["-x"]' '["a/-x"]' \
           '["a b"]' '["a;id"]' '["$(id)"]' '["sdk/go","sdk/go"]' '["a/"]' '["a//b"]' \
           '["a","b","c","d","e","f","g","h","i","j","k"]'; do
    PREFIXES="$v" run bash "$TMP/validate.sh"
    [ "$status" -ne 0 ]
  done
}

# ----- Tag Go submodules -----

@test "tags the release commit, not the checked-out HEAD, and reports the tag" {
  run bash "$TMP/tag.sh"
  [ "$status" -eq 0 ]
  [ "$(remote_tag sdk/go/v1.0.0)" = "$RELEASE" ]
  [ "$RELEASE" != "$HEAD_C" ]
  grep -qx 'submodule_tags=\["sdk/go/v1.0.0"\]' "$GITHUB_OUTPUT"
}

@test "tags several prefixes" {
  PREFIXES='["sdk/go","sdk/other"]' run bash "$TMP/tag.sh"
  [ "$status" -eq 0 ]
  [ "$(remote_tag sdk/go/v1.0.0)" = "$RELEASE" ]
  [ "$(remote_tag sdk/other/v1.0.0)" = "$RELEASE" ]
  grep -qx 'submodule_tags=\["sdk/go/v1.0.0","sdk/other/v1.0.0"\]' "$GITHUB_OUTPUT"
}

@test "an empty list creates nothing and reports []" {
  PREFIXES='[]' run bash "$TMP/tag.sh"
  [ "$status" -eq 0 ]
  grep -qx 'submodule_tags=\[\]' "$GITHUB_OUTPUT"
  [ -z "$(git -C "$ORIGIN" tag -l 'sdk/*')" ]
}

@test "a replace directive (single line) fails and creates no tag" {
  printf 'module example.com/r/sdk/go\n\ngo 1.22\n\nreplace example.com/x => ../x\n' > sdk/go/go.mod
  commit_files "replace"
  run bash "$TMP/tag.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"replace directive"* ]]
  [ -z "$(git -C "$ORIGIN" tag -l 'sdk/*')" ]
}

@test "a replace block, tab-indented, also fails" {
  printf 'module example.com/r/sdk/go\n\ngo 1.22\n\n\treplace (\n\t\texample.com/x => ../x\n\t)\n' > sdk/go/go.mod
  commit_files "replace block"
  run bash "$TMP/tag.sh"
  [ "$status" -ne 0 ]
  [ -z "$(git -C "$ORIGIN" tag -l 'sdk/*')" ]
}

@test "a commented-out replace and a module path containing the word are fine" {
  printf 'module example.com/r/replace/sdk/go\n\ngo 1.22\n\n// replace example.com/x => ../x\n' > sdk/go/go.mod
  commit_files "comment"
  run bash "$TMP/tag.sh"
  [ "$status" -eq 0 ]
}

@test "all prefixes are checked before any tag is created" {
  printf 'module example.com/r/sdk/other\n\nreplace a => ../a\n' > sdk/other/go.mod
  commit_files "second prefix broken"
  PREFIXES='["sdk/go","sdk/other"]' run bash "$TMP/tag.sh"
  [ "$status" -ne 0 ]
  # sdk/go waere in Ordnung, wurde aber nicht getaggt
  [ -z "$(git -C "$ORIGIN" tag -l 'sdk/*')" ]
}

@test "the check looks at the release commit, not at HEAD" {
  # HEAD (nach dem Release) hat ein replace, der Release-Commit nicht
  printf 'module example.com/r/sdk/go\n\nreplace a => ../a\n' > sdk/go/go.mod
  git commit -qam "replace after release"
  run bash "$TMP/tag.sh"
  [ "$status" -eq 0 ]
  [ "$(remote_tag sdk/go/v1.0.0)" = "$RELEASE" ]
}

@test "a go.mod that is missing in the release commit fails" {
  PREFIXES='["sdk/nicht-da"]' run bash "$TMP/tag.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"does not exist"* ]]
}

@test "a go.mod that exists only at HEAD fails (release commit is what counts)" {
  mkdir -p sdk/neu && printf 'module example.com/r/sdk/neu\n' > sdk/neu/go.mod
  git add -A && git commit -qm "new module after release"
  PREFIXES='["sdk/neu"]' run bash "$TMP/tag.sh"
  [ "$status" -ne 0 ]
}

@test "a symlinked go.mod fails" {
  rm sdk/go/go.mod && ln -s ../other/go.mod sdk/go/go.mod
  commit_files "symlink"
  run bash "$TMP/tag.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not a regular file"* ]]
}

@test "an existing tag on the same commit is a no-op, not an error" {
  git tag sdk/go/v1.0.0 "$RELEASE" && git push -q origin sdk/go/v1.0.0 && git tag -d sdk/go/v1.0.0 >/dev/null
  run bash "$TMP/tag.sh"
  [ "$status" -eq 0 ]
  grep -qx 'submodule_tags=\["sdk/go/v1.0.0"\]' "$GITHUB_OUTPUT"
}

@test "an existing tag on another commit is an error and is not moved" {
  git tag sdk/go/v1.0.0 "$HEAD_C" && git push -q origin sdk/go/v1.0.0 && git tag -d sdk/go/v1.0.0 >/dev/null
  run bash "$TMP/tag.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"never moved"* ]]
  [ "$(remote_tag sdk/go/v1.0.0)" = "$HEAD_C" ]
}

@test "a release tag that is not vX.Y.Z is refused" {
  for t in '' latest v1.0 'v1.0.0;id' 'sdk-v1.0.0'; do
    NEW_TAG="$t" run bash "$TMP/tag.sh"
    [ "$status" -ne 0 ]
  done
}

@test "a missing release tag is refused, like in the float step" {
  NEW_TAG=v9.9.9 run bash "$TMP/tag.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not found"* ]]
}

@test "prerelease tags are tagged too" {
  git tag v1.1.0-rc.1 "$RELEASE" && git push -q origin v1.1.0-rc.1 && git tag -d v1.1.0-rc.1 >/dev/null
  NEW_TAG=v1.1.0-rc.1 run bash "$TMP/tag.sh"
  [ "$status" -eq 0 ]
  [ "$(remote_tag sdk/go/v1.1.0-rc.1)" = "$RELEASE" ]
}

@test "dry run checks go.mod at HEAD but creates no tag and reports []" {
  DRY_RUN=true NEW_TAG='' run bash "$TMP/tag.sh"
  [ "$status" -eq 0 ]
  [ -z "$(git -C "$ORIGIN" tag -l 'sdk/*')" ]
  grep -qx 'submodule_tags=\[\]' "$GITHUB_OUTPUT"
}

@test "dry run still fails on a replace directive" {
  printf 'module example.com/r/sdk/go\n\nreplace a => ../a\n' > sdk/go/go.mod
  git commit -qam "replace at head"
  DRY_RUN=true NEW_TAG='' run bash "$TMP/tag.sh"
  [ "$status" -ne 0 ]
}

@test "coexists with the float step: v1, v1.0 and the submodule tag all land on the release commit" {
  NEW_TAG=v1.0.0 bash "$TMP/float.sh" >/dev/null
  run bash "$TMP/tag.sh"
  [ "$status" -eq 0 ]
  [ "$(remote_tag v1)" = "$RELEASE" ]
  [ "$(remote_tag v1.0)" = "$RELEASE" ]
  [ "$(remote_tag sdk/go/v1.0.0)" = "$RELEASE" ]
  # und die Float-Tags blieben unberuehrt, als das Untermodul-Tag entstand
  [ "$(remote_tag v1.0.0)" = "$RELEASE" ]
}

# ----- Pre-check Go submodules (vor release-please, gegen HEAD) -----

@test "pre-check: the same check_prefix text sits in both steps" {
  fn() { awk '/^# --- check_prefix/ {on=1} on {print} /^}$/ && on {exit}' "$1"; }
  [ -n "$(fn "$TMP/pre.sh")" ]
  [ "$(fn "$TMP/pre.sh")" = "$(fn "$TMP/tag.sh")" ]
}

@test "pre-check: valid submodules at HEAD pass and create nothing" {
  run bash "$TMP/pre.sh"
  [ "$status" -eq 0 ]
  [ -z "$(git -C "$ORIGIN" tag -l 'sdk/*')" ]
}

@test "pre-check: a replace directive at HEAD fails before any release exists" {
  printf 'module example.com/r/sdk/go\n\nreplace a => ../a\n' > sdk/go/go.mod
  git commit -qam "replace at head"
  run bash "$TMP/pre.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"replace directive"* ]]
}

@test "pre-check: a missing go.mod and a module path that does not fit fail" {
  PREFIXES='["sdk/nicht-da"]' run bash "$TMP/pre.sh"
  [ "$status" -ne 0 ]
  printf 'module example.com/r/falsch\n' > sdk/go/go.mod
  git commit -qam "wrong module"
  run bash "$TMP/pre.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"must end in /sdk/go"* ]]
}

@test "pre-check: a /vN module suffix with N >= 2 is accepted, /v1 and /v0 are not" {
  printf 'module example.com/r/sdk/go/v2\n' > sdk/go/go.mod; git commit -qam v2
  run bash "$TMP/pre.sh"; [ "$status" -eq 0 ]
  printf 'module example.com/r/sdk/go/v1\n' > sdk/go/go.mod; git commit -qam v1
  run bash "$TMP/pre.sh"; [ "$status" -ne 0 ]
}

# ----- module-Zeile gegen den Release-Tag -----

@test "module: a path that does not end in the prefix fails and creates no tag" {
  printf 'module example.com/r/sdk/anders\n' > sdk/go/go.mod
  commit_files "wrong module"
  run bash "$TMP/tag.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"must end in /sdk/go"* ]]
  [ -z "$(git -C "$ORIGIN" tag -l 'sdk/*')" ]
}

@test "module: a v1 release rejects a /v2 suffix, a v2 release requires /v2" {
  printf 'module example.com/r/sdk/go/v2\n' > sdk/go/go.mod
  commit_files "v2 module"
  run bash "$TMP/tag.sh"                      # Tag v1.0.0, Modul endet auf /v2
  [ "$status" -ne 0 ]
  git tag v2.0.0 "$RELEASE" && git push -q origin v2.0.0 && git tag -d v2.0.0 >/dev/null
  NEW_TAG=v2.0.0 run bash "$TMP/tag.sh"
  [ "$status" -eq 0 ]
  [ "$(remote_tag sdk/go/v2.0.0)" = "$RELEASE" ]
}

@test "module: a v2 release with a module path without /v2 fails" {
  git tag v2.0.0 "$RELEASE" && git push -q origin v2.0.0 && git tag -d v2.0.0 >/dev/null
  NEW_TAG=v2.0.0 run bash "$TMP/tag.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"/sdk/go/v2"* ]]
  [ -z "$(git -C "$ORIGIN" tag -l 'sdk/*')" ]
}

@test "module: a quoted module path and a leading comment are read correctly; a missing module line fails" {
  printf '// kommentar\nmodule "example.com/r/sdk/go"\n' > sdk/go/go.mod
  commit_files "quoted"
  run bash "$TMP/tag.sh"; [ "$status" -eq 0 ]
  printf 'go 1.22\n' > sdk/go/go.mod
  commit_files "no module"
  git tag -d sdk/go/v1.0.0 >/dev/null 2>&1 || true
  run bash "$TMP/tag.sh"; [ "$status" -ne 0 ]
  [[ "$output" == *"no module line"* ]]
}
