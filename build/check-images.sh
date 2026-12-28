#!/bin/sh
# platform: host-agnostic -- the image checks; --repros and --relocate run the images, on macOS only
#   usage: build/check-images.sh PREFIX [LIBCXX_DIR] [--archs "ARCH ..."] [--slimmed] [--repros] [--relocate]
#          The llvm22 image gate. Over every Mach-O image under PREFIX (executables and dylibs; static
#          archives are not images; PREFIX/deps, the archive's bundled libcxx22, is not llvm22's), each finding one line naming the image and slice, exit 1 on any:
#            - its slices are not exactly --archs (default "x86_64 arm64"); the rest is asked of each slice.
#              --slimmed: PREFIX is installed on an x86_64 Mac, where `mavergreen slim` leaves bin/ x86_64 alone;
#            - it defines __ZGVZNSt3__116generic_categoryEvE6helper, the guard of libc++'s generic_category
#              singleton: a private libc++ got in, and an error_code made in one image never equals an errc
#              made in another (spec, "Dylib variant ... BROKEN"; the ENOENT bug);
#            - it names /usr/lib/libc++.1.dylib (a plain -lc++ against the 10.9 SDK resolves there);
#            - it takes the C++ library's symbols from any dylib but @rpath/libc++.1.dylib (libcxx22's), or loads that and
#              uses nothing from it (a C image: llvm-c-test, libRemarks.dylib);
#            - libRemarks.dylib loses its libLLVM load (the parser lookup in tests/fixtures/native/remarks.cpp);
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
[ $# -ge 1 ] || { echo 'usage: check-images.sh PREFIX [LIBCXX_DIR] [--archs "ARCH ..."] [--slimmed] [--repros] [--relocate]' >&2; exit 2; }
P="$(cd "$1" && pwd)"; shift
LX=; repros=; relocate=; archs='x86_64 arm64'; slimmed=
while [ $# -gt 0 ]; do
  case "$1" in
    --repros) repros=1 ;;
    --relocate) relocate=1 ;;
    --slimmed) slimmed=1 ;;
    --archs) [ $# -ge 2 ] || { echo 'check-images: --archs needs a list' >&2; exit 2; }; archs="$2"; shift ;;
    -*) echo "check-images: unknown $1" >&2; exit 2 ;;
    *) LX="$1" ;;
  esac
  shift
done
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
O="$CL/bin/llvm-otool"; N="$CL/bin/llvm-nm"; LP="$CL/bin/llvm-lipo"
GUARD=__ZGVZNSt3__116generic_categoryEvE6helper
bad=0; n=0
say() { echo "check-images: $*"; bad=$((bad+1)); }
want_rpaths="$(printf '%s\n' "$LLVM22_RPATHS" | tr ';' '\n')"
imgs="$(mktemp "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -f "$imgs"*' EXIT
# file(1) on 10.9 adds a "(for architecture ...)" line per slice of a fat file; static archives are fat Mach-O too.
find "$P" -path "$P/deps" -prune -o -type f ! -name '*.a' -exec file {} + | grep 'Mach-O' | grep -v '(for architecture ' | cut -d: -f1 | sort >"$imgs"
sorted() { printf '%s\n' $1 | sort | tr '\n' ' '; }
while IFS= read -r f; do
  n=$((n+1)); r="${f#"$P"/}"
  want="$archs"; case "$slimmed$r" in 1bin/*) want=x86_64 ;; esac
  has="$("$LP" -archs "$f" | sed 's/ *$//')"
  [ "$(sorted "$has")" = "$(sorted "$want")" ] || say "$r has slices [$has], not [$want]"
  printf '%s\n' "$f" >>"$imgs.$(printf '%s' "$want" | tr ' ' _)"
  for arch in $has; do
    at="$r ($arch)"
    "$N" --arch="$arch" -m "$f" >"$imgs-syms" || say "$at could not read symbols"
    if grep -v '(undefined)' "$imgs-syms" | grep -q "$GUARD"; then say "$at defines $GUARD (a private libc++)"; fi
    loads="$("$O" -arch "$arch" -L "$f" | tail -n +2 | sed 's/^[[:space:]]*//; s/ (compatibility.*//')"
    id="$("$O" -arch "$arch" -D "$f" | tail -n +2)"
    if [ -n "$id" ]; then loads="$(printf '%s\n' "$loads" | tail -n +2)"
      case "$id" in @rpath/*) : ;; *) say "$at has install name $id, not @rpath/" ;; esac; fi
    wrong="$(printf '%s\n' "$loads" | awk -F/ '$NF ~ /^libc[+][+]([.][0-9]+)*[.]dylib$/ && $0 != "@rpath/libc++.1.dylib"')"
    [ -z "$wrong" ] || say "$at names $wrong"
    if [ "$r" = lib/libRemarks.dylib ]; then
      printf '%s\n' "$loads" | grep -Fqx '@rpath/libLLVM.dylib' || say "$at does not load @rpath/libLLVM.dylib"
    fi
    if printf '%s\n' "$loads" | grep -Fqx '@rpath/libc++.1.dylib'; then
      grep -q '(from libc++)$' "$imgs-syms" || say "$at loads @rpath/libc++.1.dylib and uses nothing from it"
    elif grep -q '(from libc++)$' "$imgs-syms"; then
      say "$at imports from libc++ without loading @rpath/libc++.1.dylib"
    fi
    # libc++'s own namespace first (std::__1), so a name that only mentions it, as one of libLLVM's can, does not count
    grep '(undefined)' "$imgs-syms" | grep -E ' __Z(T[ISVT]|N[KVRO]*)?NSt3__1|__ZNK?St3__1' | grep -qv '(from libc++)$' && say "$at takes C++ library symbols from something other than @rpath/libc++.1.dylib"
    abs="$(printf '%s\n' "$loads" | grep -vE '^(@rpath/|/usr/lib/|/System/)' | grep . || true)"
    [ -z "$abs" ] || say "$at loads absolute $(printf '%s' "$abs" | tr '\n' ' ')"
    got="$("$O" -arch "$arch" -l "$f" | awk '/cmd LC_RPATH/{r=1} r&&/ path /{print $2; r=0}')"
    [ "$got" = "$want_rpaths" ] || say "$at rpaths [$(printf '%s' "$got" | tr '\n' ' ')] are not [$(printf '%s' "$want_rpaths" | tr '\n' ' ')]"
  done
done <"$imgs"
[ "$n" -gt 0 ] || { echo "check-images: no Mach-O image under $P" >&2; exit 1; }
for l in "$imgs".*; do   # one list per set of slices the guard is to require
  if ! (cd "$REPO_ROOT" && MAVERICKS_ALLOW_ARCHS="$(printf '%s' "${l##*.}" | sed 's/_arm64/ arm64/')" OTOOL="$O" NM="$N" LIPO="$LP" STRINGS="$CL/bin/llvm-strings" \
        xargs sh "$SHIPYARD_SCRIPTS/assert_binary_compatible.sh" <"$l"); then say "the compat guard refused an image"; fi
done

if [ -n "$repros$relocate" ]; then
  [ -n "$LX" ] || { echo 'check-images: --repros and --relocate need LIBCXX_DIR' >&2; exit 2; }
  [ "$(uname -s)" = Darwin ] || { echo 'check-images: --repros and --relocate run the images: macOS only' >&2; exit 2; }
  T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -f "$imgs"*; rm -rf "$T"' EXIT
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
