#!/usr/bin/env bash
# ── Format Caddyfiles with Caddy's own formatter ─────────────────────
# caddy fmt is the gofmt of Caddyfiles: canonical tabs, spacing, one
# blank line between blocks. It runs in the pinned caddy image from
# compose.yaml — the host needs no caddy binary, the same pattern
# `make validate-steps` uses for checking.
#
#   scripts/fmt.sh                               # all steps/*.caddyfile
#   scripts/fmt.sh steps/02-matchers.caddyfile   # or specific files
#                                                 (lint-staged passes these)
#   make fmt                                      # the make wrapper
set -euo pipefail
cd "$(dirname "$0")/.."

CADDY_IMAGE="$(grep -oE 'caddy:[0-9.]+-alpine' compose.yaml | head -1)"

shopt -s nullglob
# lint-staged passes absolute paths; the container mounts the repo at
# /src, so strip the repo prefix (a no-op for already-relative paths)
files=()
for f in "$@"; do
  files+=("${f#"$PWD"/}")
done
if [ ${#files[@]} -eq 0 ]; then
  files=(steps/*.caddyfile)
fi
if [ ${#files[@]} -eq 0 ]; then
  echo "no Caddyfiles to format"
  exit 0
fi

docker run --rm -v "$PWD":/src -w /src "$CADDY_IMAGE" \
  sh -c 'for f in "$@"; do caddy fmt --overwrite "$f"; done' fmt "${files[@]}"

printf "  ✓ caddy fmt: %s\n" "${files[*]}"
