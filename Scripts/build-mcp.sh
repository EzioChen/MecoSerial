#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/mcp"

CONFIGURATION="${1:-release}"
swift build -c "$CONFIGURATION"

BINARY="$ROOT/mcp/.build/$CONFIGURATION/meco-serial-mcp"
echo "$BINARY"
