#!/bin/sh
# platform: host-agnostic -- the image checks; --repros and --relocate run the images, on macOS only
#   usage: build/check-images.sh PREFIX [LIBCXX_DIR] [--repros] [--relocate]
#          The llvm22 image gate. Over every Mach-O image under PREFIX (executables and dylibs; static
#          archives are not images; PREFIX/deps, the archive's bundled libcxx22, is not llvm22's), each finding one line naming the image, exit 1 on any:
#            - it defines __ZGVZNSt3__116generic_categoryEvE6helper, the guard of libc++'s generic_category
#              singleton: a private libc++ got in, and an error_code made in one image never equals an errc
#              made in another (spec, "Dylib variant ... BROKEN"; the ENOENT bug);
#            - it names /usr/lib/libc++.1.dylib (a plain -lc++ against the 10.9 SDK resolves there);
#            - it does not load @rpath/libc++.1.dylib (libcxx22's);
#            - its LC_RPATHs are not exactly LLVM22_RPATHS, in order (build/versions.sh);
#            - a dylib's install name does not start @rpath/, or a load is absolute outside /usr/lib and
#              /System;
#            - shipyard's assert_binary_compatible.sh refuses it.
#          The gate checks what an image NAMES, never what a process LOADS: 10.9's libSystem loads
#          /usr/lib/libc++.1.dylib into every process through /usr/lib/system/libkxld.dylib (MEASURED:
#          DYLD_PRINT_LIBRARIES=1 /bin/echo), and our images bind two-level to libcxx22's libc++.
#          --relocate copies PREFIX and LIBCXX_DIR side by side at a fresh path (the pkg layout,
#          .../llvm22 beside .../libcxx22) and runs llvm-config --version there; --repros, in that copy:
#          llvm-ar on a missing input names ENOENT, llvm-config --link-static still lists -lLLVMCore, and
#          --targets-built lists 20 targets.
#          Tools: CLANG22 (a clang22 prefix) or fetch_clang22.sh components/clang22.
set -eu
HERE="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$HERE"; . "$HERE/build/versions.sh" >/dev/null
[ $# -ge 1 ] || { echo 'usage: check-images.sh PREFIX [LIBCXX_DIR] [--repros] [--relocate]' >&2; exit 2; }
P="$(cd "$1" && pwd)"; shift
LX=; repros=; relocate=
for a in "$@"; do case "$a" in --repros) repros=1 ;; --relocate) relocate=1 ;; -*) echo "check-images: unknown $a" >&2; exit 2 ;; *) LX="$a" ;; esac; done
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
O="$CL/bin/llvm-otool"; N="$CL/bin/llvm-nm"
GUARD=__ZGVZNSt3__116generic_categoryEvE6helper
bad=0; n=0
say() { echo "check-images: $*"; bad=$((bad+1)); }
want_rpaths="$(printf '%s\n' "$LLVM22_RPATHS" | tr ';' '\n')"
imgs="$(mktemp "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -f "$imgs"' EXIT
find "$P" -path "$P/deps" -prune -o -type f -exec file {} + | grep -E 'Mach-O 64-bit (x86_64 )?(executable|dynamically linked shared library)' | cut -d: -f1 | sort >"$imgs"
while IFS= read -r f; do
  n=$((n+1)); r="${f#"$P"/}"
  if "$N" -m "$f" 2>/dev/null | grep -v '(undefined)' | grep -q "$GUARD"; then say "$r defines $GUARD (a private libc++)"; fi
  loads="$("$O" -L "$f" | tail -n +2 | sed 's/^[[:space:]]*//; s/ (compatibility.*//')"
  case "$(file "$f")" in *shared\ library*) id="$(printf '%s\n' "$loads" | head -1)"; loads="$(printf '%s\n' "$loads" | tail -n +2)"
    case "$id" in @rpath/*) : ;; *) say "$r has install name $id, not @rpath/" ;; esac ;; esac
  printf '%s\n' "$loads" | grep -qx '/usr/lib/libc++.1.dylib' && say "$r names /usr/lib/libc++.1.dylib"
  printf '%s\n' "$loads" | grep -qx '@rpath/libc++.1.dylib' || say "$r does not load @rpath/libc++.1.dylib"
  abs="$(printf '%s\n' "$loads" | grep -vE '^(@rpath/|/usr/lib/|/System/)' | grep . || true)"
  [ -z "$abs" ] || say "$r loads absolute $(printf '%s' "$abs" | tr '\n' ' ')"
  got="$("$O" -l "$f" | awk '/cmd LC_RPATH/{r=1} r&&/ path /{print $2; r=0}')"
  [ "$got" = "$want_rpaths" ] || say "$r rpaths [$(printf '%s' "$got" | tr '\n' ' ')] are not [$(printf '%s' "$want_rpaths" | tr '\n' ' ')]"
done <"$imgs"
[ "$n" -gt 0 ] || { echo "check-images: no Mach-O image under $P" >&2; exit 1; }
if ! (cd "$REPO_ROOT" && OTOOL="$O" NM="$N" LIPO="$CL/bin/llvm-lipo" STRINGS="$CL/bin/llvm-strings" \
      xargs sh "$SHIPYARD_SCRIPTS/assert_binary_compatible.sh" <"$imgs"); then say "the compat guard refused an image"; fi

if [ -n "$repros$relocate" ]; then
  [ -n "$LX" ] || { echo 'check-images: --repros and --relocate need LIBCXX_DIR' >&2; exit 2; }
  [ "$(uname -s)" = Darwin ] || { echo 'check-images: --repros and --relocate run the images: macOS only' >&2; exit 2; }
  T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -f "$imgs"; rm -rf "$T"' EXIT
  cp -R "$P" "$T/llvm22"; cp -R "$LX" "$T/libcxx22"; B="$T/llvm22/bin"
  if [ -n "$relocate" ]; then
    v="$("$B/llvm-config" --version 2>&1)" || true
    [ "$v" = "$UPSTREAM_VERSION" ] || say "relocated llvm-config --version printed '$v', not $UPSTREAM_VERSION"
  fi
  if [ -n "$repros" ]; then
    e="$(cd "$T" && "$B/llvm-ar" rc t.a /nonexistent/zz.o 2>&1)" || true
    case "$e" in *'/nonexistent/zz.o: No such file or directory'*) : ;; *) say "llvm-ar on a missing input said '$e' (the ENOENT bug)" ;; esac
    "$B/llvm-config" --link-static --libs core | grep -q -- '-lLLVMCore' || say "llvm-config --link-static --libs core lacks -lLLVMCore"
    t="$("$B/llvm-config" --targets-built | wc -w | tr -d ' ')"; [ "$t" = 20 ] || say "--targets-built lists $t targets, not 20"
  fi
fi
[ "$bad" -eq 0 ] || { echo "check-images: FAIL, $bad finding(s) over $n image(s)"; exit 1; }
echo "check-images: ok, $n image(s)${repros:+, repros}${relocate:+, relocated}"
