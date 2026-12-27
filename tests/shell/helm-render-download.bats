#!/usr/bin/env bats

setup() {
  export ROOT="$BATS_TEST_DIRNAME/../.." RUNNER_TEMP="$BATS_TEST_TMPDIR"
  cd "$RUNNER_TEMP"
  export PATH="$PWD:$PATH" CHART_PATH=chart VALUES_DIR=values KUBE_VERSION=1.31.0 API_VERSIONS=example/v1 GITHUB_OUTPUT=out
  mkdir values
  touch values/first.yaml
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/helm-render.yml" validate > validate
  cat > helm <<'SH'
#!/usr/bin/env bash
echo render >> renders
echo "kind: ConfigMap"
SH
  printf '#!/bin/sh\nexit 0\n' > sleep
  cat > kubeconform <<'SH'
#!/usr/bin/env bash
set -eu
cat > "stdin-$(wc -l < calls | tr -d ' ')"
echo "$*" >> calls
if [[ "$MODE" == ok || ("$MODE" == transient && -e attempted) ]]; then
  echo 'Summary: 1 resource found parsing stdin - Valid: 1, Invalid: 0, Errors: 0, Skipped: 0'
  exit 0
fi
touch attempted
case "$MODE" in
  invalid)
    echo 'Summary: 1 resource found parsing stdin - Valid: 0, Invalid: 1, Errors: 0, Skipped: 0' ;;
  mixed)
    echo 'failed downloading schema at https://raw.githubusercontent.com/a giving up after 3 attempt(s)'
    echo 'Summary: 2 resources found parsing stdin - Valid: 0, Invalid: 1, Errors: 1, Skipped: 0' ;;
  missing) echo 'could not find schema for SomeKind' ;;
  malformed) echo 'Summary: not a report' ;;
  silent) echo 'Summary: 1 resource found parsing stdin - Valid: 0, Invalid: 0, Errors: 1, Skipped: 0'; exit 0 ;;
  skipped) echo 'Summary: 1 resource found parsing stdin - Valid: 0, Invalid: 0, Errors: 0, Skipped: 1'; exit 0 ;;
  incomplete) echo 'Summary: 1 resource found parsing stdin - Valid: 0, Invalid: 0, Errors: 0, Skipped: 0'; exit 0 ;;
  *) echo 'stdin - HTTPRoute sample failed validation: failed downloading schema at https://raw.githubusercontent.com/yannh/path.json: Get "https://raw.githubusercontent.com/yannh/path.json": GET https://raw.githubusercontent.com/yannh/path.json giving up after 3 attempt(s)'
     echo 'Summary: 1 resource found parsing stdin - Valid: 0, Invalid: 0, Errors: 1, Skipped: 0' ;;
esac
exit 1
SH
  chmod +x helm kubeconform sleep
  : > calls
}

@test "one transient schema download retries the identical render without a second helm build" {
  export MODE=transient
  bash validate
  [ "$(wc -l < calls)" -eq 2 ]
  [ "$(wc -l < renders)" -eq 1 ]
  cmp stdin-0 stdin-1
  grep -Fx 'invalid_files=0' out
}

@test "successful inputs share a job-local schema cache while strict validation stays enabled" {
  touch values/second.yaml
  MODE=ok bash validate
  [ "$(wc -l < calls)" -eq 2 ]
  [ "$(sort -u calls | wc -l)" -eq 1 ]
  grep -F -- "-cache $RUNNER_TEMP/helm-render/" calls
  grep -F -- '-strict' calls
  ! grep -F -- '-ignore-missing-schemas' calls
}

@test "persistent network failure blocks and invalid, missing or malformed schemas never retry" {
  for mode in permanent invalid missing malformed mixed silent skipped incomplete; do
    : > calls
    run env MODE="$mode" bash validate
    [ "$status" -ne 0 ]
    expected=1
    if [[ "$mode" == permanent ]]; then expected=2; fi
    [ "$(wc -l < calls)" -eq "$expected" ]
    invalid=0
    if [[ "$mode" == invalid || "$mode" == mixed ]]; then invalid=1; fi
    [ "$(tail -1 out)" = "invalid_files=$invalid" ]
  done
}

@test "the retry budget is shared by the entire values directory" {
  touch values/second.yaml
  run env MODE=permanent bash validate
  [ "$status" -ne 0 ]
  [ "$(wc -l < calls)" -eq 3 ]
  [ "$(wc -l < renders)" -eq 2 ]
}
