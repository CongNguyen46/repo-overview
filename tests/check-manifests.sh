#!/usr/bin/env bash
# Check that plugin.json and marketplace.json parse and agree with each other.
#
# Usage: bash tests/check-manifests.sh
#
# The version lives in plugin.json; marketplace.json repeats it twice
# (metadata.version and plugins[].version). Bump all three together.

set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

python3 -I - "$ROOT/.claude-plugin/plugin.json" "$ROOT/.claude-plugin/marketplace.json" <<'PY'
import json, sys

plugin_path, market_path = sys.argv[1], sys.argv[2]
errors = []

def load(path):
    try:
        with open(path) as f:
            return json.load(f)
    except Exception as e:
        errors.append("%s: %s" % (path, e))
        return {}

plugin, market = load(plugin_path), load(market_path)
name, version = plugin.get("name"), plugin.get("version")
entries = [p for p in market.get("plugins", []) if p.get("name") == name]

if not name or not version:
    errors.append("plugin.json needs both name and version")
if not entries:
    errors.append("marketplace.json lists no plugin named %r" % name)
for p in entries:
    if p.get("version") != version:
        errors.append("marketplace.json plugins[].version is %r, plugin.json has %r" % (p.get("version"), version))
    if p.get("source") != "./":
        errors.append("marketplace.json plugins[].source should be './', got %r" % p.get("source"))
meta = market.get("metadata", {}).get("version")
if meta is not None and meta != version:
    errors.append("marketplace.json metadata.version is %r, plugin.json has %r" % (meta, version))

if errors:
    print("Manifest check failed:")
    for e in errors:
        print("  - " + e)
    sys.exit(1)
print("Manifests OK: %s %s" % (name, version))
PY
