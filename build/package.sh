#!/bin/sh
# platform: host-agnostic -- shipyard's seams run on Linux, 10.9 or modern macOS
#   usage: build/package.sh STAGE_PREFIX LIBCXX22 UPDATER_APP VERSION OUTDIR
#          Archive-first (SKILL "standalone archive"): the standalone archive llvm22-VERSION-macos-universal.tar.gz
#          is the staged prefix with libcxx22's lib/ bundled at deps/libcxx22, its licences beside it (packaging/llvm22.standalone-bundled);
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
mv "$tree/licenses/libcxx22/"* "$tree/deps/libcxx22/"; rmdir "$tree/licenses/libcxx22"
A="$OUT/llvm22-$V-macos-universal.tar.gz"
sh "$SHIPYARD_SCRIPTS/stage_standalone.sh" "$w/sa" llvm22 "$V" universal "$A" >&2
req="libcxx22>=$LIBCXX22_VERSION"
ROOT="$w/root"
sh "$SHIPYARD_SCRIPTS/stage_pkg_from_archive.sh" --repo "$REPO_ROOT" --requires "$req" \
  "$A" "$REPO_ROOT/packaging/llvm22.standalone-bundled" "$ROOT" >&2
# --exclude bin/: clang22 owns the LLVM tool names in /usr/local/mavergreen/bin, so llvm22 links none of
# its tools there. Revisit when clang-22 consumes llvm22 and drops its own LLVM tools: llvm22 then exports them.
# --slim-host names the programs alone: consumers link lib/libLLVM.dylib and the archives, so those keep both slices.
# The pkg alone has the updater, and so Sparkle; shipyard's updater carries no licence for it. Exit: when it does.
mkdir -p "$ROOT$PREFIX/licenses/sparkle"; cp "$REPO_ROOT/packaging/licenses/sparkle/LICENSE" "$ROOT$PREFIX/licenses/sparkle/"
sh "$SHIPYARD_SCRIPTS/stage_product.sh" --stage "$ROOT" --product llvm22 --name "LLVM 22 for Mavericks" --exclude bin/ --slim-host 'bin/*' \
  --version "$V" --line 22 --requires "$req" --scripts-out "$w/scripts" --updater-app "$APP" >&2
sh "$SHIPYARD_SCRIPTS/build_component_pkg.sh" --root "$ROOT" --identifier dev.mavergreen.llvm.llvm22 \
  --version "$V" --install-location / --scripts "$w/scripts" --out "$w/llvm22-component.pkg" >&2
P="$OUT/llvm22-$V.pkg"
sh "$SHIPYARD_SCRIPTS/set_install_floor.sh" --identifier dev.mavergreen.llvm.llvm22 --title "LLVM 22 for Mavericks" \
  --component "$w/llvm22-component.pkg" --out "$P" --require-scripts --host-arch x86_64,arm64 >&2
echo "$A"; echo "$P"
