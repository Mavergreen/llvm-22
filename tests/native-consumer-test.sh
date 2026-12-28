#!/bin/sh
# platform: host-agnostic -- builds for either arch anywhere; runs what this host can run
#   usage: tests/native-consumer-test.sh PREFIX LIBCXX_DIR x86_64|arm64
#          Against the universal llvm22, for one arch: a CXX-only project configures, gets that arch's
#          LLVM_HOST_TRIPLE and LLVM_NATIVE_ARCH, and links lib/libLLVM.dylib (tests/fixtures/native/jit.cpp, which
#          must initialise that arch's backend) and the static LLVMSupport. On a Mac of that arch it then runs
#          both, checks parser lookup through libRemarks, and runs llc with no triple named, which must give x86_64 for 10.9 whatever the host. SKIP (77) with no
#          arguments. Tools: CLANG22, shipyard-cmake, and ninja or make.
set -eu
[ $# -ne 0 ] || { echo 'SKIP: needs a built llvm22 (native-consumer-test.sh PREFIX LIBCXX_DIR ARCH)'; exit 77; }
[ $# -eq 3 ] || { echo 'usage: native-consumer-test.sh PREFIX LIBCXX_DIR x86_64|arm64' >&2; exit 2; }
H="$(cd "$(dirname "$0")" && pwd)"; R="$(cd "$H/.." && pwd)"
REPO_ROOT="$R"; . "$R/build/versions.sh" >/dev/null
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
P="$(cd "$1" && pwd)"; LX="$(cd "$2" && pwd)"; ARCH="$3"
fail() { echo "FAIL: native-consumer ($ARCH): $*" >&2; exit 1; }
link="--ld-path=$CL/bin/ld64.lld $LX/lib/libc++.1.dylib"; flags=
case "$ARCH" in
  x86_64) floor=10.9; want='LLVM_HOST_TRIPLE=x86_64-apple-macos10.9 LLVM_NATIVE_ARCH=X86'; init=LLVMInitializeX86Target ;;
  arm64) floor=11.0; want='LLVM_HOST_TRIPLE=arm64-apple-macos11 LLVM_NATIVE_ARCH=AArch64'; init=LLVMInitializeAArch64Target
    link="--no-default-config --target=arm64-apple-macos11 -fuse-ld=lld -nostdlib++ $link"
    flags="--no-default-config --target=arm64-apple-macos11 -nostdinc++ -isystem $CL/include/c++/v1" ;;
  *) echo "native-consumer-test: ARCH is x86_64 or arm64, not '$ARCH'" >&2; exit 2 ;;
esac
SDK="$(sh "$SHIPYARD_SCRIPTS/fetch_sdk.sh" --arch "$ARCH")"
T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
set -- "-DCMAKE_CXX_COMPILER=$CL/bin/clang++" "-DCMAKE_AR=$CL/bin/llvm-ar" "-DCMAKE_RANLIB=$CL/bin/llvm-ranlib" "-DCMAKE_INSTALL_NAME_TOOL=$CL/bin/llvm-install-name-tool" \
  "-DCMAKE_OSX_SYSROOT=$SDK" "-DCMAKE_OSX_DEPLOYMENT_TARGET=$floor" "-DCMAKE_OSX_ARCHITECTURES=$ARCH" "-DCMAKE_CXX_FLAGS=$flags" \
  "-DCMAKE_EXE_LINKER_FLAGS=$link" "-DCMAKE_BUILD_RPATH=$P/lib;$LX/lib" "-DLLVM_DIR=$P/lib/cmake/llvm" "-DLLVM_WANT=${UPSTREAM_VERSION%.*}"
[ "$(uname -s)" = Darwin ] || set -- "$@" -DCMAKE_SYSTEM_NAME=Darwin "-DCMAKE_SYSTEM_PROCESSOR=$ARCH"
gen='Unix Makefiles'; if command -v ninja >/dev/null 2>&1; then gen=Ninja; fi
shipyard-cmake -G "$gen" -S "$H/fixtures/native" -B "$T/b" -DCMAKE_BUILD_TYPE=Release "$@" >"$T/cfg.log" 2>&1 || { cat "$T/cfg.log"; fail "configure failed"; }
grep -qF -- "-- $want LLVM_TARGET_TRIPLE=x86_64-apple-macos10.9" "$T/cfg.log" || { grep LLVM_HOST_TRIPLE "$T/cfg.log"; fail "wanted $want"; }
shipyard-cmake --build "$T/b" >"$T/build.log" 2>&1 || { tail -30 "$T/build.log"; fail "did not build"; }
arch_of() { "$CL/bin/llvm-lipo" -info "$1" | sed -n 's/.*: //p' | xargs; }
for e in jit support remarks; do [ "$(arch_of "$T/b/$e")" = "$ARCH" ] || fail "$e is not $ARCH"; done
"$CL/bin/llvm-nm" -u "$T/b/jit" | grep -qw "_$init" || fail "jit does not call $init: the header answered for another arch"
if [ "$(uname -s)/$(uname -m)" != "Darwin/$ARCH" ]; then echo "PASS: native-consumer ($ARCH: configured and linked; NOT RUN on this host)"; exit 0; fi
"$T/b/remarks" "$P/lib/libRemarks.dylib" || fail "parser lookup through libRemarks failed"
out="$("$T/b/jit")" || fail "jit exited $?"; [ "$out" = 42 ] || fail "jit printed '$out', not 42"
out="$("$T/b/support")" || fail "support exited $?"; [ "$out" = 64 ] || fail "support printed '$out', not 64 (BLAKE3 of abc)"
# Upstream gives this triple the running macOS's version (patches/0014): on 10.9 only the exact name shows it.
"$P/bin/llc" --version > "$T/llc.version" || fail "llc --version exited $?"
grep -qx ' *Default target: x86_64-apple-macos10\.9' "$T/llc.version" || fail "llc's default target is not x86_64-apple-macos10.9: $(grep 'Default target' "$T/llc.version")"
printf 'define i32 @f() {\n  ret i32 1\n}\n' > "$T/f.ll"
"$P/bin/llc" -filetype=obj "$T/f.ll" -o "$T/f.o" || fail "llc exited $?"
[ "$(arch_of "$T/f.o")" = x86_64 ] || fail "llc with no triple did not make x86_64"
"$P/bin/llc" "$T/f.ll" -o - | grep -Eq '(macosx_version_min|build_version macos,) *10, 9' || fail "llc with no triple does not target 10.9"
echo "PASS: native-consumer ($ARCH: configured, linked, JITted and ran; llc defaults to x86_64 10.9)"
