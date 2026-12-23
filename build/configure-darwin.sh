#!/bin/sh
# platform: host-agnostic -- Linux cross-builds for 10.9 with host tablegen tools; 10.9 builds natively
#   usage: configure-darwin.sh SOURCE BUILD CLANG22 LIBCXX22 SDK [HOST_TOOLS]
#          Configures llvm22 for x86_64 Mac OS X 10.9: `all` targets, libLLVM.dylib with every tool linked
#          to it, Release with assertions off and no debug info. CLANG22 is a clang22 prefix; LIBCXX22 is
#          libcxx22's prefix (its lib/libc++.1.dylib is linked by full path); SDK the pinned 10.9 SDK.
#          HOST_TOOLS, a directory with llvm-tblgen and llvm-min-tblgen built for the build host, is
#          required off a Mac (clang-22's configure-darwin-host.sh passes it the same way).
#          Recipe and reasons: the spec's "Rulings after the dylib measurement". In short:
#            - --ld-path=ld64.lld bypasses clang22's portable-ld, which would give each image a hidden,
#              private libc++ (the ENOENT bug); libcxx22's libc++.1.dylib is named by full path, never
#              -lc++ (against the 10.9 SDK that resolves to /usr/lib/libc++.1.dylib);
#            - CMAKE_INSTALL_RPATH is set, so upstream's llvm_setup_rpath adds no absolute
#              LLVM_LIBRARY_DIR and every image carries exactly LLVM22_RPATHS;
#            - LD64_EXECUTABLE is pinned, so a Mac configure never asks xcrun for the CLT's ld.
#          No workaround for clang22's Recaulk archives under libLLVM.dylib's -all_load: a clang22 whose
#          Recaulk fails that link must fail this build (spec, "Dylib build depends on a Recaulk fix").
set -eu
[ $# -ge 5 ] || { echo 'usage: configure-darwin.sh SOURCE BUILD CLANG22 LIBCXX22 SDK [HOST_TOOLS]' >&2; exit 2; }
SRC="$1"; BLD="$2"; CL="$3"; LX="$4"; SDK="$5"; HT="${6:-}"
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"; . "$HERE/versions.sh" >/dev/null
[ -f "$LX/lib/libc++.1.dylib" ] || { echo "configure-darwin: no libc++.1.dylib under $LX/lib" >&2; exit 1; }
cross=
if [ "$(uname -s)" != Darwin ]; then
  [ -n "$HT" ] || { echo 'configure-darwin: off a Mac, HOST_TOOLS is required' >&2; exit 2; }
  for g in llvm-tblgen llvm-min-tblgen; do [ -x "$HT/$g" ] || { echo "configure-darwin: missing $HT/$g" >&2; exit 1; }; done
  cross=1
fi
components="$(grep -v '^#' "$REPO_ROOT/packaging/distribution-components.txt" | grep . | paste -sd ';' -)"
link="--ld-path=$CL/bin/ld64.lld $LX/lib/libc++.1.dylib"
# The build path is the same literal on every host (versions.sh's WORK); the maps take it out of every
# object anyway, and /private/tmp is how a Mac spells /tmp once a path is resolved.
maps=
for d in "$SRC=/llvm22-src" "$BLD=/llvm22-build"; do
  maps="$maps -ffile-prefix-map=$d"
  case "$d" in /tmp/*) maps="$maps -ffile-prefix-map=/private$d" ;; esac
done
set -- \
  -DCMAKE_BUILD_TYPE=Release "-DCMAKE_INSTALL_PREFIX=$PREFIX" \
  "-DCMAKE_C_COMPILER=$CL/bin/clang" "-DCMAKE_CXX_COMPILER=$CL/bin/clang++" \
  "-DCMAKE_AR=$CL/bin/llvm-ar" "-DCMAKE_RANLIB=$CL/bin/llvm-ranlib" \
  "-DCMAKE_LIBTOOL=$CL/bin/llvm-libtool-darwin" "-DCMAKE_LIPO=$CL/bin/llvm-lipo" \
  "-DCMAKE_INSTALL_NAME_TOOL=$CL/bin/llvm-install-name-tool" \
  -DCMAKE_OSX_ARCHITECTURES=x86_64 -DCMAKE_OSX_DEPLOYMENT_TARGET=10.9 "-DCMAKE_OSX_SYSROOT=$SDK" \
  "-DCMAKE_C_FLAGS=$maps" "-DCMAKE_CXX_FLAGS=$maps" \
  "-DCMAKE_EXE_LINKER_FLAGS=$link" "-DCMAKE_SHARED_LINKER_FLAGS=$link" "-DCMAKE_MODULE_LINKER_FLAGS=$link" \
  "-DCMAKE_INSTALL_RPATH=$LLVM22_RPATHS" \
  "-DLD64_EXECUTABLE=$CL/bin/ld64.lld" \
  -DLLVM_TARGETS_TO_BUILD=all -DLLVM_ENABLE_ASSERTIONS=OFF \
  -DLLVM_BUILD_LLVM_DYLIB=ON -DLLVM_LINK_LLVM_DYLIB=ON -DLLVM_INSTALL_UTILS=ON \
  "-DLLVM_DISTRIBUTION_COMPONENTS=$components" \
  -DLLVM_PARALLEL_LINK_JOBS=4 \
  -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF \
  -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF \
  -DLLVM_ENABLE_TERMINFO=OFF -DLLVM_ENABLE_LIBEDIT=OFF \
  '-DCMAKE_IGNORE_PREFIX_PATH=/opt/pkg;/opt/homebrew;/usr/local;/opt/local;/sw'
if [ -n "$cross" ]; then
  set -- "$@" -DCMAKE_SYSTEM_NAME=Darwin -DCMAKE_SYSTEM_PROCESSOR=x86_64 \
    -DLLVM_HOST_TRIPLE=x86_64-apple-macos10.9 "-DLLVM_NATIVE_TOOL_DIR=$HT"
fi
exec shipyard-cmake -G Ninja -S "$SRC/llvm" -B "$BLD" "$@"
