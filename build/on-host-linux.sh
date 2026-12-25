#!/bin/sh
# platform: host-agnostic -- runs no macOS tool; meant for Linux x86_64: the on-host command, run by on-host-smoke.sh in shipyard's ubuntu-base guest
#   usage: build/on-host-linux.sh TREE VERSION
#          TREE is the installed x86_64-unknown-linux-gnu tree, beside libcxx22 as install-products lays them.
#          llvm-config reports VERSION, shared mode and the backends remill needs (X86, AArch64, ARM, Sparc);
#          llvm-as, llvm-link and llvm-dis round-trip two modules into one. Needs nothing but sh.
set -eu
[ $# -eq 2 ] || { echo 'usage: on-host-linux.sh TREE VERSION' >&2; exit 2; }
B="$1/bin"; V="$2"
fail() { echo "FAIL: on-host: $*" >&2; exit 1; }
got="$("$B/llvm-config" --version)"; [ "$got" = "$V" ] || fail "llvm-config --version is $got, not $V"
[ "$("$B/llvm-config" --shared-mode)" = shared ] || fail "llvm-config --shared-mode is not shared"
t="$("$B/llvm-config" --targets-built)"
for w in X86 AArch64 ARM Sparc; do printf ' %s \n' "$t" | grep -q " $w " || fail "no $w in --targets-built: $t"; done
T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-on-host.XXXXXX")"; trap 'rm -rf "$T"' EXIT
printf 'define i32 @f() {\n  ret i32 1\n}\n' > "$T/a.ll"
printf 'declare i32 @f()\ndefine i32 @g() {\n  %%r = call i32 @f()\n  ret i32 %%r\n}\n' > "$T/b.ll"
"$B/llvm-as" "$T/a.ll" -o "$T/a.bc"; "$B/llvm-as" "$T/b.ll" -o "$T/b.bc"
"$B/llvm-link" "$T/a.bc" "$T/b.bc" -o "$T/c.bc"
"$B/llvm-dis" "$T/c.bc" -o - | grep -q '^define i32 @f()' || fail "llvm-link lost @f"
"$B/llvm-dis" "$T/c.bc" -o - | grep -q '^define i32 @g()' || fail "llvm-link lost @g"
echo "PASS: on-host ($V; shared; X86 AArch64 ARM Sparc; llvm-link round-trip)"
