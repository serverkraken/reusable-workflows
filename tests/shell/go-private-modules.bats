#!/usr/bin/env bats
# scripts/go-private-modules.sh: Eingabe private_go_repos der Go-Atome (test-go, lint-go) prüfen und für den
# Token-Schritt aufbereiten. Ausgaben als key=value-Zeilen wie für $GITHUB_OUTPUT.

setup() {
  SH="$BATS_TEST_DIRNAME/../../scripts/go-private-modules.sh"
}

@test "leere Liste: kein privater Zugang, kein Secret nötig" {
  REPOS='[]' CLIENT_ID='' PRIVATE_KEY='' run bash "$SH"
  [ "$status" -eq 0 ]
  echo "$output" | grep -qx "enabled=false"
  ! echo "$output" | grep -q "^repositories="
}

@test "ein Repo: Kommaliste und GOPRIVATE genau dieses Repos" {
  REPOS='["arena"]' CLIENT_ID='id' PRIVATE_KEY='key' run bash "$SH"
  [ "$status" -eq 0 ]
  echo "$output" | grep -qx "enabled=true"
  echo "$output" | grep -qx "repositories=arena"
  echo "$output" | grep -qx "goprivate=github.com/serverkraken/arena"
}

@test "zwei Repos" {
  REPOS='["arena","arena-sdk"]' CLIENT_ID='id' PRIVATE_KEY='key' run bash "$SH"
  [ "$status" -eq 0 ]
  echo "$output" | grep -qx "repositories=arena,arena-sdk"
  echo "$output" | grep -qx "goprivate=github.com/serverkraken/arena,github.com/serverkraken/arena-sdk"
}

@test "Liste ohne Secrets bricht laut ab" {
  REPOS='["arena"]' CLIENT_ID='' PRIVATE_KEY='' run bash "$SH"
  [ "$status" -ne 0 ]
  echo "$output" | grep -q "release_please_app_client_id"
}

@test "kein JSON-Array bricht ab" {
  REPOS='arena' CLIENT_ID='id' PRIVATE_KEY='key' run bash "$SH"
  [ "$status" -ne 0 ]
}

@test "Name mit Pfad oder Org bricht ab" {
  for bad in '["serverkraken/arena"]' '["../x"]' '[""]' '["a b"]' '[1]'; do
    REPOS="$bad" CLIENT_ID='id' PRIVATE_KEY='key' run bash "$SH"
    [ "$status" -ne 0 ] || { echo "angenommen: $bad"; return 1; }
  done
}
