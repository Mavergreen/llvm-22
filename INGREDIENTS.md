# Build ingredients

Everything baked into the shipped llvm22 `.pkg` and standalone archive, where it is pinned, and how a
change to it reaches a release. The own upstream is LLVM; an own-upstream bump cuts
`<upstream>-mavericks.1`, a declared ingredient bump a `-mavericks.(N+1)` repackage of the same upstream.

| Ingredient | Pinned in | Renovate | On a bump |
|---|---|---|---|
| LLVM source (own upstream) | `UPSTREAM_VERSION` | ✅ customManager → `github-tags` on `llvm/llvm-project`, capped `<23` | `-mavericks.1`; clang-22's own `llvm-22` bump waits for this release (lockstep) |
| clang22 (the compiler; carries Recaulk through its `clang.cfg`) | `components/clang22/version` | ✅ `github-releases` on `Mavergreen/clang-22`, `-mavericks.N` versioning | test now, ship with the next LLVM release |
| libcxx22 (`libc++.1.dylib`, required by the pkg, linked directly only where used) | `components/libcxx22/version` (its pkg verified by `fetch_product_pkg.sh` against that release's `SHA256SUMS`) | ✅ same manager as clang22 | test now, ship with the next LLVM release; the pkg's floor is this version |
| LLVM release-signing keys | `keys/llvm-release.asc` | ❌ **untrackable**: LLVM's release-key bundle (https://releases.llvm.org/release-keys.asc) has no version or datasource to compare; refreshed by hand, as clang-22's | not watched; a stale bundle fails `gpg --verify` loudly, never silently |
| MacOSX10.9 SDK (x86_64), MacOSX11.3 SDK (arm64), Sparkle | `Mavergreen/shipyard@v1` | ✅ github-actions manager | content moves with `@v1` |

Patches (`patches/*.patch`, applied by shipyard's `apply_patches.sh`). Five are byte copies of clang-22's
(f9c07bc), those that touch LLVM proper; clang-22 drops them once it builds against llvm22:
`0001-arm64e-x1-tbd.patch` (ld64.lld and llvm-objdump read macOS 27's SDK stubs; upstream's),
`0008-llvm-objcopy-macho-refuse-header-overflow.patch` (llvm-install-name-tool refuses load commands that
outgrow the header pad; ours), `0011-llvm-coro-frame-stable-alloca-sort.patch` (a coroutine frame's
layout depends on the IR alone, so Linux- and Mac-hosted builds agree; ours),
`0012-llvm-objcopy-macho-reexport-dylib.patch` (llvm-install-name-tool edits a dylib that re-exports
another, as libcxx22's `libc++.1.dylib` does; ours), and `0013-llvm-otool-honour-arch.patch` (llvm-otool
-arch reads the slice it names, not the host's; ours). Two are llvm22's own:
`0014-llvm-default-triple-keeps-version.patch` (the default target stays 10.9 on a newer Mac; ours) and
`0015-llvm-macho-host-arch-from-process.patch` (llvm-otool, llvm-nm and llvm-size with no -arch show the
host's slice, not the default target's; ours).

Test-only, not shipped and so not in the declared state (a bump releases nothing): the 10.9 acceptance
job's find_package consumer runs under the family's cmake and shipyard (shipyard's own pins) and ninja
(`components/ninja/version`, ✅ `github-releases` on `Mavergreen/ninja`, `-mavericks.N` versioning).

Not ingredients: `build/`, `tests/` and `packaging/` are this repo's own recipe.

## Universal

The pkg and the standalone archive carry x86_64 for 10.9 and arm64 for macOS 11 in every Mach-O file, static
archives included, at the same paths (coordinator ruling, shipyard QUEUE 372). `build/build-darwin.sh` builds each
slice and `build/merge-slices.sh` merges them.

- `LLVM_DEFAULT_TARGET_TRIPLE` is `x86_64-apple-macos10.9` in both slices, the family's default target: llc,
  llvm-mc, llvm-mca and llvm-exegesis read it when no triple is named, and so does `LLVMGetDefaultTargetTriple()`; a
  program that wants its host asks `sys::getProcessTriple()`. Upstream would replace its version with the running macOS's;
  `patches/0014-llvm-default-triple-keeps-version.patch` keeps 10.9 on every Mac. lli runs code in its own process,
  so it uses the host's triple. `LLVM_HOST_TRIPLE` and `LLVM_NATIVE_*` are each slice's own, because an
  in-process JIT needs them.
- Three installed text files differ between the slices, and `build/merge-slice-texts.sh` ships one of each: it fails
  on any difference it does not list, so an LLVM bump cannot add one unnoticed. `LLVMConfig.cmake`'s answers follow
  the consumer's target; a project that builds both arches in one configure gets the x86_64 ones.
- `tests/native-consumer-test.sh` configures and links a consumer for each arch on Linux, and runs it, a JIT included,
  on 10.9 (`on-mavericks`) and on Apple Silicon (`modern-smoke`, macOS 26). UNVERIFIED: macOS 11 to 15 on arm64.
- On an x86_64 Mac `mavergreen slim` leaves `bin/` x86_64 alone; `lib/` keeps both slices, since consumers link it.

## Linux host archive

`llvm22-<V>-linux-x86_64.tar.gz` (coordinator ruling, 2026-12-25) holds the pkg's own llvm22 prefix unchanged
(the darwin payload, its `mavergreen.plist` and so its libcxx22 require), plus a Linux-host LLVM under
`x86_64-unknown-linux-gnu/`. install-products lays it at `/usr/local/mavergreen/llvm22`, beside libcxx22's own
Linux archive at `/usr/local/mavergreen/libcxx22`, so a Linux runner keeps the darwin payload for 10.9 cross-builds.

- Path, a consumer contract (remill): `/usr/local/mavergreen/llvm22/x86_64-unknown-linux-gnu/{bin,lib,include}`.
  Find it only with `LLVM_DIR=<that>/lib/cmake/llvm`: `CMAKE_PREFIX_PATH=/usr/local/mavergreen/llvm22` finds the
  darwin `lib/cmake/llvm` first.
- Built in ubuntu:22.04 (`build/linux/Dockerfile`) by clang22 under `--no-default-config`, against libcxx22's
  `lib/x86_64-unknown-linux-gnu/libc++.so.1` and `libc++abi.so.1`, with libgcc's runtime and unwinder
  (clang22 has no Linux compiler-rt) and `-mcx16`.
- Every ELF: RUNPATH exactly `$ORIGIN/../lib:$ORIGIN/../../../libcxx22/lib/x86_64-unknown-linux-gnu`, NEEDED
  `libc++.so.1` and `libc++abi.so.1`, nothing off an allowlist, and glibc floor GLIBC_2.34, libcxx22's
  (`build/check-images-linux.sh`). Revisit the floor when the family names another (shipyard is to own the
  family's Linux baseline image).
- A consumer links both `.so` files by full path under `-nostdlib++` (any C++ object built with exceptions
  references `__gxx_personality_v0`, in libc++abi; lld does not take it through libLLVM.so's NEEDED), adds
  `-mcx16`, and carries a RUNPATH to libcxx22's Linux directory as well as to this `lib/`.
- `bin/llvm-exegesis` is left out of the Linux tree only (coordinator ruling, 2026-12-25): built against
  ubuntu 22.04's glibc 2.35 headers, upstream's `BenchmarkRunner.cpp` (`GLIBC_INITS_RSEQ`) needs
  `__rseq_size` and `__rseq_offset` at GLIBC_2.35, above the floor. `configure-linux.sh` drops it from the
  distribution and `check-images-linux.sh` fails a tree that carries it. Exit: when the family glibc floor
  (shipyard QUEUE 375) reaches 2.35, or upstream guards `GLIBC_INITS_RSEQ` at run time.
- `LLVM_DEFAULT_TARGET_TRIPLE` is `x86_64-apple-macos10.9` here too (coordinator ruling, 2026-12-26): llc or
  llvm-mc with no triple named targets 10.9, not Linux, and `LLVMGetDefaultTargetTriple()` answers 10.9 as well. `LLVM_HOST_TRIPLE` stays `x86_64-unknown-linux-gnu`, which JITs use.
- The darwin payload is the pkg's file for file (`build/check-host-archive.sh`); the subtree holds no Mach-O,
  and nothing outside it is ELF.

## Licences

The pkg and both archives carry `LICENSE.TXT` (LLVM's), `NOTICE`, and `licenses/<work>/` for each work `NOTICE`
names; `build/stage-licenses.sh` lays them down in each slice. The standalone archive has libcxx22's licences in
`deps/libcxx22/`.

- LLVM's third-party texts come out of the source being built. `packaging/licenses/llvm-sources.txt` lists every
  file there with licence words, with a checksum of them, and says what ships for it; a bump that adds, drops or
  changes one stops the build until somebody reads it.
- clang22 links parts of Recaulk into the x86_64 slice, and ships none of its notices, nor does Recaulk ship its
  MacPorts members' own. `packaging/licenses/recaulk/` holds them here, and a clang22 whose Recaulk has a MacPorts
  member not in it stops the build; a MacPorts bump that only edits a notice does not. Exit: when clang22 ships those notices, copy them from it.
- Sparkle's licence (`packaging/licenses/sparkle/`, from the 1.27.3 release shipyard pins) is in the pkg alone, which
  has the updater. Exit: when shipyard's updater carries it.
- libcxx22's own third-party code (Ryu, for one) is libcxx22's to list; `NOTICE` only names it.

## Declared state

- upstream: UPSTREAM_VERSION

## Versioning

- port

An llvm-project bump moves in lockstep: clang-22 builds clang and lld against a released llvm22 of the
same upstream version, so its `llvm-22` manager's bump waits for llvm22's.

## Trust

- trust: none: libraries and developer tools; no TLS

## Bootstrap updates

- clang22 — clang-22 will consume llvm22, so publishing for compiler updates would feed the next clang-22 release back into LLVM. Test the pin on every update. Compiler fixes reach users at the next LLVM release. Use local_release for an urgent fix. Revisit if clang-22 stops following llvm22.
- libcxx22 — clang-22 also ships libcxx22, so following its runtime releases would reopen the same cycle. Each LLVM release requires the tested libcxx22 pin or newer and bundles that runtime in its standalone archive. Existing releases keep their original requirements. Use local_release when an ABI change or runtime fix needs a new LLVM package. Revisit if libcxx22 releases independently.


## Conformance deviations

- macos-runner:release.yml:modern-smoke: installs the pkg and runs its arm64 slice, a JIT included, on Apple Silicon, which no Linux runner can; exit: none while the slice ships
- arm64:usr/local/mavergreen/llvm22/bin/*: remill and baude lift natively on Apple Silicon, and remill's arm64 build runs these tools (llvm-link, llvm-config, llvm-tblgen); revisit if remill drops its arm64 slice or Rosetta lifting is ruled good enough
- arm64:usr/local/mavergreen/llvm22/lib/*: remill's arm64 slice links libLLVM and the static libraries; retires with the line above
- arm64:opt/mavergreen/llvm22/bin/*: the same programs in the Linux host archive, which carries the pkg's payload unchanged; retires with the first line
- arm64:opt/mavergreen/llvm22/lib/*: the same libraries in the Linux host archive; retires with the first line
- pin:build/linux/base-image: the ubuntu:22.04 digest the Linux tree is built in; Renovate moves it, and it ships with the next release instead of cutting one
- unlinked:build/linux/base-image: Docker Hub publishes no notes for an ubuntu:22.04 digest; the pin itself names the image
- standalone-install-name:*/libcxx22/lib/libc++abi.1.dylib: libcxx22 keeps libc++abi's absolute install name so a process loads one libc++abi (revisit: with clang-22's own deviation of the same name)
