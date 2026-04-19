#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source_dir="$repo_root/skills/testflight"
codex_home="${CODEX_HOME:-$HOME/.codex}"
dest_dir="$codex_home/skills/testflight"

if [[ ! -d "$source_dir" ]]; then
    echo "error: skill source not found: $source_dir" >&2
    exit 1
fi

if [[ -e "$dest_dir" ]]; then
    echo "error: destination already exists: $dest_dir" >&2
    exit 1
fi

mkdir -p "$(dirname "$dest_dir")"
cp -R "$source_dir" "$dest_dir"

echo "Installed to $dest_dir"
echo "Restart Codex to pick up new skills."
