#!/usr/bin/env bash
# ── Switch the active lab step ───────────────────────────────────────
# Copies a steps/*.caddyfile over conf.d/Caddyfile (the only config
# Caddy loads), validates it, and hot-reloads the running server:
#
#   copy → caddy validate → caddy reload    (via the admin API, :2019)
#
# No container restart, no dropped connections. A rejected config never
# reaches the running Caddy (the previous step stays active).
#
#   scripts/step.sh steps/04-random.caddyfile   # full path
#   scripts/step.sh 4                           # or just the step number
#   make step s=steps/04-random.caddyfile       # the make wrapper (or s=4)
set -euo pipefail
shopt -s nullglob

GREEN='\033[0;32m'; RED='\033[0;31m'; DIM='\033[2m'; NC='\033[0m'
cd "$(dirname "$0")/.."

die() { printf "  ${RED}✗ %s${NC}\n" "$1" >&2; exit 1; }

# ── resolve the step file (full path or just the number) ──
[ $# -eq 1 ] || die "usage: scripts/step.sh steps/04-random.caddyfile  (or just: 4)"
STEP="$1"

if [[ "$STEP" =~ ^[0-9]+$ ]]; then
  # steps are zero-padded (01–25): 1 → 01, 10 → 10 (10# avoids octal parsing)
  padded="$(printf '%02d' "$((10#$STEP))")"
  matches=(steps/"$padded"-*.caddyfile)
  [ ${#matches[@]} -ge 1 ] || die "no step numbered $STEP in steps/"
  [ ${#matches[@]} -eq 1 ] || die "step $STEP is ambiguous — use the full path"
  STEP="${matches[0]}"
fi
[ -f "$STEP" ] || die "no such step file: $STEP"

# ── the stack must be running (conf.d is live-mounted into caddy) ──
[ -n "$(docker compose ps --status running --quiet caddy)" ] \
  || die "caddy is not running — start the stack first: make up"
[ -f conf.d/Caddyfile ] || cp steps/01-hello.caddyfile conf.d/Caddyfile

# ── swap the active config, validating before reload ──
backup="$(mktemp)"
cp conf.d/Caddyfile "$backup"
cp "$STEP" conf.d/Caddyfile

if ! docker compose exec -T caddy caddy validate \
  --config /etc/caddy/Caddyfile --adapter caddyfile; then
  cp "$backup" conf.d/Caddyfile
  rm -f "$backup"
  die "caddy rejected the new config — the previous step stays active"
fi
rm -f "$backup"

if ! docker compose exec -T caddy caddy reload \
  --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1; then
  printf "  ${RED}✗${NC} the reload was rejected (403) — the running server kept its config\n" >&2
  printf "    ${DIM}→ the new config IS in place in conf.d — finish the switch with: make boot\n" >&2
  printf "    ${DIM}→ reloads cannot change the admin endpoint (steps 17–18); a restart can${NC}\n" >&2
  exit 1
fi
# reload returns once the new config is live — one beat to settle before probing
sleep 1

printf "  ${GREEN}✓${NC} active step: %s\n" "$(basename "$STEP")"
printf "    ${DIM}→ probes and expected output: the header of %s and docs/LAB.md${NC}\n" "$(basename "$STEP")"
