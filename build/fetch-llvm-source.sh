#!/bin/sh
# platform: host-agnostic
#   usage: fetch-llvm-source.sh WORK
#          Fetches this release's llvm-project source into WORK (kept across runs), verifies it, unpacks it
#          fresh, applies patches/ with shipyard's apply_patches.sh, and prints the source directory.
#          Verification: LLVM's release signature against keys/llvm-release.asc when gpg is available
#          (GPG names another binary); otherwise LLVM_SRC_SHA256 must be given (10.9 has no gpg), and
#          with neither it refuses -- unverified must never look like a pass.
set -eu
[ $# -eq 1 ] || { echo 'usage: fetch-llvm-source.sh WORK' >&2; exit 2; }
WORK="$1"
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"
. "$HERE/versions.sh" >/dev/null
. "$SHIPYARD_SCRIPTS/mavericks_fetch.sh"
mkdir -p "$WORK"
tb="$WORK/llvm-project-$UPSTREAM_VERSION.src.tar.xz"
[ -f "$tb" ] || shipyard_curl "$LLVM_SRC_URL" "$tb" >&2
gpg="${GPG:-$(command -v gpg 2>/dev/null || true)}"
if [ -n "$gpg" ] && [ -x "$gpg" ]; then
  [ -f "$tb.sig" ] || shipyard_curl "$LLVM_SIG_URL" "$tb.sig" >&2
  GNUPGHOME="$WORK/gpg"; export GNUPGHOME
  mkdir -p "$GNUPGHOME"; chmod 700 "$GNUPGHOME"
  "$gpg" --batch --quiet --import "$REPO_ROOT/keys/llvm-release.asc" >&2
  "$gpg" --batch --quiet --verify "$tb.sig" "$tb" >&2
elif [ -n "${LLVM_SRC_SHA256:-}" ]; then
  got="$(shasum -a 256 "$tb" | cut -d' ' -f1)"
  [ "$got" = "$LLVM_SRC_SHA256" ] || { echo "fetch-llvm-source: $tb is $got, expected $LLVM_SRC_SHA256" >&2; exit 1; }
else
  echo "fetch-llvm-source: no gpg here and no LLVM_SRC_SHA256 given; refusing an unverified source" >&2; exit 1
fi
SRC="$WORK/llvm-project-$UPSTREAM_VERSION.src"
rm -rf "$SRC"; tar -xf "$tb" -C "$WORK"
sh "$SHIPYARD_SCRIPTS/apply_patches.sh" "$SRC" "$REPO_ROOT/patches" >&2
echo "$SRC"
