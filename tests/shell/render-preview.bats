#!/usr/bin/env bats

setup() {
  export PREVIEW="$BATS_TEST_DIRNAME/../../actions/setup-render-preview/preview.py"
  cd "$BATS_TEST_TMPDIR"
  echo '[{"apiVersion":"v1","kind":"Secret","metadata":{"name":"private"},"data":{"token":"one"}}]' > base
}

@test "secret changes stay visible without disclosing names, keys, values, digests or annotations" {
  echo '[{"apiVersion":"v1","kind":"Secret","metadata":{"name":"private","annotations":{"raw":"private"}},
         "data":{"credential":"two"},"stringData":{"password":"clear"},"untrusted":"no"}]' > head
  run python3 -I "$PREVIEW" base head
  [ "$status" -eq 0 ]
  [ "$output" = "1 Secret changed (data, metadata, other, stringData)" ]
}

@test "custom kinds, replacements and duplicate identities cannot disappear or inject Markdown" {
  jq '. + . + [{"apiVersion":"custom/v1","kind":"private","metadata":{"name":"x"}}]' base > head
  run python3 -I "$PREVIEW" base head
  [ "$status" -eq 0 ]
  [ "$output" = $'1 Other added\n1 Secret added' ]
  run python3 -I "$PREVIEW" head base
  [ "$output" = $'1 Other removed\n1 Secret removed' ]
  jq 'reverse' head > reordered
  run python3 -I "$PREVIEW" head reordered
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "malformed render output and invalid identities fail without echoing any input" {
  for invalid in 'private' '{}' '[{"private": 2}]' '[{"kind":"Deployment","apiVersion":"v1","metadata":null}]'; do
    echo "$invalid" > head
    run python3 -I "$PREVIEW" base head
    [ "$status" -ne 0 ]
    [ "$output" = "Unable to compare rendered Kubernetes resources. Check both JSON arrays locally." ]
  done
}
