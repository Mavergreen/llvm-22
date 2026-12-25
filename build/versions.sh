#!/bin/sh
# platform: host-agnostic
# Every pinned input, in one place. Sourced, not executed.
: "${REPO_ROOT:=$(cd "$(dirname "$0")/.." && pwd)}"
export REPO_ROOT
# Build I/O belongs on a local disk: a family checkout may live on NFS.
: "${MAVERICKS_BUILD_ROOT:=${TMPDIR:-/tmp}/mm-build}"; export MAVERICKS_BUILD_ROOT
# One fixed build path on every host, the same literal, so a Linux build and a 10.9 build can be
# compared byte for byte (the -ffile-prefix-map flags in configure-darwin.sh map it away as well).
export WORK="${MAVERICKS_WORK:-/tmp/mm-build/llvm22}"
: "${MAVERICKS_ROOT:=$REPO_ROOT}"; export MAVERICKS_ROOT
. "$REPO_ROOT/build/msc.sh"

export MAVERICKS_UPSTREAM_FILE="$REPO_ROOT/UPSTREAM_VERSION"
UPSTREAM_VERSION="$(tr -d ' \t\r\n' < "$REPO_ROOT/UPSTREAM_VERSION")"; export UPSTREAM_VERSION
case "$UPSTREAM_VERSION" in
  22.*) : ;;
  *) echo "versions.sh: UPSTREAM_VERSION holds $UPSTREAM_VERSION; this repo is the 22 line" >&2; exit 1 ;;
esac
if [ -f "$REPO_ROOT/VERSION" ]; then PKG_VERSION="$(cat "$REPO_ROOT/VERSION")"
else PKG_VERSION="$(sh "$SHIPYARD_SCRIPTS/release-version.sh" --product llvm22 --root "$REPO_ROOT" 2>/dev/null || echo "$UPSTREAM_VERSION-mavericks.0")"
fi
export PKG_VERSION

# Upstream source: GPG-verified against keys/llvm-release.asc where gpg exists (CI, Linux). A host
# without gpg (10.9 has none) must pass LLVM_SRC_SHA256; fetch-llvm-source.sh refuses otherwise.
export LLVM_SRC_URL="https://github.com/llvm/llvm-project/releases/download/llvmorg-${UPSTREAM_VERSION}/llvm-project-${UPSTREAM_VERSION}.src.tar.xz"
export LLVM_SIG_URL="${LLVM_SRC_URL}.sig"

export CLANG22_PIN="$REPO_ROOT/components/clang22"
LIBCXX22_VERSION="$(tr -d ' \t\r\n' < "$REPO_ROOT/components/libcxx22/version")"; export LIBCXX22_VERSION

export PREFIX=/usr/local/mavergreen/llvm22
export LIBCXX22_PREFIX=/usr/local/mavergreen/libcxx22
# Every image's rpaths, in this order (spec, "Rulings after the dylib measurement"): LLVM's own lib/,
# the standalone archive's deps/ (first, so a stale sibling libcxx22 cannot win), then the pkg layout.
export LLVM22_RPATHS='@loader_path/../lib;@loader_path/../deps/libcxx22/lib;@loader_path/../../libcxx22/lib'
# The Linux-host tree's RUNPATH (coordinator ruling (a), 2026-12-25): its own lib/, then libcxx22's Linux
# libraries beside llvm22 (/usr/local/mavergreen/libcxx22), from <prefix>/x86_64-unknown-linux-gnu/{bin,lib}.
export LLVM22_LINUX_TRIPLE=x86_64-unknown-linux-gnu
export LLVM22_LINUX_RUNPATH='$ORIGIN/../lib:$ORIGIN/../../../libcxx22/lib/x86_64-unknown-linux-gnu'
# The Linux-host tree's glibc floor (coordinator, 2026-12-25): libcxx22's, so a Linux consumer never needs a
# newer glibc for LLVM than for the libc++ it links. Built in ubuntu:22.04; check-images-linux.sh fails above it.
# Revisit when the family names another floor.
export LLVM22_LINUX_GLIBC_MAX=2.34
