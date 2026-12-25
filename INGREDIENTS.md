# Build ingredients

Everything baked into the shipped llvm22 `.pkg` and standalone archive, where it is pinned, and how a
change to it reaches a release. The own upstream is LLVM; an own-upstream bump cuts
`<upstream>-mavericks.1`, an ingredient bump a `-mavericks.(N+1)` repackage of the same upstream.

| Ingredient | Pinned in | Renovate | On a bump |
|---|---|---|---|
| LLVM source (own upstream) | `UPSTREAM_VERSION` | ✅ customManager → `github-tags` on `llvm/llvm-project`, capped `<23` | `-mavericks.1`; clang-22's own `llvm-22` bump waits for this release (lockstep) |
| clang22 (the compiler; carries Recaulk through its `clang.cfg`) | `components/clang22/version` | ✅ `github-releases` on `Mavergreen/clang-22`, `-mavericks.N` versioning | declared state → `-mavericks.(N+1)` |
| libcxx22 (`libc++.1.dylib`, linked by every image and required by the pkg) | `components/libcxx22/version` (its pkg verified by `fetch_product_pkg.sh` against that release's `SHA256SUMS`) | ✅ same manager as clang22 | declared state → `-mavericks.(N+1)`; the pkg's floor is this version |
| LLVM release-signing keys | `keys/llvm-release.asc` | ❌ **untrackable**: LLVM's release-key bundle (https://releases.llvm.org/release-keys.asc) has no version or datasource to compare; refreshed by hand, as clang-22's | not watched; a stale bundle fails `gpg --verify` loudly, never silently |
| MacOSX10.9 SDK, Sparkle | `Mavergreen/shipyard@v1` | ✅ github-actions manager | content moves with `@v1` |

Patches (`patches/*.patch`, applied by shipyard's `apply_patches.sh`), byte copies of clang-22's
(d1b80a0), the four that touch LLVM proper; clang-22 drops them once it builds against llvm22:
`0001-arm64e-x1-tbd.patch` (ld64.lld and llvm-objdump read macOS 27's SDK stubs; upstream's),
`0008-llvm-objcopy-macho-refuse-header-overflow.patch` (llvm-install-name-tool refuses load commands that
outgrow the header pad; ours), `0011-llvm-coro-frame-stable-alloca-sort.patch` (a coroutine frame's
layout depends on the IR alone, so Linux- and Mac-hosted builds agree; ours), and
`0012-llvm-objcopy-macho-reexport-dylib.patch` (llvm-install-name-tool edits a dylib that re-exports
another, as libcxx22's `libc++.1.dylib` does; ours).

Test-only, not shipped and so not in the declared state (a bump releases nothing): the 10.9 acceptance
job's find_package consumer runs under the family's cmake and shipyard (shipyard's own pins) and ninja
(`components/ninja/version`, ✅ `github-releases` on `Mavergreen/ninja`, `-mavericks.N` versioning).

Not ingredients: `build/`, `tests/` and `packaging/` are this repo's own recipe.

## Declared state

- upstream: UPSTREAM_VERSION
- clang22: components/clang22/version
- libcxx22: components/libcxx22/version

## Versioning

- port

An llvm-project bump moves in lockstep: clang-22 builds clang and lld against a released llvm22 of the
same upstream version, so its `llvm-22` manager's bump waits for llvm22's.

## Trust

- trust: none: libraries and developer tools; no TLS

## Conformance deviations

- standalone-install-name:*/libcxx22/lib/libc++abi.1.dylib: libcxx22 keeps libc++abi's absolute install name so a process loads one libc++abi (revisit: with clang-22's own deviation of the same name)
- libcxx-boundary:usr/local/mavergreen/llvm22/lib/libRemarks.dylib: a one-function C shim (_LLVMRemarkVersion) whose whole symbol table is external, so it holds no libc++; it loads libcxx22's libc++.1.dylib only because every image names it on the link line; exit: when shipyard's libcxx-boundary can prove that an image without local symbols holds no libc++
