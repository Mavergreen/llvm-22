#!/bin/sh
# platform: host-agnostic
#   usage: tests/check-images-test.sh
#          check-images.sh passes the recipe-built pair and refuses: the clang22-default pair (guard
#          defined in both images), a copy with an absolute rpath added, and a copy relinked to
#          /usr/lib/libc++.1.dylib.
set -eu
H="$(cd "$(dirname "$0")" && pwd)"; R="$(cd "$H/.." && pwd)"
REPO_ROOT="$R"; . "$R/build/versions.sh" >/dev/null
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"; export CLANG22="$CL"
F="$H/fixtures/two-image"; T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
sh "$R/build/check-images.sh" "$F/pass" >"$T/out" 2>&1 || { cat "$T/out"; fail "the recipe-built pair was refused"; }
if sh "$R/build/check-images.sh" "$F/fail" >"$T/out" 2>&1; then fail "the clang22-default pair passed"; fi
for i in bin/main lib/libt.dylib; do grep -q "$i defines __ZGVZNSt3__116generic_categoryEvE6helper" "$T/out" || fail "no guard finding for $i"; done
cp -R "$F/pass" "$T/abs"; "$CL/bin/llvm-install-name-tool" -add_rpath /usr/local/mavergreen/libcxx22/lib "$T/abs/bin/main"
if sh "$R/build/check-images.sh" "$T/abs" >"$T/out" 2>&1; then fail "an absolute rpath passed"; fi
grep -q 'bin/main rpaths' "$T/out" || fail "no rpath finding"
cp -R "$F/pass" "$T/sys"; "$CL/bin/llvm-install-name-tool" -change @rpath/libc++.1.dylib /usr/lib/libc++.1.dylib "$T/sys/lib/libt.dylib"
if sh "$R/build/check-images.sh" "$T/sys" >"$T/out" 2>&1; then fail "a /usr/lib/libc++.1.dylib load passed"; fi
grep -q 'lib/libt.dylib names /usr/lib/libc++.1.dylib' "$T/out" || fail "no /usr/lib/libc++ finding"
echo "PASS: check-images (pass, fail, absolute rpath, system libc++)"
