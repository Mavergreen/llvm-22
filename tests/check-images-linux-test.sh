#!/bin/sh
# platform: host-agnostic
#   usage: tests/check-images-linux-test.sh
#          check-images-linux.sh passes a shared object linked as the Linux recipe links (RUNPATH exactly
#          LLVM22_LINUX_RUNPATH, NEEDED libc++.so.1 and libc++abi.so.1, GLIBC_2.2.5 and GLIBC_2.34 symbols), and refuses one each with: another
#          RUNPATH, a DT_RPATH, no libc++abi NEEDED, libstdc++.so.6 NEEDED, the generic_category guard
#          defined, std::locale::classic() defined with no guard (one of libc++'s own exports, as shipyard's
#          libcxx-own-exports.txt lists them), a GLIBC_2.35 symbol (above LLVM22_LINUX_GLIBC_MAX), a host library
#          off the allowlist (libz.so.1), a tree that carries bin/llvm-exegesis (left out: its rseq use needs
#          GLIBC_2.35), and an i386 build (clang22 on 10.9 has X86 targets only). Stand-in libraries carry the
#          sonames, so no Linux sysroot is needed.
set -eu
H="$(cd "$(dirname "$0")" && pwd)"; R="$(cd "$H/.." && pwd)"
REPO_ROOT="$R"; . "$R/build/versions.sh" >/dev/null
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"; export CLANG22="$CL"
T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
cc() { arch="$1"; shift; "$CL/bin/clang" --no-default-config "--target=$arch-unknown-linux-gnu" -fPIC -shared -nostdlib \
  -fuse-ld=lld "--ld-path=$CL/bin/ld.lld" "$@"; }
mkdir -p "$T/stub"
for a in x86_64 i386; do
  for s in libc++.so.1 libc++abi.so.1 libstdc++.so.6 libz.so.1; do
    mkdir -p "$T/stub/$a"; printf 'int stub_%s;\n' "$(echo "$s" | tr -c 'a-z0-9\n' _)" > "$T/s.c"
    cc "$a" "-Wl,-soname,$s" "$T/s.c" -o "$T/stub/$a/$s"
  done
done
# a libc.so.6 stand-in whose memfd_secret is versioned GLIBC_2.35, above the floor
printf 'int memfd_secret(unsigned f) { return (int)f; }\n' > "$T/libc.c"
printf 'GLIBC_2.35 { global: memfd_secret; local: *; };\n' > "$T/libc.map"
cc x86_64 -Wl,-soname,libc.so.6 "-Wl,--version-script=$T/libc.map" "$T/libc.c" -o "$T/stub/x86_64/libc.so.6"
printf 'int memfd_secret(unsigned);\nint f(void) { return memfd_secret(0); }\n' > "$T/new.c"
# and one at the floor and below it (real images need GLIBC_2.2.5 and up): these must pass
printf 'int old_sym(void) { return 0; }\nint floor_sym(void) { return 0; }\n' > "$T/libc2.c"
printf 'GLIBC_2.2.5 { global: old_sym; local: *; };\nGLIBC_2.34 { global: floor_sym; } GLIBC_2.2.5;\n' > "$T/libc2.map"
cc x86_64 -Wl,-soname,libc.so.6 "-Wl,--version-script=$T/libc2.map" "$T/libc2.c" -o "$T/stub/x86_64/libc-ok.so.6"
printf 'int old_sym(void);\nint floor_sym(void);\nint f(void) { return old_sym() + floor_sym(); }\n' > "$T/old.c"
printf 'int f(void) { return 1; }\n' > "$T/f.c"
printf 'int f(void) { return 1; }\nint g __asm__("_ZGVZNSt3__116generic_categoryEvE6helper") = 0;\n' > "$T/g.c"
printf 'int f(void) { return 1; }\nint c(void) __asm__("_ZNSt3__16locale7classicEv");\nint c(void) { return 0; }\n' > "$T/l.c"
rp="-Wl,-rpath,$LLVM22_LINUX_RUNPATH"
# img NAME ARCH SRC FLAGS... : NAME/lib/libf.so linked against the stand-ins
img() { n="$1"; a="$2"; src="$3"; shift 3; mkdir -p "$T/$n/lib"; s="$T/stub/$a"
  cc "$a" "$T/$src" "$@" -o "$T/$n/lib/libf.so"; }
x="$T/stub/x86_64"
img good x86_64 old.c "$rp" "$x/libc++.so.1" "$x/libc++abi.so.1" "$x/libc-ok.so.6"
img runpath x86_64 f.c -Wl,-rpath,'$ORIGIN/../lib' "$x/libc++.so.1" "$x/libc++abi.so.1"
img rpath x86_64 f.c -Wl,--disable-new-dtags "$rp" "$x/libc++.so.1" "$x/libc++abi.so.1"
img noabi x86_64 f.c "$rp" "$x/libc++.so.1"
img gnu x86_64 f.c "$rp" "$x/libc++.so.1" "$x/libc++abi.so.1" "$x/libstdc++.so.6"
img glibc x86_64 new.c "$rp" "$x/libc++.so.1" "$x/libc++abi.so.1" "$x/libc.so.6"
img zlib x86_64 f.c "$rp" "$x/libc++.so.1" "$x/libc++abi.so.1" "$x/libz.so.1"
img locale x86_64 l.c "$rp" "$x/libc++.so.1" "$x/libc++abi.so.1"
img guard x86_64 g.c "$rp" "$x/libc++.so.1" "$x/libc++abi.so.1"
img exegesis x86_64 f.c "$rp" "$x/libc++.so.1" "$x/libc++abi.so.1"
mkdir -p "$T/exegesis/bin"; cp "$T/exegesis/lib/libf.so" "$T/exegesis/bin/llvm-exegesis"
a="$T/stub/i386"
img i386 i386 f.c "$rp" "$a/libc++.so.1" "$a/libc++abi.so.1"
out="$(sh "$R/build/check-images-linux.sh" "$T/good" 2>&1)" || fail "the recipe-linked image is refused: $out"
printf '%s\n' "$out" | grep -q 'ok, 1 image(s); glibc floor 2.34$' || fail "the gate did not count the image and its floor: $out"
refused() { n="$1"; want="$2"
  if out="$(sh "$R/build/check-images-linux.sh" "$T/$n" 2>&1)"; then fail "$n passed the gate"; fi
  printf '%s\n' "$out" | grep -q -- "$want" || fail "$n was refused without '$want': $out"; }
refused runpath 'RUNPATH \[$ORIGIN/../lib\] is not'
refused rpath 'has a DT_RPATH'
refused noabi 'does not NEED libc++abi.so.1'
refused gnu 'NEEDS libstdc++.so.6'
refused glibc 'needs GLIBC_2.35, above the floor 2.34'
refused zlib 'NEEDS libz.so.1, not on the allowlist'
refused guard 'defines _ZGVZNSt3__116generic_categoryEvE6helper'
refused locale 'defines _ZNSt3__16locale7classicEv, one of libc++'"'"'s own exports'
refused exegesis 'bin/llvm-exegesis is in the Linux tree'
refused i386 'is not x86_64'
echo "PASS: check-images-linux (the recipe passes; ten mutants refused)"
