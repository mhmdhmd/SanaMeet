#!/usr/bin/env bash
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT/jitsi-docker"
docker compose down
echo "Jitsi containers stopped."
