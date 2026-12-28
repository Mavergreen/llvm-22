#!/bin/sh
# platform: host-agnostic -- Linux x86_64 cross-builds; Mac OS X 10.9 builds natively
#   usage: build-darwin.sh x86_64|arm64
#          Builds one slice of llvm22, x86_64 for Mac OS X 10.9 or arm64 for macOS 11, and leaves it at
#          $WORK/stage-ARCH/usr/local/mavergreen/llvm22, for build/merge-slices.sh to merge and gate; prints that
#          path alone on stdout, with the configure's and the build's output on stderr. 10.9's own clang22 has no AArch64 backend, so arm64 is refused there. Inputs, all pinned (build/versions.sh): the patched LLVM
#          source (fetch-llvm-source.sh), clang22 (fetch_clang22.sh), ARCH's SDK (MavericksToolchain.cmake, at configure) and
#          libcxx22's pkg (fetch_product_pkg.sh, verified against its release's SHA256SUMS), unpacked at
#          $WORK/libcxx22. Off a Mac it first builds the host
#          tablegen tools, as clang-22 does. MAVERICKS_JOBS overrides the job count. On 10.9, which has no
#          gpg, pass LLVM_SRC_SHA256.
set -eu
exec 3>&1 1>&2
case "${1:-}" in x86_64|arm64) ARCH="$1" ;; *) echo 'usage: build-darwin.sh x86_64|arm64' >&2; exit 2 ;; esac
[ "$ARCH" = x86_64 ] || [ "$(uname -s)/$(uname -r | cut -d. -f1)" != Darwin/13 ] || { echo 'build-darwin: the arm64 slice cross-builds elsewhere: 10.9 has no arm64 clang22' >&2; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"; . "$HERE/versions.sh" >/dev/null
mkdir -p "$WORK"
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(sh "$SHIPYARD_SCRIPTS/source-date-epoch.sh")}"; export SOURCE_DATE_EPOCH
SRC="$(sh "$HERE/fetch-llvm-source.sh" "$WORK")"
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
LX="$WORK/libcxx22"
sh "$SHIPYARD_SCRIPTS/fetch_product_pkg.sh" libcxx22 "$LIBCXX22_VERSION" "$LX" >&2
if [ -n "${MAVERICKS_JOBS:-}" ]; then jobs=$MAVERICKS_JOBS
elif [ "$(uname -s)" = Linux ]; then jobs="$(getconf _NPROCESSORS_ONLN)"
else jobs="$(sysctl -n hw.ncpu)"; mem=$(( $(sysctl -n hw.memsize) / 3221225472 )); [ "$mem" -ge 1 ] || mem=1; [ "$mem" -lt "$jobs" ] && jobs=$mem
fi
HT=
if [ "$(uname -s)" != Darwin ]; then
  HT="$WORK/host-tools"
  shipyard-cmake -G Ninja -S "$SRC/llvm" -B "$HT" -DCMAKE_BUILD_TYPE=Release -DLLVM_TARGETS_TO_BUILD=X86 \
    -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF \
    -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF
  shipyard-cmake --build "$HT" --parallel "$jobs" --target llvm-tblgen llvm-min-tblgen
  HT="$HT/bin"
fi
BLD="$WORK/build-$ARCH"; STAGE="$WORK/stage-$ARCH"
sh "$HERE/configure-darwin.sh" "$ARCH" "$SRC" "$BLD" "$CL" "$LX" $HT
ninja -C "$BLD" -j "$jobs"
rm -rf "$STAGE"
DESTDIR="$STAGE" ninja -C "$BLD" install-distribution
sh "$HERE/stage-licenses.sh" "$SRC" "$CL" "$STAGE$PREFIX"
echo "$STAGE$PREFIX" >&3
