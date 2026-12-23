#!/bin/sh
# platform: host-agnostic -- Linux x86_64 cross-builds; Mac OS X 10.9 builds natively
#   usage: build-darwin.sh
#          Builds llvm22 for x86_64 Mac OS X 10.9 and leaves it at $WORK/stage/usr/local/mavergreen/llvm22,
#          gated by build/check-images.sh. Inputs, all pinned (build/versions.sh): the patched LLVM
#          source (fetch-llvm-source.sh), clang22 (fetch_clang22.sh), the 10.9 SDK (fetch_sdk.sh) and
#          libcxx22's pkg (fetch_product_pkg.sh, verified against its release's SHA256SUMS and against
#          components/libcxx22/sha256), unpacked at $WORK/libcxx22. Off a Mac it first builds the host
#          tablegen tools, as clang-22 does. MAVERICKS_JOBS overrides the job count. On 10.9, which has no
#          gpg, pass LLVM_SRC_SHA256.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"; . "$HERE/versions.sh" >/dev/null
mkdir -p "$WORK"
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(sh "$SHIPYARD_SCRIPTS/source-date-epoch.sh")}"; export SOURCE_DATE_EPOCH
SRC="$(sh "$HERE/fetch-llvm-source.sh" "$WORK")"
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
SDK="$(sh "$SHIPYARD_SCRIPTS/fetch_sdk.sh")"
LX="$WORK/libcxx22"
sh "$SHIPYARD_SCRIPTS/fetch_product_pkg.sh" libcxx22 "$LIBCXX22_VERSION" "$LX" >&2
pkg="$(find "${MAVERGREEN_PKG_CACHE:-$HOME/Library/Caches/mavergreen-pkgs}" -name "libcxx22-$LIBCXX22_VERSION.pkg" 2>/dev/null | head -1)"
if [ -n "$pkg" ]; then
  got="$(shasum -a 256 "$pkg" | cut -d' ' -f1)"
  [ "$got" = "$LIBCXX22_SHA256" ] || { echo "build-darwin: $pkg is $got, components/libcxx22/sha256 says $LIBCXX22_SHA256" >&2; exit 1; }
else
  echo "build-darwin: cannot find the fetched libcxx22-$LIBCXX22_VERSION.pkg to check against components/libcxx22/sha256" >&2; exit 1
fi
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
BLD="$WORK/build"
sh "$HERE/configure-darwin.sh" "$SRC" "$BLD" "$CL" "$LX" "$SDK" $HT
ninja -C "$BLD" -j "$jobs"
rm -rf "$WORK/stage"
DESTDIR="$WORK/stage" ninja -C "$BLD" install-distribution
CLANG22="$CL" sh "$REPO_ROOT/build/check-images.sh" "$WORK/stage$PREFIX"
echo "$WORK/stage$PREFIX"
