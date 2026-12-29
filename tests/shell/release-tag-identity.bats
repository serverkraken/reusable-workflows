#!/usr/bin/env bats

@test "GoReleaser uses the requested annotated or lightweight tag even with two tags on a commit" {
  file=.github/workflows/goreleaser.yml
  python3 tests/shell/lib/extract-run-body.py "$file" target > "$BATS_TEST_TMPDIR/target"
  [ "$(yq '.jobs.release.steps[] | select(.uses=="goreleaser/goreleaser-action@*") | .env.GORELEASER_CURRENT_TAG' "$file")" = '${{ steps.target.outputs.tag }}' ]
  cd "$BATS_TEST_TMPDIR"
  export GITHUB_OUTPUT="$BATS_TEST_TMPDIR/out"
  git init -q
  git config user.name test
  git config user.email test@example.org
  git commit --allow-empty -qm first
  git tag -a v1.2.3 -m release
  REQUESTED=refs/heads/main bash target
  grep -Fx tag=v1.2.3 out
  git tag 0.0.0-selftest.123.1
  for request in 0.0.0-selftest.123.1 refs/tags/v1.2.3; do
    REQUESTED="$request" bash target
    [ "$(tail -1 out)" = "tag=${request#refs/tags/}" ]
  done
  for request in refs/tags/missing refs/heads/main "$(git rev-parse HEAD)"; do
    run env REQUESTED="$request" bash target
    [ "$status" -ne 0 ]
  done
  git commit --allow-empty -qm second
  for request in refs/heads/main v1.2.3 refs/tags/0.0.0-selftest.123.1; do
    run env REQUESTED="$request" bash target
    [ "$status" -ne 0 ]
  done
}

@test "manual Flutter tag prefixes are opt-in, safe and exclusive with existing tags" {
  script=scripts/resolve-flutter-version.sh
  run env CREATE_TAG_PREFIX=ci-flutter- bash "$script" v0.0.1-fixture-123-1 true 1
  [ "$status" -eq 0 ]
  [[ "$output" == *"tag=ci-flutter-v0.0.1-fixture-123-1"* ]]
  run env CREATE_TAG_PREFIX=app- bash "$script" 1.2.3 false 1
  [ "$status" -ne 0 ]
  run env CREATE_TAG_PREFIX=app- RELEASE_TAG=v1.2.3 bash "$script" 1.2.3 true 1
  [ "$status" -ne 0 ]
  for value in -app- 'x/' 'x.' app '/tmp/' $'app\nfake-'; do
    run env CREATE_TAG_PREFIX="$value" bash "$script" 1.2.3 true 1
    [ "$status" -ne 0 ]
  done
}

@test "fixture tags are unique per attempt outside protected aliases and cleanup errors propagate" {
  nightly=.github/workflows/failure-paths-nightly.yml
  integration=.github/workflows/integration.yml
  tag=$(yq '.jobs.test-goreleaser-publish.with.ref' "$nightly")
  [[ "$tag" == '0.0.0-selftest.${{ github.run_id }}.${{ github.run_attempt }}' ]]
  [ "$(grep -Fc "TAG: $tag" "$nightly")" = 3 ]
  prefix=$(yq '.jobs.test-release-flutter-android.with.create_tag_prefix' "$integration")
  version=$(yq '.jobs.test-release-flutter-android.with.version' "$integration")
  [ "$prefix" = ci-flutter- ]
  [ "$(grep -Fc "TAG: $prefix$version" "$integration")" = 2 ]
  yq -e '.jobs.summary.needs | contains(["cleanup-flutter-release"])' "$integration"
  yq -r '.jobs.assert-goreleaser-publish.steps[-1].run' "$nightly" > "$BATS_TEST_TMPDIR/cleanup"
  cd "$BATS_TEST_TMPDIR"
  cat >gh <<'MOCK'
#!/usr/bin/env bash
if [[ "$*" == *"-X DELETE"* ]]; then
  echo "$*" >> deleted
  exit "${DELETE_RESULT:-0}"
fi
echo "$RELEASES"
MOCK
  chmod +x gh
  export PATH="$PWD:$PATH" GITHUB_REPOSITORY=org/catalog TAG=0.0.0-selftest.123.1
  export RELEASES='[[{"tag_name":"v1.2.3","draft":true,"id":1}],[{"tag_name":"0.0.0-selftest.123.1","draft":true,"id":2}]]'
  run env TAG=v1.2.3 bash cleanup
  [ "$status" -ne 0 ]
  run env RELEASES="$(jq '.[1][0].draft=false' <<< "$RELEASES")" bash cleanup
  [ "$status" -ne 0 ]
  [ ! -e deleted ]
  bash cleanup
  [ "$(wc -l <deleted)" -eq 2 ]
  grep -Fx 'api -X DELETE /repos/org/catalog/releases/2' deleted
  grep -Fx 'api -X DELETE /repos/org/catalog/git/refs/tags/0.0.0-selftest.123.1' deleted
  run env DELETE_RESULT=1 bash cleanup
  [ "$status" -ne 0 ]
}

@test "manual Android releases refuse foreign commits, changed assets and prerelease changes" {
  python3 tests/shell/lib/extract-run-body.py .github/workflows/release-flutter-android.yml attach > "$BATS_TEST_TMPDIR/upload"
  cd "$BATS_TEST_TMPDIR"
  git init -q
  git config user.name test
  git config user.email test@example.org
  git remote add origin .
  git commit --allow-empty -qm first
  git tag -a v1.2.3 -m release
  git commit --allow-empty -qm second
  printf data > file.apk
  cat > gh <<'GH'
#!/usr/bin/env bash
if [[ "$2" == view ]]; then
  echo "${RELEASE}"
else
  echo "$*" >> calls
fi
GH
  chmod +x gh
  export PATH="$PWD:$PATH" FILES=file.apk TAG=v1.2.3 CREATE_RELEASE=true PRE=true
  export RELEASE='{"isPrerelease":true,"assets":[]}'
  run bash upload
  [ "$status" -ne 0 ]
  git checkout -q "$TAG"
  run env PRE=false bash upload
  [ "$status" -ne 0 ]
  run env RELEASE='{"isPrerelease":true,"assets":[{"name":"file.apk","digest":"different"}]}' bash upload
  [ "$status" -ne 0 ]
  RELEASE="$(jq --arg d "sha256:$(sha256sum file.apk | cut -d' ' -f1)" '.assets=[{name:"file.apk",digest:$d}]' <<<"$RELEASE")" bash upload
  [ ! -s calls ]
  bash upload
  [ "$(cat calls)" = "release upload v1.2.3 file.apk" ]
}
