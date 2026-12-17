#!/usr/bin/env bash
# Check the Claude plugin directory edition (directory-edition/) before it is submitted.
#
# Usage: bash tests/check-directory-edition.sh
#
# The directory accepts only plain files from accounts that are not Verified organizations:
# Markdown, text, JSON, YAML and images, no scripts, and skills whose allowed-tools are only
# Read, Grep, Glob and LS. It also refuses a new plugin's images when any text names an image
# file, so the edition ships no images at all (the icon is set in the directory's listing
# instead). This mirrors those rules, so a change that the directory would
# refuse fails here first. It also checks that the files the two editions share are still
# identical, so a fix made in one edition is not forgotten in the other.

set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

python3 -I - "$ROOT" <<'PY'
import os, re, sys

root = sys.argv[1]
ed = os.path.join(root, "directory-edition")
errors = []

# Files the two editions share, byte for byte.
SHARED = [
    ".claude-plugin/plugin.json",
    "LICENSE",
    "agents/repo-explorer.md",
    "skills/overview/references/report-template.md",
    "skills/overview/references/detection-guide.md",
]
for rel in SHARED:
    a, b = os.path.join(root, rel), os.path.join(ed, rel)
    if not os.path.isfile(b):
        errors.append("missing in directory-edition: " + rel)
    elif open(a, "rb").read() != open(b, "rb").read():
        errors.append("differs from the full edition: %s (copy it over: cp %s directory-edition/%s)" % (rel, rel, rel))

TEXT_EXT = {".md", ".json", ".txt", ".yaml", ".yml"}
IMAGE_EXT = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".ico"}
TOOLS_OK = {"Read", "Grep", "Glob", "LS"}
SECRET_RE = re.compile(r"sk_(live|test)_|-----BEGIN [A-Z ]*PRIVATE KEY|[A-Za-z][A-Za-z0-9+.-]*://[^/\s:@]+:[^@\s/]+@|\b(api|secret)_?key\s*=\s*[^\s<]", re.I)
FETCH_RUN_RE = re.compile(r"(curl|wget)[^\n|]*\|\s*(ba|z)?sh\b")
text_bytes = 0

for dirpath, dirnames, filenames in os.walk(ed):
    for name in filenames:
        path = os.path.join(dirpath, name)
        rel = os.path.relpath(path, ed)
        if os.path.islink(path):
            errors.append("symlink not allowed: " + rel)
            continue
        ext = os.path.splitext(name)[1].lower()
        data = open(path, "rb").read()
        if ext in IMAGE_EXT or ext in {".svg", ".woff", ".woff2", ".ttf", ".otf", ".eot"}:
            errors.append("image or font (the directory edition ships none): " + rel)
            continue
        if ext not in TEXT_EXT and name != "LICENSE":
            errors.append("file type the directory refuses: " + rel)
            continue
        text_bytes += len(data)
        if data.startswith(b"#!"):
            errors.append("starts with #!: " + rel)
        if b"\0" in data:
            errors.append("NUL byte: " + rel)
        try:
            text = data.decode("utf-8")
        except UnicodeDecodeError:
            errors.append("not UTF-8: " + rel)
            continue
        if SECRET_RE.search(text):
            errors.append("looks like a secret or credential: " + rel)
        if FETCH_RUN_RE.search(text):
            errors.append("download-and-run command: " + rel)
        if ext == ".md" and text.startswith("---"):
            front = text.split("---", 2)[1]
            for key in ("allowed-tools", "allowedTools", "tools"):
                m = re.search(r"^%s:\s*(.*)$" % key, front, re.M)
                if not m:
                    continue
                tools = [t.strip().strip("\"'") for t in m.group(1).strip("[] ").split(",") if t.strip()]
                bad = [t for t in tools if t not in TOOLS_OK]
                if bad:
                    errors.append("%s in %s allows more than Read/Grep/Glob/LS: %s" % (key, rel, ", ".join(bad)))
            for key in ("hooks", "mcpServers"):
                if re.search(r"^%s:" % key, front, re.M):
                    errors.append("%s in the frontmatter of %s" % (key, rel))
        if ext == ".json" and re.search(r'"(hooks|mcpServers|lspServers|permissions|env)"\s*:', text):
            errors.append("settings, hooks or servers in " + rel)

if text_bytes > 500 * 1024:
    errors.append("text files total %d KiB, over the 500 KiB limit" % (text_bytes // 1024))

if errors:
    print("Directory edition check failed:")
    for e in errors:
        print("  - " + e)
    sys.exit(1)
print("Directory edition OK: %d KiB of text, shared files identical" % (text_bytes // 1024))
PY
