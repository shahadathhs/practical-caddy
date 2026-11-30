# ── practical-caddy Makefile ─────────────────────────────────────────
# Run `make` (or `make help`) to list all targets.
#
# The lab: three Node backends + one Caddy (compose.yaml), driven by
# switchable Caddyfiles in steps/. Switch with `make step` — never by
# hand-editing conf.d/Caddyfile.

.DEFAULT_GOAL := help

# caddy image for config validation — read from compose.yaml so it can
# never drift from the image the lab actually runs (dependabot bumps it).
# Keep version tags out of compose.yaml comments: this grep takes the
# first match, and comments count too.
CADDY_IMAGE := $(shell grep -oE 'caddy:[0-9.]+-alpine' compose.yaml | head -1)

.PHONY: help setup install up down ps step reset stop start slow normal recreate sick heal logs lint format format-check validate-steps check version

help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / \
	  {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

# ── Setup ─────────────────────────────────────────────────────────────

install: ## Install workspace dependencies (pnpm)
	pnpm install

setup: ## First-time setup: prerequisites, deps, and the lab stack
	@./scripts/setup.sh

up: ## Start the lab stack (seeds conf.d/Caddyfile from step 01 if missing)
	@mkdir -p conf.d
	@test -f conf.d/Caddyfile || cp steps/01-hello.caddyfile conf.d/Caddyfile
	docker compose up -d

down: ## Stop the lab stack and remove the containers
	docker compose down

ps: ## Show the lab stack status
	docker compose ps

# ── Proxy experiments ────────────────────────────────────────────────

step: ## Switch the active step: make step s=steps/04-random.caddyfile (or s=4)
	@test -n "$(s)" || { echo 'Usage: make step s=steps/04-random.caddyfile  (or just s=4)'; exit 1; }
	./scripts/step.sh "$(s)"

reset: ## Reset the active config back to step 01 (hello, caddy)
	./scripts/step.sh steps/01-hello.caddyfile

stop: ## Stop one backend (failover demo): make stop s=api2
	@test -n "$(s)" || { echo 'Usage: make stop s=api2'; exit 1; }
	docker compose stop "$(s)"

start: ## Start a stopped backend: make start s=api2
	@test -n "$(s)" || { echo 'Usage: make start s=api2'; exit 1; }
	docker compose start "$(s)"

slow: ## Make a backend artificially slow: make slow api=api1 ms=2000
	@test -n "$(api)" && test -n "$(ms)" || { echo 'Usage: make slow api=api1 ms=2000'; exit 1; }
	./scripts/slow.sh "$(api)" "$(ms)"

normal: ## Restore a backend to normal speed: make normal api=api1
	@test -n "$(api)" || { echo 'Usage: make normal api=api1'; exit 1; }
	./scripts/slow.sh "$(api)" 0

recreate: ## Force-recreate one backend (picks up env changes): make recreate s=api1
	@test -n "$(s)" || { echo 'Usage: make recreate s=api1'; exit 1; }
	docker compose up -d --force-recreate "$(s)"

sick: ## Flip a backend's /health to 503 (health-check steps): make sick api=api2
	@test -n "$(api)" || { echo 'Usage: make sick api=api2'; exit 1; }
	./scripts/flip.sh "$(api)" sick

heal: ## Restore a backend's /health to 200: make heal api=api2
	@test -n "$(api)" || { echo 'Usage: make heal api=api2'; exit 1; }
	./scripts/flip.sh "$(api)" healthy

logs: ## Tail a service's logs (default: caddy): make logs s=api1
	docker compose logs --tail=50 $(or $(s),caddy)

# ── Quality ──────────────────────────────────────────────────────────

lint: ## Lint (oxlint) + format check (prettier)
	pnpm lint

format: ## Format everything (prettier)
	pnpm format

format-check: ## Check formatting without writing (prettier)
	pnpm format:check

validate-steps: ## Validate every step Caddyfile with caddy validate (needs Docker)
	@for f in steps/*.caddyfile; do \
	  tmp=$$(mktemp -d); cp "$$f" "$$tmp/Caddyfile"; \
	  docker run --rm -v "$$tmp":/etc/caddy -w /etc/caddy \
	    $(CADDY_IMAGE) caddy validate --config Caddyfile --adapter caddyfile >/dev/null 2>&1 \
	    || { echo "  ✗ invalid: $$f"; rm -rf "$$tmp"; exit 1; }; \
	  rm -rf "$$tmp"; echo "  ✓ $$f"; \
	done

check: lint validate-steps ## Run all quality gates

version: ## Print the running caddy and Docker Compose versions
	@docker compose exec caddy caddy version 2>&1 || echo "caddy: stack not running — make up"
	@docker compose version
