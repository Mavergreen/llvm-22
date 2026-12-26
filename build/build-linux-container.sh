#!/bin/sh
# platform: host-agnostic -- runs no macOS tool; meant for Linux x86_64: docker on a runner, podman where docker is absent (rootless on a dev box)
#   usage: build/build-linux-container.sh WORK_DIR
#          Runs build/build-linux.sh inside build/linux/Dockerfile's ubuntu 22.04 baseline, with this
#          checkout read-only at /src, the installed shipyard prefix (SHIPYARD_SCRIPTS's) at its own path,
#          and WORK_DIR as /work (MAVERICKS_WORK), where the tree, the source and the clang22 cache land.
#          Prints the tree's path under WORK_DIR last.
set -eu
[ $# -eq 1 ] || { echo 'usage: build-linux-container.sh WORK_DIR' >&2; exit 2; }
H="$(cd "$(dirname "$0")/.." && pwd)"
: "${SHIPYARD_SCRIPTS:?need shipyard}"
SP="$(cd "$SHIPYARD_SCRIPTS/../../../.." && pwd)"   # the shipyard prefix: <prefix>/share/cmake/MavericksShipyard/scripts
[ -x "$SP/bin/shipyard-cmake" ] || { echo "build-linux-container: no shipyard prefix at $SP" >&2; exit 1; }
mkdir -p "$1"; W="$(cd "$1" && pwd)"
if command -v docker >/dev/null 2>&1; then C=docker; else C=podman; fi
"$C" build -q -t llvm22-linux-build --build-arg "BASE_IMAGE=$(cat "$H/build/linux/base-image")" "$H/build/linux" >&2
"$C" run --rm -v "$H:/src:ro" -v "$SP:$SP:ro" -v "$W:/work" -w /src \
  -e "SHIPYARD_SCRIPTS=$SHIPYARD_SCRIPTS" -e "PATH=$SP/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
  -e MAVERICKS_WORK=/work -e MAVERICKS_BUILD_ROOT=/work/mm-build -e HOME=/work/home \
  -e MAVERGREEN_CLANG22_CACHE=/work/clang22-cache -e MAVERGREEN_PKG_CACHE=/work/pkgs \
  -e "MAVERICKS_JOBS=${MAVERICKS_JOBS:-}" -e "SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(sh "$SHIPYARD_SCRIPTS/source-date-epoch.sh")}" \
  -e GIT_CONFIG_COUNT=1 -e GIT_CONFIG_KEY_0=safe.directory -e GIT_CONFIG_VALUE_0=/src \
  llvm22-linux-build sh build/build-linux.sh > "$W/build-linux.out"
tail -1 "$W/build-linux.out" | sed "s#^/work#$W#"
