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

@test "jeder Artefaktname kommt aus needs.version.outputs.digest_artifact (Image + Tag)" {
  run artifact_names
  [ "$status" -eq 0 ]
  while IFS= read -r name; do
    [[ "$name" == *'needs.version.outputs.digest_artifact'* ]] || {
      echo "Artefaktname ohne Tag: $name" >&2
      return 1
    }
  done <<<"$output"
}

@test "digest_artifact wird genau einmal berechnet, im Job version, aus Image und Tag" {
  [ "$(grep -c 'digest_artifact=' "$WF")" -eq 1 ]
  grep -q 'ART="${IMG//\\//-}-${TAG//\[^A-Za-z0-9._-\]/-}"' "$WF"
  grep -q 'digest_artifact: ${{ steps.resolve.outputs.digest_artifact }}' "$WF"
}

@test "platform SBOM is verified and uploaded before the digest becomes available" {
  python3 - "$WF" <<'PY'
import sys, yaml
with open(sys.argv[1]) as f:
    jobs = yaml.safe_load(f)["jobs"]
steps = jobs["build"]["steps"]
ids = [s.get("id") for s in steps]
generator, = [s for s in steps if s.get("uses","").startswith("anchore/sbom-action@")]
assert generator["with"]["image"].endswith("@${{ steps.child.outputs.digest }}")
assert ids.index("child") < steps.index(generator) < ids.index("spdx") < ids.index("upload-spdx") < ids.index("evidence")
assert "arm64" in generator["env"]["SYFT_PARALLELISM"]
assert "MiB" in generator["env"]["GOMEMLIMIT"]
assert steps[ids.index("child")]["if"] == "inputs.sbom || inputs.defer_publication || !inputs.prerelease"
assert all(s.get("if") == "inputs.sbom" for s in steps[ids.index("child")+1:ids.index("evidence")])
assert "matrix.arch" in steps[ids.index("upload-spdx")]["with"]["name"]
merge = jobs["merge"]
assert "build" in merge["needs"]
assert not any("sbom-action" in s.get("uses","") for s in merge["steps"])
steps = merge["steps"]
ids = [s.get("id") for s in steps]
assert ids.index("sbom") < ids.index("merge_step") < ids.index("verify-index")
assert steps[ids.index("verify-index")]["if"] == "inputs.defer_publication || inputs.sbom || !inputs.prerelease"
assert ids.index("verify-index") < next(i for i,s in enumerate(steps) if "staged.json" in s.get("run",""))
PY
}
