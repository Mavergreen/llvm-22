#!/bin/sh
# platform: host-agnostic
# spec: INGREDIENTS.md "Declared state" and "Bootstrap updates"
set -eu
cd "$(dirname "$0")/.."
. build/msc.sh
tmp="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-release.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/build"
cp INGREDIENTS.md UPSTREAM_VERSION "$tmp/"
cp build/msc.sh build/versions.sh "$tmp/build/"
cp -R components "$tmp/"
cd "$tmp"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE MAVERICKS_UPSTREAM_FILE LOCAL_RELEASE
export MAVERICKS_ROOT="$PWD" REPO_ROOT="$PWD"
export GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/main
git init -q
record() {
  git add .
  git -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false commit -qm "$1"
}
record baseline
tag="$(cat UPSTREAM_VERSION)-mavericks.1"
git tag "$tag"
digest="$(sh "$SHIPYARD_SCRIPTS/release-state.sh")"
MAVERICKS_RELEASES_RAW="$(printf '%s\tfalse\tMavergreen-State: %s' "$tag" "$digest")"
export MAVERICKS_RELEASES_RAW

expect() {
  result="$(sh "$SHIPYARD_SCRIPTS/release-decision.sh" --product llvm22 --repo Mavergreen/llvm-22)"
  echo "$result" | grep -qx "publish=$1" || { echo "FAIL $2 expected publish=$1, got $result" >&2; exit 1; }
}
expect no baseline
for product in clang22 libcxx22 both successive; do
  if [ "$product" != successive ]; then git checkout "$tag" -- components; fi
  case "$product" in
    both|successive) pins='clang22 libcxx22' ;;
    *) pins=$product ;;
  esac
  for pin in $pins; do
    file="components/$pin/version"
    next="$(awk -F. '{sub(/[0-9]+$/, $NF+1); print}' "$file")"
    echo "$next" > "$file"
  done
  record "$product"
  expect no "$product"
  pr="$(GITHUB_EVENT_NAME=pull_request GITHUB_REF=refs/pull/1/merge sh "$SHIPYARD_SCRIPTS/release-decision.sh" --product llvm22 --repo Mavergreen/llvm-22 --as-main)"
  echo "$pr" | grep -qx 'as_main_publish=no' || { echo "FAIL $product PR: $pr" >&2; exit 1; }
done
(
  . build/versions.sh
  test "$LIBCXX22_VERSION" = "$next"
  test "$CLANG22_PIN" = "$PWD/components/clang22"
)
[ $? -eq 0 ] || exit 1
(export GITHUB_EVENT_NAME=workflow_dispatch LOCAL_RELEASE=true GITHUB_TRIGGERING_ACTOR=maintainer; expect yes dispatch)
[ $? -eq 0 ] || exit 1
echo '# packaging change' >> build/versions.sh
record packaging
expect yes packaging
git checkout "$tag" -- build/versions.sh
awk -F. '{sub(/[0-9]+$/, $NF+1); print}' UPSTREAM_VERSION > next
mv next UPSTREAM_VERSION
record upstream
expect yes upstream
echo 'bootstrap-release OK'
