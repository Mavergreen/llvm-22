#!/bin/sh
# platform: host-agnostic -- reads a CMakeCache.txt
#   usage: build/check-pic-probes.sh BUILD
#          Fails unless BUILD/CMakeCache.txt records LLVM's -fPIC probes as passed: C_SUPPORTS_FPIC and
#          CXX_SUPPORTS_FPIC (HandleLLVMOptions.cmake, under LLVM_ENABLE_PIC) both 1. A failed probe does not
#          stop the configure: LLVM just builds without -fPIC, and libLLVM.so fails to link an hour later
#          (measured 2026-12-25, when an unused -rtlib under the probe's -Werror sank it).
set -eu
[ $# -eq 1 ] || { echo 'usage: check-pic-probes.sh BUILD' >&2; exit 2; }
c="$1/CMakeCache.txt"
[ -f "$c" ] || { echo "check-pic-probes: no $c" >&2; exit 1; }
bad=0
for v in C_SUPPORTS_FPIC CXX_SUPPORTS_FPIC; do
  grep -qx "$v:INTERNAL=1" "$c" || { echo "check-pic-probes: $v is not 1 in $c: LLVM would build without -fPIC (see CMakeFiles/CMakeError.log)" >&2; bad=1; }
done
[ "$bad" -eq 0 ] || exit 1
echo "check-pic-probes: ok, C and C++ -fPIC probes passed"
