/**
 * Tasks run by lint-staged on git-staged files (via the husky pre-commit hook).
 *
 * The tasks mirror the repo's content: Caddyfiles go through Caddy's own
 * formatter (scripts/fmt.sh runs caddy fmt in the pinned image); the one
 * JS file is syntax-checked by its runtime and prettier-formatted; docs
 * and config files get prettier.
 */
export default {
  "*.caddyfile": ["./scripts/fmt.sh"],
  "*.js": ["node --check", "prettier --write"],
  "*.{cjs,mjs,json,md,yml,yaml}": ["prettier --write"],
};
