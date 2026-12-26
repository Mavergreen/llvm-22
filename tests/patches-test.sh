#!/bin/sh
# platform: host-agnostic
#   usage: tests/patches-test.sh
#          fetch-llvm-source.sh verifies, unpacks and patches the pinned source: its record lists exactly
#          patches/*, with their SHA-256s, and a host without gpg is refused unless LLVM_SRC_SHA256 is given.
set -eu
HERE="$(cd "$(dirname "$0")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }
if ! command -v gpg >/dev/null 2>&1 && [ -z "${LLVM_SRC_SHA256:-}" ]; then echo "SKIP: no gpg here and no LLVM_SRC_SHA256 to verify the source with"; exit 77; fi
src="$(sh "$HERE/build/fetch-llvm-source.sh" "${MAVERICKS_WORK:-/tmp/mm-build/llvm22}")" || fail "fetch-llvm-source.sh exited $?"
[ -f "$src/llvm/CMakeLists.txt" ] || fail "no llvm/CMakeLists.txt under $src"
rec="$src/.mavergreen-patches"; [ -f "$rec" ] || fail "no $rec"
want="$(cd "$HERE/patches" && for p in *.patch; do printf '%s  %s\n' "$(shasum -a 256 "$p" | cut -d' ' -f1)" "$p"; done)"
n="$(ls "$HERE/patches"/*.patch | wc -l | tr -d ' ')"; [ "$n" = 6 ] || fail "expected 6 patches, have $n"
for p in $(cd "$HERE/patches" && ls *.patch); do
  h="$(shasum -a 256 "$HERE/patches/$p" | cut -d' ' -f1)"
  grep -q "$h" "$rec" || fail "$rec does not record $p ($h)"
done
[ "$(grep -c . "$rec")" -ge 6 ] || fail "$rec records fewer than 6 entries"
# Refusal: no gpg and no LLVM_SRC_SHA256 must fail, never skip verification.
empty="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$empty"' EXIT
if PATH="$empty:/usr/bin:/bin" LLVM_SRC_SHA256= GPG=/nonexistent sh "$HERE/build/fetch-llvm-source.sh" "${MAVERICKS_WORK:-/tmp/mm-build/llvm22}" >/dev/null 2>&1; then
  fail "fetch-llvm-source.sh passed with neither gpg nor LLVM_SRC_SHA256"
fi
echo "PASS: patches ($n applied, recorded in $rec)"
