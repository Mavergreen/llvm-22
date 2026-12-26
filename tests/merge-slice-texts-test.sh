#!/bin/sh
# platform: host-agnostic
#   usage: tests/merge-slice-texts-test.sh
#          build/merge-slice-texts.sh over two small stand-in slices: the header answers for each arch, the CMake
#          file for each kind of consumer, the exports keep x86_64's languages; and each unexpected difference,
#          or missing expected one, is refused with nothing written.
set -eu
R="$(cd "$(dirname "$0")/.." && pwd)"; M="$R/build/merge-slice-texts.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL: merge-slice-texts: $*" >&2; exit 1; }
CMAKE="$(command -v shipyard-cmake || command -v cmake || true)"; [ -n "$CMAKE" ] || CMAKE=/usr/local/mavergreen/bin/shipyard-cmake
H=include/llvm/Config/llvm-config.h; C=lib/cmake/llvm/LLVMConfig.cmake; E=lib/cmake/llvm/LLVMExports-release.cmake
slice() { # DIR TRIPLE ARCH LANGS
  mkdir -p "$1/include/llvm/Config" "$1/lib/cmake/llvm"
  { echo '#define LLVM_DEFAULT_TARGET_TRIPLE "x86_64-apple-macos10.9"'; echo "#define LLVM_HOST_TRIPLE \"$2\""; echo "#define LLVM_NATIVE_ARCH $3"
    for m in ASMPARSER:AsmParser ASMPRINTER:AsmPrinter DISASSEMBLER:Disassembler TARGET:Target TARGETINFO:TargetInfo TARGETMC:TargetMC; do
      echo "/* $m */"; echo "#define LLVM_NATIVE_${m%%:*} LLVMInitialize$3${m#*:}"; done; echo '#define LLVM_ENABLE_ZLIB 0'; } > "$1/$H"
  { echo 'set(LLVM_TARGET_TRIPLE "x86_64-apple-macos10.9")'; echo "set(LLVM_HOST_TRIPLE \"$2\")"; echo 'set(LLVM_ENABLE_ZLIB 0)'
    echo "set(LLVM_NATIVE_ARCH $3)"; echo 'set(LLVM_ENABLE_RTTI OFF)'; } > "$1/$C"
  { echo 'set_target_properties(LLVMDemangle PROPERTIES'; echo '  IMPORTED_LINK_INTERFACE_LANGUAGES_RELEASE "CXX"'; echo '  )'
    echo 'set_target_properties(LLVMSupport PROPERTIES'; echo "  IMPORTED_LINK_INTERFACE_LANGUAGES_RELEASE \"$4\""; echo '  )'; } > "$1/$E"
}
fresh() { rm -rf "$T/x" "$T/a" "$T/out"; slice "$T/x" x86_64-apple-macos10.9 X86 'ASM;C;CXX'; slice "$T/a" arm64-apple-macos11 AArch64 'C;CXX'; }

fresh; sh "$M" "$T/x" "$T/a" "$T/out" || fail "refused two good slices"
cpp() { awk -v arm="$1" '/^#if defined\(__aarch64__\)$/ { inif=1; keep=arm; next } /^#else$/ { keep=!arm; next } /^#endif$/ { inif=0; next } !inif || keep' "$T/out/$H"; }
cpp 0 | cmp - "$T/x/$H" || fail "the header, compiled for x86_64, is not x86_64's"
cpp 1 | cmp - "$T/a/$H" || fail "the header, compiled for arm64, is not arm64's"
cmp "$T/out/$E" "$T/x/$E" || fail "the exports are not x86_64's"
printf 'include("%s")\nmessage("${LLVM_HOST_TRIPLE} ${LLVM_NATIVE_ARCH} ${LLVM_TARGET_TRIPLE} [${_llvm22_arm64}]")\n' "$T/out/$C" > "$T/p.cmake"
ask() { want="$1"; shift; got="$("$CMAKE" "$@" -P "$T/p.cmake" 2>&1)" || fail "cmake $*: $got"; [ "$got" = "$want x86_64-apple-macos10.9 []" ] || fail "cmake $*: '$got', wanted '$want'"; }
x='x86_64-apple-macos10.9 X86'; a='arm64-apple-macos11 AArch64'
ask "$a" -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_SYSTEM_PROCESSOR=x86_64
ask "$x" -DCMAKE_OSX_ARCHITECTURES=x86_64 -DCMAKE_SYSTEM_PROCESSOR=arm64
ask "$x" '-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64' -DCMAKE_SYSTEM_PROCESSOR=arm64
ask "$a" -DCMAKE_SYSTEM_PROCESSOR=arm64
ask "$a" -DCMAKE_SYSTEM_PROCESSOR=aarch64
ask "$x" -DCMAKE_SYSTEM_PROCESSOR=x86_64
ask "$x"

refused() { # WHAT PATTERN
  if sh "$M" "$T/x" "$T/a" "$T/out" 2>"$T/err"; then fail "accepted $1"; fi
  grep -q -- "$2" "$T/err" || fail "$1: the refusal does not say '$2': $(cat "$T/err")"
  [ ! -e "$T/out" ] || fail "$1: refused, but wrote $T/out"
}
ed() { sed "$2" "$1" > "$T/ed"; cp "$T/ed" "$1"; }
fresh; ed "$T/a/$H" 's/ZLIB 0/ZLIB 1/';                    refused 'another header macro' ZLIB
fresh; ed "$T/a/$H" 's/TRIPLE "x86_64-apple-macos10.9"/TRIPLE "arm64-apple-macos11"/'; refused 'a differing default triple' LLVM_DEFAULT_TARGET_TRIPLE
fresh; ed "$T/a/$H" 's/^#define LLVM_NATIVE_ARCH .*/\/* #undef LLVM_NATIVE_ARCH *\//'; refused 'a macro undefined in one slice' LLVM_NATIVE_ARCH
fresh; echo '#define NEW 1' >> "$T/a/$H";                  refused 'a longer arm64 header' longer
fresh; echo '#define NEW 1' >> "$T/x/$H";                  refused 'a shorter arm64 header' shorter
fresh; ed "$T/a/$C" 's/RTTI OFF/RTTI ON/';                 refused 'another CMake variable' RTTI
fresh; ed "$T/a/$E" 's/"CXX"/"C"/';                        refused "another target's languages" 'line 2 '
fresh; ed "$T/a/$E" 's/"C;CXX"/"C;CXX;OBJC"/';             refused 'other LLVMSupport languages' OBJC
fresh; ed "$T/a/$E" 's/"C;CXX"/"ASM;C;CXX"/';              refused 'exports that do not differ' 'LLVMSupport does not differ'
fresh; rm -rf "$T/a"; cp -R "$T/x" "$T/a";                 refused 'the same slice twice' 'does not differ'
fresh; ed "$T/a/$H" 's/^#define LLVM_NATIVE_ARCH .*/#define LLVM_NATIVE_ARCH Sparc/'; refused 'another native arch' "own value"
fresh; ed "$T/a/$H" 's/"arm64-apple-macos11"/"arm64-apple-darwin24.6.0"/'; refused "the build host's triple in the header" "own value"
fresh; ed "$T/a/$C" 's/"arm64-apple-macos11"/"arm64-apple-darwin24.6.0"/'; refused "the build host's triple in LLVMConfig" "own value"
fresh; rm "$T/a/$C";                                       refused 'a missing file' 'no lib/cmake/llvm/LLVMConfig.cmake'
echo "PASS: merge-slice-texts (header per arch, 7 kinds of CMake consumer, 14 refusals)"
