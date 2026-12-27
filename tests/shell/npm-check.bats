#!/usr/bin/env bats

setup() {
  local root="$BATS_TEST_DIRNAME/../.."
  cd "$BATS_TEST_TMPDIR"
  export GITHUB_WORKSPACE="$(pwd -P)" RUNNER_TEMP="$PWD/tmp"
  export GITHUB_STEP_SUMMARY="$PWD/summary" GITHUB_OUTPUT="$PWD/out" GITHUB_SHA=abc
  export DIRECTORY=app SCRIPT=test RESULTS=test-results NODE_VERSION=26.13.1
  export IGNORE=true BROWSER=false SCRIPTS='["lint","typecheck","test","build"]'
  mkdir -p app/node_modules/.bin tmp
  touch app/package-lock.json
  for step in validate checks journey; do
    action=npm-check
    if [[ "$step" == journey ]]; then action=browser-test; fi
    python3 "$root/tests/shell/lib/extract-run-body.py" "$root/actions/$action/action.yml" "$step" > "$step"
  done
  export PATH="$PWD:$PATH"
  cat > npm <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$GITHUB_WORKSPACE/commands"
if [[ "$1" == ci && "$FAIL" == ci ]]; then exit 6; fi
if [[ "$*" == "run $FAIL" ]]; then
  mkdir -p test-results
  echo '{"url":"credential","failedTests":["00000000000000000000-11111111111111111111","credential"]}' > test-results/.last-run.json
  exit "${CODE:-3}"
fi
EOF
  chmod +x npm
  cp npm app/node_modules/.bin/playwright
}

@test "one install, explicit ordered tasks and a blocking type error before tests and build" {
  bash validate
  export FAIL=typecheck
  run bash checks
  [ "$status" -eq 3 ]
  [ "$(grep -c '^ci ' commands)" -eq 1 ]
  grep -q '^ci --ignore-scripts=true' commands
  [ "$(tail -2 commands)" = $'run lint\nrun typecheck' ]
  grep -q 'typecheck .*exit 3' summary
}

@test "the locked Playwright CLI runs after the workspace installation" {
  export BROWSER=true IGNORE=false SCRIPTS='["lint:format","test"]'
  bash validate
  bash checks
  grep -q '^ci --ignore-scripts=false' commands
  [ "$(tail -3 commands)" = $'install --with-deps chromium\nrun lint:format\nrun test' ]
  [ "$(grep -c '^ci ' commands)" -eq 1 ]
}

@test "installation failure blocks browser downloads and tests" {
  export BROWSER=true FAIL=ci
  run bash checks
  [ "$status" -eq 6 ]
  ! grep -Eq '^(install|run) ' commands
}

@test "reject path escapes, unsafe script names, flags and empty checks" {
  for invalid in DIRECTORY=../app DIRECTORY=/tmp IGNORE=1 NODE_VERSION=latest \
    SCRIPTS='[]' SCRIPTS='[] ["lint"]' SCRIPTS='["--if-present"]' SCRIPTS='["lint\nbuild"]' SCRIPTS='["test;true"]'; do
    run env "$invalid" bash validate
    [ "$status" -ne 0 ]
  done
  BROWSER=true SCRIPTS='[]' bash validate
}

@test "browser failures preserve exit status and expose only a bounded sanitized report" {
  export FAIL=test
  run bash journey
  [ "$status" -eq 3 ]
  [ "$(grep -c '^run test$' commands)" -eq 1 ]
  report=$(cut -d= -f2 out)
  jq -e 'keys==["exit_code","failed_tests","seconds","sha"] and .exit_code==3 and .sha=="abc" and
    .failed_tests==["00000000000000000000-11111111111111111111"]' "$report"
  ! grep -q credential "$report"
}

@test "browser success and cancellation never upload failure data" {
  bash journey
  [ ! -e out ]
  export CODE=143 FAIL=test
  run bash journey
  [ "$status" -eq 143 ]
  [ ! -e out ]
}
