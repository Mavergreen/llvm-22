#!/bin/sh
# platform: host-agnostic -- pkg_read.sh and stage_host_archive.sh run anywhere
#   usage: build/package-linux.sh PKG LINUX_TREE VERSION OUT_DIR
#          Writes OUT_DIR/llvm22-VERSION-linux-x86_64.tar.gz (coordinator ruling (a), 2026-12-25): the pkg's
#          own llvm22 prefix, unchanged and with its mavergreen.plist (so install-products reads the same
#          libcxx22 require), plus LINUX_TREE (build-linux.sh's) at x86_64-unknown-linux-gnu/. Only the
#          prefix leaves the pkg: its updater and LaunchAgent are a Mac's. Prints the archive's path.
set -eu
[ $# -eq 4 ] || { echo 'usage: package-linux.sh PKG LINUX_TREE VERSION OUT_DIR' >&2; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"; . "$HERE/versions.sh" >/dev/null
PKG="$1"; LT="$(cd "$2" && pwd)"; V="$3"; mkdir -p "$4"; OUT="$(cd "$4" && pwd)"
x="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-pkg.XXXXXX")"; trap 'rm -rf "$x"' EXIT
sh "$SHIPYARD_SCRIPTS/pkg_read.sh" payload "$PKG" dev.mavergreen.llvm.llvm22 "$x/payload" >/dev/null
[ -f "$x/payload$PREFIX/mavergreen.plist" ] || { echo "package-linux: $PKG has no ${PREFIX#/}/mavergreen.plist" >&2; exit 1; }
[ ! -e "$x/payload$PREFIX/$LLVM22_LINUX_TRIPLE" ] || { echo "package-linux: the pkg already has $LLVM22_LINUX_TRIPLE/" >&2; exit 1; }
mv "$x/payload$PREFIX" "$x/tree"
cp -pR "$LT" "$x/tree/$LLVM22_LINUX_TRIPLE"
A="$OUT/llvm22-$V-linux-x86_64.tar.gz"
sh "$SHIPYARD_SCRIPTS/stage_host_archive.sh" "$x/tree" llvm22 "$V" linux x86_64 "$A" >&2
echo "$A"
