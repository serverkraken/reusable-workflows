#!/usr/bin/env bats

setup() {
  export ROOT="$BATS_TEST_DIRNAME/../.." RUNNER_TEMP="$BATS_TEST_TMPDIR"
  cd "$RUNNER_TEMP"
}

@test "actionlint installation fails closed on XML and extracts only the verified executable" {
  mkdir scripts source
  cp "$ROOT"/scripts/{verified-download,install-actionlint}.sh scripts/
  cp "$ROOT/scripts/tool-downloads.sha256" scripts/
  cat > curl <<'SH'
#!/usr/bin/env bash
cp "$RESPONSE" "${!#}"
SH
  chmod +x curl
  export RESPONSE="$PWD/response" PATH="$PWD:$PATH"
  printf '%s\n' '<?xml version="1.0" encoding="utf-8"?>' > "$RESPONSE"
  run bash scripts/install-actionlint.sh
  [ "$status" -ne 0 ]
  [[ "$output" == *"SHA256 mismatch"* ]]
  [ ! -e actionlint ]
  echo verified > source/actionlint
  echo unrelated > source/extra
  tar -czf "$RESPONSE" -C source actionlint extra
  digest=$(sha256sum "$RESPONSE" | cut -d' ' -f1)
  awk -v digest="$digest" '/rhysd\/actionlint\// { print digest, $2 }' "$ROOT/scripts/tool-downloads.sha256" > scripts/tool-downloads.sha256
  bash scripts/install-actionlint.sh
  cmp actionlint source/actionlint
  [ ! -e extra ]
}

@test "validation and preview share the verified actionlint installer" {
  cd "$ROOT"
  [ "$(grep -c 'bash scripts/install-actionlint.sh' .github/workflows/validate.yml)" = 2 ]
  grep -F 'bash scripts/install-actionlint.sh' .github/workflows/self-ci.yml
  ! grep -F 'download-actionlint.bash' .github/workflows/{validate,self-ci}.yml
}
