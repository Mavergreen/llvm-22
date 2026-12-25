#!/bin/sh
# platform: host-agnostic -- reads ELF with clang22's llvm-readobj and llvm-nm; runs nothing
#   usage: build/check-images-linux.sh TREE
#          The Linux-host image gate, over every ELF executable and shared object under TREE (the
#          x86_64-unknown-linux-gnu subtree; static archives are not images). Each finding is one line
#          naming the image; exit 1 on any:
#            - it is not ELFCLASS64 x86_64 (e_machine 62);
#            - its DT_RUNPATH is not exactly LLVM22_LINUX_RUNPATH (build/versions.sh), or it has a DT_RPATH;
#            - it does not NEED libc++.so.1 and libc++abi.so.1 (libcxx22's; LLVM throws, and lld needs the
#              personality routine's library directly), or it NEEDS libstdc++.so.6 or any library off
#              the allowlist (libcxx22's two, libLLVM, glibc's and libgcc_s), so no build-host library slips in;
#            - it defines _ZGVZNSt3__116generic_categoryEvE6helper, or any of libc++'s own exports (shipyard's
#              libcxx-own-exports.txt less libcxx-own-exports-inline.txt, the Mach-O names less their leading
#              underscore): a private libc++ got in. The guard alone misses a copy that never pulled in
#              generic_category (remill measured one on 10.9 defining only locale::classic's guard, 2026-12-25).
#            - it needs a GLIBC_ symbol version above LLVM22_LINUX_GLIBC_MAX (libcxx22's floor).
#          It also fails when the tree carries bin/llvm-exegesis, which configure-linux.sh leaves out (its rseq
#          use needs GLIBC_2.35, above the floor; INGREDIENTS.md "Linux host archive").
#          It prints the highest GLIBC_ version any image needs: the tree's measured glibc floor.
#          Tools: CLANG22 (a clang22 prefix) or fetch_clang22.sh components/clang22.
set -eu
HERE="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$HERE"; . "$HERE/build/versions.sh" >/dev/null
[ $# -eq 1 ] || { echo 'usage: check-images-linux.sh TREE' >&2; exit 2; }
P="$(cd "$1" && pwd)"
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
N="$CL/bin/llvm-nm"
# platform: clang22's Linux archive has llvm-readobj but no llvm-readelf link (measured, 22.1.8-mavericks.51);
#           readobj's GNU style prints what readelf does
re() { "$CL/bin/llvm-readobj" --elf-output-style=GNU "$@"; }
GUARD=_ZGVZNSt3__116generic_categoryEvE6helper
bad=0; n=0
OWN="$SHIPYARD_SCRIPTS/libcxx-own-exports.txt"; INL="$SHIPYARD_SCRIPTS/libcxx-own-exports-inline.txt"
for l in "$OWN" "$INL"; do [ -s "$l" ] || { echo "check-images-linux: $l is missing or empty" >&2; exit 1; }; done
say() { echo "check-images-linux: $*"; bad=$((bad+1)); }
imgs="$(mktemp "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; vers="$imgs.v"; own="$imgs.own"; trap 'rm -f "$imgs" "$vers" "$own"' EXIT
: >"$vers"
grep -v '^#' "$INL" | sed 's/^_//' | sort -u >"$own.inl"
grep -v '^#' "$OWN" | sed 's/^_//' | sort -u | comm -23 - "$own.inl" >"$own"; rm -f "$own.inl"
[ -s "$own" ] || { echo "check-images-linux: no libc++ own exports read from $OWN" >&2; exit 1; }
find "$P" -type f -exec file {} + | grep -E ': *ELF .*(executable|shared object)' | cut -d: -f1 | sort >"$imgs"
while IFS= read -r f; do
  n=$((n+1)); r="${f#"$P"/}"
  h="$(re --file-header "$f")"
  printf '%s\n' "$h" | grep -q 'Class: *ELF64' || say "$r is not ELFCLASS64"
  printf '%s\n' "$h" | grep -q 'Machine: *Advanced Micro Devices X86-64' || say "$r is not x86_64"
  d="$(re --dynamic-table "$f")"
  rp="$(printf '%s\n' "$d" | sed -n 's/.*(RUNPATH) *Library runpath: \[\(.*\)\]$/\1/p')"
  [ "$rp" = "$LLVM22_LINUX_RUNPATH" ] || say "$r RUNPATH [$rp] is not [$LLVM22_LINUX_RUNPATH]"
  printf '%s\n' "$d" | grep -q '(RPATH)' && say "$r has a DT_RPATH"
  need="$(printf '%s\n' "$d" | sed -n 's/.*(NEEDED) *Shared library: \[\(.*\)\]$/\1/p')"
  for l in libc++.so.1 libc++abi.so.1; do printf '%s\n' "$need" | grep -qxF "$l" || say "$r does not NEED $l"; done
  for l in $need; do
    case "$l" in
      libstdc++.so.6) say "$r NEEDS libstdc++.so.6" ;;
      libc++.so.1|libc++abi.so.1|libLLVM.so.*|libc.so.6|libm.so.6|libgcc_s.so.1|ld-linux-x86-64.so.2|libpthread.so.0|libdl.so.2|librt.so.1) : ;;
      *) say "$r NEEDS $l, not on the allowlist" ;;
    esac
  done
  defs="$({ "$N" --defined-only "$f" 2>/dev/null; "$N" -D --defined-only "$f" 2>/dev/null; } | awk 'NF>=3 {print $3}' | sort -u)"
  if printf '%s\n' "$defs" | grep -qxF "$GUARD"; then
    say "$r defines $GUARD (a private libc++)"
  fi
  for s in $(printf '%s\n' "$defs" | comm -12 - "$own" | head -3); do
    say "$r defines $s, one of libc++'s own exports (a private libc++)"
  done
  for v in $(re --version-info "$f" | grep -o 'GLIBC_[0-9][0-9.]*' | sed 's/GLIBC_//' | sort -u); do
    echo "$v" >>"$vers"
    top="$(printf '%s\n%s\n' "$v" "$LLVM22_LINUX_GLIBC_MAX" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
    [ "$top" = "$LLVM22_LINUX_GLIBC_MAX" ] || say "$r needs GLIBC_$v, above the floor $LLVM22_LINUX_GLIBC_MAX"
  done
done <"$imgs"
# spec: INGREDIENTS.md "Linux host archive" -- llvm-exegesis is left out of the Linux tree (coordinator ruling, 2026-12-25)
[ ! -e "$P/bin/llvm-exegesis" ] || say "bin/llvm-exegesis is in the Linux tree: configure-linux.sh leaves it out (it needs GLIBC_2.35)"
[ "$n" -gt 0 ] || { echo "check-images-linux: no ELF image under $P" >&2; exit 1; }
floor="$(sort -u -t. -k1,1n -k2,2n -k3,3n "$vers" | tail -1)"
[ "$bad" -eq 0 ] || { echo "check-images-linux: $bad finding(s) over $n image(s)" >&2; exit 1; }
echo "check-images-linux: ok, $n image(s); glibc floor ${floor:-none}"
