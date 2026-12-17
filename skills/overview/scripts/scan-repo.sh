#!/usr/bin/env bash
# scan-repo.sh — collect deterministic facts about a repository for /overview.
#
# Usage:
#   scan-repo.sh [TARGET_DIR]          scan TARGET_DIR (default: current directory)
#   scan-repo.sh --classify TOKEN...   print "dir|file|none<TAB>TOKEN" for each token
#
# Output: plain-text sections headed "## <name>", each bounded in length,
# so the result stays small enough to read in one pass.
#
# Read-only and safe on untrusted repos: git runs with fsmonitor disabled,
# symlinks and special files are never read, and only variable NAMES (never
# values) are printed from env templates.
#
# Requirements: bash 3.2+, find, awk, sort, wc, xargs. Uses git, jq, python3 or
# node when present; works without them.

set -u
export LC_ALL=C

# Never let the scanned repo's own git config run commands (core.fsmonitor).
git() { command git -c core.fsmonitor=false -c core.untrackedCache=false "$@"; }

if [ "${1:-}" = "--classify" ]; then
  shift
  for t in "$@"; do
    if [ -d "$t" ]; then printf 'dir\t%s\n' "$t"
    elif [ -e "$t" ]; then printf 'file\t%s\n' "$t"
    else printf 'none\t%s\n' "$t"; fi
  done
  exit 0
fi

TARGET="${1:-.}"
if [ ! -d "$TARGET" ]; then
  echo "error: not a directory: $TARGET" >&2
  exit 1
fi
cd "$TARGET" || exit 1

# Scratch folder. Try $TMPDIR first, then the usual system folders: sandboxes often block the
# default one. Never continue without it: an empty $TMP would put the scratch files at /.
TMP=""
for base in "${TMPDIR:-}" /tmp /private/tmp /var/tmp; do
  [ -n "$base" ] && [ -d "$base" ] || continue
  TMP="$(mktemp -d "${base%/}/scanrepo.XXXXXX" 2>/dev/null)" && [ -d "$TMP" ] && break
  TMP=""
done
if [ -z "$TMP" ]; then
  echo "error: cannot create a temporary folder (tried \$TMPDIR, /tmp, /private/tmp, /var/tmp); set TMPDIR to a writable folder" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT
FILES="$TMP/files"

# Real env files, keys and credential stores: listed by path, never opened (not even to
# count lines).
SENSITIVE_RE='(^|/)\.env(\.[A-Za-z0-9_-]+)?$|(^|/)[^/]*\.(pem|key|p12|pfx|jks|keystore)$|(^|/)id_(rsa|dsa|ecdsa|ed25519)$|(^|/)(credentials|secrets?)(\.[a-z]+)?\.(json|ya?ml|toml)$|(^|/)\.npmrc$|(^|/)\.pypirc$'

# Folders never worth scanning (dependencies, build output, caches).
EXCLUDE_RE='(^|/)(node_modules|vendor|bower_components|\.git|dist|target|\.venv|__pycache__|\.next|\.nuxt|\.svelte-kit|\.turbo|\.cache|\.gradle|\.idea|\.vscode|Pods|DerivedData|\.terraform|\.tox|\.mypy_cache|\.pytest_cache|coverage)/'
# Generic names are excluded at the target root only when they are clearly not source:
# env/ and venv/ when they hold a virtualenv (pyvenv.cfg).
for d in env venv; do
  [ -f "$d/pyvenv.cfg" ] && EXCLUDE_RE="$EXCLUDE_RE|^$d/"
done

section() { printf '\n## %s\n' "$1"; }

# Print "(none found)" when a section produced no lines.
or_none() { awk '{ print; n++ } END { if (!n) print "(none found)" }'; }

# Print paths sorted shallowest first, so root-level files come before nested ones.
by_depth() { awk -F/ '{ print NF "\t" $0 }' | sort -t "$(printf '\t')" -k1,1n -k2,2 | cut -f2-; }

# True for a regular file that is not a symlink (never follow links out of the repo).
is_plain_file() { [ -f "$1" ] && [ ! -L "$1" ]; }

# Collapse paths that repeat across sibling folders (common in monorepos):
#   packages/a/src/index.ts, packages/b/src/index.ts, ... -> packages/*/src/index.ts  (x42)
# Applies once a pattern occurs 4+ times; other paths print unchanged, in order.
collapse() {
  awk -F/ '
    { line[NR] = $0
      if (NF >= 3) { k = $1 "/*"; for (i = 3; i <= NF; i++) k = k "/" $i; key[NR] = k; cnt[k]++ } }
    END {
      for (i = 1; i <= NR; i++) {
        k = key[i]
        if (k != "" && cnt[k] >= 4) { if (!(k in done)) { printf "%s  (x%d)\n", k, cnt[k]; done[k] = 1 } }
        else print line[i]
      }
    }'
}

# ---------------------------------------------------------------- file list
# Repo paths come from an untrusted repo and may start with "-" or contain "=": never pass one
# where a tool could read it as an option or an awk assignment. Use `--`, or `< "$f"`.
list_with_find() {
  # Prune heavy folders instead of walking them; EXCLUDE_RE filters the rest.
  find . \( -name node_modules -o -name .git -o -name vendor -o -name target -o -name dist \
         -o -name .venv -o -name __pycache__ -o -name .next -o -name Pods -o -name build \
         -o -name out \) -prune \
         -o -type f -print0 2>/dev/null | tr '\n\0' '\001\n' | sed 's|^\./||'
}

IS_GIT=0
LISTING="find (no .gitignore filtering)"
if command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  IS_GIT=1
  git ls-files -co --exclude-standard -z -- . 2>/dev/null | tr '\n\0' '\001\n' > "$FILES.raw"
  LISTING="git (respects .gitignore)"
  if [ ! -s "$FILES.raw" ]; then
    # The target is itself gitignored (e.g. a scratch folder or nested project).
    list_with_find > "$FILES.raw"
    LISTING="find (target is gitignored or untracked)"
  fi
else
  list_with_find > "$FILES.raw"
fi
# Both listings are NUL-separated; a line break inside a name became \001 above, so a name
# like "a<LF>../x" stays one path (that no longer exists) instead of splitting into "../x".
# Keep only regular, non-symlink files that still exist (drops deleted-but-tracked
# files, symlinks to /dev/zero or outside the repo, FIFOs, submodule dirs), and never a
# path that could leave the target ("..", absolute).
grep -Ev "$EXCLUDE_RE" "$FILES.raw" | grep -v '^$' | grep -Ev '(^|/)\.\.(/|$)|^/' | while IFS= read -r f; do
  is_plain_file "$f" && printf '%s\n' "$f"
done > "$FILES"
TOTAL_FILES=$(wc -l < "$FILES" | tr -d ' ')

section "Target"
echo "path: $(pwd)"
echo "name: $(basename "$(pwd)")"
if [ "$IS_GIT" -eq 1 ]; then
  echo "git: yes"
  echo "git_root: $(git rev-parse --show-toplevel 2>/dev/null)"
else
  echo "git: no"
fi
echo "listing: $LISTING"
echo "files_scanned: $TOTAL_FILES (dependency, build and cache folders excluded)"

if [ "$TOTAL_FILES" -eq 0 ]; then
  echo
  echo "No files found. The target is empty or everything is excluded."
  exit 0
fi

# ---------------------------------------------------------------- languages
# Map a path to a language name. Prints nothing for unknown or generated files.
LANG_AWK='
function lang(p,   b, e, n, parts) {
  n = split(p, parts, "/"); b = parts[n]
  if (b ~ /(^|[.-])lock(\.json|\.yaml)?$/ || b ~ /\.lock$/ || b == "package-lock.json" || b ~ /\.min\.(js|css)$/) return ""
  if (b == "Dockerfile" || b ~ /^Dockerfile\./ || b ~ /\.dockerfile$/) return "Dockerfile"
  if (b == "Makefile" || b == "makefile" || b == "GNUmakefile") return "Makefile"
  if (b == "Jenkinsfile") return "Groovy"
  if (b == "CMakeLists.txt") return "CMake"
  if (index(b, ".") == 0) return ""
  e = tolower(b); sub(/^.*\./, "", e)
  if (e == "ts" || e == "mts" || e == "cts") return "TypeScript"
  if (e == "tsx") return "TypeScript (TSX)"
  if (e == "js" || e == "mjs" || e == "cjs") return "JavaScript"
  if (e == "jsx") return "JavaScript (JSX)"
  if (e == "py" || e == "pyi") return "Python"
  if (e == "ipynb") return "Jupyter Notebook"
  if (e == "go") return "Go"
  if (e == "rs") return "Rust"
  if (e == "java") return "Java"
  if (e == "kt" || e == "kts") return "Kotlin"
  if (e == "scala" || e == "sc") return "Scala"
  if (e == "groovy" || e == "gradle") return "Groovy"
  if (e == "c" || e == "h") return "C"
  if (e == "cc" || e == "cpp" || e == "cxx" || e == "hpp" || e == "hh" || e == "hxx") return "C++"
  if (e == "cs") return "C#"
  if (e == "fs" || e == "fsx") return "F#"
  if (e == "vb") return "Visual Basic"
  if (e == "swift") return "Swift"
  if (e == "m" || e == "mm") return "Objective-C"
  if (e == "rb" || e == "erb" || e == "rake") return "Ruby"
  if (e == "php") return "PHP"
  if (e == "dart") return "Dart"
  if (e == "lua") return "Lua"
  if (e == "r") return "R"
  if (e == "jl") return "Julia"
  if (e == "ex" || e == "exs" || e == "heex") return "Elixir"
  if (e == "erl" || e == "hrl") return "Erlang"
  if (e == "hs") return "Haskell"
  if (e == "ml" || e == "mli") return "OCaml"
  if (e == "clj" || e == "cljs" || e == "cljc" || e == "edn") return "Clojure"
  if (e == "zig") return "Zig"
  if (e == "nim") return "Nim"
  if (e == "sol") return "Solidity"
  if (e == "sh" || e == "bash" || e == "zsh") return "Shell"
  if (e == "ps1" || e == "psm1") return "PowerShell"
  if (e == "sql") return "SQL"
  if (e == "html" || e == "htm") return "HTML"
  if (e == "css") return "CSS"
  if (e == "scss" || e == "sass" || e == "less") return "SCSS/Sass/Less"
  if (e == "vue") return "Vue"
  if (e == "svelte") return "Svelte"
  if (e == "astro") return "Astro"
  if (e == "md" || e == "mdx" || e == "rst" || e == "adoc") return "Markdown/Docs"
  if (e == "json" || e == "jsonc") return "JSON"
  if (e == "yml" || e == "yaml") return "YAML"
  if (e == "toml") return "TOML"
  if (e == "xml") return "XML"
  if (e == "tf" || e == "tfvars" || e == "hcl") return "Terraform/HCL"
  if (e == "proto") return "Protocol Buffers"
  if (e == "graphql" || e == "gql") return "GraphQL"
  if (e == "prisma") return "Prisma"
  return ""
}'

section "Languages"
echo "(physical lines incl. blanks/comments; code_share excludes docs, JSON, YAML, TOML, XML)"
awk "$LANG_AWK"' { l = lang($0); if (l != "") print l "\t" $0 }' "$FILES" > "$TMP/langmap"
: > "$TMP/wc"
if [ ! -s "$TMP/langmap" ]; then
  echo "(no files of a recognized language)"
else
  if [ "$TOTAL_FILES" -le 60000 ]; then
    cut -f2- "$TMP/langmap" | grep -Ev "$SENSITIVE_RE" | tr '\n' '\0' | xargs -0 wc -l -- 2>/dev/null \
      | awk '$NF != "total" || NF > 2' > "$TMP/wc"
  else
    echo "(over 60000 files: line counts skipped, file counts only)"
  fi

  # Join file->language with file->lines; sum per language. The 4th column marks
  # code languages (1) versus docs/data formats (0) for code_share.
  awk -F'\t' '
    function is_code(l) { return !(l == "Markdown/Docs" || l == "JSON" || l == "YAML" || l == "TOML" || l == "XML") }
    FNR == NR { lang[$2] = $1; next }
    {
      # wc -l prints "<spaces><count> <path>"; the path may contain spaces.
      rec = $0; sub(/^[ \t]+/, "", rec)
      n = rec + 0; sub(/^[0-9]+[ \t]+/, "", rec)
      if (rec in lang) lines[lang[rec]] += n
    }
    END {
      for (p in lang) files[lang[p]]++
      for (l in files) {
        printf "%s\t%d\t%d\t%d\n", l, files[l], lines[l], is_code(l)
        tl += lines[l]; if (is_code(l)) { cl += lines[l]; cf += files[l] }
      }
      printf "__TOTAL__\t%d\t%d\t%d\n", cf, tl, cl
    }' "$TMP/langmap" "$TMP/wc" > "$TMP/langstats"

  TL=$(awk -F'\t' '$1 == "__TOTAL__" { print $3 }' "$TMP/langstats")
  CL=$(awk -F'\t' '$1 == "__TOTAL__" { print $4 }' "$TMP/langstats")
  CF=$(awk -F'\t' '$1 == "__TOTAL__" { print $2 }' "$TMP/langstats")
  printf '%-22s %8s %10s %7s %11s\n' "language" "files" "lines" "share" "code_share"
  grep -v '^__TOTAL__' "$TMP/langstats" | sort -t "$(printf '\t')" -k3,3nr -k2,2nr | head -25 \
    | awk -F'\t' -v tl="${TL:-0}" -v cl="${CL:-0}" '{
        s = (tl > 0) ? 100 * $3 / tl : 0
        c = ($4 == 1 && cl > 0) ? sprintf("%10.1f%%", 100 * $3 / cl) : sprintf("%11s", "-")
        printf "%-22s %8d %10d %6.1f%% %s\n", $1, $2, $3, s, c }'
  echo "code totals: ${CF:-0} files, ${CL:-0} lines"
fi
UNMAPPED=$((TOTAL_FILES - $(wc -l < "$TMP/langmap" | tr -d ' ')))
echo "other files (binary, assets, unknown types): $UNMAPPED"

# ---------------------------------------------------------------- structure
section "Structure (files per folder, two levels deep; biggest subfolders first)"
echo "./ (root files): $(awk -F/ 'NF == 1' "$FILES" | wc -l | tr -d ' ')"
# Rows: "<top>\t0\t-\t<count>" for a top-level folder, "<top>\t1\t<sub>\t<count>" for a subfolder.
awk -F/ '
  NF == 1 { next }
  { d1[$1]++; if (NF > 2) d2[$1 "\t" $2]++ }
  END {
    for (d in d1) printf "%s\t0\t-\t%d\n", d, d1[d]
    for (d in d2) { split(d, part, "\t"); printf "%s\t1\t%s\t%d\n", part[1], part[2], d2[d] }
  }' "$FILES" \
  | sort -t "$(printf '\t')" -k1,1 -k2,2n -k4,4nr \
  | awk -F'\t' -v MAX=8 '
    function flush() { if (more > 0) printf "    ... +%d more subfolders (%d files)\n", more, morefiles; more = 0; morefiles = 0 }
    $2 == 0 { flush(); shown = 0; printf "%s/  (%d)\n", $1, $4; next }
    { if (shown < MAX) { printf "    %s/%s/  (%d)\n", $1, $3, $4; shown++ } else { more++; morefiles += $4 } }
    END { flush() }' | head -70

section "Root files"
awk -F/ 'NF == 1' "$FILES" | sort | head -40 | or_none

# ---------------------------------------------------------------- manifests
section "Manifests and build files (depth <= 3)"
MANIFEST_RE='(^|/)(package\.json|pnpm-workspace\.yaml|lerna\.json|nx\.json|turbo\.json|deno\.jsonc?|tsconfig\.json|pyproject\.toml|setup\.py|setup\.cfg|requirements[^/]*\.txt|Pipfile|environment\.ya?ml|go\.mod|go\.work|Cargo\.toml|pom\.xml|build\.gradle(\.kts)?|settings\.gradle(\.kts)?|[^/]+\.csproj|[^/]+\.sln|[^/]+\.fsproj|Gemfile|[^/]+\.gemspec|composer\.json|mix\.exs|pubspec\.yaml|Package\.swift|Podfile|[^/]+\.xcodeproj/project\.pbxproj|CMakeLists\.txt|Makefile|meson\.build|BUILD(\.bazel)?|WORKSPACE|MODULE\.bazel|stack\.yaml|[^/]+\.cabal|dune-project|build\.zig|Justfile|justfile|Taskfile\.ya?ml|Rakefile|Procfile|flake\.nix|shell\.nix|default\.nix|gradlew|mvnw|\.claude-plugin/(plugin|marketplace)\.json)$'
awk -F/ 'NF <= 4' "$FILES" | grep -E "$MANIFEST_RE" | by_depth > "$TMP/manifests"
collapse < "$TMP/manifests" | head -40 | or_none
N_PKG=$(grep -Ec '(^|/)(package\.json|pyproject\.toml|go\.mod|Cargo\.toml|pom\.xml|build\.gradle(\.kts)?|[^/]+\.csproj|composer\.json|pubspec\.yaml|mix\.exs)$' "$TMP/manifests" || true)
[ "${N_PKG:-0}" -gt 2 ] && echo "monorepo signal: $N_PKG package manifests found"

section "Lock files (package manager hints)"
grep -E '(^|/)(package-lock\.json|yarn\.lock|pnpm-lock\.yaml|bun\.lockb?|poetry\.lock|uv\.lock|Pipfile\.lock|Cargo\.lock|go\.sum|Gemfile\.lock|composer\.lock|mix\.lock|pubspec\.lock|Podfile\.lock|gradle\.lockfile)$' "$FILES" \
  | awk -F/ 'NF <= 3' | sort | head -20 | or_none

# ---------------------------------------------------------------- tasks
print_pkg_scripts() {
  if command -v jq >/dev/null 2>&1; then
    jq -r '(.scripts // {}) | to_entries[] | "  \(.key): \(.value)"' < "$1" 2>/dev/null
  elif command -v python3 >/dev/null 2>&1; then
    python3 -I -c 'import json,sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(0)
for k, v in (d.get("scripts") or {}).items():
    print("  %s: %s" % (k, v))' "$1" 2>/dev/null
  elif command -v node >/dev/null 2>&1; then
    # JSON.parse, never require(): the file is data, not code.
    node -e 'try{const s=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).scripts||{};for(const k in s)console.log("  "+k+": "+s[k])}catch(e){}' -- "$1" 2>/dev/null
  else
    echo "  (jq, python3 and node not found: read $1 directly)"
  fi
}

section "Defined tasks (package.json scripts, Makefile/Justfile targets, pyproject scripts)"
awk -F/ 'NF <= 3' "$FILES" | grep -E '(^|/)package\.json$' | by_depth > "$TMP/pkgs"
N_PKGS=$(wc -l < "$TMP/pkgs" | tr -d ' ')
head -5 "$TMP/pkgs" | while IFS= read -r f; do
  echo "$f:"
  print_pkg_scripts "$f" | head -25
done
[ "${N_PKGS:-0}" -gt 5 ] && echo "(+$((N_PKGS - 5)) more package.json files not shown)"
awk -F/ 'NF <= 2' "$FILES" | grep -E '(^|/)(Makefile|GNUmakefile|makefile)$' | head -3 | while IFS= read -r f; do
  echo "$f targets:"
  grep -E '^[A-Za-z0-9][A-Za-z0-9_.-]*:([^=]|$)' -- "$f" 2>/dev/null | cut -d: -f1 | sort -u | head -30 | sed 's/^/  /'
done
awk -F/ 'NF <= 2' "$FILES" | grep -E '(^|/)([Jj]ustfile|\.justfile)$' | head -2 | while IFS= read -r f; do
  echo "$f recipes:"
  grep -E '^@?[A-Za-z0-9][A-Za-z0-9_-]*( [^:=]*)?:([^=]|$)' -- "$f" 2>/dev/null | sed 's/^@//' | cut -d: -f1 | awk '{print $1}' | sort -u | head -30 | sed 's/^/  /'
done
awk -F/ 'NF <= 2' "$FILES" | grep -E '(^|/)pyproject\.toml$' | head -3 | while IFS= read -r f; do
  SCAN_F="$f" awk '/^\[(project\.scripts|tool\.poetry\.scripts|tool\.(poe|pdm|hatch\.envs\.[a-z]+)\.(tasks|scripts))\]/ { on = 1; print ENVIRON["SCAN_F"] ": " $0; next } /^\[/ { on = 0 } on && NF { print "  " $0 }' < "$f" 2>/dev/null | head -25
done
[ "${N_PKGS:-0}" -eq 0 ] && ! awk -F/ 'NF <= 2' "$FILES" | grep -qE '(^|/)(Makefile|GNUmakefile|makefile|[Jj]ustfile|pyproject\.toml)$' \
  && echo "(none found)"

# ---------------------------------------------------------------- entry points
section "Entry point candidates"
{
grep -E '(^|/)(main|index|app|server|cli|__main__|manage|wsgi|asgi|program|Program|Main|Application|bootstrap)\.(ts|tsx|js|mjs|cjs|py|go|rs|java|kt|cs|rb|php|swift|dart|ex|c|cpp)$|(^|/)cmd/[^/]+/main\.go$|(^|/)src/(main|lib)\.rs$|(^|/)src/bin/[^/]+\.rs$|(^|/)bin/[^/]+$|(^|/)(app|pages)/(layout|page|_app|index)\.(tsx|jsx|ts|js)$' "$FILES" \
  | awk -F/ 'NF <= 4'
# Claude Code plugins: skills, agents, commands and hooks are the entry points. Only in a
# repo with a plugin manifest, since agents/*.md or commands/*.md are often plain docs.
# One level deeper than above, to reach plugins/<name>/skills/<skill>/SKILL.md.
if grep -qE '(^|/)\.claude-plugin/plugin\.json$' "$FILES"; then
  grep -E '(^|/)skills/[^/]+/SKILL\.md$|(^|/)(agents|commands)/[^/]+\.md$|(^|/)hooks/hooks\.json$' "$FILES" \
    | awk -F/ 'NF <= 5'
fi
} | by_depth | collapse | head -25 | or_none

# ---------------------------------------------------------------- tests
section "Tests"
TEST_RE='(^|/)(tests?|__tests__|spec|specs|e2e|integration)/|[._-](test|spec)s?\.[A-Za-z]+$|(^|/)test_[^/]+\.py$|_test\.(go|py|exs)$|(^|/)[A-Za-z0-9_]*Tests?\.(cs|java|kt|swift)$'
grep -E "$TEST_RE" "$FILES" > "$TMP/tests" || true
echo "test-like files: $(wc -l < "$TMP/tests" | tr -d ' ')"
awk -F/ '{ if (NF > 1) { NF--; print } else print "./" }' OFS=/ "$TMP/tests" | sort | uniq -c | sort -rn | head -10
grep -E '(^|/)(jest|vitest|playwright|cypress|karma|mocha|ava)\.config\.[a-z]+$|(^|/)\.mocharc|(^|/)(pytest\.ini|tox\.ini|noxfile\.py|conftest\.py|phpunit\.xml(\.dist)?|\.rspec)$' "$FILES" \
  | awk -F/ 'NF <= 3' | by_depth | collapse | head -15

# ---------------------------------------------------------------- CI/CD & infra
section "CI/CD"
grep -E '^\.github/workflows/[^/]+\.ya?ml$|(^|/)\.gitlab-ci\.yml$|(^|/)Jenkinsfile$|^\.circleci/|(^|/)azure-pipelines\.ya?ml$|(^|/)bitbucket-pipelines\.yml$|(^|/)\.travis\.yml$|^\.buildkite/|^\.drone\.ya?ml$|(^|/)cloudbuild\.ya?ml$|(^|/)buildspec\.ya?ml$|^\.woodpecker|(^|/)\.pre-commit-config\.yaml$|^\.husky/|(^|/)lefthook\.ya?ml$|^\.github/dependabot\.ya?ml$|(^|/)renovate\.json5?$' "$FILES" | sort | head -30 | or_none
# Triggers for up to 10 workflows; names like test, ci, build, check or lint come first.
grep -E '^\.github/workflows/[^/]+\.ya?ml$' "$FILES" \
  | awk '{ b = $0; sub(/.*\//, "", b); print (b ~ /(^|[^a-z])(tests?|ci|build|checks?|lint(ers?)?)([^a-z]|$)/ ? 0 : 1) "\t" $0 }' \
  | sort | cut -f2- > "$TMP/workflows"
N_WF=$(wc -l < "$TMP/workflows" | tr -d ' ')
head -10 "$TMP/workflows" | while IFS= read -r wf; do
  NAME=$(grep -m1 -E '^name:' -- "$wf" 2>/dev/null | sed 's/^name:[ ]*//')
  # Trigger keys: inline "on: push" / "on: [push, pull_request]", or keys indented under "on:".
  ON=$(awk '
    /^"?on"?:/ { on = 1; sub(/^"?on"?:[ ]*/, ""); gsub(/[][,]/, " "); gsub(/[ \t]+/, " "); sub(/^ /, ""); sub(/ $/, ""); if ($0 ~ /[a-z]/) { print; exit } next }
    on && /^[^ \t#]/ { exit }
    on && ind == "" && /^[ \t]+[a-z_]+:?/ { match($0, /^[ \t]+/); ind = RLENGTH }
    on && /^[ \t]+[a-z_]+:?/ { match($0, /^[ \t]+/); if (RLENGTH == ind) { k = $1; sub(/:.*/, "", k); printf "%s ", k } }
  ' < "$wf" 2>/dev/null)
  echo "  $wf -> name: ${NAME:-?} | triggers: ${ON:-?}"
done
[ "${N_WF:-0}" -gt 10 ] && echo "  (+$((N_WF - 10)) more workflows; triggers not shown)"

section "Containers, deploy and infrastructure"
grep -E '(^|/)(Dockerfile[^/]*|[^/]+\.dockerfile|docker-compose[^/]*\.ya?ml|compose\.ya?ml|\.dockerignore|Procfile|fly\.toml|vercel\.json|netlify\.toml|render\.yaml|railway\.json|app\.yaml|serverless\.ya?ml|template\.ya?ml|samconfig\.toml|cdk\.json|Chart\.yaml|skaffold\.yaml|kustomization\.ya?ml|wrangler\.toml|firebase\.json|amplify\.yml|Tiltfile)$|(^|/)(k8s|kubernetes|helm|charts|deploy|deployment|infra|infrastructure|terraform|ansible|pulumi)/' "$FILES" \
  | awk -F/ '{ if (NF > 2) { print $1 "/" $2 "/..." } else print }' | sort -u | head -25 | or_none

# ---------------------------------------------------------------- config & docs
ENV_TEMPLATE_RE='(^|/)\.env(\.[A-Za-z0-9_-]+)?\.(example|sample|template|dist)$'
section "Environment and config"
grep -E "$ENV_TEMPLATE_RE"'|(^|/)(config|settings)\.(ya?ml|json|toml|ini)$|(^|/)\.(editorconfig|nvmrc|node-version|python-version|ruby-version|tool-versions|sdkmanrc|java-version)$|(^|/)(\.eslintrc[^/]*|eslint\.config\.[a-z]+|\.prettierrc[^/]*|prettier\.config\.[a-z]+|biome\.jsonc?|ruff\.toml|\.flake8|\.rubocop\.yml|rustfmt\.toml|clippy\.toml|\.golangci\.ya?ml|\.stylelintrc[^/]*|rust-toolchain(\.toml)?)$' "$FILES" \
  | awk -F/ 'NF <= 3' | by_depth | collapse | head -25 | or_none
# Variable NAMES only, from env templates (never real .env files, never values).
awk -F/ 'NF <= 3' "$FILES" | grep -E "$ENV_TEMPLATE_RE" | by_depth | head -3 | while IFS= read -r f; do
  echo "$f variables:"
  sed -E 's/^[[:space:]]*export[[:space:]]+//' < "$f" 2>/dev/null | grep -E '^[A-Za-z_][A-Za-z0-9_]*=' \
    | cut -d= -f1 | head -40 | tr '\n' ' ' | sed 's/^/  /'
  echo
done
for v in .nvmrc .node-version .python-version .ruby-version .tool-versions; do
  grep -qxF "$v" "$FILES" && echo "$v: $(head -5 "$v" | cut -c1-80 | tr '\n' ' ')"
done

section "Sensitive files present in the listing (paths only; contents never read)"
# Real env files, keys and credential stores (SENSITIVE_RE, defined at the top).
# In a git repo, "tracked" means committed.
grep -E "$SENSITIVE_RE" "$FILES" | grep -Ev "$ENV_TEMPLATE_RE" | head -20 > "$TMP/sensitive" || true
if [ -s "$TMP/sensitive" ]; then
  while IFS= read -r f; do
    if [ "$IS_GIT" -eq 1 ] && git ls-files --error-unmatch -- "$f" >/dev/null 2>&1; then
      echo "$f  [tracked in git]"
    elif [ "$IS_GIT" -eq 1 ]; then
      echo "$f  [untracked, not ignored]"
    else
      echo "$f"
    fi
  done < "$TMP/sensitive"
else
  echo "(none found)"
fi

section "Documentation"
grep -Ei '(^|/)(README|CONTRIBUTING|ARCHITECTURE|DESIGN|DEVELOPMENT|HACKING|SETUP|INSTALL|CHANGELOG|CLAUDE|AGENTS|GEMINI|SECURITY|CODEOWNERS)(\.[a-z]+)?$|^docs?/[^/]+\.(md|mdx|rst|adoc)$|^\.github/(PULL_REQUEST_TEMPLATE|ISSUE_TEMPLATE)' "$FILES" \
  | awk -F/ 'NF <= 3' | by_depth | collapse | head -30 | or_none
DOCS_COUNT=$(grep -Ec '^(docs?|documentation)/' "$FILES" || true)
[ "${DOCS_COUNT:-0}" -gt 0 ] && echo "files under docs/: $DOCS_COUNT"

# ---------------------------------------------------------------- largest source files
section "Largest source files (by lines)"
if [ -s "$TMP/wc" ]; then
  grep -Ev '\.(json|ya?ml|md|mdx|lock|xml|svg|csv|txt|html?)$' "$TMP/wc" | sort -rn | head -10 \
    | awk '{ if ($0 ~ /(\.gen\.|\.generated\.|_pb2?\.|\.pb\.|\.g\.dart|(^|[ \/])(generated|gen|__generated__)\/)/) print $0 "  [likely generated]"; else print }' | or_none
else
  echo "(not computed)"
fi

echo
echo "## End of scan"
