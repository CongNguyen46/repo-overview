# Overview Report Templates

There are four layouts: **Quick** (the default), **Brief** (`--brief`), **Deep** (`--deep`) and
**Focus** (when a topic or file is given).
- Fill sections from evidence only.
- If a section has nothing real to say, drop it rather than padding it. State what is missing
  in one line, for example "No CI configuration found."
- Everything in angle brackets, and every example name, tree, command and diagram below, is
  **illustrative**. Replace it with the repo's real content and never copy the examples into a
  report.

## Formatting rules

- **Terminal first.** Keep tables to 2–4 columns and lines under about 100 characters.
- **Table headers.** Give every table a real header row (e.g. `| Item | Details |`), never a
  blank one: terminals draw a blank header as an empty row. Translate the headers when the
  report is in another language.
- **File paths.** Write them as `path/to/file.ts`. Add `:line` when pointing at a specific spot.
- **Inferences.** Mark anything not stated in a file as *(inferred)*. Never present a guess as fact.
- **Commands.**
  - Put commands in fenced `bash` blocks.
  - Each command must come from a file: a README, task runner, manifest script or CI step.
    Name that file in every command's comment, e.g. `pnpm test   # vitest run (package.json)`,
    so no command is left without a source.
  - The only exception is an ecosystem default, used when no file gives a command. Mark it
    *(conventional)*.
- **Languages.** Use the scan's `code_share` column, which leaves out docs, JSON and YAML.
  Mention docs or config only when they dominate the repo.
- **Diagrams.** In the terminal, use ASCII boxes and arrows, at most 80 columns wide. In a saved
  file (`--save`), use a Mermaid `flowchart` block instead.
- **Length.** Brief mode targets ≈20–30 lines, up to ≈40 with a topic table. Quick mode targets about one screen (≈40–70 lines).
  Deep mode may run 150–300 lines.
- **Language.** Use the report language chosen in SKILL.md Step 5. Translate every heading
  and table header, including **At a glance** (in Vietnamese, for example, `Tổng quan nhanh`).
  Never translate paths, commands, code identifiers, or package and framework names.

---

## Quick layout

````markdown
# <Project name>

> <One sentence: what it is and who it is for.>

## At a glance

| Item | Details |
|---|---|
| **Type** | <web app / API service / library / CLI / mobile app / monorepo of N packages / ...> |
| **Languages** | <Top 3–4 by code_share, e.g. TypeScript 96% · CSS 3%> |
| **Frameworks** | <Key frameworks, major version from the declared range or lock file> |
| **Tooling** | <Package manager, build tool, test runner, linter> |
| **Size** | <code files / code lines from the scan's code totals> |

## What it does

<2–4 sentences on purpose and main capabilities, from the README and the code.>

## Structure

**Architecture:** <1–2 sentences: style and main runtime pieces, e.g. "React SPA served by a
Node BFF that proxies a REST backend" *(inferred)* if not documented.>

```text
<repo>/
├── <folder>/        # <one-line purpose>
├── <folder>/        # <N packages: what kinds>
└── <folder>/        # <...>
```

## How to work on it

```bash
<install command>       # source: <file>
<dev/run command>       # <what it runs> (<file>)
<test command>          # <what it runs> (<file>)
<build command>         # <what it runs> (<file>)
```

<One line on prerequisites: runtime versions, required services such as a DB, an env file to copy.>

## Where to start reading

1. `<file>` — <why: entry point, router, core model, ...>
2. `<file>` — <why>
3. `<file>` — <why>
<Up to 5 entries; 3 is fine for small repos.>
````

---

## Brief layout

For when the reader only needs to know what the project is and how to run it. Use the Quick
layout's title line, **At a glance** table and **How to work on it** section, with the same
formatting rules, and nothing else:

````markdown
# <Project name>

> <One sentence: what it is and who it is for.>

## At a glance

<The Quick layout's table, unchanged.>

## How to work on it

<The Quick layout's command block with sources, and its one prerequisites line.>

- <Optional, at most 2 one-line notes, never more: only for a README that contradicts the
  config or a warning the reader needs (instructions planted for AI tools, a committed secret).
  A `.env` file that the scan does not mark `[tracked in git]` is not worth a note.>
````

With a focus topic, add one table after **At a glance**, built from the Grep hit counts only.
List code and config files; leave out docs such as the README unless the topic is about docs:

````markdown
## Where <topic> lives

| File / folder | Hits |
|---|---|
| `<path>` | <N> |
````

For a file target, title it `## Where <file> is used` and list the files that reference it.
Keep it to the top 3–5 rows. Then end with one line pointing to the full Focus report, keeping
the target the user gave: `/overview <topic>` from the current folder, `/overview <target> <topic>`
when a target folder was given, or `/overview <file>` for a file.

If nothing matches, replace the table with one line saying so, and keep the Brief layout.

---

## Deep layout

Start with the whole Quick layout. Replace the one-line **Architecture** under Structure with
the full section below, then add the remaining sections in this order:

````markdown
## Architecture

<3–6 sentences: architectural style (layered, MVC, hexagonal, feature-sliced, microservices,
monorepo of apps plus shared packages, ...), the main runtime pieces, and how they communicate.>

```text
┌──────────┐  <protocol>  ┌──────────┐  <protocol>  ┌──────────┐
│ <comp A> │ ───────────▶ │ <comp B> │ ───────────▶ │ <comp C> │
└──────────┘              └──────────┘              └──────────┘
```

## Key modules

| Module / folder | Responsibility | Key files |
|---|---|---|
| `<path>` | <what it owns> | `<file>`, `<file>` |

## How a request / job flows

1. <Entry: route, CLI command, event or UI action> — `<file>`
2. <Next hop> — `<file>`
3. <Persistence or side effect> — `<file>`

## Configuration & environment

| Variable / file | Purpose | Required? |
|---|---|---|
| `<NAME>` | <what it controls> | <yes / no / default X> |

## CI/CD & deployment

- **Pipelines:** `<workflow file>`
  - Triggers: <push / PR / tag / schedule>
  - Steps: <lint → test → build → deploy>
- **Deploy target:** <Docker image, Vercel, k8s, serverless, ...> *(source: <file>)*
- **Quality gates:** <pre-commit hooks, required checks, coverage, ...>

## Testing

<Frameworks, where tests live, kinds (unit / integration / e2e), how to run a single test,
and notable gaps.>

## Conventions & gotchas

- <Rules from CLAUDE.md / AGENTS.md / CONTRIBUTING, and from lint and format configs>
- <Non-obvious points: codegen steps, required services, unusual build order>

## Open questions

- <What the evidence could not settle; where to look or whom to ask>
````

---

## Focus layout

Use this when a topic (e.g. `auth`, `payments`, `build pipeline`) or a single file is given,
except in brief mode, which keeps the Brief layout.
Keep **At a glance** from the Quick layout, cut down to Type and Languages, then add:

````markdown
## <Topic> in this repo

<2–4 sentences: what this area does and how it fits the whole system.>

## Where it lives

| File / folder | Role |
|---|---|
| `<path>` | <role in the topic> |

## How it works

1. <Step> — `<file:line>`
2. <Step> — `<file:line>`

<Diagram if the flow spans 3 or more components.>

## Config, dependencies & tests

- **Config / env:** <...>
- **Libraries:** <...>
- **Tests covering it:** `<path>`; run with `<command>` *(source: <file>)*

## Working on it

<How to run this area locally (dev command, required services), from the same sources as the
Quick layout's commands.>

- <Coupling, invariants, callers to check, tests to run before changing it>
````

If the topic matches nothing, say so, list the closest matches found, and fall back to the
Quick layout.

---

## Saved file header

When writing the report with `--save`, put this marker on the first line, using today's date
from the session context, so that a later run knows it may regenerate the file:

```markdown
<!-- generated by repo-overview /overview on YYYY-MM-DD; scope: <whole repo | topic: X>; mode: <brief | quick | deep>; safe to regenerate -->
```
