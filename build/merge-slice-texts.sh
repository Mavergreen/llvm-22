#!/bin/sh
# platform: host-agnostic
#   usage: build/merge-slice-texts.sh X86_64_PREFIX ARM64_PREFIX OUTDIR
#          The three installed text files that name the arch LLVM was built for, one of each, written at its own
#          path under OUTDIR, good for both slices (coordinator ruling, shipyard QUEUE 372):
#            - include/llvm/Config/llvm-config.h: LLVM_HOST_TRIPLE and LLVM_NATIVE_* under #if defined(__aarch64__),
#              since an in-process JIT needs its own slice's;
#            - lib/cmake/llvm/LLVMConfig.cmake: LLVM_HOST_TRIPLE and LLVM_NATIVE_ARCH follow the consumer's target;
#            - lib/cmake/llvm/LLVMExports-release.cmake: LLVMSupport's link languages are x86_64's, whose
#              BLAKE3 has assembly.
#          LLVM_DEFAULT_TARGET_TRIPLE is not here: both slices are configured with the same one.
#          Exit 1, writing nothing, when the slices differ in any other line, do not differ in one of these, or
#          differ by anything but x86_64-apple-macos10.9 for arm64-apple-macos11 and X86 for AArch64:
#          an LLVM bump that adds a difference, or a slice built for the wrong arch, must stop the merge.
set -eu
[ $# -eq 3 ] || { echo 'usage: merge-slice-texts.sh X86_64_PREFIX ARM64_PREFIX OUTDIR' >&2; exit 2; }
X="${1%/}"; A="${2%/}"; OUT="${3%/}"
w="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-texts.XXXXXX")"; trap 'rm -rf "$w"' EXIT

# merge KIND FILE NAMES: KIND says how a differing line is read and what replaces it; NAMES must each differ once.
merge() {
  for d in "$X" "$A"; do [ -f "$d/$2" ] || { echo "merge-slice-texts: no $2 under $d" >&2; exit 1; }; done
  mkdir -p "$w/$(dirname "$2")"
  awk -v kind="$1" -v file="$2" -v names="$3" -v armfile="$A/$2" '
    function die(m) { print "merge-slice-texts: " file ": " m > "/dev/stderr"; bad = 1; exit 1 }
    function name(l,   t) {
      if (kind == "h")     return match(l, /^#define [A-Za-z0-9_]+ /) ? substr(l, 9, RLENGTH - 9) : ""
      if (kind == "cmake") return match(l, /^set\([A-Za-z0-9_]+ /) ? substr(l, 5, RLENGTH - 5) : ""
      return target
    }
    BEGIN { n = split(names, want, " "); for (i = 1; i <= n; i++) allowed[want[i]] = 1 }
    {
      if ((getline a < armfile) != 1) die("the arm64 file is shorter, from line " NR)
      if (match($0, /^set_target_properties\([A-Za-z0-9_]+ /)) target = substr($0, 23, RLENGTH - 23)
      if ($0 == a) { print; next }
      k = name($0)
      if (k == "" || k != name(a) || !(k in allowed) || (k in seen))
        die("line " NR " differs and is not expected to:\n  x86_64: " $0 "\n  arm64:  " a)
      if (kind == "exports" && ($0 != "  IMPORTED_LINK_INTERFACE_LANGUAGES_RELEASE \"ASM;C;CXX\"" || a != "  IMPORTED_LINK_INTERFACE_LANGUAGES_RELEASE \"C;CXX\""))
        die("line " NR " differs and is not expected to:\n  x86_64: " $0 "\n  arm64:  " a)
      if (kind != "exports") {
        arm = $0; n1 = gsub(/"x86_64-apple-macos10\.9"/, "\"arm64-apple-macos11\"", arm); n2 = gsub(/X86/, "AArch64", arm)
        if (n1 + n2 != 1 || (k == "LLVM_HOST_TRIPLE") != n1 || arm != a)
          die("line " NR " does not hold each slice\047s own value:\n  x86_64: " $0 "\n  arm64:  " a)
      }
      seen[k] = 1
      if (kind == "h") print "#if defined(__aarch64__)\n" a "\n#else\n" $0 "\n#endif"
      else if (kind == "exports") print
      else {
        if (!first++) {
          print "# This LLVM is universal, so what it calls its host follows the target this project builds for. A project"
          print "# that builds arm64 and x86_64 in one configure gets the x86_64 answer, which is wrong for its arm64 half."
          print "if(\"${CMAKE_OSX_ARCHITECTURES}\" STREQUAL \"arm64\" OR"
          print "   (\"${CMAKE_OSX_ARCHITECTURES}\" STREQUAL \"\" AND \"${CMAKE_SYSTEM_PROCESSOR}\" MATCHES \"^(arm64|aarch64)$\"))"
          print "  set(_llvm22_arm64 TRUE)\nelse()\n  set(_llvm22_arm64 FALSE)\nendif()"
        }
        print "if(_llvm22_arm64)\n  " a "\nelse()\n  " $0 "\nendif()"
        if (++done == n) print "unset(_llvm22_arm64)"
      }
    }
    END {
      if (bad) exit 1
      if ((getline a < armfile) == 1) die("the arm64 file is longer, from line " NR + 1)
      for (i = 1; i <= n; i++) if (!(want[i] in seen)) die(want[i] " does not differ between the slices")
    }' "$X/$2" > "$w/$2" || exit 1
}
merge h include/llvm/Config/llvm-config.h 'LLVM_HOST_TRIPLE LLVM_NATIVE_ARCH LLVM_NATIVE_ASMPARSER LLVM_NATIVE_ASMPRINTER LLVM_NATIVE_DISASSEMBLER LLVM_NATIVE_TARGET LLVM_NATIVE_TARGETINFO LLVM_NATIVE_TARGETMC'
merge cmake lib/cmake/llvm/LLVMConfig.cmake 'LLVM_HOST_TRIPLE LLVM_NATIVE_ARCH'
merge exports lib/cmake/llvm/LLVMExports-release.cmake 'LLVMSupport'
mkdir -p "$OUT"; cp -R "$w/." "$OUT/"
