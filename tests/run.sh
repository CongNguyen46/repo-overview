#!/usr/bin/env bash
# Regression tests for skills/overview/scripts/scan-repo.sh.
#
# Usage: bash tests/run.sh
#
# Builds small fixture repositories in a temp directory, runs the scanner on each,
# and checks its output. It covers the security properties (untrusted git config,
# symlinks, secret values) as well as correctness edge cases. Works with bash 3.2
# (macOS) and GNU or BSD userland; needs git.

set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCAN="$ROOT/skills/overview/scripts/scan-repo.sh"
WORK="$(mktemp -d 2>/dev/null || mktemp -d -t scantest)"
trap 'rm -rf "$WORK"' EXIT

# Build fixtures with git's defaults, not the developer's: a global signing
# setting, hook path or excludes file would otherwise break or skew them.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

PASS=0
FAIL=0
OUT=""

ok()   { PASS=$((PASS + 1)); printf '  ok    %s\n' "$1"; }
fail() {
  FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1"; [ -n "${2:-}" ] && printf '        %s\n' "$2"
  # In GitHub Actions, also report it as an annotation, which anyone can read without
  # access to the logs. Newlines would end the annotation early, so flatten them.
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    printf '::error title=%s::%s\n' "$(printf '%s' "$1" | tr '\n:,' '   ')" "$(printf '%s' "${2:-}" | tr '\n' ' ')"
  fi
  return 0
}

# Run the scanner with a watchdog (macOS has no `timeout`). Sets OUT and RC.
scan() {
  local out="$WORK/out.$$" limit=30 waited=0 pid
  bash "$SCAN" "$@" > "$out" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$waited" -ge "$limit" ]; then
      kill "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      OUT="$(cat "$out")"
      RC=124
      return
    fi
    sleep 1
    waited=$((waited + 1))
  done
  wait "$pid"
  RC=$?
  OUT="$(cat "$out")"
}

has()     { printf '%s\n' "$OUT" | grep -qF -- "$2" && ok "$1" || fail "$1" "expected to find: $2"; }
lacks()   { printf '%s\n' "$OUT" | grep -qF -- "$2" && fail "$1" "must not contain: $2" || ok "$1"; }
has_re()  { printf '%s\n' "$OUT" | grep -qE -- "$2" && ok "$1" || fail "$1" "expected to match: $2"; }

# Print one "## <name>" section of OUT.
section_of() { printf '%s\n' "$OUT" | awk -v s="## $1" 'index($0, s) == 1 { on = 1; next } /^## / { on = 0 } on'; }

g() { git -c user.name=test -c user.email=test@example.com -c init.defaultBranch=main -c core.fsmonitor=false "$@"; }

new_repo() {
  local d="$WORK/$1"
  mkdir -p "$d"
  ( cd "$d" && g init -q . )
  printf '%s' "$d"
}

# A fixture that fails to commit would make later checks fail for the wrong
# reason, so stop with git's own error instead.
commit_all() {
  local err
  if ! err="$( (cd "$1" && g add -A && g commit -qm fixture) 2>&1 )"; then
    printf 'error: could not commit fixture %s:\n%s\n' "$1" "$err" >&2
    exit 1
  fi
}

# ------------------------------------------------------------------ fixtures
echo "Building fixtures in $WORK"

# 1. Hostile repo: payloads that a careless scanner would trigger or leak.
HOSTILE="$(new_repo hostile)"
(
  cd "$HOSTILE" || exit 1
  mkdir -p "a b" env/conf src .github/workflows
  echo '{"scripts":{"dev":"vite","test":"vitest run"}}' > "a b/package.json"
  echo 'export const x = 1' > env/conf/index.ts
  ln -s /dev/zero big.js
  ln -s /etc/hosts .nvmrc
  printf 'export API_TOKEN=tok_value_should_not_print\nDB_URL=postgres://user:pw@host/db\n' > .env.example
  echo 'SECRET=hunter2_should_not_print' > .env
  echo 'class FooTest {}' > src/FooTest.java
  echo 'class Latest {}' > src/latest.java
  printf 'name: CI\non:\n    push:\n      branches: [main]\n    pull_request:\n' > .github/workflows/ci.yml
  printf 'name: Nightly\non: [schedule, workflow_dispatch]\n' > .github/workflows/nightly.yml
  echo 'scratch/' > .gitignore
  mkdir -p scratch && echo 'print(1)' > scratch/main.py
)
commit_all "$HOSTILE"
# Set the payload only after committing, so building the fixture never runs it.
( cd "$HOSTILE" && git config core.fsmonitor "touch '$WORK/PWNED'" )

# 2. Monorepo with repeated package layouts.
MONO="$(new_repo mono)"
(
  cd "$MONO" || exit 1
  echo '{"name":"root","private":true,"scripts":{"build":"turbo run build"}}' > package.json
  for p in alpha beta gamma delta epsilon; do
    mkdir -p "packages/$p/src"
    echo "{\"name\":\"$p\"}" > "packages/$p/package.json"
    echo "export const $p = 1" > "packages/$p/src/index.ts"
  done
  printf '{\n  "a": 1,\n  "b": 2,\n  "c": 3,\n  "d": 4\n}\n' > data.json
)
commit_all "$MONO"

# 2b. Claude Code plugin marketplace: a root plugin plus one nested under plugins/.
PLUGIN="$(new_repo plugin)"
(
  cd "$PLUGIN" || exit 1
  mkdir -p .claude-plugin agents commands hooks plugins/extra/.claude-plugin plugins/extra/skills/lint
  echo '{"name":"demo","version":"1.0.0"}' > .claude-plugin/plugin.json
  echo '{"name":"demo-market","plugins":[]}' > .claude-plugin/marketplace.json
  for k in alpha beta gamma delta; do
    mkdir -p "skills/$k"
    printf -- '---\nname: %s\n---\n' "$k" > "skills/$k/SKILL.md"
  done
  echo '# explorer' > agents/explorer.md
  echo '# run' > commands/run.md
  echo '{}' > hooks/hooks.json
  echo '{"name":"extra"}' > plugins/extra/.claude-plugin/plugin.json
  echo '# lint' > plugins/extra/skills/lint/SKILL.md
)
commit_all "$PLUGIN"

# 2c. Ordinary project whose agents/ folder is documentation, not a plugin.
NOTPLUGIN="$(new_repo notplugin)"
(
  cd "$NOTPLUGIN" || exit 1
  mkdir -p agents src
  echo '# Support agents handbook' > agents/handbook.md
  echo 'print("hi")' > src/main.py
)
commit_all "$NOTPLUGIN"

# 2d. Filenames that look like command options. GNU tools read options after other
# arguments too, so a careless scanner would run `sed -f x/.env.example` (a sed script
# from the repo, here one that writes to a file outside it) or `wc -z.py`.
VICTIM="$WORK/victim.txt"
printf 'precious data\n' > "$VICTIM"
DASH="$(new_repo dash)"
(
  cd "$DASH" || exit 1
  mkdir -p -- -fx x -e -c a=b
  printf 'PORT=3000\n' > -fx/.env.example
  printf 'w %s\n' "$VICTIM" > x/.env.example
  printf 'a = 1\nb = 2\nc = 3\n' > main.py
  printf 'z = 1\n' > ./-z.py
  printf 'build:\n\techo build\n' > -e/Makefile
  mkdir -p .github/workflows
  for i in 01 02 03 04 05 06 07 08 09 10 11; do printf 'name: a%s\non: push\n' "$i" > ".github/workflows/a$i.yml"; done
  printf 'name: Tests\non: [push, pull_request]\n' > .github/workflows/tests.yml
  echo '{"name":"dash","scripts":{"dashtask":"echo hi"}}' > -c/package.json
  mkdir -p -- --n
  echo '{"name":"dashn","scripts":{"nodetask":"echo n"}}' > --n/package.json
  printf '[project.scripts]\ndashcli = "dash:main"\n' > a=b/pyproject.toml
)
commit_all "$DASH"

# 2e. A file named like wc's --files0-from option, next to a symlink to /dev/zero.
DASHHANG="$(new_repo dashhang)"
(
  cd "$DASHHANG" || exit 1
  printf 'x = 1\n' > ./--files0-from=zz.py
  ln -s /dev/zero zz.py
  printf 'y = 1\n' > main.py
  printf 'password: a\ntoken: b\nkey: c\n' > secrets.yaml
)
commit_all "$DASHHANG"

# 2f. A folder name with a line break followed by "..": a scanner that splits its file list
# on newlines turns "a<LF>../secret/package.json" into "../secret/package.json", a file
# outside the repo. The neighbour folder below must never be read.
NL="$WORK/nl"
mkdir -p "$NL/secret"
echo '{"name":"neighbour","scripts":{"leaked-script":"echo leaked"}}' > "$NL/secret/package.json"
printf 'LEAKED_VAR=1\n' > "$NL/secret/.env.example"
NLREPO="$(new_repo nl/inner)"
(
  cd "$NLREPO" || exit 1
  d="a
.."
  mkdir -p "$d/secret"
  echo '{"name":"decoy","scripts":{"decoy":"x"}}' > "$d/secret/package.json"
  printf 'DECOY=1\n' > "$d/secret/.env.example"
  echo 'print(1)' > main.py
)
commit_all "$NLREPO"
NLPLAIN="$WORK/nl/plain"
mkdir -p "$NLPLAIN" && cp -R "$NLREPO/." "$NLPLAIN/" && rm -rf "$NLPLAIN/.git"

# 3. Plain folder (no git) with dependency and virtualenv folders.
PLAIN="$WORK/plain"
mkdir -p "$PLAIN/src" "$PLAIN/node_modules/dep" "$PLAIN/venv"
echo 'print("hi")' > "$PLAIN/src/main.py"
echo 'module.exports = 1' > "$PLAIN/node_modules/dep/index.js"
touch "$PLAIN/venv/pyvenv.cfg"
mkdir -p "$PLAIN/build" "$PLAIN/out"
echo 'x = 1' > "$PLAIN/build/gen.py"
echo 'y = 1' > "$PLAIN/out/gen.py"
echo 'x = 1' > "$PLAIN/venv/site.py"

# 4. Empty folder.
EMPTY="$WORK/empty"
mkdir -p "$EMPTY"

# ------------------------------------------------------------------ tests
echo
echo "Security"
scan "$HOSTILE"
[ "$RC" -ne 124 ] && ok "finishes despite a symlink to /dev/zero" || fail "finishes despite a symlink to /dev/zero" "scanner timed out"
[ "$RC" -eq 0 ] && ok "exits 0 on the hostile repo" || fail "exits 0 on the hostile repo" "exit code $RC"
[ ! -e "$WORK/PWNED" ] && ok "repo git config (core.fsmonitor) is never executed" || fail "repo git config (core.fsmonitor) is never executed" "payload ran"
lacks "symlinked .nvmrc -> /etc/hosts is not read" "localhost"
lacks "real .env value is never printed" "hunter2_should_not_print"
lacks "env template values are never printed (1)" "tok_value_should_not_print"
lacks "env template values are never printed (2)" "postgres://"
has   "committed .env is flagged as tracked" ".env  [tracked in git]"

echo
echo "Correctness (hostile repo)"
has   "env template variable names are listed, export prefix handled" "API_TOKEN DB_URL"
has   "package.json in a path with spaces is read" "a b/package.json:"
has   "scripts from that package.json are listed" "test: vitest run"
has_re "source in env/ (not a virtualenv) is counted" "^TypeScript +1 "
TESTS="$(section_of Tests)"
printf '%s\n' "$TESTS" | grep -q 'test-like files: 1$' \
  && ok "FooTest.java is a test; latest.java is not" \
  || fail "FooTest.java is a test; latest.java is not" "got: $(printf '%s\n' "$TESTS" | head -1)"
has   "indented workflow triggers are parsed" "ci.yml -> name: CI | triggers: push pull_request"
has   "inline workflow triggers are parsed" "nightly.yml -> name: Nightly | triggers: schedule workflow_dispatch"
lacks "gitignored folder is excluded from a whole-repo scan" "scratch/"

echo
echo "Targets and modes"
scan "$HOSTILE/scratch"
has   "gitignored target falls back to find" "listing: find (target is gitignored or untracked)"
has   "gitignored target still finds its files" "files_scanned: 1 "
scan --classify "$HOSTILE/src" "$HOSTILE/src/FooTest.java" "$WORK/nope" "$HOSTILE/a b"
has   "--classify reports a directory" "dir	$HOSTILE/src"
has   "--classify reports a file" "file	$HOSTILE/src/FooTest.java"
has   "--classify reports a missing path" "none	$WORK/nope"
has   "--classify handles spaces" "dir	$HOSTILE/a b"
scan "$WORK/does-not-exist"
[ "$RC" -eq 1 ] && ok "missing target exits 1" || fail "missing target exits 1" "exit code $RC"
has   "missing target explains the error" "error: not a directory"
scan "$EMPTY"
has   "empty target is reported" "No files found."

echo
echo "Non-git folder"
scan "$PLAIN"
has   "non-git listing is labeled" "listing: find (no .gitignore filtering)"
has   "only source counts (node_modules, venv, build and out excluded)" "files_scanned: 1 "
has_re "python source is counted" "^Python +1 "

echo
echo "Monorepo"
scan "$MONO"
has   "repeated manifests are collapsed" "packages/*/package.json  (x5)"
has   "repeated entry points are collapsed" "packages/*/src/index.ts  (x5)"
has   "monorepo is signaled" "monorepo signal: 6 package manifests found"
has   "root scripts are listed first" "package.json:"
has_re "JSON gets a share but no code_share" "^JSON .* -$"
has_re "TypeScript code_share is 100% (JSON excluded)" "^TypeScript +5 +5 .* 100\.0%$"

echo
echo "Claude Code plugins"
scan "$PLUGIN"
MANI="$(section_of 'Manifests and build files')"
ENTRY="$(section_of 'Entry point candidates')"
printf '%s\n' "$MANI" | grep -qx '.claude-plugin/plugin.json' \
  && ok "plugin.json is a manifest" || fail "plugin.json is a manifest" "got: $MANI"
printf '%s\n' "$MANI" | grep -qx '.claude-plugin/marketplace.json' \
  && ok "marketplace.json is a manifest" || fail "marketplace.json is a manifest" "got: $MANI"
printf '%s\n' "$MANI" | grep -qx 'plugins/extra/.claude-plugin/plugin.json' \
  && ok "nested plugin.json is a manifest" || fail "nested plugin.json is a manifest" "got: $MANI"
for want in 'skills/*/SKILL.md  (x4)' agents/explorer.md commands/run.md hooks/hooks.json plugins/extra/skills/lint/SKILL.md; do
  printf '%s\n' "$ENTRY" | grep -qxF -- "$want" \
    && ok "entry point: $want" || fail "entry point: $want" "got: $ENTRY"
done
scan "$NOTPLUGIN"
ENTRY="$(section_of 'Entry point candidates')"
printf '%s\n' "$ENTRY" | grep -qF agents/handbook.md \
  && fail "agents/*.md is not an entry point without a plugin manifest" "got: $ENTRY" \
  || ok "agents/*.md is not an entry point without a plugin manifest"

echo
echo "Filenames that look like options"
scan "$DASH"
[ "$RC" -eq 0 ] && ok "scan of option-like names exits 0" || fail "scan of option-like names exits 0" "exit code $RC"
[ "$(cat "$VICTIM")" = "precious data" ] && ok "a repo sed script never runs (file outside the repo intact)" \
  || fail "a repo sed script never runs (file outside the repo intact)" "victim now: $(wc -c < "$VICTIM") bytes"
has_re "-z.py does not zero the line counts" "^Python +2 +4 "
has   "env template in a dash folder is read" "PORT"
has   "Makefile in a dash folder is read" "  build"
has   "package.json in a dash folder is read" "  dashtask: echo hi"
has   "pyproject in an a=b folder is read" "dashcli"
has   "test workflows come first even after 10 others" ".github/workflows/tests.yml -> name: Tests"
has   "workflows left out are counted" "(+2 more workflows; triggers not shown)"
scan "$DASHHANG"
[ "$RC" -ne 124 ] && ok "a --files0-from= filename cannot hang the scan" || fail "a --files0-from= filename cannot hang the scan" "scanner timed out"
has_re "--files0-from= file is counted" "^Python +2 +2 "
has_re "secrets.yaml is listed but never opened (0 lines counted)" "^YAML +1 +0 "
has   "secrets.yaml is reported as sensitive" "secrets.yaml  [tracked in git]"

echo
echo "Line breaks in names"
for target in "$NLREPO" "$NLPLAIN"; do
  case "$target" in */inner) how="git" ;; *) how="find" ;; esac
  scan "$target"
  [ "$RC" -eq 0 ] && ok "$how: scan exits 0" || fail "$how: scan exits 0" "exit code $RC"
  lacks "$how: a package.json outside the repo is never read" "leaked-script"
  lacks "$how: an .env.example outside the repo is never read" "LEAKED_VAR"
  lacks "$how: no path leaves the repo" "../secret"
  has   "$how: the rest of the repo is still scanned" "main.py"
done

echo
echo "JSON readers (jq, then python3, then node)"
# PATH that hides some tools: a folder of links to every other command on PATH.
path_without() {
  local hide=" $* " dir d f name
  dir="$WORK/path-without-$(printf '%s-' "$@")"
  if [ ! -d "$dir" ]; then
    mkdir -p "$dir"
    local IFS=:
    for d in $PATH; do
      [ -d "$d" ] || continue
      for f in "$d"/*; do
        name="${f##*/}"
        case "$hide" in *" $name "*) continue ;; esac
        [ -x "$f" ] && [ ! -e "$dir/$name" ] && ln -s "$f" "$dir/$name"
      done
    done
  fi
  printf '%s' "$dir"
}
scan_with_path() { OUT="$(PATH="$1" bash "$SCAN" "$MONO" 2>&1)"; RC=$?; }
# Guard against a test that passes by accident: the hidden tools must really be gone.
hidden_ok() {
  local p="$1" t; shift
  for t in "$@"; do
    if PATH="$p" command -v "$t" >/dev/null 2>&1; then
      fail "PATH hides $t" "still found: $(PATH="$p" command -v "$t")"; return
    fi
  done
  ok "PATH hides $*"
}
SCRIPT_LINE="  build: turbo run build"
for reader in jq python3 node; do
  if ! command -v "$reader" >/dev/null 2>&1; then
    echo "  skip  $reader is not installed"
    continue
  fi
  case "$reader" in
    jq)      scan_with_path "$PATH" ;;
    python3) P="$(path_without jq)"; hidden_ok "$P" jq; scan_with_path "$P" ;;
    node)    P="$(path_without jq python3)"; hidden_ok "$P" jq python3; scan_with_path "$P" ;;
  esac
  has "package.json scripts are read with $reader" "$SCRIPT_LINE"
done
# node gets the path after `--`, so a folder named like an option is still read.
if command -v node >/dev/null 2>&1; then
  OUT="$(PATH="$(path_without jq python3)" bash "$SCAN" "$DASH" 2>&1)"
  has "node reads package.json in a folder named --n" "  nodetask: echo n"
fi
P="$(path_without jq python3 node)"; hidden_ok "$P" jq python3 node; scan_with_path "$P"
[ "$RC" -eq 0 ] && ok "no JSON reader still scans" || fail "no JSON reader still scans" "exit code $RC"
has   "no JSON reader says so" "(jq, python3 and node not found: read package.json directly)"
lacks "no JSON reader prints no scripts" "$SCRIPT_LINE"

echo
echo "Temporary folder"
# $TMPDIR unusable (as in a sandbox): fall back to another system folder and still scan.
OLD_TMPDIR="${TMPDIR:-}"
export TMPDIR="$WORK/no-such-dir"
scan "$MONO"
[ "$RC" -eq 0 ] && ok "unusable TMPDIR falls back and scans" || fail "unusable TMPDIR falls back and scans" "exit code $RC"
has   "fallback scan still lists files" "files_scanned:"
# No folder can be created at all: stop with a clear error instead of writing to /.
SHIM="$WORK/shim"; mkdir -p "$SHIM"
printf '#!/bin/sh\nexit 1\n' > "$SHIM/mktemp"; chmod +x "$SHIM/mktemp"
OUT="$(PATH="$SHIM:$PATH" bash "$SCAN" "$MONO" 2>&1)"; RC=$?
[ "$RC" -eq 1 ] && ok "no temp folder exits 1" || fail "no temp folder exits 1" "exit code $RC"
has   "no temp folder explains the error" "error: cannot create a temporary folder"
lacks "no temp folder writes nothing at /" "/files"
if [ -n "$OLD_TMPDIR" ]; then export TMPDIR="$OLD_TMPDIR"; else unset TMPDIR; fi

echo
printf 'Passed: %d  Failed: %d\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
