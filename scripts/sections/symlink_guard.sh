#!/usr/bin/env bash
# scripts/sections/symlink_guard.sh
#
# Pre-flight guard against PR-controlled symlinks at artifact paths.
#
# The review pipeline writes its working artifacts (pr.json, review-corpus.md,
# classification.json, linked-sources.md, ...) into CWD, which is the reviewed
# PR's checkout. Shell `>` redirects and Python writes both follow symlinks, so
# a PR containing a tracked symlink at one of those artifact names would redirect
# the write to the symlink's target on the runner. On persistent self-hosted
# runners this could clobber files outside the workspace. See issue #406.
#
# This module exposes one function:
#   pr_reviewer_check_artifact_symlinks
# which fails (non-zero exit) if any entry in the canonical artifact-name set
# exists in the current directory and is a symlink.

# Hard-fail on errors, undefined variables, and pipeline failures while this
# guard runs. The caller (run_review.sh) already sets these, but we re-assert
# them so this file is safe to source standalone (e.g. from tests).
set -euo pipefail

# Canonical artifact-name set: every filename the review pipeline writes into
# CWD. Keep this list aligned with the writers in scripts/sections/*.sh and
# scripts/*.py. Grouped by purpose for readability.
_PR_REVIEWER_ARTIFACT_NAMES=(
  # PR context (context.sh)
  pr.json
  pr-object.json
  pr-body.txt
  pr-files.json
  pr-files.raw.json
  # Corpus assembly (corpus.sh)
  review-corpus.md
  review-corpus.body.md
  review-corpus.diff.md
  # Standards / repo context
  standards-context.md
  manifest-context.md
  image-digest-context.md
  # Repository analysis (impact.sh, history capture)
  repo-history.md
  repo-history.part
  repo-impact.md
  repo-impact.combined.txt
  # Enrichment / classification
  enrichment.json
  classification.json
  classification.cache.json
  resolve-findings.json
  # Linked sources / issues
  linked-sources.md
  linked-issues.md
  linked-issues.json
  linked-issue.raw.json
  linked-issue.filtered.json
  # Evidence / tool harness
  evidence-providers.json
  evidence-providers.md
  tool-harness.json
  tool-harness.md
  # Review output
  ai-output.json
  review-output.md
  review-body.md
  summary.md
  escalation-reason.md
  # Auxiliary working files
  terms.txt
  terms.all.txt
  urls.txt
  urls.all.txt
  version-hints.txt
  version-hints.truncated.txt
  verdict.txt
  compare-shas.txt
  ghcr-images.txt
  analysis_engine.txt
)

# pr_reviewer_check_artifact_symlinks
#
# Refuses to proceed if any canonical artifact path in CWD is a symlink.
# Regular files (including files written by a previous run) are left alone —
# the pipeline is expected to overwrite them. The check is run from CWD, which
# is the reviewed PR's checkout directory.
pr_reviewer_check_artifact_symlinks() {
  local cwd
  cwd="$(pwd -P 2>/dev/null || pwd)"
  local found=()
  local name
  for name in "${_PR_REVIEWER_ARTIFACT_NAMES[@]}"; do
    if [ -e "$name" ] || [ -L "$name" ]; then
      # [[ -L ]] catches dangling symlinks too; -e alone would not.
      if [ -L "$name" ]; then
        found+=("$name")
      fi
    fi
  done

  if [ "${#found[@]}" -gt 0 ]; then
    local joined
    joined="$(printf '%s, ' "${found[@]}")"
    joined="${joined%, }"
    # Use stderr directly so the message reaches the runner log even if the
    # caller has not yet sourced common.sh (which defines `log`/`error`).
    printf 'ERROR: refusing to run: tracked symlink(s) present at artifact path(s) in %s: %s\n' "$cwd" "$joined" >&2
    printf '       These would redirect the pipeline'\''s writes outside the workspace.\n' >&2
    printf '       Remove the symlink(s) or rename the artifact target(s) and retry.\n' >&2
    return 1
  fi
}