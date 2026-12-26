#!/bin/sh
# platform: host-agnostic -- runs no macOS tool; meant for Linux x86_64: the Linux-host tree is built on its host
#   usage: build-linux.sh
#          Builds the Linux-host llvm22 tree and leaves it at
#          $WORK/stage-linux/usr/local/mavergreen/llvm22/x86_64-unknown-linux-gnu, gated by
#          build/check-images-linux.sh, a find_package consumer (build/find-package-linux.sh) and
#          tests/otool-arch-test.sh; prints that path last. Inputs, all pinned (build/versions.sh): the
#          patched LLVM source, clang22's Linux archive (fetch_clang22.sh) and libcxx22's Linux archive
#          (fetch_product_tar.sh, verified against its release's SHA256SUMS), unpacked at
#          $WORK/libcxx22-linux. MAVERICKS_JOBS overrides the job count.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"; . "$HERE/versions.sh" >/dev/null
[ "$(uname -s)/$(uname -m)" = Linux/x86_64 ] || { echo 'build-linux: requires Linux x86_64' >&2; exit 1; }
mkdir -p "$WORK"
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(sh "$SHIPYARD_SCRIPTS/source-date-epoch.sh")}"; export SOURCE_DATE_EPOCH
SRC="$(sh "$HERE/fetch-llvm-source.sh" "$WORK")"
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
LX="$WORK/libcxx22-linux"
sh "$SHIPYARD_SCRIPTS/fetch_product_tar.sh" libcxx22 "$LIBCXX22_VERSION" "$LX" >&2
jobs="${MAVERICKS_JOBS:-$(getconf _NPROCESSORS_ONLN)}"
BLD="$WORK/build-linux"
sh "$HERE/configure-linux.sh" "$SRC" "$BLD" "$CL" "$LX"
ninja -C "$BLD" -j "$jobs"
rm -rf "$WORK/stage-linux"
DESTDIR="$WORK/stage-linux" ninja -C "$BLD" install-distribution
TREE="$WORK/stage-linux$PREFIX/$LLVM22_LINUX_TRIPLE"
CLANG22="$CL" sh "$REPO_ROOT/build/check-images-linux.sh" "$TREE" >&2
CLANG22="$CL" sh "$REPO_ROOT/build/find-package-linux.sh" "$TREE" "$LX" >&2
# The stage has no libcxx22 beside it for the RUNPATH to find, hence LD_LIBRARY_PATH.
LD_LIBRARY_PATH="$LX/lib/$LLVM22_LINUX_TRIPLE" "$TREE/bin/llc" --version | grep -x ' *Default target: x86_64-apple-macos10\.9' >&2 || { echo "build-linux: llc's default target is not x86_64-apple-macos10.9" >&2; exit 1; }
LD_LIBRARY_PATH="$LX/lib/$LLVM22_LINUX_TRIPLE" TC="$CL" OTOOL="$TREE/bin/llvm-otool" sh "$REPO_ROOT/tests/otool-arch-test.sh" >&2
echo "$TREE"
