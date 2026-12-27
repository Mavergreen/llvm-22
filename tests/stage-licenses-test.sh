#!/bin/sh
# platform: host-agnostic -- clang22's llvm tools
#   usage: tests/stage-licenses-test.sh
#          stage-licenses.sh, on a stand-in LLVM source made from packaging/licenses/llvm-sources.txt: it lays down
#          every file NOTICE promises, and stops on a file with licence words that the list lacks, a listed file that
#          is gone, a listed file whose notice it cannot find, and a clang22 whose Recaulk has a MacPorts member
#          without a notice here.
set -eu
H="$(cd "$(dirname "$0")" && pwd)"; R="$(cd "$H/.." && pwd)"
REPO_ROOT="$R"; . "$R/build/versions.sh" >/dev/null
CL="${CLANG22:-$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$CLANG22_PIN")}"
T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
run() { rm -rf "$T/out"; mkdir "$T/out"; sh "$R/build/stage-licenses.sh" "$T/src" "$1" "$T/out" >"$T/log" 2>&1; }
refused() { if run "$1"; then fail "$2 passed"; fi; grep -qF -- "$3" "$T/log" || fail "$2: the message lacks '$3': $(cat "$T/log")"; }
grep -v '^#' "$R/packaging/licenses/llvm-sources.txt" | while read -r f c _; do
  mkdir -p "$T/src/$(dirname "$f")"
  printf 'int a; /* not a notice */\n/*\n * Copyright the author of %s\n */\nint b;\n' "$f" >"$T/src/$f"
done
mkdir -p "$T/src/cmake" "$T/src/llvm/utils/FileCheck" "$T/src/llvm/utils/TableGen" "$T/src/third-party/siphash" "$T/src/libcxx" "$T/src/libcxxabi"
for d in llvm libcxx libcxxabi; do echo "$d's licence" >"$T/src/$d/LICENSE.TXT"; done
echo '// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception' >"$T/src/llvm/lib/plain.cpp"

run "$CL" || fail "the listed source was refused: $(cat "$T/log")"
grep -q "llvm's licence" "$T/out/LICENSE.TXT" || fail "LICENSE.TXT is not LLVM's"
cmp -s "$R/NOTICE" "$T/out/NOTICE" || fail "NOTICE is not the repository's"
for c in $(sed -n 's/^  \([a-z0-9]*\)  .*/\1/p' "$R/NOTICE"); do
  [ -n "$(ls "$T/out/licenses/$c" 2>/dev/null)" ] || fail "NOTICE names $c, and licenses/$c is missing or empty"
done
f="$T/out/licenses/xxhash/xxhash.cpp.txt"
grep -q 'Copyright the author of llvm/lib/Support/xxhash.cpp' "$f" || fail "xxhash.cpp's notice was not taken"
if grep -qE 'not a notice|int ' "$f"; then fail "more than the notice was taken: $(cat "$f")"; fi
grep -q 'mp-utimensat.o .*Apple Public Source License' "$T/out/licenses/recaulk/NOTICE.apple" || fail "no Apple notice from Recaulk"

echo '// Copyright (c) 2027 Someone Else' >"$T/src/llvm/lib/new.cpp"
refused "$CL" "an unlisted file" llvm/lib/new.cpp; rm "$T/src/llvm/lib/new.cpp"
echo 'Do as you like.' >"$T/src/llvm/lib/LICENSE.new"
refused "$CL" "an unlisted licence file" llvm/lib/LICENSE.new; rm "$T/src/llvm/lib/LICENSE.new"
x="$T/src/llvm/lib/Support/xxhash.cpp"; mv "$x" "$T/kept"
refused "$CL" "a listed file that is gone" llvm/lib/Support/xxhash.cpp
echo '// Copyright in a comment of another kind' >"$x"
refused "$CL" "a notice that cannot be read" 'xxhash.cpp has no comment with a copyright notice'; mv "$T/kept" "$x"

mkdir -p "$T/cl/bin" "$T/cl/lib"
for t in llvm-lipo llvm-ar llvm-strings; do printf '#!/bin/sh\nexec "%s" "$@"\n' "$CL/bin/$t" >"$T/cl/bin/$t"; chmod +x "$T/cl/bin/$t"; done
echo 'int f(void) { return 0; }' >"$T/f.c"
"$CL/bin/clang" --no-default-config --target=x86_64-apple-macos10.9 -c "$T/f.c" -o "$T/mp-brandnew.o"
"$CL/bin/llvm-ar" rc "$T/thin.a" "$T/mp-brandnew.o"
for a in libsystem rest; do "$CL/bin/llvm-lipo" -create "$T/thin.a" -output "$T/cl/lib/librecaulk-$a.a"; done   # clang22's are universal
refused "$T/cl" "a MacPorts member with no notice" 'mp-brandnew.o'
echo "PASS: stage-licenses (laid down; new file, new licence file, gone file, unreadable notice, new MacPorts member refused)"
