#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v gh >/dev/null 2>&1; then
    echo "GitHub CLI (gh) is required to trigger the deploy workflow" >&2
    exit 1
fi

gh workflow run deploy.yml --ref main
echo "Dispatched deploy.yml; track it with: gh run watch"
