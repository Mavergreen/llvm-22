#!/bin/sh
# platform: host-agnostic -- runs no macOS tool; meant for Linux x86_64: builds the Linux-host tree on its own host, against the host's glibc
#   usage: configure-linux.sh SOURCE BUILD CLANG22 LIBCXX22
#          Configures llvm22 for an x86_64 Linux host: the same targets, components and options as
#          configure-darwin.sh, installed at $PREFIX/x86_64-unknown-linux-gnu. CLANG22 is clang22's Linux
#          prefix; LIBCXX22 is libcxx22's prefix as its Linux archive lays it out.
#          libcxx22's consumer contract (clang-22 INGREDIENTS.md): libc++.so.1 by full path under
#          -nostdlib++, libc++abi.so.1 beside it (LLVM throws), -mcx16 for 16-byte atomics. clang22's
#          Linux archive carries compiler-rt for Darwin targets only, so the runtime and unwinder are
#          libgcc's, under --no-default-config (its cfgs are the Darwin ones). CMAKE_INSTALL_RPATH is set,
#          so upstream's llvm_setup_rpath adds nothing and every image carries exactly LLVM22_LINUX_RUNPATH;
#          the build tree's own images find libcxx22 through CMAKE_BUILD_RPATH.
#          It fails after the configure unless LLVM's -fPIC probes passed (check-pic-probes.sh).
set -eu
[ $# -eq 4 ] || { echo 'usage: configure-linux.sh SOURCE BUILD CLANG22 LIBCXX22' >&2; exit 2; }
SRC="$1"; BLD="$2"; CL="$3"; LX="$4"
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"; . "$HERE/versions.sh" >/dev/null
[ "$(uname -s)/$(uname -m)" = Linux/x86_64 ] || { echo 'configure-linux: requires Linux x86_64' >&2; exit 1; }
T="$LLVM22_LINUX_TRIPLE"; LXL="$LX/lib/$T"
for f in "$LXL/libc++.so.1" "$LXL/libc++abi.so.1" "$LX/include/c++/v1/vector" "$LX/include/$T/c++/v1/__config_site"; do
  [ -f "$f" ] || { echo "configure-linux: libcxx22 has no ${f#"$LX"/}" >&2; exit 1; }
done
# spec: INGREDIENTS.md "Linux host archive" -- llvm-exegesis is left out: built against glibc 2.35's headers it
#       needs __rseq_size and __rseq_offset (GLIBC_2.35), above the floor (coordinator ruling, 2026-12-25)
components="$(grep -v '^#' "$REPO_ROOT/packaging/distribution-components.txt" | grep . | grep -vx llvm-exegesis | paste -sd ';' -)"
maps=
for d in "$SRC=/llvm22-src" "$BLD=/llvm22-build"; do maps="$maps -ffile-prefix-map=$d"; done
# LLVM_DEFAULT_TARGET_TRIPLE is the family's default target on every host (coordinator, QUEUE 372).
base="--no-default-config -mcx16$maps"
cxx="$base -nostdinc++ -isystem $LX/include/$T/c++/v1 -isystem $LX/include/c++/v1"
link="-fuse-ld=lld --ld-path=$CL/bin/ld.lld -rtlib=libgcc --unwindlib=libgcc -nostdlib++ $LXL/libc++.so.1 $LXL/libc++abi.so.1 -pthread"
rpath="$(printf '%s' "$LLVM22_LINUX_RUNPATH" | tr ':' ';')"
shipyard-cmake -G Ninja -S "$SRC/llvm" -B "$BLD" \
  -DCMAKE_BUILD_TYPE=Release "-DCMAKE_INSTALL_PREFIX=$PREFIX/$T" \
  "-DCMAKE_C_COMPILER=$CL/bin/clang" "-DCMAKE_CXX_COMPILER=$CL/bin/clang++" \
  "-DCMAKE_C_COMPILER_TARGET=$T" "-DCMAKE_CXX_COMPILER_TARGET=$T" "-DCMAKE_ASM_COMPILER_TARGET=$T" \
  "-DCMAKE_AR=$CL/bin/llvm-ar" "-DCMAKE_RANLIB=$CL/bin/llvm-ranlib" \
  "-DCMAKE_C_FLAGS=$base" "-DCMAKE_CXX_FLAGS=$cxx" "-DCMAKE_ASM_FLAGS=$base" \
  "-DCMAKE_EXE_LINKER_FLAGS=$link" "-DCMAKE_SHARED_LINKER_FLAGS=$link" "-DCMAKE_MODULE_LINKER_FLAGS=$link" \
  "-DCMAKE_INSTALL_RPATH=$rpath" "-DCMAKE_BUILD_RPATH=$LXL" \
  -DLLVM_HOST_TRIPLE=$T -DLLVM_DEFAULT_TARGET_TRIPLE=x86_64-apple-macos10.9 \
  -DLLVM_TARGETS_TO_BUILD=all -DLLVM_ENABLE_ASSERTIONS=OFF \
  -DLLVM_BUILD_LLVM_DYLIB=ON -DLLVM_LINK_LLVM_DYLIB=ON -DLLVM_INSTALL_UTILS=ON \
  "-DLLVM_DISTRIBUTION_COMPONENTS=$components" \
  -DLLVM_PARALLEL_LINK_JOBS=4 \
  -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF \
  -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF \
  -DLLVM_ENABLE_TERMINFO=OFF -DLLVM_ENABLE_LIBEDIT=OFF -DLLVM_ENABLE_LIBPFM=OFF \
  -DLLVM_ENABLE_CURL=OFF -DLLVM_ENABLE_HTTPLIB=OFF -DLLVM_ENABLE_Z3_SOLVER=OFF \
  '-DCMAKE_IGNORE_PREFIX_PATH=/opt/pkg;/opt/homebrew;/usr/local;/opt/local;/sw'
# spec: tests/check-pic-probes-test.sh -- a failed -fPIC probe does not stop the configure, so check it here
sh "$HERE/check-pic-probes.sh" "$BLD"
