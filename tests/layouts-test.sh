#!/bin/sh
# platform: macOS-only -- it runs the stub tool from both layouts
#   usage: tests/layouts-test.sh [LIBCXX_DIR]
#          LIBCXX_DIR defaults to the pinned libcxx22 (fetch_product_pkg.sh). SKIP (77) while the
#          family registry has no llvm22 line.
#          Builds a stub llvm22 (bin/stubtool loading lib/libLLVM.dylib, both linked as configure-darwin.sh
#          links, with LLVM22_RPATHS) with libcxx22 at deps/libcxx22, then measures, in order:
#            1. stage_standalone.sh makes the archive and check-standalone-archive.sh --run passes it;
#            2. stage_pkg_from_archive.sh derives the pkg tree, and check-pkg-linkage.sh judges it --
#               the deps/ rpath leads nowhere there, and whether that is allowed is this step's finding;
#            3. the unpacked archive loads deps/libcxx22's libc++, even with a decoy libcxx22/ beside it;
#            4. the pkg layout (llvm22 beside libcxx22) loads that libcxx22's libc++.
#          Exit 1 at the first step that fails, after printing its output.
set -eu
H="$(cd "$(dirname "$0")" && pwd)"; R="$(cd "$H/.." && pwd)"
REPO_ROOT="$R"; . "$R/build/versions.sh" >/dev/null
[ $# -le 1 ] || { echo 'usage: layouts-test.sh [LIBCXX_DIR]' >&2; exit 2; }
sh "$SHIPYARD_SCRIPTS/product-name.sh" identifier llvm22 >/dev/null 2>&1 || { echo 'SKIP: the registry has no llvm22 line yet (shipyard llvm22-registry)'; exit 77; }
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
if [ $# -eq 0 ]; then sh "$SHIPYARD_SCRIPTS/fetch_product_pkg.sh" libcxx22 "$LIBCXX22_VERSION" "$T/in-libcxx22" >&2; set -- "$T/in-libcxx22"; fi
LX="$(cd "$1" && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }
V="$UPSTREAM_VERSION-mavericks.0"
tree="$T/root/usr/local/mavergreen/llvm22"; mkdir -p "$tree/bin" "$tree/lib" "$tree/deps"
rp=; IFS=';'; for r in $LLVM22_RPATHS; do rp="$rp -Wl,-rpath,$r"; done; unset IFS
link="--ld-path=$CL/bin/ld64.lld $LX/lib/libc++.1.dylib"
printf '#include <string>\nstd::string llvm_stub() { return "stub"; }\n' >"$T/l.cpp"
printf '#include <cstdio>\n#include <string>\nstd::string llvm_stub();\nint main() { std::puts(llvm_stub().c_str()); }\n' >"$T/m.cpp"
# shellcheck disable=SC2086
"$CL/bin/clang++" -dynamiclib "$T/l.cpp" -install_name @rpath/libLLVM.dylib $link $rp -o "$tree/lib/libLLVM.dylib"
# shellcheck disable=SC2086
"$CL/bin/clang++" "$T/m.cpp" "$tree/lib/libLLVM.dylib" $link $rp -o "$tree/bin/stubtool"
mkdir -p "$tree/deps/libcxx22"; cp -R "$LX/lib" "$tree/deps/libcxx22/lib"
# The stub is x86_64 alone, since 10.9's clang22 has no arm64 target, so the bundled libcxx22 is thinned to match it.
for l in libc++.1.dylib libc++abi.1.dylib; do "$CL/bin/llvm-lipo" "$LX/lib/$l" -thin x86_64 -output "$tree/deps/libcxx22/lib/$l"; done
CLANG22="$CL" sh "$R/build/check-images.sh" "$tree" --archs x86_64 || fail "check-images.sh refused the stub"
A="$T/llvm22-$V-macos-x86_64.tar.gz"
echo "== 1. archive"
sh "$SHIPYARD_SCRIPTS/stage_standalone.sh" "$T/root" llvm22 "$V" x86_64 "$A" 2>"$T/1.err" || { cat "$T/1.err"; fail "stage_standalone.sh"; }
echo "== 2. derived pkg tree"
sh "$SHIPYARD_SCRIPTS/stage_pkg_from_archive.sh" --repo "$R" --requires "libcxx22>=$LIBCXX22_VERSION" "$A" "$R/packaging/llvm22.standalone-bundled" "$T/pkgroot" || fail "stage_pkg_from_archive.sh"
sh "$SHIPYARD_SCRIPTS/stage_product.sh" --stage "$T/pkgroot" --product llvm22 --name llvm22 --version "$V" --scripts-out "$T/scripts" --requires "libcxx22>=$LIBCXX22_VERSION" >"$T/2.log" 2>&1 || { cat "$T/2.log"; fail "stage_product.sh"; }
plist="$(find "$T/pkgroot" -name mavergreen.plist | head -1)"; [ -n "$plist" ] || fail "stage_product.sh wrote no mavergreen.plist"
(cd "$R" && sh "$SHIPYARD_SCRIPTS/check-standalone-archive.sh" --run --plist "$plist" --repo "$R" --bundled-list "$R/packaging/llvm22.standalone-bundled" "$A") || fail "check-standalone-archive.sh"
(cd "$R" && sh "$SHIPYARD_SCRIPTS/check-pkg-linkage.sh" --plist "$plist" --repo "$R" --bundled-list "$R/packaging/llvm22.standalone-bundled" "=$T/pkgroot") || fail "check-pkg-linkage.sh refused the derived pkg tree"
echo "== 3. unpacked archive, decoy sibling libcxx22"
mkdir -p "$T/u/libcxx22/lib"; tar -xzf "$A" -C "$T/u"
printf 'int decoy;\n' | "$CL/bin/clang" -x c - -dynamiclib -install_name @rpath/libc++.1.dylib -o "$T/u/libcxx22/lib/libc++.1.dylib"
o="$(DYLD_PRINT_LIBRARIES=1 "$T/u/llvm22-$V/bin/stubtool" 2>&1)" || { printf '%s\n' "$o"; fail "the unpacked stubtool did not run"; }
printf '%s\n' "$o" | grep -q "llvm22-$V/bin/../deps/libcxx22/lib/libc++.1.dylib" || { printf '%s\n' "$o"; fail "the archive did not load deps/libcxx22's libc++"; }
echo "== 4. pkg layout"
mkdir -p "$T/p"; cp -R "$T/pkgroot/usr/local/mavergreen/llvm22" "$T/p/llvm22"; cp -R "$LX" "$T/p/libcxx22"
o="$(DYLD_PRINT_LIBRARIES=1 "$T/p/llvm22/bin/stubtool" 2>&1)" || { printf '%s\n' "$o"; fail "the pkg-layout stubtool did not run"; }
printf '%s\n' "$o" | grep -q "llvm22/bin/../../libcxx22/lib/libc++.1.dylib" || { printf '%s\n' "$o"; fail "the pkg layout did not load the sibling libcxx22's libc++"; }
echo "PASS: layouts (archive, derived pkg linkage, decoy, pkg layout)"
