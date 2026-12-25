#!/bin/sh
# platform: host-agnostic -- pkg_read.sh, tar, file and a sha256 tool
#   usage: build/check-host-archive.sh ARCHIVE PKG
#          The Linux host archive against the pkg it was made from (coordinator, 2026-12-25), exit 1 on any:
#            - an entry outside opt/mavergreen/llvm22/;
#            - outside x86_64-unknown-linux-gnu/, a path, type, symlink target or file sha256 that differs
#              from the pkg's llvm22 prefix (the darwin payload is the pkg's, unchanged), or any ELF file;
#            - under x86_64-unknown-linux-gnu/, any Mach-O file, or no bin/llvm-config, bin/llvm-link,
#              lib/libLLVM.so or lib/cmake/llvm/LLVMConfig.cmake.
set -eu
[ $# -eq 2 ] || { echo 'usage: check-host-archive.sh ARCHIVE PKG' >&2; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"; . "$HERE/versions.sh" >/dev/null
A="$1"; PKG="$2"; L="$LLVM22_LINUX_TRIPLE"
fail() { echo "FAIL: host archive: $*" >&2; exit 1; }
x="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$x"' EXIT
if command -v sha256sum >/dev/null 2>&1; then sha() { sha256sum "$1" | cut -d' ' -f1; }; else sha() { shasum -a 256 "$1" | cut -d' ' -f1; }; fi
stray="$(tar tzf "$A" | grep -v '^opt/mavergreen/llvm22/' | grep -vxE 'opt/|opt/mavergreen/|opt/mavergreen/llvm22' || true)"
[ -z "$stray" ] || fail "entries outside opt/mavergreen/llvm22/: $(printf '%s' "$stray" | head -3 | tr '\n' ' ')"
mkdir "$x/a"; tar xzf "$A" -C "$x/a"
sh "$SHIPYARD_SCRIPTS/pkg_read.sh" payload "$PKG" dev.mavergreen.llvm.llvm22 "$x/p" >/dev/null
AR="$x/a/opt/mavergreen/llvm22"; PR="$x/p$PREFIX"
# one line per path: type, then the sha256 of a file or the target of a symlink
inv() { (cd "$1" && find . -path "./$L" -prune -o -print | LC_ALL=C sort | while IFS= read -r f; do
  if [ -L "$f" ]; then echo "$f l $(readlink "$f")"; elif [ -d "$f" ]; then echo "$f d"; else echo "$f f $(sha "$f")"; fi
done); }
inv "$PR" >"$x/p.inv"; inv "$AR" >"$x/a.inv"
if ! cmp -s "$x/p.inv" "$x/a.inv"; then
  diff "$x/p.inv" "$x/a.inv" | head -10 >&2; fail "the darwin payload differs from the pkg's"
fi
elf="$(cd "$AR" && find . -path "./$L" -prune -o -type f -print | xargs file | grep ': *ELF' | cut -d: -f1 | head -3 || true)"
[ -z "$elf" ] || fail "ELF outside $L/: $(printf '%s' "$elf" | tr '\n' ' ')"
[ -d "$AR/$L" ] || fail "no $L/"
mo="$(find "$AR/$L" -type f -exec file {} + | grep 'Mach-O' | cut -d: -f1 | head -3 || true)"
[ -z "$mo" ] || fail "Mach-O under $L/: $(printf '%s' "$mo" | sed "s#$AR/##" | tr '\n' ' ')"
for f in bin/llvm-config bin/llvm-link lib/libLLVM.so lib/cmake/llvm/LLVMConfig.cmake; do
  [ -e "$AR/$L/$f" ] || fail "no $L/$f"
done
echo "PASS: host archive (darwin payload is the pkg's; $L/ is ELF only)"
