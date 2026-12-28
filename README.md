# llvm22

LLVM 22 for Mac OS X 10.9 (Mavericks), x86_64: `libLLVM.dylib` and the static `libLLVM*.a`, headers,
`lib/cmake/llvm`, `llvm-config`, and the LLVM tools, with every target LLVM builds (`all`). The tools
and libraries share [libcxx22](https://github.com/Mavergreen/clang-22)'s `libc++.1.dylib`.
`libRemarks.dylib` and `llvm-c-test` load it indirectly through `libLLVM.dylib`.

Installs at `/usr/local/mavergreen/llvm22` and requires libcxx22. clang-22, zig and remill build
against it. A standalone archive, `llvm22-VERSION-macos-universal.tar.gz`, carries libcxx22 in `deps/` and
runs from wherever it is unpacked.

Build: `sh build/build-darwin.sh x86_64` (Linux or 10.9) and `sh build/build-darwin.sh arm64` (Linux), then
`sh build/merge-slices.sh` for the universal prefix; see `build/versions.sh` for the pins.
