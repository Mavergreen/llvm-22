#!/bin/sh
# platform: host-agnostic
# spec: INGREDIENTS.md "Conformance deviations" -- keep testing both bootstrap inputs on arm64
set -eu
cd "$(dirname "$0")/.."
workflow=.github/workflows/release.yml
tmp="$(mktemp -d "${TMPDIR:-/tmp}/llvm22-smoke.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
awk '/^      - id: bootstrap$/ { step=1; next }
     step && /^        run: \|$/ { body=1; next }
     body && !/^          / { exit }
     body { print substr($0,11) }' "$workflow" > "$tmp/check"
test -s "$tmp/check" || { echo "missing bootstrap detection" >&2; exit 1; }
grep -Fq 'bootstrap_changed: ${{ steps.bootstrap.outputs.changed }}' "$workflow"
sed -n '/^  modern-smoke:/,/^    runs-on:/p' "$workflow" |
  grep -Fq "|| needs.version-check.outputs.bootstrap_changed == 'yes'"
cd "$tmp"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
git init -q
export GITHUB_OUTPUT="$PWD/output"
record() {
  git add "$1"
  git -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false commit -qm "$1"
}
expect() {
  : > "$GITHUB_OUTPUT"
  GITHUB_EVENT_NAME="$1" BASE="$2" sh -eu check
  test "$(cat output)" = "changed=$3" || { echo "FAIL $1 $2 expected $3, got $(cat output)" >&2; exit 1; }
}
touch README
record README
expect push HEAD no
expect push 0000000000000000000000000000000000000000 yes
expect pull_request '' yes
expect workflow_dispatch '' no
for pin in ninja clang22 libcxx22; do
  mkdir -p "components/$pin"
  echo 1 > "components/$pin/version"
  record "components/$pin"
  case "$pin" in ninja) wanted=no ;; *) wanted=yes ;; esac
  expect push HEAD^ "$wanted"
  expect pull_request HEAD^ "$wanted"
done
echo 'bootstrap-smoke OK'
