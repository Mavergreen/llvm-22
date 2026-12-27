#!/bin/sh
# platform: host-agnostic -- POSIX sh, awk, find and grep
#   usage: build/stage-licenses.sh SOURCE CLANG22 PREFIX
#          Adds to PREFIX, an installed llvm22 prefix, the licences of everything compiled into it: LICENSE.TXT
#          (LLVM's), NOTICE (this repo's, which names the rest) and licenses/COMPONENT/. LLVM's and its third-party
#          texts come out of SOURCE, the patched llvm-project tree, so an LLVM bump brings its own;
#          licenses/libcxx22/ is for the standalone archive alone (package.sh moves it beside the bundled
#          library). Recaulk's come from packaging/licenses/recaulk/, and its Apple notices out of CLANG22's archives.
#          Exit 1, and the build stops, when
#            - a file under the scanned directories has licence words other than LLVM's own, and
#              packaging/licenses/llvm-sources.txt does not list it with the checksum of those lines (of the whole
#              file, for one named LICENSE or the like), or lists one that has none;
#            - a component named there is not in NOTICE;
#            - CLANG22's Recaulk has a MacPorts member with no notice here (packaging/licenses/update-recaulk.sh). A
#              newer legacy-support with the same members passes: its notices here are as of the commit they name.
set -eu
[ $# -eq 3 ] || { echo 'usage: stage-licenses.sh SOURCE CLANG22 PREFIX' >&2; exit 2; }
SRC="${1%/}"; CL="${2%/}"; P="${3%/}"
HERE="$(cd "$(dirname "$0")" && pwd)"; L="$HERE/../packaging/licenses"
die() { echo "stage-licenses: $*" >&2; exit 1; }
LC_ALL=C; export LC_ALL
w="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-licenses.XXXXXX")"; trap 'rm -rf "$w"' EXIT

# Every directory with code that packaging/distribution-components.txt installs or links in.
dirs='cmake llvm/cmake llvm/include llvm/lib llvm/tools llvm/utils/FileCheck llvm/utils/TableGen third-party/siphash'
for d in $dirs; do [ -d "$SRC/$d" ] || die "no $d in $SRC: the scanned directories need another look"; done
words='copyright|public domain|all rights reserved|permission (to use, copy|is hereby)|redistribution and use|spdx-license-identifier|(licensed|released|distributed) under'
own='Apache-2\.0 WITH LLVM-exception|distributed under the University of Illinois Open Source'
(cd "$SRC" && {
  grep -rIiE "$words" $dirs | grep -vE "$own" | cut -d: -f1 | sort -u || true
  find $dirs -type f \( -iname 'licen[sc]e*' -o -iname 'copying*' -o -iname 'copyright*' -o -iname 'notice*' \)
} | sort -u | while IFS= read -r f; do
  b="$(basename "$f" | tr '[:upper:]' '[:lower:]')"
  case "$b" in
    license*|licence*|copying*|copyright*|notice*) sum="$(cksum < "$f")" ;;
    *) sum="$(grep -iE "$words" "$f" | grep -vE "$own" | cksum)" ;;
  esac
  echo "$f ${sum%% *}"
done) > "$w/found" || exit 1
[ -s "$w/found" ] || die "no licence words anywhere in $SRC"
grep -v '^#' "$L/llvm-sources.txt" | grep . > "$w/table"
cut -d' ' -f1,2 "$w/table" | sort > "$w/listed"
new="$(comm -23 "$w/found" "$w/listed")"; gone="$(comm -13 "$w/found" "$w/listed")"
[ -z "$new" ] || die "licence words that packaging/licenses/llvm-sources.txt does not list; read each file, then list its path, checksum and component:
$new"
[ -z "$gone" ] || die "packaging/licenses/llvm-sources.txt lists files that are gone, or whose licence words are gone or changed:
$gone"

mkdir -p "$P/licenses"
cp "$SRC/llvm/LICENSE.TXT" "$P/LICENSE.TXT"
cp "$HERE/../NOTICE" "$P/NOTICE"
while read -r f _ c rest; do
  [ -n "$c" ] || die "$f names no component in llvm-sources.txt"
  if [ "$c" = - ]; then [ -n "$rest" ] || die "$f says '-' with no reason in llvm-sources.txt"; continue; fi
  mkdir -p "$P/licenses/$c"; b="${f##*/}"
  case "$b" in
    LICENSE*|COPYRIGHT*) cp "$SRC/$f" "$P/licenses/$c/$b" ;;
    *) awk -f "$L/notice-comments.awk" "$SRC/$f" > "$P/licenses/$c/$b.txt" || die "$f has no comment with a copyright notice" ;;
  esac
done < "$w/table"
mkdir -p "$P/licenses/libcxx22" "$P/licenses/recaulk"
cp "$SRC/libcxx/LICENSE.TXT" "$P/licenses/libcxx22/LICENSE.TXT"
cp "$SRC/libcxxabi/LICENSE.TXT" "$P/licenses/libcxx22/LICENSE.libcxxabi.TXT"

cp "$L/recaulk/"* "$P/licenses/recaulk/"
for a in libsystem rest; do
  a="$CL/lib/librecaulk-$a.a"
  [ -f "$a" ] || die "no $a: which Recaulk archives does this clang22 link?"
  "$CL/bin/llvm-lipo" "$a" -thin x86_64 -output "$w/r.a"
  "$CL/bin/llvm-ar" t "$w/r.a" >> "$w/members"
  "$CL/bin/llvm-strings" -a "$w/r.a" >> "$w/strings"
done
for m in $(sed -n 's/^mp-\(.*\)\.o$/\1/p' "$w/members" | sort -u); do
  grep -qx "==== src/$m\.c" "$L/recaulk/NOTICE.macports-legacy-support" \
    || die "clang22's Recaulk has mp-$m.o, and packaging/licenses/recaulk has no notice of src/$m.c; run packaging/licenses/update-recaulk.sh"
done
grep '^Recaulk member .* contains Covered Code' "$w/strings" | sort -u > "$P/licenses/recaulk/NOTICE.apple" \
  || die "no Apple notices in $CL's Recaulk archives, which clang22 .52's had"
for d in "$P/licenses"/*/; do
  c="$(basename "$d")"; grep -q "^  $c  " "$P/NOTICE" || die "NOTICE does not name licenses/$c"
done
