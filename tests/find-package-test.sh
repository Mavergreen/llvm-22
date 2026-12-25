#!/bin/sh
# platform: macOS-only -- the consumer it builds runs (spec: on 10.9)
#   usage: tests/find-package-test.sh [PREFIX LIBCXX_DIR]
#          With no arguments: a stand-in prefix (tests/fixtures/stub-llvm/mk-stub.sh) and the pinned
#          libcxx22 (fetch_product_pkg.sh), proving the test itself; with them, the real package.
#          A consumer configures with find_package(LLVM <major.minor> CONFIG) against PREFIX (the install-distribution
#          trim), builds, links libLLVM.dylib and runs, printing "f". Then, from a copy with one installed
#          tool removed, find_package must FAIL: the test can see a trim that drops an exported file
#          (spec, "What llvm22 ships": LLVMExports.cmake refuses a missing tool).
set -eu
H="$(cd "$(dirname "$0")" && pwd)"; R="$(cd "$H/.." && pwd)"
REPO_ROOT="$R"; . "$R/build/versions.sh" >/dev/null
[ $# -eq 0 ] || [ $# -eq 2 ] || { echo 'usage: find-package-test.sh [PREFIX LIBCXX_DIR]' >&2; exit 2; }
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
SDK="$(sh "$SHIPYARD_SCRIPTS/fetch_sdk.sh")"
T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
if [ $# -eq 0 ]; then
  sh "$SHIPYARD_SCRIPTS/fetch_product_pkg.sh" libcxx22 "$LIBCXX22_VERSION" "$T/in-libcxx22" >&2
  sh "$H/fixtures/stub-llvm/mk-stub.sh" "$T/in-llvm22" "$CL" "$T/in-libcxx22"
  set -- "$T/in-llvm22" "$T/in-libcxx22"
fi
fail() { echo "FAIL: $*" >&2; exit 1; }
# The pkg layout at a fresh path: llvm22 beside libcxx22, so the images' rpaths resolve.
cp -R "$1" "$T/llvm22"; cp -R "$2" "$T/libcxx22"
link="--ld-path=$CL/bin/ld64.lld $T/libcxx22/lib/libc++.1.dylib"
cfg() { shipyard-cmake -G Ninja -S "$H/fixtures/consumer" -B "$1" -DCMAKE_BUILD_TYPE=Release \
  "-DCMAKE_CXX_COMPILER=$CL/bin/clang++" "-DCMAKE_OSX_SYSROOT=$SDK" -DCMAKE_OSX_DEPLOYMENT_TARGET=10.9 \
  -DCMAKE_OSX_ARCHITECTURES=x86_64 "-DCMAKE_EXE_LINKER_FLAGS=$link" \
  "-DCMAKE_BUILD_RPATH=$T/llvm22/lib;$T/libcxx22/lib" "-DLLVM_DIR=$2/lib/cmake/llvm" "-DLLVM_WANT=${UPSTREAM_VERSION%.*}"; }
cfg "$T/b" "$T/llvm22" >"$T/cfg.log" 2>&1 || { cat "$T/cfg.log"; fail "configure against the trim failed"; }
grep -q "LLVM_PACKAGE_VERSION=$UPSTREAM_VERSION" "$T/cfg.log" || fail "LLVM_PACKAGE_VERSION is not $UPSTREAM_VERSION"
ninja -C "$T/b" >"$T/build.log" 2>&1 || { tail -30 "$T/build.log"; fail "the consumer did not build"; }
out="$("$T/b/consumer")" || fail "the consumer exited $?"
[ "$out" = f ] || fail "the consumer printed '$out', not f"
cp -R "$T/llvm22" "$T/cut"; rm "$T/cut/bin/llvm-ar"
if cfg "$T/b2" "$T/cut" >"$T/cfg2.log" 2>&1; then fail "find_package passed with bin/llvm-ar removed"; fi
grep -q 'llvm-ar' "$T/cfg2.log" || fail "the refusal does not name llvm-ar"
echo "PASS: find-package (configure, build, run 'f'; a missing tool is refused)"
