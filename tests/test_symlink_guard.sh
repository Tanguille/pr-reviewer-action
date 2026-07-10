#!/usr/bin/env bash
# tests/test_symlink_guard.sh
#
# Regression coverage for issue #406: pre-flight guard against PR-controlled
# symlinks at artifact paths. The guard must:
#   1. Pass cleanly when the workspace contains no symlinks at artifact names.
#   2. Pass cleanly when a regular file (e.g. a leftover from a previous run)
#      exists at an artifact name — the pipeline is expected to overwrite it.
#   3. Fail (non-zero exit) when any canonical artifact path is a symlink,
#      including dangling symlinks whose target does not exist.
#   4. Only inspect CWD; symlinks elsewhere in the tree must not trigger.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tests/_lib/assert.sh
source "${SCRIPT_DIR}/_lib/assert.sh"

PASS=0
FAIL=0

GUARD="${SCRIPT_DIR}/../scripts/sections/symlink_guard.sh"

if [[ -f "$GUARD" ]]; then
  echo "  PASS: guard module exists at scripts/sections/symlink_guard.sh"
  PASS=$((PASS + 1))
else
  echo "  FAIL: guard module missing at $GUARD"
  FAIL=$((FAIL + 1))
fi

cleanup_dirs=()
trap 'rm -rf "${cleanup_dirs[@]:-}"' EXIT

setup_clean_dir() {
  local dir
  dir="$(mktemp -d)"
  cleanup_dirs+=("$dir")
  printf '%s\n' "$dir"
}

# Runs the guard inside the given directory and echoes the exit status.
run_guard_in() {
  local dir="$1"
  ( cd "$dir" && source "$GUARD" && pr_reviewer_check_artifact_symlinks ) >/dev/null 2>&1
  echo $?
}

# --- Case 1: empty workspace passes ---
dir="$(setup_clean_dir)"
status="$(run_guard_in "$dir")"
check "guard passes in an empty workspace" "$status" "0"

# --- Case 2: regular files at artifact names pass (expected to be overwritten) ---
dir="$(setup_clean_dir)"
touch "$dir/pr.json" "$dir/review-corpus.md" "$dir/classification.json" "$dir/linked-sources.md"
status="$(run_guard_in "$dir")"
check "guard passes when artifact names are regular files" "$status" "0"

# --- Case 3: a symlink at one of the canonical artifact names fails ---
dir="$(setup_clean_dir)"
ln -s /etc/passwd "$dir/pr.json"
status="$(run_guard_in "$dir")"
check "guard fails on symlink at pr.json" "$status" "1"

dir="$(setup_clean_dir)"
ln -s /tmp/elsewhere "$dir/review-corpus.md"
status="$(run_guard_in "$dir")"
check "guard fails on symlink at review-corpus.md" "$status" "1"

dir="$(setup_clean_dir)"
ln -s /tmp/elsewhere "$dir/classification.json"
status="$(run_guard_in "$dir")"
check "guard fails on symlink at classification.json" "$status" "1"

dir="$(setup_clean_dir)"
ln -s /tmp/elsewhere "$dir/linked-sources.md"
status="$(run_guard_in "$dir")"
check "guard fails on symlink at linked-sources.md" "$status" "1"

# --- Case 4: dangling symlink (target missing) also fails ---
dir="$(setup_clean_dir)"
ln -s "$dir/does-not-exist" "$dir/ai-output.json"
status="$(run_guard_in "$dir")"
check "guard fails on dangling symlink at ai-output.json" "$status" "1"

# --- Case 5: symlinks elsewhere in the tree must not trigger ---
dir="$(setup_clean_dir)"
mkdir -p "$dir/subdir"
ln -s /etc/passwd "$dir/subdir/innocent-symlink"
status="$(run_guard_in "$dir")"
check "guard ignores symlinks outside CWD" "$status" "0"

# --- Case 6: a symlink whose name is not a known artifact must not trigger ---
dir="$(setup_clean_dir)"
ln -s /etc/passwd "$dir/random-name.md"
status="$(run_guard_in "$dir")"
check "guard ignores symlinks at non-artifact names" "$status" "0"

# --- Case 7: failure message names the offending artifact(s) so the operator
#              can locate and remove them ---
dir="$(setup_clean_dir)"
ln -s /etc/passwd "$dir/pr.json"
output="$(cd "$dir" && source "$GUARD" && pr_reviewer_check_artifact_symlinks 2>&1 || true)"
check_contains "error message names the offending artifact" "$output" "pr.json"

# --- Case 8: multiple symlinks are all reported in one pass ---
dir="$(setup_clean_dir)"
ln -s /etc/passwd "$dir/pr.json"
ln -s /etc/hosts "$dir/classification.json"
output="$(cd "$dir" && source "$GUARD" && pr_reviewer_check_artifact_symlinks 2>&1 || true)"
check_contains "first offending artifact is reported" "$output" "pr.json"
check_contains "second offending artifact is reported" "$output" "classification.json"

echo
echo "PASS=$PASS FAIL=$FAIL"
if [[ "$FAIL" -ne 0 ]]; then
  echo "Symlink-guard tests FAILED."
  exit 1
fi
echo "All symlink-guard checks passed."