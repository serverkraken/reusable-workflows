#!/usr/bin/env bash
# scripts/package-guard.sh — Waechter fuer Sichtbarkeit und Token im Paket-Workflow
#
# Verhindert, dass ein privates Repo keyless signiert und damit sein Name im
# oeffentlichen Rekor-Log landet. Die Regeln stehen in fester Reihenfolge; die
# erste zutreffende Zeile gewinnt, Unbekanntes und Leeres wird abgelehnt.
#
# Laeuft aus dem Katalog-Checkout am Commit catalog_sha. Liest nur die Umgebung,
# fragt kein Netz ab und bestimmt nicht selbst, von welchem Katalog-Commit es kommt.
# Den Wert von ID_TOKEN_URL gibt es nie aus, nur die Tatsache, ob er leer ist.
#
# Eingabe (Umgebung):
#   PACKAGE_API     muss 1 sein
#   MODE            keyless | key
#   VISIBILITY      github.event.repository.visibility
#   PRIVATE         github.event.repository.private
#   ID_TOKEN_URL    ACTIONS_ID_TOKEN_REQUEST_URL, darf leer sein
#   CHECK_TOKEN     1 nur in den Jobs guard und sign-keyless, sonst 0
# Tests: tests/shell/package-guard.bats
#
# Keine Werte in Meldungen: Eingaben kommen aus dem Aufrufer. Trace aus bleibt,
# damit die URL nicht in Debug-Ausgaben landet.
set +x
set -euo pipefail

fail() { echo "::error::$*" >&2; exit 1; }

# Regel 1
[[ "${PACKAGE_API:-}" == "1" ]] || fail "PACKAGE_API muss 1 sein"
# Regel 2
[[ "${MODE:-}" =~ ^(keyless|key)$ && "${CHECK_TOKEN:-}" =~ ^[01]$ ]] || fail "MODE muss keyless oder key sein, CHECK_TOKEN muss 0 oder 1 sein"
# Regel 3
[[ "${VISIBILITY:-}:${PRIVATE:-}" =~ ^(public:false|private:true|internal:true)$ ]] || fail "Sichtbarkeit nicht eindeutig (erlaubt: public/false, private/true, internal/true)"
# Regel 4
[[ "${MODE}" != keyless || "${VISIBILITY}" == public ]] || fail "keyless nur für öffentliche Repos"
# Regel 5
[[ "${MODE}" != keyless || "${CHECK_TOKEN}" != 1 || -n "${ID_TOKEN_URL:-}" ]] || fail "Aufrufer gewährt kein id-token: write"
# Regel 6
[[ "${MODE}" != key || "${CHECK_TOKEN}" != 1 || "${PRIVATE}" != true || -z "${ID_TOKEN_URL:-}" ]] || fail "private Repos gewähren kein id-token: write (Vorlage)"
