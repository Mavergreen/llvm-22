#!/bin/sh
# platform: host-agnostic
#   usage: build/merge-slices.sh X86_64_PREFIX ARM64_PREFIX OUT
#          The universal llvm22 prefix at OUT, from build-darwin.sh's two slices, gated by check-images.sh; prints
#          OUT. The text files that name an arch are made one first (merge-slice-texts.sh), so
#          lipo-merge-tree.sh sees no other difference and refuses any it does; every Mach-O file, static archives
#          included, must carry both slices. OUT must not exist. Tools: CLANG22, or fetch_clang22.sh.
set -eu
[ $# -eq 3 ] || { echo 'usage: merge-slices.sh X86_64_PREFIX ARM64_PREFIX OUT' >&2; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"; . "$HERE/versions.sh" >/dev/null
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
mkdir -p "$(dirname "$3")"
w="$(mktemp -d "$(dirname "$3")/llvm22-merge.XXXXXX")"; trap 'rm -rf "$w"' EXIT
sh "$HERE/merge-slice-texts.sh" "$1" "$2" "$w/texts"
cp -pR "$1" "$w/x86_64"; cp -pR "$2" "$w/arm64"
for d in x86_64 arm64; do cp -R "$w/texts/." "$w/$d/"; done
LIPO="$CL/bin/llvm-lipo" sh "$SHIPYARD_SCRIPTS/lipo-merge-tree.sh" --a "$w/x86_64" --b "$w/arm64" --out "$3" --require-archs "x86_64 arm64" >&2
CLANG22="$CL" sh "$HERE/check-images.sh" "$3" >&2
echo "$3"
