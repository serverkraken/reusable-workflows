#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031  # jeder @test laeuft in einer Subshell, Exporte sind Absicht

bats_require_minimum_version 1.5.0

load 'lib/assertions'
# Unit-Tests für scripts/package-sign.sh. `cosign`, `docker` (sops und oras) und
# `curl` (OIDC-Token) sind Stubs. Sie protokollieren Argumente nach $ARGLOG,
# Stdin nach $STDINLOG und Umgebungs-Fakten nach $ENVLOG. Die Logs liegen
# ausserhalb von $RUNNER_TEMP und $TMPDIR, damit "keine Schluesseldatei" pruefbar
# bleibt. Jeder Ablehnungstest prueft den Meldungstext und dass cosign nicht
# aufgerufen wurde, wo das Skript vor dem Signieren abbrechen muss.

KEY_TEXT='-----BEGIN ENCRYPTED SIGSTORE PRIVATE KEY-----
c2VjcmV0LWtleS1ib2R5LW5pZW1hbHMtYXVzZ2ViZW4=
-----END ENCRYPTED SIGSTORE PRIVATE KEY-----'
SOPS_KEY_VALUE='AGE-SECRET-KEY-1QQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQ'
REG_TOKEN='reg-tok-0123456789'
CATALOG_COMMIT='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
OTHER_COMMIT='cccccccccccccccccccccccccccccccccccccccc'
BUNDLE_MT='application/vnd.dev.sigstore.bundle.v0.3+json'
REQ_TOKEN='req-tok-abcdef'

# base64url ohne Auffuellung, wie in einem JWT.
b64url() { printf '%s' "$1" | base64 | tr -d '\r\n=' | tr '+/' '-_'; }

# JWT mit dem Payload $1. Die Signatur ist ein Fuellwert, der nie ausgegeben werden darf.
make_jwt() { printf '%s.%s.%s' "$(b64url '{"alg":"RS256"}')" "$(b64url "$1")" "SIGNATUREPART_never_print_1234"; }

setup() {
  TESTDIR="$(mktemp -d)"
  BINDIR="$TESTDIR/bin"; LOGDIR="$TESTDIR/log"
  mkdir -p "$BINDIR" "$LOGDIR" "$TESTDIR/runner" "$TESTDIR/tmp" "$TESTDIR/work"
  ARGLOG="$LOGDIR/arglog"; : > "$ARGLOG"
  STDINLOG="$LOGDIR/stdinlog"; : > "$STDINLOG"
  ENVLOG="$LOGDIR/envlog"; : > "$ENVLOG"
  KEY_SHA="$(printf '%s' "$KEY_TEXT" | shasum -a 256 | cut -d' ' -f1)"
  export ARGLOG STDINLOG ENVLOG KEY_TEXT BUNDLE_MT

  cat > "$BINDIR/cosign" <<'EOF'
#!/usr/bin/env bash
echo "cosign $*" >> "$ARGLOG"
{
  echo "cosign-key-sha=$(printf '%s' "${COSIGN_PRIVATE_KEY-}" | shasum -a 256 | cut -d' ' -f1)"
  echo "cosign-password=[${COSIGN_PASSWORD-unset}]"
  echo "cosign-sops-env=${SOPS_AGE_KEY:+set}"
  echo "cosign-registry-env=${REGISTRY_TOKEN:+set}"
  echo "cosign-oidc-token-env=[${ACTIONS_ID_TOKEN_REQUEST_TOKEN:+set}]"
  echo "cosign-oidc-url-env=[${ACTIONS_ID_TOKEN_REQUEST_URL:+set}]"
  echo "cosign-sigstore-token-env=[${SIGSTORE_ID_TOKEN:+set}]"
} >> "$ENVLOG"
if [[ "${COSIGN_FAIL_ON:-}" == "$(grep -c '^cosign ' "$ARGLOG")" ]]; then
  echo "cosign: signing failed" >&2; exit 1
fi
exit 0
EOF
  cat > "$BINDIR/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >> "$ARGLOG"
cat >> "$STDINLOG"
case "$*" in
  "pull "*)
    [[ "${PULL_EXIT:-0}" -eq 0 ]] || exit "$PULL_EXIT" ;;
  *" decrypt "*)
    {
      echo "sops-age-env=${SOPS_AGE_KEY:+set}"
      echo "sops-registry-env=[${REGISTRY_TOKEN:+set}]"
      echo "sops-oidc-env=[${ACTIONS_ID_TOKEN_REQUEST_TOKEN:+set}]"
    } >> "$ENVLOG"
    if [[ "${SOPS_EXIT:-0}" -ne 0 ]]; then
      echo "sops: failed to decrypt" >&2
      [[ -z "${SOPS_PARTIAL:-}" ]] || { printf '%s\n' "$KEY_TEXT"; printf '%s\n' "$KEY_TEXT" >&2; }
      exit "$SOPS_EXIT"
    fi
    printf '%s\n' "${SOPS_OUT-$KEY_TEXT}" ;;
  *" discover "*)
    {
      echo "discover-key-env=${COSIGN_PRIVATE_KEY:+set}"
      echo "discover-sops-env=${SOPS_AGE_KEY:+set}"
      echo "discover-oidc-env=[${ACTIONS_ID_TOKEN_REQUEST_TOKEN:+set}]"
    } >> "$ENVLOG"
    # Zaehler ueber alle Subjects: die ersten DISCOVER_FAIL_UNTIL Aufrufe scheitern,
    # die ersten NOBUNDLE_UNTIL Aufrufe liefern eine leere Liste.
    n=$(cat "$DISCOVERCOUNT" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$DISCOVERCOUNT"
    [[ "${DISCOVER_EXIT:-0}" -eq 0 ]] || exit "$DISCOVER_EXIT"
    [[ "$n" -gt "${DISCOVER_FAIL_UNTIL:-0}" ]] || exit 1
    if [[ "$n" -le "${NOBUNDLE_UNTIL:-0}" ]]; then
      printf '{"reference":"x","referrers":[]}\n'
    elif [[ -n "${NOBUNDLE_FOR:-}" && "$*" == *"$NOBUNDLE_FOR"* ]]; then
      printf '{"reference":"x","referrers":[]}\n'
    elif [[ -n "${WRONGTYPE_FOR:-}" && "$*" == *"$WRONGTYPE_FOR"* ]]; then
      printf '{"reference":"x","referrers":[{"artifactType":"application/vnd.other+json","digest":"sha256:%064d"}]}\n' 0
    elif [[ -n "${OLDKEY_FOR:-}" && "$*" == *"$OLDKEY_FOR"* ]]; then
      printf '{"manifests":[{"artifactType":"%s","digest":"sha256:%064d"}]}\n' "$BUNDLE_MT" 0
    else
      printf '{"reference":"x","referrers":[{"artifactType":"%s","digest":"sha256:%064d"}]}\n' "$BUNDLE_MT" 0
    fi ;;
  *) echo "docker stub: unexpected args: $*" >&2; exit 99 ;;
esac
EOF
  cat > "$BINDIR/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl $*" >> "$ARGLOG"
echo "curl-registry-env=[${REGISTRY_TOKEN:+set}]" >> "$ENVLOG"
cat >> "$STDINLOG"
[[ "${CURL_EXIT:-0}" -eq 0 ]] || exit "$CURL_EXIT"
printf '%s' "$CURL_BODY"
EOF
  cat > "$BINDIR/sleep" <<'EOF'
#!/usr/bin/env bash
echo "sleep $*" >> "$ARGLOG"
EOF
  chmod +x "$BINDIR/cosign" "$BINDIR/docker" "$BINDIR/curl" "$BINDIR/sleep"
  DISCOVERCOUNT="$LOGDIR/discovercount"; export DISCOVERCOUNT

  export PATH="$BINDIR:$PATH"
  export RUNNER_TEMP="$TESTDIR/runner" TMPDIR="$TESTDIR/tmp"
  export PACKAGE_API=1 MODE=keyless CHECK_TOKEN=1
  export VISIBILITY=public PRIVATE=false
  export ACTIONS_ID_TOKEN_REQUEST_URL='https://token.example.invalid/idtoken?api-version=2.0'
  export BUNDLE_RETRY_STEP=0
  export ACTIONS_ID_TOKEN_REQUEST_TOKEN="$REQ_TOKEN"
  export CATALOG_SHA="$CATALOG_COMMIT"
  export ORAS_IMAGE='ghcr.io/oras-project/oras:v1.4.0@sha256:5fabb4e523de1781443c227fca62782a51aeacd044413c07f54dc64935d7f013'
  export REGISTRY_USER=octocat REGISTRY_TOKEN="$REG_TOKEN"
  S1="ghcr.io/serverkraken/gen/game@sha256:$(printf '1%.0s' {1..64})"
  S2="ghcr.io/serverkraken/gen/adapter@sha256:$(printf '2%.0s' {1..64})"
  S3="ghcr.io/serverkraken/gen/package@sha256:$(printf '3%.0s' {1..64})"
  export SUBJECTS="$S1
$S2
$S3"
  set_claims "{\"job_workflow_sha\":\"$CATALOG_COMMIT\",\"repository_visibility\":\"public\"}"

  printf 'encrypted\n' > "$TESTDIR/work/cosign.key.sops.json"
  export KEY_FILE="$TESTDIR/work/cosign.key.sops.json"
  export SOPS_IMAGE='ghcr.io/getsops/sops:v3.10.2@sha256:4444444444444444444444444444444444444444444444444444444444444444'
  export SOPS_AGE_KEY="$SOPS_KEY_VALUE"
  export SIGNING_CONFIG="$BATS_TEST_DIRNAME/../../configs/sigstore/signing-config-key.json"
  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/package-sign.sh"
}
teardown() { rm -rf "$TESTDIR"; }

# Der OIDC-Token, den der curl-Stub liefert, traegt die Claims $1.
set_claims() {
  JWT="$(make_jwt "$1")"
  export JWT
  export CURL_BODY="{\"count\":1,\"value\":\"$JWT\"}"
}

use_key_mode() {
  export MODE=key VISIBILITY=private PRIVATE=true
  unset ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN
}

sign_calls() { grep -c '^cosign sign ' "$ARGLOG" || true; }
no_cosign_call() { [ "$(grep -c '^cosign ' "$ARGLOG" || true)" -eq 0 ]; }

# Nichts, was geheim ist, steht in $output, in den Argumenten oder in einer Datei
# unter $RUNNER_TEMP und $TMPDIR. Das Token der Anfrage geht nur ueber stdin.
assert_no_secret_leak() {
  local s
  for s in "$KEY_TEXT" 'c2VjcmV0LWtleS1ib2R5' "$SOPS_KEY_VALUE" "$REG_TOKEN" "$REQ_TOKEN" "$JWT" 'SIGNATUREPART_never_print_1234'; do
    [[ "$output" != *"$s"* ]]
    refute_grep -qF -- "$s" "$ARGLOG"
  done
  [ -z "$(ls -A "$RUNNER_TEMP")" ]
  [ -z "$(ls -A "$TMPDIR")" ]
}

# --- keyless ------------------------------------------------------------------

@test "keyless signs exactly the three subjects" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(sign_calls)" -eq 3 ]
  grep -qxF -- "cosign sign --yes $S1" "$ARGLOG"
  grep -qxF -- "cosign sign --yes $S2" "$ARGLOG"
  grep -qxF -- "cosign sign --yes $S3" "$ARGLOG"
  refute_grep -q -e '--key' -e '--recursive' -e '--signing-config' "$ARGLOG"
  # kein Schluesselmaterial im keyless-Pfad, kein Registry-Token im Prozess von cosign
  [ "$(grep -c '^cosign-key-sha=e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855$' "$ENVLOG")" -eq 3 ]
  refute_grep -q -e 'cosign-registry-env=set' -e 'cosign-sops-env=set' "$ENVLOG"
  # cosign braucht Request-Token und -URL fuer den GitHub-Provider (sonst Device-Flow)
  [ "$(grep -c '^cosign-oidc-token-env=\[set\]$' "$ENVLOG")" -eq 3 ]
  [ "$(grep -c '^cosign-oidc-url-env=\[set\]$' "$ENVLOG")" -eq 3 ]
}

@test "keyless keeps a foreign SIGSTORE_ID_TOKEN away from cosign" {
  # Ein gesetztes SIGSTORE_ID_TOKEN wuerde cosign statt des GitHub-Providers nutzen.
  SIGSTORE_ID_TOKEN='foreign-sigstore-token' run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^cosign-sigstore-token-env=\[\]$' "$ENVLOG")" -eq 3 ]
  [[ "$output" != *"foreign-sigstore-token"* ]]
  refute_grep -qF -- "foreign-sigstore-token" "$ARGLOG"
}

@test "keyless stops at the guard for a private repository" {
  export VISIBILITY=private PRIVATE=true
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::keyless nur für öffentliche Repos"* ]]
  no_cosign_call
  refute_grep -q '^curl ' "$ARGLOG"
}

@test "the guard gets the CHECK_TOKEN and the token URL of the caller" {
  # Regel 6 des Waechters: Schluesselmodus, privat, Aufrufer gewaehrt id-token
  use_key_mode
  export ACTIONS_ID_TOKEN_REQUEST_URL='https://token.example.invalid/idtoken?api-version=2.0'
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::private Repos gewähren kein id-token: write (Vorlage)"* ]]
  no_cosign_call
  [[ "$output" != *"token.example.invalid"* ]]
}

@test "the guard runs without secrets and gets the token URL from the runner variable" {
  local d="$TESTDIR/guarddir"
  mkdir -p "$d/lib"
  cp "$(dirname "$SCRIPT")/lib/oras.sh" "$d/lib/"
  cp "$SCRIPT" "$d/package-sign.sh"
  cat > "$d/package-guard.sh" <<'EOF'
#!/usr/bin/env bash
{
  echo "guard-registry-env=[${REGISTRY_TOKEN:+set}]"
  echo "guard-sops-env=[${SOPS_AGE_KEY:+set}]"
  echo "guard-oidc-token-env=[${ACTIONS_ID_TOKEN_REQUEST_TOKEN:+set}]"
  echo "guard-id-url=[${ID_TOKEN_URL-unset}]"
  echo "guard-check-token=[${CHECK_TOKEN-unset}]"
} >> "$ENVLOG"
EOF
  ID_TOKEN_URL='https://caller-supplied.invalid/x' run bash "$d/package-sign.sh"
  [ "$status" -eq 0 ]
  grep -qx 'guard-registry-env=\[\]' "$ENVLOG"
  grep -qx 'guard-sops-env=\[\]' "$ENVLOG"
  grep -qx 'guard-oidc-token-env=\[\]' "$ENVLOG"
  grep -qxF 'guard-id-url=[https://token.example.invalid/idtoken?api-version=2.0]' "$ENVLOG"
  grep -qx 'guard-check-token=\[1\]' "$ENVLOG"
}

@test "keyless refuses a private repository by OIDC claim" {
  set_claims "{\"job_workflow_sha\":\"$CATALOG_COMMIT\",\"repository_visibility\":\"private\"}"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::keyless nur für öffentliche Repos (OIDC)"* ]]
  no_cosign_call
}

@test "keyless refuses every visibility claim except exactly public" {
  local v
  for v in internal Public 'public ' ''; do
    : > "$ARGLOG"
    set_claims "{\"job_workflow_sha\":\"$CATALOG_COMMIT\",\"repository_visibility\":\"$v\"}"
    run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"::error::keyless nur für öffentliche Repos (OIDC)"* ]]
    no_cosign_call
  done
}

@test "keyless refuses a missing visibility claim" {
  set_claims "{\"job_workflow_sha\":\"$CATALOG_COMMIT\"}"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::keyless nur für öffentliche Repos (OIDC)"* ]]
  no_cosign_call
}

@test "keyless refuses scripts from another commit" {
  set_claims "{\"job_workflow_sha\":\"$OTHER_COMMIT\",\"repository_visibility\":\"public\"}"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::Skripte stammen nicht vom Commit des aufgerufenen package.yml"* ]]
  [[ "$output" != *"$OTHER_COMMIT"* && "$output" != *"$CATALOG_COMMIT"* ]]
  no_cosign_call
}

@test "keyless refuses a missing job_workflow_sha claim" {
  set_claims '{"repository_visibility":"public"}'
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::Skripte stammen nicht vom Commit des aufgerufenen package.yml"* ]]
  no_cosign_call
}

@test "keyless accepts scripts from the called commit" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(sign_calls)" -eq 3 ]
}

@test "keyless decodes payloads of every base64 padding length" {
  local pad
  for pad in "" a ab abc; do
    : > "$ARGLOG"
    set_claims "{\"job_workflow_sha\":\"$CATALOG_COMMIT\",\"repository_visibility\":\"public\",\"x\":\"$pad\"}"
    run bash "$SCRIPT"
    [ "$status" -eq 0 ]
    [ "$(sign_calls)" -eq 3 ]
  done
}

@test "keyless fetches the token with the audience and sends the request token only on stdin" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qxF -- "curl -fsS --max-time 30 --config - https://token.example.invalid/idtoken?api-version=2.0&audience=sigstore" "$ARGLOG"
  grep -qx 'curl-registry-env=\[\]' "$ENVLOG"
  refute_grep -qF -- "$REQ_TOKEN" "$ARGLOG"
  grep -qF -- "$REQ_TOKEN" "$STDINLOG"
}

@test "keyless appends the audience with a question mark when the URL has no query" {
  export ACTIONS_ID_TOKEN_REQUEST_URL='https://token.example.invalid/idtoken'
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qxF -- "curl -fsS --max-time 30 --config - https://token.example.invalid/idtoken?audience=sigstore" "$ARGLOG"
}

@test "keyless refuses a shortened job_workflow_sha" {
  set_claims "{\"job_workflow_sha\":\"${CATALOG_COMMIT:0:12}\",\"repository_visibility\":\"public\"}"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::Skripte stammen nicht vom Commit des aufgerufenen package.yml"* ]]
  no_cosign_call
}

@test "keyless refuses a token URL that is not https" {
  export ACTIONS_ID_TOKEN_REQUEST_URL='http://token.example.invalid/idtoken?api-version=2.0'
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
  refute_grep -q '^curl ' "$ARGLOG"
  no_cosign_call
}

@test "keyless refuses a request token with characters that could extend the curl config" {
  local bad
  for bad in 'abc"
url = "https://evil.invalid/' 'abc def' 'abc"x'; do
    ACTIONS_ID_TOKEN_REQUEST_TOKEN="$bad" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"::error::no OIDC token request token"* ]]
    refute_grep -q '^curl ' "$ARGLOG"
    no_cosign_call
  done
}

@test "keyless fails closed without a token request" {
  unset ACTIONS_ID_TOKEN_REQUEST_TOKEN
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
  no_cosign_call
}

@test "keyless fails closed when the token fetch fails or the answer is not a token" {
  CURL_EXIT=22 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
  no_cosign_call
  local body
  for body in '{}' '{"value":"nicht.ein-jwt"}' 'kein json' '{"value":"a.!!!.c"}'; do
    CURL_BODY="$body" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"::error::"* ]]
    no_cosign_call
  done
}

@test "keyless never prints the OIDC token" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  assert_no_secret_leak
}

@test "an inherited xtrace does not print the OIDC token or the registry token" {
  run bash -x "$SCRIPT"
  [ "$status" -eq 0 ]
  assert_no_secret_leak
}

@test "an inherited xtrace does not print the OIDC token when a claim is refused" {
  set_claims "{\"job_workflow_sha\":\"$OTHER_COMMIT\",\"repository_visibility\":\"public\"}"
  run bash -x "$SCRIPT"
  [ "$status" -eq 1 ]
  assert_no_secret_leak
}

# --- key ----------------------------------------------------------------------

@test "key signs with env key and signing config" {
  use_key_mode
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(sign_calls)" -eq 3 ]
  grep -qxF -- "cosign sign --yes --key env://COSIGN_PRIVATE_KEY --signing-config $SIGNING_CONFIG $S1" "$ARGLOG"
  grep -qxF -- "cosign sign --yes --key env://COSIGN_PRIVATE_KEY --signing-config $SIGNING_CONFIG $S2" "$ARGLOG"
  grep -qxF -- "cosign sign --yes --key env://COSIGN_PRIVATE_KEY --signing-config $SIGNING_CONFIG $S3" "$ARGLOG"
  refute_grep -q -e '--recursive' -e 'curl' "$ARGLOG"
  # cosign bekommt den entschluesselten Schluessel und ein leeres Passwort,
  # aber weder den age-Schluessel noch das Registry-Token
  [ "$(grep -c "^cosign-key-sha=$KEY_SHA\$" "$ENVLOG")" -eq 3 ]
  [ "$(grep -c '^cosign-password=\[\]$' "$ENVLOG")" -eq 3 ]
  refute_grep -q -e 'cosign-sops-env=set' -e 'cosign-registry-env=set' "$ENVLOG"
  [ "$(grep -c '^cosign-oidc-token-env=\[\]$' "$ENVLOG")" -eq 3 ]
  [ "$(grep -c '^cosign-oidc-url-env=\[\]$' "$ENVLOG")" -eq 3 ]
}

@test "key hides the OIDC variables from cosign even when the caller grants id-token" {
  export MODE=key VISIBILITY=public PRIVATE=false
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^cosign-oidc-token-env=\[\]$' "$ENVLOG")" -eq 3 ]
  [ "$(grep -c '^cosign-oidc-url-env=\[\]$' "$ENVLOG")" -eq 3 ]
  [ "$(grep -c '^discover-oidc-env=\[\]$' "$ENVLOG")" -eq 3 ]
  grep -qx 'sops-oidc-env=\[\]' "$ENVLOG"
  refute_grep -q '^curl ' "$ARGLOG"
}

@test "key keeps a foreign SIGSTORE_ID_TOKEN away from cosign" {
  use_key_mode
  SIGSTORE_ID_TOKEN='foreign-sigstore-token' run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^cosign-sigstore-token-env=\[\]$' "$ENVLOG")" -eq 3 ]
  [[ "$output" != *"foreign-sigstore-token"* ]]
  refute_grep -qF -- "foreign-sigstore-token" "$ARGLOG"
}

@test "key decrypts with sops in a container that gets the age key by name" {
  use_key_mode
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  # ganze Zeile: kein weiteres -e, Mount nur lesend, Dateiname mit ./ (nie als Option)
  grep -qxF -- "docker run --rm -i -e SOPS_AGE_KEY --user $(id -u):$(id -g) -v $TESTDIR/work:/workspace:ro -w /workspace $SOPS_IMAGE decrypt --input-type json --output-type binary ./cosign.key.sops.json" "$ARGLOG"
  [ "$(grep '^docker ' "$ARGLOG" | grep -c ' -e ')" -eq 1 ]
  grep -qxF -- "docker pull -q $SOPS_IMAGE" "$ARGLOG"
  grep -qx 'sops-age-env=set' "$ENVLOG"
  grep -qx 'sops-registry-env=\[\]' "$ENVLOG"
  grep -qx 'sops-oidc-env=\[\]' "$ENVLOG"
  refute_grep -qF -- "$SOPS_KEY_VALUE" "$ARGLOG"
}

@test "key passes a key file name that starts with a dash as a path" {
  use_key_mode
  printf 'encrypted\n' > "$TESTDIR/work/-evil.json"
  KEY_FILE="$TESTDIR/work/-evil.json" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qF -- "decrypt --input-type json --output-type binary ./-evil.json" "$ARGLOG"
}

@test "key reports a failed sops image pull separately and does not sign" {
  use_key_mode
  PULL_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::could not pull the sops image"* ]]
  no_cosign_call
  refute_grep -q ' decrypt ' "$ARGLOG"
}

@test "key is gone from the environment before the bundles are checked" {
  use_key_mode
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^discover-key-env=' "$ENVLOG")" -eq 3 ]
  refute_grep -q 'discover-key-env=set' "$ENVLOG"
  [ "$(grep -c '^discover-sops-env=$' "$ENVLOG")" -eq 3 ]
}

@test "key never prints the private key" {
  use_key_mode
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  assert_no_secret_leak
}

@test "key never prints the private key under xtrace" {
  use_key_mode
  run bash -x "$SCRIPT"
  [ "$status" -eq 0 ]
  assert_no_secret_leak
}

@test "key writes no key file" {
  use_key_mode
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  assert_no_secret_leak
}

@test "key writes no key file when cosign fails" {
  use_key_mode
  COSIGN_FAIL_ON=2 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
  [ "$(sign_calls)" -eq 2 ]
  refute_grep -q ' discover ' "$ARGLOG"
  assert_no_secret_leak
}

@test "key writes no key file when sops fails" {
  use_key_mode
  SOPS_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
  no_cosign_call
  assert_no_secret_leak
}

@test "key does not sign when sops fails after a partial answer and shows none of it" {
  use_key_mode
  SOPS_EXIT=1 SOPS_PARTIAL=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::could not decrypt the signing key"* ]]
  no_cosign_call
  assert_no_secret_leak
}

@test "key refuses an empty decrypted key" {
  use_key_mode
  SOPS_OUT='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
  no_cosign_call
}

@test "key refuses a missing key file, signing config or sops image" {
  use_key_mode
  KEY_FILE="$TESTDIR/work/nope.json" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  no_cosign_call
  SIGNING_CONFIG="$TESTDIR/work/nope.json" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  no_cosign_call
  SOPS_IMAGE='sops:latest' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  no_cosign_call
  SOPS_AGE_KEY='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  no_cosign_call
}

# --- Bundle-Nachweis -------------------------------------------------------------

@test "checks one bundle referrer per subject with the bundle media type" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(grep -c ' discover ' "$ARGLOG")" -eq 3 ]
  local s
  for s in "$S1" "$S2" "$S3"; do
    grep ' discover ' "$ARGLOG" | grep -qF -- "--artifact-type $BUNDLE_MT --format json"
    grep ' discover ' "$ARGLOG" | grep -qF -- "$s"
  done
  grep ' discover ' "$ARGLOG" | grep -q -- '--password-stdin'
  local line
  for s in "$S1" "$S2" "$S3"; do
    line="docker run --rm -i --user $(id -u):$(id -g) $ORAS_IMAGE discover --artifact-type $BUNDLE_MT --format json $s --username octocat --password-stdin"
    grep -qxF -- "$line" "$ARGLOG"
  done
  [ "$(grep '^docker ' "$ARGLOG" | grep -c ' -e ')" -eq 0 ]
  [ "$(grep -c '^discover-oidc-env=\[\]$' "$ENVLOG")" -eq 3 ]
  refute_grep -qF -- "$REG_TOKEN" "$ARGLOG"
  grep -qF -- "$REG_TOKEN" "$STDINLOG"
}

@test "fails when a subject has no bundle afterwards" {
  NOBUNDLE_FOR="$S2" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::Bundle fehlt (NoBundle wäre endgültig)"* ]]
}

@test "fails when the referrer is not a sigstore bundle" {
  WRONGTYPE_FOR="$S3" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::Bundle fehlt (NoBundle wäre endgültig)"* ]]
}

@test "fails when oras discover fails" {
  DISCOVER_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
}

@test "accepts the manifests key of older oras output" {
  OLDKEY_FOR="$S1" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "retries the bundle check and succeeds on the third attempt" {
  NOBUNDLE_UNTIL=2 run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  # drei Versuche fuer das erste Subject, je einer fuer die beiden anderen
  [ "$(grep -c ' discover ' "$ARGLOG")" -eq 5 ]
  [ "$(grep -c '^::notice::' <<<"$output")" -eq 2 ]
  [[ "$output" != *"::error::"* ]]
  assert_no_secret_leak
}

@test "retries the bundle check after a failing discover" {
  DISCOVER_FAIL_UNTIL=2 run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(grep -c ' discover ' "$ARGLOG")" -eq 5 ]
  assert_no_secret_leak
}

@test "gives up after five attempts with the NoBundle message" {
  NOBUNDLE_FOR="$S2" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::Bundle fehlt (NoBundle wäre endgültig)"* ]]
  # ein Versuch fuer S1, fuenf fuer S2, S3 wird nie erreicht
  [ "$(grep -c ' discover ' "$ARGLOG")" -eq 6 ]
  [ "$(grep -c '^::notice::' <<<"$output")" -eq 4 ]
  assert_no_secret_leak
}

@test "gives up after five failing discover calls" {
  DISCOVER_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::oras discover failed"* ]]
  [ "$(grep -c ' discover ' "$ARGLOG")" -eq 5 ]
  assert_no_secret_leak
}

@test "waits attempt times two seconds between the attempts" {
  unset BUNDLE_RETRY_STEP
  NOBUNDLE_FOR="$S1" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [ "$(grep '^sleep ' "$ARGLOG" | tr '\n' ',')" = "sleep 2,sleep 4,sleep 6,sleep 8," ]
}

@test "the wait between attempts follows BUNDLE_RETRY_STEP" {
  BUNDLE_RETRY_STEP=3 NOBUNDLE_FOR="$S1" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [ "$(grep '^sleep ' "$ARGLOG" | tr '\n' ',')" = "sleep 3,sleep 6,sleep 9,sleep 12," ]
}

@test "refuses a non numeric retry step" {
  BUNDLE_RETRY_STEP='1;x' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::BUNDLE_RETRY_STEP must be a number"* ]]
  no_cosign_call
}

@test "stops at the first failing cosign call" {
  COSIGN_FAIL_ON=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
  [ "$(sign_calls)" -eq 1 ]
  refute_grep -q ' discover ' "$ARGLOG"
}

# --- Eingaben ---------------------------------------------------------------------

@test "refuses not exactly three subjects" {
  local bad
  for bad in "$S1" "$S1
$S2" "$S1
$S2
$S3
$S1
$S2" ""; do
    SUBJECTS="$bad" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"::error::SUBJECTS must be exactly three distinct lines of ref@sha256:<64 hex>"* ]]
    no_cosign_call
  done
}

@test "refuses a blank line, a duplicate or a malformed subject" {
  local bad
  for bad in "$S1

$S2
$S3" "$S1
$S1
$S2" "$S1
$S2
$S1" "$S1
$S2
$S2" "$S1
$S2
ghcr.io/serverkraken/gen/package:v1" "$S1
$S2
--recursive@sha256:$(printf '3%.0s' {1..64})" "$S1
$S2
ghcr.io/x/y@sha256:SHORT"; do
    SUBJECTS="$bad" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"::error::SUBJECTS must be exactly three distinct lines of ref@sha256:<64 hex>"* ]]
    no_cosign_call
  done
}

@test "accepts three subjects with a trailing newline" {
  SUBJECTS="$SUBJECTS
" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(sign_calls)" -eq 3 ]
}

@test "refuses an unknown package API" {
  PACKAGE_API=2 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::PACKAGE_API must be 1"* ]]
  no_cosign_call
  PACKAGE_API='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  no_cosign_call
}

@test "refuses an unknown mode" {
  MODE=other run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::MODE muss keyless oder key sein"* ]]
  no_cosign_call
}

@test "refuses an ORAS_IMAGE without a digest and a bad CATALOG_SHA" {
  ORAS_IMAGE='ghcr.io/oras-project/oras:v1.4.0' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::ORAS_IMAGE must be name:tag@sha256:<64 hex>"* ]]
  no_cosign_call
  CATALOG_SHA='main' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::CATALOG_SHA must be a 40 digit commit hash"* ]]
  no_cosign_call
}

@test "refuses missing registry credentials" {
  REGISTRY_TOKEN='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  no_cosign_call
  REGISTRY_USER='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  no_cosign_call
}

# --- Signing-Config -----------------------------------------------------------------

@test "signing config has a TSA and no Rekor" {
  local cfg="$BATS_TEST_DIRNAME/../../configs/sigstore/signing-config-key.json"
  jq -e '.rekorTlogUrls == []' "$cfg"
  jq -e '[.tsaUrls[].url] == ["https://timestamp.sigstore.dev/api/v1/timestamp"]' "$cfg"
  jq -e '.caUrls == [] and .oidcUrls == []' "$cfg"
}

@test "key refuses a signing config that would reach Rekor or has no TSA" {
  use_key_mode
  jq '.rekorTlogUrls = [{"url":"https://rekor.example.invalid"}]' "$SIGNING_CONFIG" > "$TESTDIR/work/rekor.json"
  SIGNING_CONFIG="$TESTDIR/work/rekor.json" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::SIGNING_CONFIG must have no Rekor and exactly one TSA"* ]]
  no_cosign_call
  jq '.tsaUrls = []' "$SIGNING_CONFIG" > "$TESTDIR/work/notsa.json"
  SIGNING_CONFIG="$TESTDIR/work/notsa.json" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  no_cosign_call
}
