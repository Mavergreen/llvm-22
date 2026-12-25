#!/bin/sh
# platform: macOS-only -- its stand-in images are run by tests/find-package-test.sh, which is macOS-only
#   usage: tests/fixtures/stub-llvm/mk-stub.sh OUT CLANG22 LIBCXX22
#          Builds a stand-in llvm22 prefix at OUT: just enough of LLVM's API for the consumer fixture
#          (parseAssemblyString over a Module of named functions) in lib/libLLVM.dylib, stub bin/
#          llvm-tblgen, llvm-link and llvm-ar, and a lib/cmake/llvm package whose exports, like the
#          ones LLVM generates, refuse an imported target whose file is missing. Every image is linked
#          as configure-darwin.sh links (libcxx22's libc++.1.dylib, LLVM22_RPATHS). It proves the test,
#          not LLVM: the real package is tested by the same script once a real build exists.
set -eu
OUT="$1"; CL="$2"; LX="$3"; H="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$H/../../.." && pwd)"; . "$REPO_ROOT/build/versions.sh" >/dev/null
rp=; IFS=';'; for r in $LLVM22_RPATHS; do rp="$rp -Wl,-rpath,$r"; done; unset IFS
link="--ld-path=$CL/bin/ld64.lld $LX/lib/libc++.1.dylib"
rm -rf "$OUT"; mkdir -p "$OUT/bin" "$OUT/lib/cmake/llvm" "$OUT/include/llvm/AsmParser" "$OUT/include/llvm/IR" "$OUT/include/llvm/Support"
cat > "$OUT/include/llvm/IR/LLVMContext.h" <<'H'
#pragma once
namespace llvm { class LLVMContext {}; }
H
cat > "$OUT/include/llvm/Support/raw_ostream.h" <<'H'
#pragma once
#include <ostream>
namespace llvm { std::ostream &outs(); std::ostream &errs(); }
H
cat > "$OUT/include/llvm/Support/SourceMgr.h" <<'H'
#pragma once
#include <ostream>
#include <string>
namespace llvm { struct SMDiagnostic { std::string msg; void print(const char *who, std::ostream &os) const; }; }
H
cat > "$OUT/include/llvm/IR/Module.h" <<'H'
#pragma once
#include <string>
#include <vector>
namespace llvm {
struct Function { std::string name; const std::string &getName() const { return name; } };
class Module { public: std::vector<Function> fns; std::vector<Function>::iterator begin() { return fns.begin(); } std::vector<Function>::iterator end() { return fns.end(); } };
}
H
cat > "$OUT/include/llvm/AsmParser/Parser.h" <<'H'
#pragma once
#include <memory>
#include "llvm/IR/LLVMContext.h"
#include "llvm/IR/Module.h"
#include "llvm/Support/SourceMgr.h"
namespace llvm { std::unique_ptr<Module> parseAssemblyString(const char *ir, SMDiagnostic &err, LLVMContext &ctx); }
H
cat > "$OUT/lib/stub.cpp" <<'C'
#include <cstring>
#include <iostream>
#include "llvm/AsmParser/Parser.h"
#include "llvm/Support/raw_ostream.h"
namespace llvm {
std::ostream &outs() { return std::cout; }
std::ostream &errs() { return std::cerr; }
void SMDiagnostic::print(const char *who, std::ostream &os) const { os << who << ": " << msg << "\n"; }
std::unique_ptr<Module> parseAssemblyString(const char *ir, SMDiagnostic &err, LLVMContext &) {
  const char *at = std::strchr(ir, '@'); if (!at) { err.msg = "no function"; return nullptr; }
  auto m = std::make_unique<Module>(); m->fns.push_back(Function{std::string(at + 1, std::strcspn(at + 1, "( "))}); return m;
}
}
C
# shellcheck disable=SC2086
"$CL/bin/clang++" -std=c++17 -O2 -dynamiclib -I"$OUT/include" "$OUT/lib/stub.cpp" -install_name @rpath/libLLVM.dylib $link $rp -o "$OUT/lib/libLLVM.dylib"
rm "$OUT/lib/stub.cpp"
printf '#include <cstdio>\nint main() { std::puts("stub"); }\n' > "$OUT/t.cpp"
for t in llvm-tblgen llvm-link llvm-ar; do
  # shellcheck disable=SC2086
  "$CL/bin/clang++" -O2 "$OUT/t.cpp" $link $rp -o "$OUT/bin/$t"
done
rm "$OUT/t.cpp"
# Upstream's rule (llvm/cmake/modules/LLVMConfigVersion.cmake.in): major.minor must match, and the
# patch must not be below the one requested, so find_package(LLVM 22) is refused by 22.1.x.
mm="${UPSTREAM_VERSION%.*}"; pa="${UPSTREAM_VERSION##*.}"
cat > "$OUT/lib/cmake/llvm/LLVMConfigVersion.cmake" <<M
set(PACKAGE_VERSION "$UPSTREAM_VERSION")
if("$mm" VERSION_EQUAL "\${PACKAGE_FIND_VERSION_MAJOR}.\${PACKAGE_FIND_VERSION_MINOR}"
   AND NOT "$pa" VERSION_LESS "\${PACKAGE_FIND_VERSION_PATCH}")
  set(PACKAGE_VERSION_COMPATIBLE 1)
  if("$pa" VERSION_EQUAL "\${PACKAGE_FIND_VERSION_PATCH}")
    set(PACKAGE_VERSION_EXACT 1)
  endif()
endif()
M
cat > "$OUT/lib/cmake/llvm/LLVMConfig.cmake" <<M
get_filename_component(_P "\${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)
set(LLVM_PACKAGE_VERSION $UPSTREAM_VERSION)
set(LLVM_INCLUDE_DIRS "\${_P}/include")
set(LLVM_DEFINITIONS "")
include("\${CMAKE_CURRENT_LIST_DIR}/LLVMExports.cmake")
M
cat > "$OUT/lib/cmake/llvm/LLVMExports.cmake" <<'M'
# The shape of LLVM's generated exports: imported targets, then a refusal of any whose file is missing.
get_filename_component(_IMPORT_PREFIX "${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)
add_library(LLVM SHARED IMPORTED)
set_target_properties(LLVM PROPERTIES IMPORTED_LOCATION_RELEASE "${_IMPORT_PREFIX}/lib/libLLVM.dylib" IMPORTED_SONAME_RELEASE "@rpath/libLLVM.dylib" IMPORTED_CONFIGURATIONS RELEASE)
foreach(t llvm-tblgen llvm-link llvm-ar)
  add_executable(${t} IMPORTED)
  set_target_properties(${t} PROPERTIES IMPORTED_LOCATION_RELEASE "${_IMPORT_PREFIX}/bin/${t}" IMPORTED_CONFIGURATIONS RELEASE)
endforeach()
foreach(t LLVM llvm-tblgen llvm-link llvm-ar)
  get_target_property(f ${t} IMPORTED_LOCATION_RELEASE)
  if(NOT EXISTS "${f}")
    message(FATAL_ERROR "The imported target \"${t}\" references the file\n   \"${f}\"\nbut this file does not exist.")
  endif()
endforeach()
M
