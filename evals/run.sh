#!/usr/bin/env bash
# Run the eval suite against this plugin. Each run is a real Claude session, so this uses
# model usage: 5 cases x 3 runs by default. Extra arguments go to `claude plugin eval`,
# e.g. --case brief, --runs 1, --model sonnet.
#
# The judge is Sonnet: the default (Haiku) misjudged line counts and layouts in testing.
#
# Grants: the scanner by its exact path (wildcards do not match it), plus Write/Edit, which
# only the save-no-clobber case lists in its allowed_tools. Fixture setup scripts run with
# --scaffold; they are ours and only write into the eval's temp workspace.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCANNER="$ROOT/skills/overview/scripts/scan-repo.sh"
exec claude plugin eval "$ROOT" --scaffold --trust-plugin --no-publish --ablation none --judge-model sonnet \
  --allow-tools "Bash(bash $SCANNER:*)" Write Edit "$@"
