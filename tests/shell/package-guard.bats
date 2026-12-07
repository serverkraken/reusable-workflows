#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

# Unit-Tests für scripts/package-guard.sh. Das Skript liest nur die Umgebung,
# kein Netz, kein Stub. Jeder Ablehnungstest prüft den Meldungstext, damit eine
# vertauschte oder fehlende Regel rot wird. Jeder Test mit gesetzter
# ID_TOKEN_URL prüft, dass deren Wert nie in der Ausgabe steht.

setup() {
  export PACKAGE_API=1
  export MODE=keyless
  export VISIBILITY=public
  export PRIVATE=false
  export ID_TOKEN_URL='https://token.example.invalid/placeholder'
  export CHECK_TOKEN=1

  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/package-guard.sh"
}

# Erfolg: rc 0 und keine Ausgabe.
assert_silent_pass() {
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# Ablehnung: rc 1, die GANZE Ausgabe ist genau die Meldung $1 (kein Teilstring:
# eine zusaetzliche Zeile, etwa ein Workflow-Befehl aus einer Eingabe, wird rot),
# URL-Wert nie in der Ausgabe.
assert_refused() {
  [ "$status" -eq 1 ]
  [ "$output" = "::error::$1" ]
  [[ -z "$ID_TOKEN_URL" || "$output" != *"$ID_TOKEN_URL"* ]]
}

MSG_PACKAGE_API='PACKAGE_API muss 1 sein'
MSG_MODE='MODE muss keyless oder key sein, CHECK_TOKEN muss 0 oder 1 sein'
MSG_VISIBILITY='Sichtbarkeit nicht eindeutig (erlaubt: public/false, private/true, internal/true)'
MSG_KEYLESS='keyless nur für öffentliche Repos'
MSG_NO_TOKEN='Aufrufer gewährt kein id-token: write'
MSG_KEY_PRIVATE='private Repos gewähren kein id-token: write (Vorlage)'

# --- Erfolgsfälle -----------------------------------------------------------

@test "guard passes keyless public with token" {
  run bash "$SCRIPT"
  assert_silent_pass
}

@test "plan passes keyless public without token check" {
  export CHECK_TOKEN=0
  export ID_TOKEN_URL=''
  run bash "$SCRIPT"
  assert_silent_pass
}

@test "guard passes key private without token" {
  export MODE=key
  export VISIBILITY=private
  export PRIVATE=true
  export ID_TOKEN_URL=''
  run bash "$SCRIPT"
  assert_silent_pass
}

@test "guard passes key public with token" {
  # Nur für privat ist Schlüsselmodus mit Token verboten; öffentlich bleibt erlaubt.
  export MODE=key
  run bash "$SCRIPT"
  assert_silent_pass
}

@test "plan passes key private with token unchecked" {
  # Nur der Job guard trägt diese Regel; plan (CHECK_TOKEN=0) lässt sie durch.
  export MODE=key
  export VISIBILITY=private
  export PRIVATE=true
  export CHECK_TOKEN=0
  run bash "$SCRIPT"
  assert_silent_pass
}

# --- Regel 4: keyless nur für öffentlich ------------------------------------

@test "guard refuses keyless for a private repository" {
  export VISIBILITY=private
  export PRIVATE=true
  run bash "$SCRIPT"
  assert_refused "$MSG_KEYLESS"
}

@test "guard refuses keyless for internal" {
  # Ohne Token: Regel 4 muss vor Regel 5 greifen, sonst stimmt die Meldung nicht.
  export VISIBILITY=internal
  export PRIVATE=true
  export ID_TOKEN_URL=''
  run bash "$SCRIPT"
  assert_refused "$MSG_KEYLESS"
}

# --- Regel 5: keyless braucht id-token -------------------------------------

@test "guard refuses keyless without id-token" {
  export ID_TOKEN_URL=''
  run bash "$SCRIPT"
  assert_refused "$MSG_NO_TOKEN"
}

@test "guard refuses keyless with unset id-token" {
  unset ID_TOKEN_URL
  run bash "$SCRIPT"
  assert_refused "$MSG_NO_TOKEN"
}

# --- Regel 6: key privat mit Token -----------------------------------------

@test "guard refuses key private with token" {
  export MODE=key
  export VISIBILITY=private
  export PRIVATE=true
  run bash "$SCRIPT"
  assert_refused "$MSG_KEY_PRIVATE"
}

@test "guard refuses key internal with token" {
  export MODE=key
  export VISIBILITY=internal
  export PRIVATE=true
  run bash "$SCRIPT"
  assert_refused "$MSG_KEY_PRIVATE"
}

# --- Regel 3: Sichtbarkeit ---------------------------------------------------

@test "guard refuses inconsistent visibility" {
  # Ohne Token: Regel 3 muss vor Regel 5 greifen.
  export MODE=keyless
  export VISIBILITY=public
  export PRIVATE=true
  export ID_TOKEN_URL=''
  run bash "$SCRIPT"
  assert_refused "$MSG_VISIBILITY"
}

@test "guard refuses private with private flag false" {
  # Diese Paarung umgeht Regel 6 (sie schaut auf PRIVATE); Regel 3 muss sie fangen.
  export MODE=key
  export VISIBILITY=private
  export PRIVATE=false
  run bash "$SCRIPT"
  assert_refused "$MSG_VISIBILITY"
}

@test "guard refuses internal with private flag false" {
  export MODE=key
  export VISIBILITY=internal
  export PRIVATE=false
  run bash "$SCRIPT"
  assert_refused "$MSG_VISIBILITY"
}

@test "guard refuses empty private flag" {
  # Keyless: Regel 3 muss vor Regel 4 greifen.
  export PRIVATE=''
  run bash "$SCRIPT"
  assert_refused "$MSG_VISIBILITY"
}

@test "guard refuses empty visibility" {
  # Keyless: Regel 3 muss vor Regel 4 greifen (leer ≠ public).
  export VISIBILITY=''
  run bash "$SCRIPT"
  assert_refused "$MSG_VISIBILITY"
}

@test "guard refuses unset visibility" {
  unset VISIBILITY
  run --separate-stderr bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [ -z "$output" ]
  [[ "$stderr" == *"::error::$MSG_VISIBILITY"* ]]
}

@test "guard refuses unset private flag" {
  unset PRIVATE
  run bash "$SCRIPT"
  assert_refused "$MSG_VISIBILITY"
}

@test "guard refuses Public with capital letter" {
  export VISIBILITY=Public
  run bash "$SCRIPT"
  assert_refused "$MSG_VISIBILITY"
}

@test "guard refuses public with trailing space" {
  export VISIBILITY='public '
  run bash "$SCRIPT"
  assert_refused "$MSG_VISIBILITY"
}

@test "guard refuses True as private flag" {
  export MODE=key
  export VISIBILITY=private
  export PRIVATE=True
  run bash "$SCRIPT"
  assert_refused "$MSG_VISIBILITY"
}

@test "guard refuses falsex as private flag" {
  export PRIVATE=falsex
  run bash "$SCRIPT"
  assert_refused "$MSG_VISIBILITY"
}

@test "guard refuses xpublic as visibility" {
  export VISIBILITY=xpublic
  run bash "$SCRIPT"
  assert_refused "$MSG_VISIBILITY"
}

# --- Regel 2: MODE und CHECK_TOKEN -----------------------------------------

@test "guard refuses an unknown mode" {
  # Leere Sichtbarkeit beweist, dass Regel 2 vor Regel 3 greift.
  export MODE=bogus
  export VISIBILITY=''
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
}

@test "guard refuses keyless-x as mode" {
  export MODE=keyless-x
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
}

@test "guard refuses keys as mode" {
  export MODE=keys
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
}

@test "guard refuses capitalised Keyless as mode" {
  export MODE=Keyless
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
}

@test "guard refuses KEYLESS as mode" {
  export MODE=KEYLESS
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
}

@test "guard refuses key with trailing space as mode" {
  export MODE='key '
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
}

@test "guard refuses key with leading space as mode" {
  export MODE=' key'
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
}

@test "guard refuses an unknown token check flag" {
  export CHECK_TOKEN=2
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
}

@test "guard refuses CHECK_TOKEN 10" {
  export CHECK_TOKEN=10
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
}

@test "guard refuses CHECK_TOKEN with trailing space" {
  export CHECK_TOKEN='1 '
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
}

@test "guard refuses unset mode" {
  unset MODE
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
}

# --- Regel 1: PACKAGE_API ---------------------------------------------------

@test "guard refuses an unknown package API" {
  # Ungültiger Modus: Regel 1 muss vor Regel 2 greifen.
  export PACKAGE_API=2
  export MODE=bogus
  run bash "$SCRIPT"
  assert_refused "$MSG_PACKAGE_API"
}

@test "guard refuses unset package API" {
  unset PACKAGE_API
  run bash "$SCRIPT"
  assert_refused "$MSG_PACKAGE_API"
}

@test "guard refuses empty package API" {
  export PACKAGE_API=''
  run bash "$SCRIPT"
  assert_refused "$MSG_PACKAGE_API"
}

@test "guard refuses package API 01" {
  export PACKAGE_API=01
  run bash "$SCRIPT"
  assert_refused "$MSG_PACKAGE_API"
}

# --- Ausgabe und Trace -------------------------------------------------------

@test "guard never echoes an input into a workflow command" {
  # MODE kommt aus dem Aufrufer. Eine Zeile `::notice::` darin darf nie als
  # eigene Zeile in der Ausgabe landen: GitHub wuerde sie als Befehl auswerten.
  export MODE=$'x\n::notice::injected'
  run bash "$SCRIPT"
  assert_refused "$MSG_MODE"
  [[ "$output" != *"::notice::"* ]]
}

@test "guard does not trace the token url" {
  # SHELLOPTS=xtrace aus der Umgebung darf die URL nicht in den Trace bringen.
  run env SHELLOPTS=xtrace bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" != *"$ID_TOKEN_URL"* ]]
}

@test "guard does not trace the token url on refusal" {
  export MODE=key
  export VISIBILITY=private
  export PRIVATE=true
  run env SHELLOPTS=xtrace bash "$SCRIPT"
  # Der Trace zeigt nur das eigene `set +x`; danach ist er aus.
  [ "$status" -eq 1 ]
  [ "$output" = "+ set +x"$'\n'"::error::$MSG_KEY_PRIVATE" ]
  [[ "$output" != *"$ID_TOKEN_URL"* ]]
}
