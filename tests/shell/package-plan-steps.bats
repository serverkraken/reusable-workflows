#!/usr/bin/env bats

# Zwei Schritte des Jobs `plan` aus package.yml, als gezogene run-Rumpf:
#   signing-prereq  Vorbedingungen des Schluessel-Modus VOR dem ersten Build
#   resolve         Tag, Image-Praefix und Spielname
# Ohne die Vorpruefung bliebe bei fehlendem Secret ein veroeffentlichtes,
# unsigniertes Paket unter dem Release-Tag zurueck.

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  WORK="$(mktemp -d)"
  mkdir -p "$WORK/ws/.cosign"
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$REPO_ROOT/.github/workflows/package.yml" signing-prereq > "$WORK/prereq.sh"
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$REPO_ROOT/.github/workflows/package.yml" resolve > "$WORK/resolve.sh"
  [ -s "$WORK/prereq.sh" ] && [ -s "$WORK/resolve.sh" ]
  : > "$WORK/out"
}

teardown() {
  rm -rf "$WORK"
}

prereq() { (cd "$WORK/ws" && HAS_SOPS_AGE_KEY="$1" KEY_FILE="$2" bash "$WORK/prereq.sh"); }

resolve() {
  GAME="${GAME:-pakettest}" INPUT_TAG="${INPUT_TAG-}" REF_NAME="${REF_NAME-v1.2.3}" \
    INPUT_PREFIX="${INPUT_PREFIX-}" REPOSITORY="${REPOSITORY-ServerKraken/PaketTest}" \
    GITHUB_OUTPUT="$WORK/out" bash "$WORK/resolve.sh"
}

@test "prereq passes with the secret and an existing key file" {
  : > "$WORK/ws/.cosign/cosign.key.sops"
  run prereq true ".cosign/cosign.key.sops"
  [ "$status" -eq 0 ]
}

@test "prereq refuses a missing sops_age_key" {
  : > "$WORK/ws/.cosign/cosign.key.sops"
  run prereq false ".cosign/cosign.key.sops"
  [ "$status" -eq 1 ]
  [[ "$output" == *"sops_age_key"* ]]
}

@test "prereq refuses an empty secret flag" {
  : > "$WORK/ws/.cosign/cosign.key.sops"
  run prereq "" ".cosign/cosign.key.sops"
  [ "$status" -eq 1 ]
}

@test "prereq refuses a missing key file" {
  run prereq true ".cosign/missing.sops"
  [ "$status" -eq 1 ]
  [[ "$output" == *"key_file"* ]]
}

@test "prereq refuses a key file name with odd characters" {
  : > "$WORK/ws/.cosign/a b.sops"
  run prereq true ".cosign/a b.sops"
  [ "$status" -eq 1 ]
}

@test "resolve lowercases the repository and takes the ref name as tag" {
  run resolve
  [ "$status" -eq 0 ]
  [[ "$(cat "$WORK/out")" == *"tag=v1.2.3"* ]]
  [[ "$(cat "$WORK/out")" == *"prefix=serverkraken/pakettest"* ]]
}

@test "resolve prefers the input tag and prefix" {
  INPUT_TAG=v9.9.9 INPUT_PREFIX=Org/Mein-Paket run resolve
  [ "$status" -eq 0 ]
  [[ "$(cat "$WORK/out")" == *"tag=v9.9.9"* ]]
  [[ "$(cat "$WORK/out")" == *"prefix=org/mein-paket"* ]]
}

@test "resolve refuses an image prefix without owner" {
  INPUT_PREFIX=justone run resolve
  [ "$status" -eq 1 ]
  [[ "$output" == *"owner/name"* ]]
}

@test "resolve refuses a game name that is not a plain lowercase name" {
  for bad in "No" "Foo" "a b" 'a`b' "-x" "-foo" "x-" "foo-" "a: b" "123 " "1spiel" "a$(printf 'b%.0s' {1..63})"; do
    GAME="$bad" run resolve
    [ "$status" -eq 1 ]
    [[ "$output" == *"game muss"* ]]
  done
}

@test "resolve accepts plain game names" {
  for ok in pakettest openarena ut2004 a q3-arena "a$(printf 'b%.0s' {1..62})"; do
    GAME="$ok" run resolve
    [ "$status" -eq 0 ]
  done
}
