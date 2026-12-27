#!/bin/sh
# platform: host-agnostic
#   usage: packaging/licenses/update-recaulk.sh RECAULK_CHECKOUT
#          Rewrites packaging/licenses/recaulk/ from a Recaulk checkout, by hand, when build/stage-licenses.sh names a
#          MacPorts member it lacks: Recaulk's LICENSE, MacPorts legacy-support's, and the copyright notice of every
#          file in its src/ (its members are licensed file by file). Check out the Recaulk release that
#          the pinned clang22 carries. Retires when clang22 ships these notices itself.
set -eu
[ $# -eq 1 ] || { echo 'usage: update-recaulk.sh RECAULK_CHECKOUT' >&2; exit 2; }
H="$(cd "$(dirname "$0")" && pwd)"; M="$1/vendor/macports-legacy-support"; OUT="$H/recaulk"
[ -f "$1/LICENSE" ] && [ -d "$M/src" ] || { echo "update-recaulk: $1 is not a Recaulk checkout" >&2; exit 1; }
LC_ALL=C; export LC_ALL
mkdir -p "$OUT"
cp "$1/LICENSE" "$OUT/LICENSE"; cp "$M/LICENSE" "$OUT/LICENSE.macports-legacy-support"
{
  echo 'The copyright notices of MacPorts legacy-support (https://github.com/macports/macports-legacy-support),'
  sed -n 's/^DIGEST=\(.*\)/as of commit \1, file by file./p' "$1/components/macports-legacy-support/version"
  for f in "$M"/src/*.c "$M"/src/*.h; do
    printf '\n==== src/%s\n' "${f##*/}"
    awk -f "$H/notice-comments.awk" "$f" || echo '(no notice of its own: see LICENSE.macports-legacy-support)'
  done
} > "$OUT/NOTICE.macports-legacy-support"
