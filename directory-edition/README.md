# repo-overview (Claude plugin directory edition)

`/overview` gives a structured overview of any repository: what it does, its languages and
stack, folder structure and architecture, and the exact commands to install, run, test and
build it, each with the file it comes from.

| Command | What you get |
|---|---|
| `/overview` | Quick overview of the current repo |
| `/overview --brief` | Just the At a glance table and the commands |
| `/overview --deep` | Adds architecture with a diagram, key modules, request flow, config, CI/CD and testing |
| `/overview src/api` | Overview of one folder |
| `/overview payments` | Overview focused on one topic |
| `/overview --save` | Also writes the report to `OVERVIEW.md` (asks first) |

This edition ships no scripts and runs no shell commands. It reads with Claude Code's Read,
Glob and Grep tools, through two bundled read-only agents. Only `--save` writes a file, and
that needs your permission. Repository text is treated as data, never as instructions, and
real environment, key and credential files are listed by path, never opened.

The full edition adds a fast scanner script for exact line counts and git-aware checks. It is
installable from GitHub: https://github.com/CongNguyen46/repo-overview

License: MIT
