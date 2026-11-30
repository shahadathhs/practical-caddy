#!/usr/bin/env bash
# ── Build the lab's custom Caddy (xcaddy) ────────────────────────────
# The stock binary ships no rate limiting and no layer-4 proxying —
# those are modules, compiled in with xcaddy. This script builds
# practical-caddy/caddy-custom from xcaddy/Dockerfile: the official
# caddy:2.11-alpine image with a binary you composed yourself.
#
#   scripts/xcaddy.sh    (or: make xcaddy)
#
# One image serves both custom-module steps: 23 (caddy-ratelimit) and
# 24 (caddy-l4). First build pulls golang + modules and compiles —
# a few minutes; afterwards it is cached.
set -euo pipefail
cd "$(dirname "$0")/.."

GREEN='\033[0;32m'; DIM='\033[2m'; NC='\033[0m'

docker build -t practical-caddy/caddy-custom -f xcaddy/Dockerfile xcaddy/

printf "  ${GREEN}✓${NC} practical-caddy/caddy-custom built\n"
printf "    ${DIM}→ run step 23: make custom   (rate limiting on :8085)\n"
printf "    ${DIM}→ run step 24: make l4       (layer-4 routing on :8086)${NC}\n"
