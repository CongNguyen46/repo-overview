# Detection Guide

How to turn scan output and a handful of files into correct claims about a repository.
Consult the section that matches what is unclear; there is no need to read it all.

## Contents

1. Evidence priority
2. Project type
3. Stack and frameworks
4. Package manager and runtime versions
5. Run, build and test commands
6. Architecture patterns
7. CI/CD and deployment
8. Environment variables
9. Traps

---

## 1. Evidence priority

When sources disagree, trust them in this order:

1. **Executable config:** CI workflow steps, task-runner scripts, Dockerfiles. These run, so they are current.
2. **Manifests:** declared dependencies and versions.
3. **Agent/contributor docs:** `CLAUDE.md`, `AGENTS.md`, `CONTRIBUTING.md`, `docs/development*`.
4. **README.** Often stale: check its commands against (1) and (2), and report any conflict.
5. **Folder and file names.** Signals only; mark conclusions *(inferred)*.

## 2. Project type

| Signal | Likely type |
|---|---|
| `apps/` + `packages/`, `pnpm-workspace.yaml`, `turbo.json`, `nx.json`, `lerna.json`, `go.work`, Cargo `[workspace]` | Monorepo: describe the apps first, then the shared packages |
| `services/*/` each with its own Dockerfile or manifest | Microservices |
| `bin` in package.json, `[project.scripts]`, `cmd/*/main.go`, `src/bin/`, `clap`/`cobra`/`click`/`typer` dependencies | CLI |
| `main`/`exports` in package.json and no app entry; `src/lib.rs`; `setup.py` without a server | Library / SDK |
| Router plus server framework (`express`, `fastify`, `nestjs`, `flask`, `django`, `fastapi`, `gin`, `spring-boot`, `rails`, `laravel`) | Web API / backend |
| `index.html` + `vite`/`webpack`, `next`, `nuxt`, `remix`, `astro`, `sveltekit` | Web frontend / full-stack web |
| `ios/` + `android/`, `pubspec.yaml`, `react-native`, `expo`, `*.xcodeproj`, `build.gradle` with `com.android.application` | Mobile app |
| Mostly `.ipynb`, `data/`, `models/`, `torch`/`tensorflow`/`sklearn` | Data science / ML |
| `*.tf`, `Chart.yaml`, `ansible/`, `pulumi` | Infrastructure-as-code |
| `.claude-plugin/`, `manifest.json` for extensions, `plugin.xml` | Plugin / extension |

## 3. Stack and frameworks

Read the dependency lists in the main manifests. Name a framework only if it is a declared dependency.

| Ecosystem | Where | Frameworks to look for |
|---|---|---|
| JS/TS | `package.json` `dependencies` / `devDependencies` | react, vue, svelte, angular, next, nuxt, remix, astro, express, fastify, koa, hono, nestjs, electron, react-native, expo, prisma, drizzle, typeorm, trpc, graphql |
| Python | `pyproject.toml`, `requirements*.txt`, `Pipfile` | django, flask, fastapi, starlette, celery, sqlalchemy, pydantic, pandas, torch, tensorflow, langchain, streamlit |
| Go | `go.mod` | gin, echo, fiber, chi, grpc, gorm, cobra, ent |
| Rust | `Cargo.toml` | axum, actix-web, rocket, tokio, tauri, clap, diesel, sqlx, bevy |
| JVM | `pom.xml`, `build.gradle*` | spring-boot, quarkus, micronaut, ktor, hibernate, android |
| .NET | `*.csproj` | `Microsoft.AspNetCore.*`, EF Core, MAUI, Blazor |
| Ruby | `Gemfile` | rails, sinatra, sidekiq, rspec |
| PHP | `composer.json` | laravel/framework, symfony/*, wordpress |
| Dart | `pubspec.yaml` | flutter |
| Elixir | `mix.exs` | phoenix, ecto |

Report the major version from the declared range (`"react": "^19.1.0"` → React 19), or the
exact resolved version from the lock file when it matters.

**Primary language:** rank by the scan's `code_share` column, which already leaves out
Markdown, JSON, YAML, TOML and XML. Generated code (flagged `[likely generated]` in the largest
files) can inflate a language's share; say so if it does. If `Markdown/Docs` has the biggest
`share`, call the repo documentation-heavy and still name the main code language.

## 4. Package manager and runtime versions

| Lock file / marker | Tool |
|---|---|
| `pnpm-lock.yaml` | pnpm |
| `yarn.lock` (+ `.yarnrc.yml` → Yarn Berry) | yarn |
| `package-lock.json` | npm |
| `bun.lock` / `bun.lockb` | bun |
| `poetry.lock` / `uv.lock` / `Pipfile.lock` / only `requirements.txt` | poetry / uv / pipenv / pip |
| `Cargo.lock`, `go.sum`, `Gemfile.lock`, `composer.lock`, `mix.lock` | cargo, go modules, bundler, composer, mix |
| `gradlew` / `mvnw` present | use the wrapper (`./gradlew`, `./mvnw`) rather than a global install |

Runtime versions come from `.nvmrc`, `.node-version`, `.python-version`, `.tool-versions`,
`engines` in package.json, `requires-python`, the `go` directive in go.mod,
`rust-toolchain.toml`, Docker `FROM` lines, or `setup-*` steps in CI.

## 5. Run, build and test commands

Never invent a command. This follows the evidence priority in §1:

1. **Task-runner entries** (the scan's "Defined tasks"): `package.json` scripts, Makefile,
   Justfile, Taskfile, `pyproject` scripts, `mix` aliases. Present them with the right runner,
   e.g. `pnpm dev` when the lock file is pnpm.
2. **CI steps:** what CI runs is the real, tested sequence, which is especially useful for
   install and test.
3. **Documented commands** in README / CONTRIBUTING / CLAUDE.md: use their wording only after
   confirming each command exists. `npm run dev` needs a `dev` script, and `make setup` needs a
   `setup` target. Report documented commands that no longer exist as a conflict.
4. **Ecosystem defaults:** only when 1–3 give nothing, and mark them *(conventional)*: `npm install`,
   `pip install -r requirements.txt`, `go test ./...`, `cargo test`, `mvn test`, `bundle exec rspec`.

In a monorepo, show root commands and how to target one package
(`pnpm --filter <pkg> dev`, `turbo run test --filter=...`, `nx run <proj>:test`, `cargo test -p <crate>`).

Note prerequisites the commands depend on: an env file to copy, a database or `docker compose up`,
a codegen step (`prisma generate`, `buf generate`, `openapi-generator`), or seeding.

## 6. Architecture patterns

| Folder signals | Pattern | How to describe it |
|---|---|---|
| `controllers/`, `models/`, `views/` or `templates/`, `routes/` | MVC | Request → route → controller → model → view/JSON |
| `domain/`, `application/`, `infrastructure/`, `interfaces/` | Layered / clean architecture | Dependencies point inward to the domain |
| `ports/`, `adapters/` | Hexagonal | Core logic plus pluggable adapters |
| `features/<x>/` or `modules/<x>/`, each holding UI + state + API | Feature-sliced / modular | One folder per business capability |
| `handlers/`, `functions/`, `serverless.yml`, `template.yaml` | Serverless | One function per route or event |
| `workers/`, `jobs/`, `queues/`, celery/sidekiq/bullmq | Background processing | Producers → queue → workers |
| `proto/`, `*.proto`, grpc dependency | RPC contracts | Contract-first services |
| `app/` with `page.tsx` / `layout.tsx` (Next.js), `pages/` | File-based routing | URL path = file path |
| `bff/`, `gateway/` | Backend-for-frontend / API gateway | UI talks only to this layer |

To confirm a pattern, open one representative file per layer and follow one real call from an
entry point to persistence. Folder names alone are not proof.

## 7. CI/CD and deployment

From each workflow file, extract:

- **Triggers:** `on:` push / pull_request / tags / schedule / workflow_dispatch
- **Jobs and their order:** lint, typecheck, test, build, security scan, release, deploy
- **Matrix:** OS and runtime versions tested
- **Deploy target:** registry pushes, `vercel`, `fly deploy`, `kubectl`/`helm`, `aws`/`gcloud`/`az` CLIs, `terraform apply`
- **Release automation:** semantic-release, changesets, release-please, goreleaser

Also count as workflow: `.pre-commit-config.yaml`, `.husky/`, `lefthook.yml` (local gates),
`dependabot.yml` / `renovate.json` (dependency updates), `CODEOWNERS` (review routing),
and PR/issue templates.

No CI files means: state "No CI configuration in the repo", and mention a Dockerfile or deploy
config if there is one.

## 8. Environment variables

1. Start from `.env.example` / `.env.sample` (the scan lists their variable names).
2. In deep mode, also search the code for variables read at runtime:
   - JS/TS: `process.env.`, `import.meta.env.`
   - Python: `os.environ`, `os.getenv`, `settings.` (pydantic/django)
   - Go: `os.Getenv`, `viper.`
   - Rust: `env::var`, `std::env`
   - JVM: `System.getenv`, `@Value("${`
   - Ruby: `ENV[`; PHP: `env(`, `getenv(`
3. Report names and purposes only. **Never print secret values.** Never open real `.env`
   files, keys or credential files.
4. The scan's "Sensitive files" section lists such files by path. Call a file *committed* only
   when it is marked `[tracked in git]`, and flag that as a security concern. A file marked
   `[untracked, not ignored]` exists only locally: suggest adding it to `.gitignore`.

## 9. Traps

- **Generated or vendored code** (`generated/`, `*_pb.go`, `*.g.dart`, `gen/`, `third_party/`):
  leave it out of architecture claims, and mention that it is generated.
- **Stale README:** if the README commands are not in the manifests or CI, report both and flag the conflict.
- **Template leftovers:** a boilerplate README ("This project was bootstrapped with...") says
  nothing about purpose. Infer purpose from the code and domain names instead *(inferred)*.
- **Huge monorepos:** describe the shape (counts, naming families such as `modules-*`),
  then 3–5 representative packages. Do not list hundreds.
- **Subfolder targets:** relate the subfolder to its parent repo in one line (the scan reports
  `git_root`), but keep the report about the subfolder.
- **Non-code repos** (docs, dotfiles, datasets): say so plainly and adapt the sections.
