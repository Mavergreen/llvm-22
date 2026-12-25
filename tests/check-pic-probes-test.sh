#!/bin/sh
# platform: host-agnostic
#   usage: tests/check-pic-probes-test.sh
#          check-pic-probes.sh passes a CMakeCache.txt whose C_SUPPORTS_FPIC and CXX_SUPPORTS_FPIC are 1, and
#          refuses one each where either is empty (the probe failed: a -Werror'd unused flag sank it on
#          2026-12-25, so LLVM built without -fPIC and libLLVM.so failed to link) or missing.
set -eu
H="$(cd "$(dirname "$0")" && pwd)"; R="$(cd "$H/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
cache() { n="$1"; shift; mkdir -p "$T/$n"; printf '%s\n' "//Test C_SUPPORTS_FPIC" "$@" > "$T/$n/CMakeCache.txt"; }
cache good 'C_SUPPORTS_FPIC:INTERNAL=1' 'CXX_SUPPORTS_FPIC:INTERNAL=1'
cache cxx 'C_SUPPORTS_FPIC:INTERNAL=1' 'CXX_SUPPORTS_FPIC:INTERNAL='
cache c 'C_SUPPORTS_FPIC:INTERNAL=' 'CXX_SUPPORTS_FPIC:INTERNAL=1'
cache none 'CMAKE_BUILD_TYPE:STRING=Release'
out="$(sh "$R/build/check-pic-probes.sh" "$T/good" 2>&1)" || fail "a cache whose probes found -fPIC is refused: $out"
for m in cxx c none; do
  if out="$(sh "$R/build/check-pic-probes.sh" "$T/$m" 2>&1)"; then fail "$m passed"; fi
  printf '%s\n' "$out" | grep -q 'SUPPORTS_FPIC is not 1' || fail "$m was refused without naming the probe: $out"
done
echo "PASS: check-pic-probes (a PIC cache passes; three mutants refused)"
