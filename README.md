# llvm22

LLVM 22 for Mac OS X 10.9 (Mavericks), x86_64: `libLLVM.dylib` and the static `libLLVM*.a`, headers,
`lib/cmake/llvm`, `llvm-config`, and the LLVM tools, with every target LLVM builds (`all`). Every image
links [libcxx22](https://github.com/Mavergreen/clang-22)'s `libc++.1.dylib`, so one libc++ serves a
process across image boundaries.

Installs at `/usr/local/mavergreen/llvm22` and requires libcxx22. clang-22, zig and remill build
against it. A standalone archive, `llvm22-VERSION-macos-x86_64.tar.gz`, carries libcxx22 in `deps/` and
runs from wherever it is unpacked.

Build: `sh build/build-darwin.sh` (Linux or 10.9; see `build/versions.sh` for the pins).
