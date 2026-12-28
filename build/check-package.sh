#!/bin/sh
# platform: host-agnostic -- pkg_read.sh
#   usage: build/check-package.sh PKG
#          The llvm22 pkg installs at usr/local/mavergreen/llvm22, requires libcxx22 at
#          components/libcxx22/version or newer, floors at 10.9.5, carries an x86_64 and an arm64 slice in every Mach-O file, no bundled
#          deps/libcxx22, LLVM's licence, NOTICE and a licenses/ directory for each work NOTICE names, no ELF and no x86_64-unknown-linux-gnu/ (the host archive's alone), and its
#          mavergreen.plist names llvm22 and keeps bin/ out of the link farm.
set -eu
H="$(cd "$(dirname "$0")/.." && pwd)"; REPO_ROOT="$H"; . "$H/build/versions.sh" >/dev/null
[ $# -eq 1 ] || { echo 'usage: build/check-package.sh PKG' >&2; exit 2; }
P="$1"; R="$SHIPYARD_SCRIPTS/pkg_read.sh"
fail() { echo "FAIL: package: $*" >&2; exit 1; }
facts="$(sh "$R" facts "$P")" || fail "pkg_read.sh facts"
printf '%s\n' "$facts" | grep -q '10\.9\.5' || fail "no 10.9.5 floor: $facts"
list="$(sh "$R" list "$P" dev.mavergreen.llvm.llvm22)" || fail "pkg_read.sh list"
printf '%s\n' "$list" | grep -q '^\./usr/local/mavergreen/llvm22/bin/llvm-config' || fail "no usr/local/mavergreen/llvm22/bin/llvm-config"
printf '%s\n' "$list" | grep -q 'usr/local/mavergreen/llvm22/deps' && fail "the pkg carries deps/: libcxx22 is a require, not bundled"
printf '%s\n' "$list" | grep -q "usr/local/mavergreen/llvm22/$LLVM22_LINUX_TRIPLE" && fail "the pkg carries $LLVM22_LINUX_TRIPLE/: the Linux-host tree is the host archive's only"
pl="$(sh "$R" plist "$P" product requires:0 exports-exclude:0)" || fail "pkg_read.sh plist"
printf '%s\n' "$pl" | grep -qx 'llvm22' || fail "the manifest's product is not llvm22: $pl"
printf '%s\n' "$pl" | grep -qxF "libcxx22>=$LIBCXX22_VERSION" || fail "the manifest does not require libcxx22>=$LIBCXX22_VERSION: $pl"
printf '%s\n' "$pl" | grep -qx 'bin/' || fail "the manifest does not keep bin/ out of the link farm (clang22 owns those names): $pl"
x="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$x"' EXIT
sh "$R" payload "$P" dev.mavergreen.llvm.llvm22 "$x" >/dev/null || fail "pkg_read.sh payload"
p="$x/usr/local/mavergreen/llvm22"
for f in LICENSE.TXT NOTICE licenses/recaulk/NOTICE.apple; do [ -s "$p/$f" ] || fail "no $f"; done
for c in $(sed -n 's/^  \([a-z0-9]*\)  .*/\1/p' "$p/NOTICE"); do   # libcxx22 is a require here, its licences in its own pkg
  [ "$c" = libcxx22 ] || [ -n "$(ls "$p/licenses/$c" 2>/dev/null)" ] || fail "NOTICE names $c, and licenses/$c is missing or empty"
done
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
find "$x/usr/local/mavergreen/llvm22" -type f -exec file {} + | grep 'Mach-O' | grep -v '(for architecture ' | cut -d: -f1 > "$x.machos"
n=0; m=0; while IFS= read -r f; do
  "$CL/bin/llvm-lipo" "$f" -verify_arch x86_64 arm64 || { echo "FAIL: package: ${f#"$x"/} lacks x86_64 or arm64" >&2; n=$((n+1)); }
  m=$((m+1))
done < "$x.machos"
rm -f "$x.machos"; [ "$n" -eq 0 ] || exit 1; [ "$m" -gt 0 ] || fail "no Mach-O file in the pkg"
elf="$(find "$x/usr/local/mavergreen/llvm22" -type f -exec file {} + | grep ': *ELF' | cut -d: -f1 | head -3 || true)"
[ -z "$elf" ] || fail "the pkg carries ELF: $(printf '%s' "$elf" | sed "s#$x/##" | tr '\n' ' ')"
echo "PASS: package ($(printf '%s\n' "$list" | grep -c .) entries)"
