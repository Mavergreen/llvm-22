#!/bin/sh
# platform: host-agnostic -- clang22 cross-links the committed fixtures on any host; kept to say how they were made
#   usage: tests/fixtures/two-image/build.sh CLANG22 LIBCXX22
#          Builds the two-image error_category pair twice: fail/ with clang22's default link (portable-ld,
#          a hidden static libc++ in each image, which defines the generic_category guard), and pass/ with
#          llvm22's recipe (libcxx22's libc++.1.dylib by full path, @rpath, LLVM22_RPATHS). Each has
#          lib/libt.dylib, whose make_enoent() returns error_code(ENOENT, generic_category()), and
#          bin/main, which prints eq=1 only when that equals errc::no_such_file_or_directory.
set -eu
CL="$1"; LX="$2"; H="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$H/../../.." && pwd)"; . "$REPO_ROOT/build/versions.sh" >/dev/null
rp=; IFS=';'; for r in $LLVM22_RPATHS; do rp="$rp -Wl,-rpath,$r"; done; unset IFS
for form in fail pass; do
  rm -rf "$H/$form"; mkdir -p "$H/$form/lib" "$H/$form/bin"
  case $form in
    fail) link= ;;
    pass) link="--ld-path=$CL/bin/ld64.lld $LX/lib/libc++.1.dylib" ;;
  esac
  # shellcheck disable=SC2086
  "$CL/bin/clang++" -O2 -dynamiclib "$H/lib.cpp" -install_name @rpath/libt.dylib $link $rp -o "$H/$form/lib/libt.dylib"
  # shellcheck disable=SC2086
  "$CL/bin/clang++" -O2 "$H/main.cpp" "$H/$form/lib/libt.dylib" $link $rp -o "$H/$form/bin/main"
done
