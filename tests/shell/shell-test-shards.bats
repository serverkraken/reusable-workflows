#!/usr/bin/env bats

@test "three test groups cover every shell suite exactly once, including new files" {
  cd "$BATS_TEST_TMPDIR"
  mkdir -p tests/shell/new
  cp -R "$BATS_TEST_DIRNAME/." tests/shell/
  touch tests/shell/new/added.bats
  for i in 0 1 2; do
    python3 "$BATS_TEST_DIRNAME/../../scripts/shell-test-shards.py" "$i" > "$i"
    [ -s "$i" ]
  done
  python3 -c 'from pathlib import Path
assert sorted(Path(f) for i in range(3) for f in Path(str(i)).read_text().splitlines()) == sorted(Path("tests/shell").rglob("*.bats"))'
}
