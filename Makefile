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

# the backends' runtime — node --check runs in it, same trick
NODE_IMAGE := $(shell grep -oE 'node:[0-9]+-alpine' compose.yaml | head -1)

.PHONY: help setup install up down ps step reset boot stop start slow normal recreate sick heal logs fmt fmt-check check-js lint format format-check validate-steps check acme fleet xcaddy custom l4 version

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

boot: ## Finish a step switch that changes the admin endpoint (restart caddy on the active config)
	docker compose restart caddy

acme: ## Bring up the local ACME authority for step 20 (pebble + challtestsrv)
	docker compose --profile acme up -d
	docker compose exec -T caddy sh -c 'wget --no-check-certificate -qO- https://pebble:15000/roots/0' > tls/pebble-root.pem
	@echo "  pebble (ACME CA)  : https://pebble:14000/dir — in-network only"
	@echo "  api root          : acme/pebble.minica.pem — committed fixture (acme_ca_root)"
	@echo "  issuance root     : tls/pebble-root.pem — for curl --cacert (ephemeral:"
	@echo "                      regenerated at every pebble launch; refetch with make acme)"

fleet: ## Bring up the second proxy sharing the cert store (step 22)
	docker compose --profile fleet up -d

xcaddy: ## Build the custom Caddy (rate limiting + layer 4 — steps 23–24)
	@./scripts/xcaddy.sh

custom: ## Run step 23 (rate limiting) on the custom build, door :8085
	docker compose --profile xcaddy up -d

l4: ## Run step 24 (layer-4 routing) on the custom build, door :8086
	docker compose --profile l4 up -d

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
# The toolchain mirrors the repo's content: the product is Caddyfiles,
# so Caddy's own tools check them (fmt + validate, in the pinned caddy
# image); the one backend file is checked by its runtime (node --check
# in the node image); prettier formats docs and config only.

fmt: ## Format step Caddyfiles with caddy fmt (Caddy's own formatter)
	@./scripts/fmt.sh

fmt-check: ## Verify every step Caddyfile is caddy-fmt clean (the CI gate)
	@docker run --rm -v "$(CURDIR)":/src -w /src $(CADDY_IMAGE) \
	  sh -c 'for f in steps/*.caddyfile; do caddy fmt "$$f" | diff -q - "$$f" >/dev/null \
	    || { echo "  ✗ not caddy-fmt clean: $$f (run: make fmt)"; exit 1; }; done; \
	    echo "  ✓ all step Caddyfiles are caddy-fmt clean"'

check-js: ## Syntax-check the backend with its own runtime (node --check)
	@docker run --rm -v "$(CURDIR)":/src -w /src $(NODE_IMAGE) \
	  node --check api/server.js && echo "  ✓ api/server.js (node --check)"

lint: ## Prettier check on docs and config (md/yaml/json — never Caddyfiles)
	pnpm lint

format: ## Prettier write on docs and config (Caddyfiles: make fmt)
	pnpm format

format-check: ## Prettier check without writing (docs and config)
	pnpm format:check

validate-steps: ## Validate every step Caddyfile with caddy validate (needs Docker)
	@for f in steps/*.caddyfile; do \
	  if grep -q '^# MODULES:' "$$f"; then echo "  ○ $$f (custom build — make xcaddy)"; continue; fi; \
	  docker run --rm -v "$(CURDIR)":/src -v "$(CURDIR)/acme":/acme:ro -w /src \
	    $(CADDY_IMAGE) caddy validate --config "$$f" --adapter caddyfile >/dev/null 2>&1 \
	    || { echo "  ✗ invalid: $$f"; exit 1; }; \
	  echo "  ✓ $$f"; \
	done

check: fmt-check validate-steps check-js lint ## Run all quality gates

version: ## Print the running caddy and Docker Compose versions
	@docker compose exec caddy caddy version 2>&1 || echo "caddy: stack not running — make up"
	@docker compose version
