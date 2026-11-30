#!/usr/bin/env bash
# ── Flip a backend's /health between 200 and 503 ─────────────────────
# The backend answers /health with 200 "ok" unless the marker file
# /tmp/sick exists in its container — then 503 "sick". This script
# touches or removes that marker: instant, no container restart, the
# request counter survives (unlike make slow, which recreates).
#
#   scripts/flip.sh api2 sick      # or: make sick api=api2   → 503
#   scripts/flip.sh api2 healthy   # or: make heal api=api2   → 200
#
# The health steps (11: passive, 12: active) depend on this.
set -euo pipefail

GREEN='\033[0;32m'; RED='\033[0;31m'; DIM='\033[2m'; NC='\033[0m'
cd "$(dirname "$0")/.."

die() { printf "  ${RED}✗ %s${NC}\n" "$1" >&2; exit 1; }

[ $# -eq 2 ] || die "usage: scripts/flip.sh api2 sick|healthy  (service, state)"
service="$1"
state="$2"

[[ "$service" =~ ^api[0-9]+$ ]] || die "service must look like api1, api2, api3 … (got: $service)"
case "$state" in
  sick)    action="touch /tmp/sick" ;;
  healthy) action="rm -f /tmp/sick" ;;
  *) die "state must be sick or healthy (got: $state)" ;;
esac

docker compose config --services 2>/dev/null | grep -qx "$service" \
  || die "unknown service: $service (check compose.yaml)"

docker compose exec -T "$service" sh -c "$action"

if [ "$state" = "sick" ]; then
  printf "  ${GREEN}✓${NC} %s /health now answers 503 sick\n" "$service"
  printf "    ${DIM}→ restore with: make heal api=%s${NC}\n" "$service"
else
  printf "  ${GREEN}✓${NC} %s /health now answers 200 ok\n" "$service"
fi
