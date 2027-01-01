#!/usr/bin/env bash
# Feed the real gate a zero-exit report, changing one field at a time.
set -euo pipefail

unset GITHUB_OUTPUT
RUNNER_TEMP=$(mktemp -d)
export RUNNER_TEMP
trap 'rm -rf "$RUNNER_TEMP"' EXIT

dart() { printf '%s\n' "$probe"; }
export -f dart
export probe

for mode in smoke nightly; do
  baseline=$(jq -c --arg mode "$mode" '
    .timeoutMs = 2000 |
    if $mode == "nightly" then
      .entryPoint = "tool/nightly.dart" | .cases = 1920 | .maxCases = 1920 | .checks = 5760
    else . end
  ' doc/results/passed.json)
  probe=$baseline
  bash tool/ci_search.sh "$mode" >/dev/null

  for change in \
    '.exhausted = "false"' '.exhausted = false' 'del(.exhausted)' \
    '.checks = "0"' '.checks += 0.5' '.checks = -1' '.checks = 0' 'del(.checks)' \
    '.cases -= 1' '.cases |= tostring' '.maxCases += 1' \
    '.violations = "0"' '.violations = 1' '.failures = {}' \
    '.coverage = []' '.missingCoverage = ["late-reply"]' \
    '.strict = "true"' '.status = "sampled"' '.exitCode = 1' \
    '.invariant = null' '.timeoutMs = "2000"' 'del(.maxShrinks)'
  do
    probe=$(jq -c "$change" <<<"$baseline")
    if bash tool/ci_search.sh "$mode" >/dev/null; then
      echo "$mode accepted invalid report with $change" >&2
      exit 1
    fi
  done
done
