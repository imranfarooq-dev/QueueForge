#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if [ ! -f .env ]; then
    echo "No .env found; creating one from .env.example"
    cp .env.example .env
fi

docker compose up -d
docker compose ps
