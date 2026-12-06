#!/usr/bin/env bats

# Unit-Tests für scripts/package-guard.sh. Das Skript liest nur die Umgebung,
# kein Netz, kein Stub. Jeder Ablehnungstest prüft den Meldungstext, damit eine
# vertauschte oder fehlende Regel rot wird.
#
# ID_TOKEN_URL ist ein Platzhalter; der Test prüft, dass er nie ausgegeben wird.

setup() {
  export PACKAGE_API=1
  export MODE=keyless
  export VISIBILITY=public
  export PRIVATE=false
  export ID_TOKEN_URL='https://token.example.invalid/placeholder'
  export CHECK_TOKEN=1

  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/package-guard.sh"
}

@test "guard passes keyless public with token" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "plan passes keyless public without token check" {
  export CHECK_TOKEN=0
  export ID_TOKEN_URL=''
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "guard refuses keyless for a private repository" {
  export VISIBILITY=private
  export PRIVATE=true
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::keyless nur für öffentliche Repos"* ]]
}

@test "guard refuses keyless for internal" {
  # Ohne Token: row 4 muss vor row 5 greifen, sonst stimmt die Meldung nicht.
  export VISIBILITY=internal
  export PRIVATE=true
  export ID_TOKEN_URL=''
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::keyless nur für öffentliche Repos"* ]]
}

@test "guard refuses keyless without id-token" {
  export ID_TOKEN_URL=''
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::Aufrufer gewährt kein id-token: write"* ]]
}

@test "guard passes key private without token" {
  export MODE=key
  export VISIBILITY=private
  export PRIVATE=true
  export ID_TOKEN_URL=''
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "guard refuses key private with token" {
  export MODE=key
  export VISIBILITY=private
  export PRIVATE=true
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::private Repos gewähren kein id-token: write (Vorlage)"* ]]
  [[ "$output" != *"$ID_TOKEN_URL"* ]]
}

@test "plan passes key private with token unchecked" {
  # Nur der Job guard trägt diese Regel; plan (CHECK_TOKEN=0) lässt sie durch.
  export MODE=key
  export VISIBILITY=private
  export PRIVATE=true
  export CHECK_TOKEN=0
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "guard refuses inconsistent visibility" {
  # Ohne Token: Zeile 3 muss vor Zeile 5 greifen.
  export MODE=keyless
  export VISIBILITY=public
  export PRIVATE=true
  export ID_TOKEN_URL=''
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::VISIBILITY 'public' does not match PRIVATE 'true'"* ]]
}

@test "guard refuses empty private flag" {
  # Keyless: Zeile 3 muss vor Zeile 4 greifen, sonst käme die Meldung zu keyless.
  export PRIVATE=''
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::VISIBILITY 'public' does not match PRIVATE ''"* ]]
}

@test "guard refuses empty visibility" {
  # Keyless: Zeile 3 muss vor Zeile 4 greifen (leer ≠ public).
  export VISIBILITY=''
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::VISIBILITY '' does not match PRIVATE 'false'"* ]]
}

@test "guard refuses an unknown mode" {
  # Gültige Sichtbarkeit wäre egal: Zeile 2 muss vor Zeile 3 greifen. Leere
  # Sichtbarkeit beweist die Reihenfolge.
  export MODE=bogus
  export VISIBILITY=''
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::MODE must be keyless or key and CHECK_TOKEN 0 or 1 (got MODE 'bogus', CHECK_TOKEN '1')"* ]]
}

@test "guard refuses an unknown token check flag" {
  export CHECK_TOKEN=2
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::MODE must be keyless or key and CHECK_TOKEN 0 or 1 (got MODE 'keyless', CHECK_TOKEN '2')"* ]]
}

@test "guard refuses an unknown package API" {
  # Ungültiger Modus: Zeile 1 muss vor Zeile 2 greifen.
  export PACKAGE_API=2
  export MODE=bogus
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::PACKAGE_API must be 1 (got '2')"* ]]
}
