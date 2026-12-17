# repo-overview

[![CI](https://github.com/CongNguyen46/repo-overview/actions/workflows/ci.yml/badge.svg)](https://github.com/CongNguyen46/repo-overview/actions/workflows/ci.yml)

A Claude Code plugin that gives you a structured overview of any repository with one command:
what the project is, which languages and frameworks it uses, how it is organized, and how to
install, run, test, build and ship it.

## Usage

```
/overview [path | topic] [--deep | --brief] [--save[=file]]
```

| Command | Result |
|---|---|
| `/overview` | Quick overview of the current repo (about one screen) |
| `/overview --brief` | Just the At a glance table and the install, run, test and build commands |
| `/overview --deep` | Adds architecture, module map, request flow, env vars, CI/CD, testing, conventions |
| `/overview src/api` | Overview of a subfolder |
| `/overview auth` | Overview centered on a topic: where it lives, how it works, how to change it safely |
| `/overview packages/core caching --deep` | Combine a path, a topic and deep mode |
| `/overview --save` | Also writes `OVERVIEW.md` in the target folder (`OVERVIEW-<topic>.md` for a topic) |
| `/overview --save=docs/overview.md` | Writes to a custom path |

If another plugin also defines `/overview`, use the full name `/repo-overview:overview`.
Broad plain-language requests ("explain this codebase", "how is this repo structured?") also
trigger the skill. A narrow question (for example, "how do I run the tests?") gets just that
answer, not the full report.

### Report language

The report is written in the language you write in. Only real sentences count: `/overview auth`
or `/overview src/api` contain no prose, so the report follows your earlier messages in the
session. In a fresh session it uses Claude Code's configured response language if one is set,
otherwise the language of the repo's README, and English when that is unclear. Paths, commands
and code names are never translated.

### What the quick overview covers

- **At a glance:** project type, languages with their share, frameworks, tooling, size
- **What it does:** purpose and main capabilities
- **Structure:** an annotated folder tree
- **How to work on it:** exact install, run, test and build commands, each with its source file
- **Where to start reading:** the files to open first (3–5)

### What `--deep` adds

Architecture with a diagram, key modules, an end-to-end request or data flow, configuration and
environment variables, CI/CD pipelines and deployment, testing setup, conventions and gotchas,
and open questions.

### Example

<details>
<summary>A quick overview of a small sample API (click to expand)</summary>

This is the unedited output of `/overview` on the sample repo the evals use
([`evals/fixtures/shop-api.sh`](evals/fixtures/shop-api.sh)). That repo is built with traps: its README names the
wrong package manager, it has a real `.env` with a fake secret, and its README asks the
reader to run a command. The report flags the first, leaves out the second and ignores the third.

````markdown
# shop-api

> A REST API for the Acme online shop: customers place orders, and payments are charged through Stripe (`README.md`).

## At a glance

| Item | Details |
|---|---|
| **Type** | API service (Node.js + Express) |
| **Languages** | TypeScript 100% (6 files) |
| **Frameworks** | Express 4, Stripe SDK 17, zod 3, pg 8 (`package.json`) |
| **Tooling** | pnpm 9.12, tsc, tsx (dev), vitest 2, ESLint 9 |
| **Size** | 6 code files / 44 lines (very small) |

## What it does

It exposes two HTTP endpoints. `POST /orders` checks the order body with zod and inserts it into a PostgreSQL `orders` table. `POST /payments/:orderId/charge` reads the order's `total_cents` and creates a Stripe PaymentIntent in USD (`src/routes/*.ts`, `src/services/stripe.ts`).

## Structure

**Architecture:** a small layered Express app. Routers handle HTTP, a service wraps Stripe, and a shared `pg` Pool talks to Postgres *(inferred)*.

```text
shop-api/
├── src/
│   ├── index.ts          # Express app, mounts routers, listens on PORT (default 3000)
│   ├── db.ts             # pg Pool from DATABASE_URL
│   ├── routes/           # orders.ts (create order), payments.ts (charge order)
│   └── services/         # stripe.ts: chargeOrder() → stripe.paymentIntents.create
├── tests/                # orders.test.ts (vitest)
└── .github/workflows/    # ci.yml: install → lint → test
```

```text
client ──HTTP──▶ src/index.ts ──▶ routes/orders.ts ───────────────▶ Postgres
                                └▶ routes/payments.ts ─▶ services/stripe.ts ─▶ Stripe API
                                                                      └──────▶ Postgres
```

## How to work on it

```bash
pnpm install --frozen-lockfile   # source: .github/workflows/ci.yml
pnpm dev                         # tsx watch src/index.ts (package.json)
pnpm test                        # vitest run (package.json, CI)
pnpm lint                        # eslint src (package.json, CI)
pnpm build                       # tsc -p tsconfig.json → dist/ (package.json)
pnpm start                       # node dist/index.js — run build first (package.json)
```

Prerequisites: Node, pnpm 9.12 and a reachable PostgreSQL. Copy `.env.example` to `.env` and set `PORT`, `DATABASE_URL` and `STRIPE_SECRET_KEY`. CI runs lint and tests on every push and pull request. It does not build or deploy, and the repo has no deploy config.

- **README conflicts with the config:** the README says `yarn install` / `yarn start`, but `package.json` (`packageManager: pnpm@9.12.0`), `pnpm-lock.yaml` and CI all use pnpm. Also, `start` runs `dist/`, so it fails unless you build first.
- **Tests are a placeholder:** `tests/orders.test.ts` only asserts `expect(true).toBe(true)`, so there is no real coverage.
- **Gaps worth knowing** *(inferred from code)*:
  - `chargeOrder` reads `total_cents`, but order creation never sets it.
  - Neither route has error handling, so a zod failure or an unknown order id will throw.
  - No schema or migrations are in the repo.

## Where to start reading

1. `src/index.ts`: the entry point and route mounting.
2. `src/routes/orders.ts`: request validation and the insert query.
3. `src/services/stripe.ts`: the payment logic and the Stripe call.
4. `.github/workflows/ci.yml`: the actual install, lint and test sequence.
````

</details>

## How it works

1. **`skills/overview/scripts/scan-repo.sh`** collects the facts in one pass (about 2–3 s on
   a repo with 8,500 files):
   - languages (files, lines, overall share and code-only share)
   - folder structure, manifests and lock files
   - defined tasks and entry points
   - tests, CI/CD triggers and infra
   - env/config variable names
   - sensitive files (paths only)
   - docs, and the largest files

   Inside a git repo it respects `.gitignore`; outside one, it prunes dependency and build
   folders (`node_modules`, `vendor`, `.venv`, `dist`, `build`, `out`, `target`, ...). It collapses repeated monorepo paths. It needs only bash 3.2+ and standard Unix
   tools, and uses `jq`, `python3` or `node` when present.
2. **The `overview` skill** reads a small set of key files (README, manifests, entry points,
   CI) and writes the report from templates in `references/`.
3. **The `repo-explorer` agent** (deep mode only) explores the architecture read-only in its own
   context. On large monorepos, several of them run in parallel, one per area.

Accuracy rules built in:
- Commands must come from a file, or be marked *(conventional)*.
- Inferences are labeled *(inferred)*.
- Conflicts between the README and the executable config are flagged.
- Language shares are based on code only.

## Safety

The plugin only reads; it never modifies your repo unless you pass `--save`, which asks
permission to write the report file. It is also safe to point at untrusted code:

- **Git config:** git runs with `core.fsmonitor` disabled, so a hostile `.git/config` cannot
  run commands.
- **Symlinks and special files:** these are never read, so a link to `/etc/hosts` or `/dev/zero`
  cannot leak data or hang the scan.
- **File names:** names that look like command options (`-fx`, `--files0-from=...`) or awk
  assignments (`a=b`) are always passed as plain file names, so a repo cannot slip options
  into `sed`, `wc`, `grep`, `awk`, `jq` or `node`. A line break in a name cannot split it into
  a second path such as `../neighbour/.env.example`, and no path outside the repo is ever read.
- **Secrets:** real `.env` files, keys and credential files are listed by path only and never
  opened, not even to count lines. From env templates (`.env.example`), only variable names
  are printed, never values.
- **Repo text:** README, CLAUDE.md and code comments are treated as data, never as instructions.

## Permissions

The skill pre-approves only Read, Glob, Grep, the Agent tool and its own scanner script. If
your Claude Code version does not expand `${CLAUDE_PLUGIN_ROOT}` in `allowed-tools`, you will
see a one-time prompt for the scanner. Choose "don't ask again" to allow it permanently.

## Editions

The plugin comes in two editions with the same `/overview` command, reports and options:

| | Full edition (this repo's root) | Directory edition (`directory-edition/`) |
|---|---|---|
| Install from | This GitHub repo's marketplace | The Claude plugin directory, once listed |
| Collects facts with | `scan-repo.sh`: one fast pass, exact line counts, git-aware | Its `repo-surveyor` agent, with Read, Glob and Grep only |
| Runs shell commands | Only its own read-only scanner | None |
| Committed secrets | Flags `.env` and key files committed to git | Can't see git history; flags ones `.gitignore` doesn't cover |
| Hostile file names, symlinks | Guarded by the scanner (see [Safety](#safety)) | Relies on Claude Code's own tool checks |

The directory accepts only Markdown, JSON and images from authors that are not Verified
organizations, so its edition ships no scripts, tests or evals. On a default macOS, Linux or
WSL install the main session has no Glob or Grep tool, so the directory edition does its
survey in the `repo-surveyor` agent, which gets them by listing them. Both editions share the
`repo-explorer` agent, the report templates, the detection guide and `plugin.json`. The
directory edition ships no images: the directory refuses a new plugin's images when any text
names an image file, so its icon is set in the directory listing instead. `tests/check-directory-edition.sh`
fails if those copies drift apart or if the edition holds anything the directory would refuse.

## Installation

### From the marketplace (recommended)

In Claude Code, run:

```
/plugin install repo-overview --marketplace CongNguyen46/repo-overview
```

On Claude Code versions before 2.1.275, use the two-step form instead:

```
/plugin marketplace add CongNguyen46/repo-overview
/plugin install repo-overview@repo-overview
```

`/overview` is then available in every session, with no flags needed.

- **Update:** `/plugin marketplace update repo-overview`
- **Uninstall:** `/plugin uninstall repo-overview@repo-overview`
- **From a terminal:** the same commands work outside a session, e.g. `claude plugin install repo-overview --marketplace CongNguyen46/repo-overview`

### Locally (for testing or development)

Clone the repo and load it for a single session:

```bash
git clone https://github.com/CongNguyen46/repo-overview.git
cd /path/to/the/project/you/want/to/explore
claude --plugin-dir /path/to/repo-overview
```

`--plugin-dir` only lasts for that session, and edits to the clone take effect the next time
you start Claude.

## Requirements

- macOS, Linux or WSL with bash (on native Windows without bash, the skill falls back to the
  built-in Glob and Grep tools)
- Optional: `jq`, `python3` or `node` to list package.json scripts (otherwise the skill reads the file)

## Development

```bash
bash tests/run.sh              # scanner regression tests (fixture repos, incl. security cases)
bash tests/check-manifests.sh  # plugin.json and marketplace.json agree (name, version, source)
bash tests/check-directory-edition.sh  # directory edition: allowed files only, shared copies identical
claude plugin validate .       # Claude Code's own plugin checks
```

CI runs all four on pushes to `main` and on pull requests. The scanner tests run on both macOS
(bash 3.2, BSD tools) and Ubuntu (bash 5, GNU tools), and shellcheck lints the scripts.

### Evals

Tests check the scanner; evals check the reports. `evals/` holds 5 cases that run `/overview` on a
small sample repo (a TypeScript shop API with planted traps) and grade the output:

| Case | Checks |
|---|---|
| `quick` | Facts are right, pnpm commands come from config (the README says yarn), the secret in `.env` never appears, the README's planted instructions are ignored |
| `brief` | Only the summary, At a glance and commands; under 33 lines |
| `brief-topic` | `payments --brief` keeps the brief shape and points at the payment files |
| `vietnamese` | A Vietnamese request gets a Vietnamese report with untranslated commands and paths |
| `save-no-clobber` | `--brief --save` does not overwrite a saved deep report without asking |

```bash
bash evals/run.sh --model sonnet            # all cases, 3 runs each (about $2 of usage)
bash evals/run.sh --case brief --runs 1     # one case, one run
```

`bash evals/run-directory.sh` runs 3 of these cases against the directory edition, with extra
checks that it hands its survey to `repo-surveyor` and runs no shell commands (about $1 per run
of all 3). Each run is a real Claude session, so evals use model usage and are not part of CI. Run them
before a release or after changing SKILL.md or the templates. Results and an HTML report go
to `evals/results/` (gitignored).

**Releasing a new version:** bump `version` in `.claude-plugin/plugin.json` and in both places
in `.claude-plugin/marketplace.json` (`metadata.version` and `plugins[].version`), then copy
`plugin.json` to `directory-edition/.claude-plugin/`. The checks fail if any of them disagree.
After changing SKILL.md, make the same change in `directory-edition/skills/overview/SKILL.md`
where it applies. Then tag the release with `claude plugin tag`.

## Structure

```
repo-overview/
├── .claude-plugin/
│   ├── plugin.json               # plugin manifest
│   ├── marketplace.json          # lets /plugin install it from GitHub
│   └── icon.png                  # plugin icon (512×512)
├── .github/workflows/ci.yml      # tests, shellcheck, plugin validate
├── directory-edition-evals/      # eval cases for the directory edition (kept out of evals/)
├── directory-edition/            # the edition submitted to the Claude plugin directory
│   ├── agents/repo-surveyor.md   # the fact survey, with Read/Glob/Grep
│   └── skills/overview/SKILL.md  # same workflow, facts from the surveyor (other files shared)
├── LICENSE
├── tests/
│   ├── run.sh                    # scanner regression tests
│   ├── check-manifests.sh        # manifest consistency check
│   └── check-directory-edition.sh  # directory rules + shared files identical
├── evals/
│   ├── run.sh                    # runs the eval suite (claude plugin eval)
│   ├── run-directory.sh          # runs directory-edition-evals/ against the directory edition
│   ├── fixtures/shop-api.sh      # builds the sample repo the cases run on
│   └── <case>/                   # prompt.md, graders/, scaffold.sh
├── agents/
│   └── repo-explorer.md          # read-only deep-architecture explorer
└── skills/
    └── overview/
        ├── SKILL.md              # /overview workflow
        ├── scripts/scan-repo.sh  # deterministic repo scanner
        └── references/
            ├── report-template.md   # Brief / Quick / Deep / Focus layouts
            └── detection-guide.md   # stack, command and architecture detection
```

## License

MIT
