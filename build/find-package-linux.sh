#!/bin/sh
# platform: host-agnostic -- runs no macOS tool; meant for Linux x86_64: configures, builds and runs a Linux consumer; build-linux.sh calls it
#   usage: build/find-package-linux.sh TREE LIBCXX22
#          TREE is the Linux-host tree (x86_64-unknown-linux-gnu), LIBCXX22 libcxx22's Linux archive prefix.
#          Lays them out as installed (.../llvm22/x86_64-unknown-linux-gnu beside .../libcxx22) at a fresh
#          path, then the consumer fixture (tests/fixtures/consumer) configures with
#          LLVM_DIR=<tree>/lib/cmake/llvm and find_package(LLVM <major.minor>), links libLLVM.so with the
#          consumer contract (both libcxx22 .so files by full path, -nostdlib++, -mcx16, a RUNPATH to each
#          lib/), and runs, printing "f". Tools: CLANG22, shipyard-cmake and ninja.
set -eu
[ $# -eq 2 ] || { echo 'usage: find-package-linux.sh TREE LIBCXX22' >&2; exit 2; }
H="$(cd "$(dirname "$0")/.." && pwd)"; REPO_ROOT="$H"; . "$H/build/versions.sh" >/dev/null
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"; L="$LLVM22_LINUX_TRIPLE"
fail() { echo "FAIL: find-package-linux: $*" >&2; exit 1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/llvm22"; cp -pR "$1" "$T/llvm22/$L"; cp -pR "$2" "$T/libcxx22"
LT="$T/llvm22/$L"; LXL="$T/libcxx22/lib/$L"
flags="--no-default-config -mcx16 -nostdinc++ -isystem $T/libcxx22/include/$L/c++/v1 -isystem $T/libcxx22/include/c++/v1"
link="-fuse-ld=lld --ld-path=$CL/bin/ld.lld -rtlib=libgcc --unwindlib=libgcc -nostdlib++ $LXL/libc++.so.1 $LXL/libc++abi.so.1 -pthread -Wl,-rpath,$LT/lib:$LXL"
shipyard-cmake -G Ninja -S "$H/tests/fixtures/consumer" -B "$T/b" -DCMAKE_BUILD_TYPE=Release \
  "-DCMAKE_CXX_COMPILER=$CL/bin/clang++" "-DCMAKE_CXX_COMPILER_TARGET=$L" "-DCMAKE_CXX_FLAGS=$flags" \
  "-DCMAKE_EXE_LINKER_FLAGS=$link" "-DLLVM_DIR=$LT/lib/cmake/llvm" "-DLLVM_WANT=${UPSTREAM_VERSION%.*}" \
  >"$T/cfg.log" 2>&1 || { cat "$T/cfg.log"; fail "configure failed"; }
grep -q "LLVM_PACKAGE_VERSION=$UPSTREAM_VERSION" "$T/cfg.log" || fail "LLVM_PACKAGE_VERSION is not $UPSTREAM_VERSION"
ninja -C "$T/b" >"$T/build.log" 2>&1 || { tail -30 "$T/build.log"; fail "the consumer did not build"; }
out="$("$T/b/consumer")" || fail "the consumer exited $?"
[ "$out" = f ] || fail "the consumer printed '$out', not f"
echo "PASS: find-package-linux (configure, build against libLLVM.so, run 'f')"
