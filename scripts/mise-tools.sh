#!/usr/bin/env bash
# mise-tools.sh [--check-rust-source] <binary>...
#
# Zweck: Werkzeuge (shellcheck, shfmt, cargo-llvm-cov) genau in der Version
# installieren, die die mise.toml des Adopter-Repos pinnt, sie per
# $GITHUB_PATH bereitstellen und die installierte Version pruefen.
# Spec 4.5 (docs/superpowers/specs/2026-12-11-atome-cargo-argumente-und-mise-werkzeuge-design.md),
# Entscheidungen 4 und 7.
#
# - Kein Fallback auf den Katalog-Pin (Entscheidung 4): fehlt das Werkzeug in
#   der mise.toml, ist das ein harter Fehler (tool_missing), keine Warnung.
# - Je Binary gilt eine feste Tabelle zulaessiger mise-Schluessel (Entscheidung 7);
#   genau ein Treffer ist Pflicht.
# - Der Kurzname `cargo-llvm-cov` fehlt bewusst: er steht nicht in der mise-Registry.
# - Erst werden alle Binaries aufgeloest, dann installiert. $GITHUB_PATH wird erst
#   nach erfolgreicher Versionsprobe geschrieben.
#
# Umgebung: GITHUB_WORKSPACE, GITHUB_PATH, GITHUB_OUTPUT, RUNNER_TEMP, optional
# MISE_GITHUB_TOKEN (wird nur durchgereicht). Arbeitsverzeichnis = working_directory.
# Ausgabe: summary=... in $GITHUB_OUTPUT; im Fehlerfall failure_reason=<code> dort
# und als einzige Zeile in $RUNNER_TEMP/mise-tools.reason (liest der Schritt
# mise-reason des Atoms).
set -euo pipefail

: "${GITHUB_WORKSPACE:?}" "${GITHUB_PATH:?}" "${GITHUB_OUTPUT:?}" "${RUNNER_TEMP:?}"
reason_file="$RUNNER_TEMP/mise-tools.reason"

fail() {
  local code="$1" text="$2"
  printf '%s\n' "$code" >"$reason_file"
  printf 'failure_reason=%s\n' "$code" >>"$GITHUB_OUTPUT"
  printf '::error::%s: %s\n' "$code" "$text" >&2
  exit 1
}

# Zulaessige Schluessel je Binary (eine Zeile, Leerzeichen getrennt). Keine
# assoziativen Arrays: macOS-bash 3.2 kennt sie nicht.
allowed_keys() {
  case "$1" in
    shellcheck) echo "shellcheck aqua:koalaman/shellcheck github:koalaman/shellcheck" ;;
    shfmt) echo "shfmt aqua:mvdan/sh github:mvdan/sh" ;;
    cargo-llvm-cov) echo "aqua:taiki-e/cargo-llvm-cov github:taiki-e/cargo-llvm-cov" ;;
    *) return 1 ;;
  esac
}

# Meldet die installierte Version (leer, wenn die Probe scheitert).
probe_version() {
  local bin="$1" dir="$2" v
  case "$bin" in
    shellcheck) v="$(PATH="$dir:$PATH" shellcheck --version 2>/dev/null | awk '/^version:/ {print $2; exit}')" || true ;;
    shfmt)
      v="$(PATH="$dir:$PATH" shfmt --version 2>/dev/null | head -n 1)" || true
      v="${v#v}"
      ;;
    cargo-llvm-cov) v="$(PATH="$dir:$PATH" cargo-llvm-cov llvm-cov --version 2>/dev/null | awk '{print $2; exit}')" || true ;;
  esac
  printf '%s' "${v:-}"
}

check_rust=false
if [[ "${1:-}" == "--check-rust-source" ]]; then
  check_rust=true
  shift
fi
[[ $# -gt 0 ]] || fail unknown_tool "no binary given"

for bin in "$@"; do
  allowed_keys "$bin" >/dev/null || fail unknown_tool "unknown binary: ${bin} (allowed: shellcheck, shfmt, cargo-llvm-cov)"
done

mise trust --all >/dev/null
ls_json="$(mise ls --current --json)"

ws_real="$(cd "$GITHUB_WORKSPACE" && pwd -P)"

# source_inside <pfad>: das physische Verzeichnis liegt im physischen Checkout.
source_inside() {
  local src_dir
  src_dir="$(cd "$(dirname "$1")" 2>/dev/null && pwd -P)" || return 1
  [[ "$src_dir" == "$ws_real" || "$src_dir" == "$ws_real"/* ]]
}

# --- Aufloesen: je Binary genau ein Schluessel ----------------------------------
# Parallele Listen (Index = Position): Binary, Schluessel.
bins=()
keys=()
for bin in "$@"; do
  hits=()
  for k in $(allowed_keys "$bin"); do
    if [[ "$(jq -r --arg k "$k" 'has($k)' <<<"$ls_json")" == "true" ]]; then
      hits+=("$k")
    fi
  done
  if [[ ${#hits[@]} -eq 0 ]]; then
    first="$(allowed_keys "$bin" | awk '{print $1}')"
    fail tool_missing "${bin} is not pinned in mise.toml. Add under [tools]: \"${first}\" = \"<version>\""
  fi
  if [[ ${#hits[@]} -gt 1 ]]; then
    fail tool_ambiguous "${bin} is pinned under more than one key in mise.toml: ${hits[*]}"
  fi
  src="$(jq -r --arg k "${hits[0]}" '.[$k][0].source.path // ""' <<<"$ls_json")"
  if [[ -z "$src" ]] || ! source_inside "$src"; then
    fail tool_source_outside_repo "the pin for ${hits[0]} comes from outside the checkout: ${src:-<unknown>}"
  fi
  bins+=("$bin")
  keys+=("${hits[0]}")
done

if [[ "$check_rust" == "true" && "$(jq -r 'has("rust")' <<<"$ls_json")" == "true" ]]; then
  rsrc="$(jq -r '.rust[0].source.path // ""' <<<"$ls_json")"
  case "${rsrc##*/}" in
    rust-toolchain.toml | rust-toolchain) ;;
    *) fail rust_not_from_toolchain_file "mise reports rust from ${rsrc:-<unknown>}; pin the toolchain in rust-toolchain.toml" ;;
  esac
fi

# --- Installieren ---------------------------------------------------------------
for k in "${keys[@]}"; do
  mise install "$k"
done
ls_json="$(mise ls --current --json)"

# --- Pruefen, dann erst PATH und Output schreiben --------------------------------
dirs=()
summary=""
for i in "${!bins[@]}"; do
  bin="${bins[$i]}"
  key="${keys[$i]}"
  want="$(jq -r --arg k "$key" '.[$k][0].version // ""' <<<"$ls_json")"
  # Erst den Pfad holen und pruefen, dann dirname: ein leeres Ergebnis wuerde
  # sonst zu "." und damit zu einem Treffer im Arbeitsverzeichnis oder PATH.
  bin_path="$(mise which "$bin")" ||
    fail tool_version_mismatch "${bin}: mise which found no binary after install"
  if [[ "$bin_path" != /* || ! -x "$bin_path" ]]; then
    fail tool_version_mismatch "${bin}: mise which returned no absolute executable path"
  fi
  bin_dir="$(dirname "$bin_path")"
  got="$(probe_version "$bin" "$bin_dir")"
  if [[ -z "$want" || "$got" != "$want" ]]; then
    fail tool_version_mismatch "${bin}: mise.toml pins ${want:-<none>} (${key}), but the installed binary reports ${got:-<nothing>}"
  fi
  dirs+=("$bin_dir")
  summary="${summary:+${summary}, }${bin} ${want} (mise.toml: ${key})"
done

for d in "${dirs[@]}"; do
  printf '%s\n' "$d" >>"$GITHUB_PATH"
done
printf 'summary=%s\n' "$summary" >>"$GITHUB_OUTPUT"
rm -f "$reason_file"
