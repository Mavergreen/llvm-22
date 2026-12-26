#!/bin/sh
# platform: host-agnostic -- shipyard's seams run on Linux, 10.9 or modern macOS
#   usage: build/package.sh STAGE_PREFIX LIBCXX22 UPDATER_APP VERSION OUTDIR
#          Archive-first (SKILL "standalone archive"): the standalone archive llvm22-VERSION-macos-x86_64.tar.gz
#          is the staged prefix with libcxx22's lib/ bundled at deps/libcxx22 (packaging/llvm22.standalone-bundled);
#          the pkg is derived from it by stage_pkg_from_archive.sh, which drops deps/libcxx22 and requires
#          libcxx22 at components/libcxx22/version or newer instead. The images are the same bytes in both:
#          their rpaths reach deps/libcxx22 in the archive and /usr/local/mavergreen/libcxx22 in the pkg.
#          Prints the archive's path, then the pkg's.
set -eu
[ $# -eq 5 ] || { echo 'usage: build/package.sh STAGE_PREFIX LIBCXX22 UPDATER_APP VERSION OUTDIR' >&2; exit 2; }
SP="$1"; LX="$2"; APP="$3"; V="$4"; OUT="$5"
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"; . "$HERE/versions.sh" >/dev/null
[ -x "$SP/bin/llvm-config" ] || { echo "package: no bin/llvm-config under $SP" >&2; exit 1; }
[ -f "$LX/lib/libc++.1.dylib" ] || { echo "package: no lib/libc++.1.dylib under $LX" >&2; exit 1; }
[ -d "$APP" ] || { echo "package: no updater at $APP; build it with shipyard's build_updater.sh" >&2; exit 1; }
w="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-package.XXXXXX")"; trap 'rm -rf "$w"' EXIT
tree="$w/sa/usr/local/mavergreen/llvm22"; mkdir -p "$tree" "$OUT"
cp -pR "$SP/." "$tree/"
mkdir -p "$tree/deps/libcxx22"; cp -pR "$LX/lib" "$tree/deps/libcxx22/lib"
# libcxx22's dylibs are universal and llvm22 is x86_64 only, so the bundled copies are thinned (until QUEUE 372).
LP="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}/bin/llvm-lipo"
for l in libc++.1.dylib libc++abi.1.dylib; do "$LP" "$LX/lib/$l" -thin x86_64 -output "$tree/deps/libcxx22/lib/$l"; done
A="$OUT/llvm22-$V-macos-x86_64.tar.gz"
sh "$SHIPYARD_SCRIPTS/stage_standalone.sh" "$w/sa" llvm22 "$V" x86_64 "$A" >&2
req="libcxx22>=$LIBCXX22_VERSION"
ROOT="$w/root"
sh "$SHIPYARD_SCRIPTS/stage_pkg_from_archive.sh" --repo "$REPO_ROOT" --requires "$req" \
  "$A" "$REPO_ROOT/packaging/llvm22.standalone-bundled" "$ROOT" >&2
# --exclude bin/: clang22 owns the LLVM tool names in /usr/local/mavergreen/bin, so llvm22 links none of
# its tools there. Revisit when clang-22 consumes llvm22 and drops its own LLVM tools: llvm22 then exports them.
sh "$SHIPYARD_SCRIPTS/stage_product.sh" --stage "$ROOT" --product llvm22 --name "LLVM 22 for Mavericks" --exclude bin/ \
  --version "$V" --line 22 --requires "$req" --scripts-out "$w/scripts" --updater-app "$APP" >&2
sh "$SHIPYARD_SCRIPTS/build_component_pkg.sh" --root "$ROOT" --identifier dev.mavergreen.llvm.llvm22 \
  --version "$V" --install-location / --scripts "$w/scripts" --out "$w/llvm22-component.pkg" >&2
P="$OUT/llvm22-$V.pkg"
sh "$SHIPYARD_SCRIPTS/set_install_floor.sh" --identifier dev.mavergreen.llvm.llvm22 --title "LLVM 22 for Mavericks" \
  --component "$w/llvm22-component.pkg" --out "$P" --require-scripts --host-arch x86_64 >&2
echo "$A"; echo "$P"
