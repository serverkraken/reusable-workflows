#!/usr/bin/env bats

# Artefakte, die docker-build.yml je Build hochlaedt und per Namen wieder laedt
# (Digests, SBOM), tragen den Tag im Namen. Zwei Aufrufe mit demselben
# image_name und verschiedenem tag im selben Lauf haetten sonst denselben
# Artefaktnamen, und der Merge-Job des zweiten zoege je nach Artefakt-ID das
# Digest des ersten (Lauf 48952643029, test-docker-build-for-cleanup-second).

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  WF="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)/.github/workflows/docker-build.yml"
}

# Namen aller upload-/download-artifact-Schritte, eine Zeile je Schritt.
artifact_names() {
  awk '
    /uses: actions\/(upload|download)-artifact@/ { inblock = 1; next }
    inblock && /^ *name: / { sub(/^ *name: /, ""); print; inblock = 0 }
    inblock && /^ *- / { inblock = 0 }
  ' "$WF"
}

@test "docker-build.yml hat Digest- und SBOM-Artefakte (Test prueft nicht ins Leere)" {
  run artifact_names
  [ "$status" -eq 0 ]
  [ "$(grep -c '^digests-' <<<"$output")" -eq 3 ]
  [ "$(grep -c '^sbom-spdx-' <<<"$output")" -eq 1 ]
}

@test "jeder Artefaktname traegt den Tag (digest_artifact), nie nur den Image-Namen" {
  run artifact_names
  [ "$status" -eq 0 ]
  while IFS= read -r name; do
    [[ "$name" == *'steps.suffix.outputs.digest_artifact'* ]] || {
      echo "Artefaktname ohne Tag: $name" >&2
      return 1
    }
  done <<<"$output"
}

@test "digest_artifact wird in beiden suffix-Schritten aus dem Tag gebildet" {
  [ "$(grep -c 'echo "digest_artifact=\${suffix}-\${IMG_TAG//' "$WF")" -eq 2 ]
}
