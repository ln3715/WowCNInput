#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
LUA="${1:-lua5.1}"
"$LUA" -v
"$LUA" tests/engine.lua
"$LUA" tests/chat.lua
"$LUA" tests/chat.lua modern
python3 tests/verify_toc.py
