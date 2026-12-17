#!/usr/bin/env bash
# Run the directory edition's eval cases (directory-edition-evals/). Each run is a real Claude
# session, so this uses model usage: 3 cases x 3 runs by default. Extra arguments go to
# `claude plugin eval`, e.g. --case brief, --runs 1, --model sonnet.
#
# The directory edition cannot ship eval scripts, and `claude plugin eval` reads cases only
# from a folder inside the plugin, so this copies the edition and the cases to a temp folder
# and runs them there. Results are copied back to directory-edition-evals/results/.
# The cases live outside evals/ because `claude plugin eval` finds cases recursively there.
#
# On a default macOS, Linux or WSL install, the main session has no Glob or Grep; only
# subagents that list them (repo-surveyor) get them. An eval session cannot reproduce exactly
# that: by default both have them, and `--disallow-tools Glob Grep` takes them from the
# subagent too. So the surveyor grader is the main check: it fails a skill that does not hand
# its survey to repo-surveyor (the previous version of this edition fails it). Bash is granted
# so that shell use is counted by the no-shell grader rather than just blocked.
#
# Stress test: add `--disallow-tools Glob Grep` to make the survey work with Read alone.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/repo-overview-direval.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
cp -R "$ROOT/directory-edition" "$WORK/plugin"
mkdir -p "$WORK/plugin/evals"
cp -R "$ROOT/evals/fixtures" "$WORK/plugin/evals/"
for c in "$ROOT"/directory-edition-evals/*; do
  [ -d "$c" ] || continue
  case "$(basename "$c")" in results) continue ;; esac
  cp -R "$c" "$WORK/plugin/evals/"   # no trailing slash: BSD cp would copy only the contents
done
rc=0
claude plugin eval "$WORK/plugin" --scaffold --trust-plugin --no-publish --ablation none \
  --judge-model sonnet --allow-tools Bash "$@" || rc=$?
if [ -d "$WORK/plugin/evals/results" ]; then
  mkdir -p "$ROOT/directory-edition-evals/results"
  cp -R "$WORK/plugin/evals/results/." "$ROOT/directory-edition-evals/results/"
fi
exit "$rc"
