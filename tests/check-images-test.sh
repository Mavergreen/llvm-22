#!/bin/sh
# platform: host-agnostic
#   usage: tests/check-images-test.sh
#          check-images.sh passes the recipe-built pair and refuses: the clang22-default pair (guard
#          defined in both images), a copy with an absolute rpath added, and a copy relinked to
#          /usr/lib/libc++.1.dylib, a C++ image that does not load libcxx22's libc++, and a C one that does; and
#          -dead_strip_dylibs, which configure-darwin.sh links with, keeps the last from being made.
set -eu
H="$(cd "$(dirname "$0")" && pwd)"; R="$(cd "$H/.." && pwd)"
REPO_ROOT="$R"; . "$R/build/versions.sh" >/dev/null
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"; export CLANG22="$CL"
F="$H/fixtures/two-image"; T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
sh "$R/build/check-images.sh" "$F/pass" --archs x86_64 >"$T/out" 2>&1 || { cat "$T/out"; fail "the recipe-built pair was refused"; }
if sh "$R/build/check-images.sh" "$F/fail" --archs x86_64 >"$T/out" 2>&1; then fail "the clang22-default pair passed"; fi
for i in bin/main lib/libt.dylib; do grep -q "$i (x86_64) defines __ZGVZNSt3__116generic_categoryEvE6helper" "$T/out" || fail "no guard finding for $i"; done
cp -R "$F/pass" "$T/abs"; "$CL/bin/llvm-install-name-tool" -add_rpath /usr/local/mavergreen/libcxx22/lib "$T/abs/bin/main"
if sh "$R/build/check-images.sh" "$T/abs" --archs x86_64 >"$T/out" 2>&1; then fail "an absolute rpath passed"; fi
grep -q 'bin/main (x86_64) rpaths' "$T/out" || fail "no rpath finding"
cp -R "$F/pass" "$T/sys"; "$CL/bin/llvm-install-name-tool" -change @rpath/libc++.1.dylib /usr/lib/libc++.1.dylib "$T/sys/lib/libt.dylib"
if sh "$R/build/check-images.sh" "$T/sys" --archs x86_64 >"$T/out" 2>&1; then fail "a /usr/lib/libc++.1.dylib load passed"; fi
grep -q 'lib/libt.dylib (x86_64) names /usr/lib/libc++.1.dylib' "$T/out" || fail "no /usr/lib/libc++ finding"
cp -R "$F/pass" "$T/wrong"
"$CL/bin/llvm-install-name-tool" -change @rpath/libc++.1.dylib @rpath/libc++.2.dylib "$T/wrong/lib/libt.dylib"
if sh "$R/build/check-images.sh" "$T/wrong" --archs x86_64 >"$T/out" 2>&1; then fail "a wrong libc++ version passed"; fi
grep -q 'lib/libt.dylib (x86_64) imports from libc++ without' "$T/out" || fail "no finding for a wrong libc++ version: $(cat "$T/out")"
cp -R "$F/pass" "$T/other"; "$CL/bin/llvm-install-name-tool" -change @rpath/libc++.1.dylib @rpath/libother.dylib "$T/other/lib/libt.dylib"
if sh "$R/build/check-images.sh" "$T/other" --archs x86_64 >"$T/out" 2>&1; then fail "a C++ image that does not load libc++ passed"; fi
grep -q 'lib/libt.dylib (x86_64) takes C++ library symbols from something other than' "$T/out" || fail "no finding for a C++ image without libc++: $(cat "$T/out")"
grep -qe '-Wl,-dead_strip_dylibs' "$R/build/configure-darwin.sh" || fail "configure-darwin.sh does not link with -dead_strip_dylibs"
echo 'int f(void) { return 0; }' >"$T/c.c"
dylib() { o="$1"; n="$2"; shift 2; "$CL/bin/clang" --no-default-config --target=x86_64-apple-macos10.9 --ld-path="$CL/bin/ld64.lld" -nostdlib -dynamiclib "$T/c.c" -install_name "@rpath/$n" -o "$o" "$@"; }
dylib "$T/libc++.1.dylib" libc++.1.dylib
for d in loads strips; do mkdir -p "$T/$d/lib"; done
dylib "$T/loads/lib/libc.dylib" libc.dylib "$T/libc++.1.dylib"
dylib "$T/strips/lib/libc.dylib" libc.dylib -Wl,-dead_strip_dylibs "$T/libc++.1.dylib"
dylib "$T/strips/lib/libRemarks.dylib" libRemarks.dylib
dylib "$T/libc++.2.dylib" libc++.2.dylib
dylib "$T/loads/lib/libwrong.dylib" libwrong.dylib "$T/libc++.2.dylib"
for d in loads strips; do sh "$R/build/check-images.sh" "$T/$d" --archs x86_64 >"$T/$d.out" 2>&1 || true; done   # neither has our rpaths
grep -q 'lib/libc.dylib (x86_64) loads @rpath/libc++.1.dylib and uses nothing from it' "$T/loads.out" || fail "no finding for a C image that loads libc++: $(cat "$T/loads.out")"
grep -q 'lib/libwrong.dylib (x86_64) names @rpath/libc++.2.dylib' "$T/loads.out" || fail "unused wrong libc++ passed"
grep -q 'lib/libc.dylib (x86_64) rpaths' "$T/strips.out" || fail "the C image was not read: $(cat "$T/strips.out")"
if grep -q 'libc++' "$T/strips.out"; then fail "a C image linked with -dead_strip_dylibs was blamed for libc++: $(cat "$T/strips.out")"; fi
grep -q 'lib/libRemarks.dylib (x86_64) does not load @rpath/libLLVM.dylib' "$T/strips.out" || fail "missing libLLVM load passed"
if sh "$R/build/check-images.sh" "$F/pass" --slimmed >"$T/out" 2>&1; then fail "--slimmed passed a thin library"; fi
grep -q 'lib/libt.dylib has slices \[x86_64\], not \[x86_64 arm64\]' "$T/out" || fail "--slimmed: no finding for the thin library: $(cat "$T/out")"
if grep -q 'bin/main' "$T/out"; then fail "--slimmed blamed a thin program: $(cat "$T/out")"; fi
if sh "$R/build/check-images.sh" "$F/pass" >"$T/out" 2>&1; then fail "a thin pair passed as universal"; fi
grep -q 'bin/main has slices \[x86_64\], not \[x86_64 arm64\]' "$T/out" || fail "no slices finding: $(cat "$T/out")"
# A fault in the arm64 slice alone: an x86_64 copy with its mach_header's CPU rewritten, as otool-arch-test.sh does.
mkdir -p "$T/fat/bin"; cp "$T/abs/bin/main" "$T/arm"
printf '\014\000\000\001\000\000\000\000' | dd of="$T/arm" bs=1 seek=4 conv=notrunc 2>/dev/null
"$CL/bin/llvm-lipo" -create "$F/pass/bin/main" "$T/arm" -output "$T/fat/bin/main"
if sh "$R/build/check-images.sh" "$T/fat" >"$T/out" 2>&1; then fail "an absolute rpath in the arm64 slice passed"; fi
grep -q 'bin/main (arm64) rpaths' "$T/out" || fail "no arm64 rpath finding: $(cat "$T/out")"
if grep -q 'bin/main (x86_64) ' "$T/out"; then fail "the good x86_64 slice was blamed"; fi
echo "PASS: check-images (pass, fail, absolute rpath, system libc++, no libc++, unused libc++, missing slice, a fault in one slice)"
