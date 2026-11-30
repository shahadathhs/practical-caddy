# practical-caddy — Project Agent Instructions

A hands-on Caddy lab: three plain-Node backends and one Caddy in Docker
Compose, with the whole lab as switchable step Caddyfiles in `steps/`.
Structured as a pnpm workspace (mirrors the `adda` /
`practical-load-balancing-using-nginx` repos' tooling). Everything
proxy-related runs in Docker; the host only needs the tooling.

## Structure

```
practical-caddy/
├── api/            # server.js — THE one backend file (identity via NAME env)
├── public/         # static root for the file_server steps
├── conf.d/         # the active Caddyfile (generated, gitignored)
├── steps/          # the lab as self-contained Caddyfiles, numbered 01–25
├── scripts/        # step.sh (switch+reload), slow.sh, flip.sh, setup.sh
├── compose.yaml    # api1–api3 (no published ports) + caddy (:8080, admin :2019 on loopback)
├── docs/           # BASICS, LAB, (TLS, PRODUCTION as the acts land)
└── .github/        # CI: lint + config validation + live stack smoke test
```

## Commands

```bash
make setup                              # first-time: prerequisites + deps + stack up
make up / make down                     # start/stop the lab
make step s=steps/04-random.caddyfile   # switch the active config (or s=4)
make slow api=api1 ms=2000              # artificial backend delay (make normal api=api1)
make sick api=api2 / make heal api=api2 # flip /health to 503 and back (no restart)
make stop s=api2 / make start s=api2    # failover experiments
make check                              # lint + validate all step Caddyfiles
```

## Conventions

- **One active config**: Caddy loads exactly `conf.d/Caddyfile`. It is
  generated state, gitignored — never hand-edit or commit it. Switch with
  `make step s=…` (copy → `caddy validate` → `caddy reload` via the admin
  API, atomically with rollback).
- **Every step file is complete and self-contained** — a full Caddyfile that
  could serve alone. New experiments are new `steps/NN-name.caddyfile`
  files, numbered in teaching order (01–25 across five acts, fixed from
  day one); step headers explain the directives, the probe commands, and
  the expected outcome.
- `api/server.js` stays **dependency-free plain Node** — backends run in
  `node:26-alpine` with no npm install. Configuration via env (`NAME`,
  `DELAY_MS`), never by copying the file three times. `make sick` breaks a
  backend — **every path answers 503** via a marker file (`make heal`
  restores); healthy responses carry a `busy` in-flight count so
  least_conn becomes visible in probes.
- Backends have **no published ports** — only `caddy` exposes `:8080` (plus
  the admin API on `127.0.0.1:2019`, loopback only). Never publish backend
  ports; the private network is the point of the lab.
- Delay experiments go through `make slow api=… ms=…` (writes the gitignored
  `compose.override.yaml` and force-recreates the service), never by editing
  `compose.yaml`.
- Validate before reload: `make step` runs `caddy validate` automatically;
  after touching any Caddyfile, run `make validate-steps`.
- Caddyfiles use **tab indentation** (caddy fmt style) and are
  hand-formatted (prettier ignores them); everything else (js/yaml/md/json)
  is prettier-formatted (semi, double quotes, width 100). Linting: oxlint,
  `correctness` as errors. Host tooling is lint/format only — the lab
  itself runs entirely in Docker, and `make validate-steps` needs nothing
  but Docker.
- Conventional commit style is preferred (`feat:`, `fix:`, `chore:`,
  `docs:` …), and commits are kept short.
- Docs live in `docs/`, not the repo root.
- Never commit unless explicitly asked.

## Quality policy

- After any step-config change: `make validate-steps`, then one real
  `make step s=…` switch plus the step's probe commands (see docs/LAB.md).
- After tooling/config changes: `make check` and a smoke run — `make up`,
  then ten curls through `http://localhost:8080`, all 200.
- CI (`.github/workflows/ci.yml`) runs lint, validates every step Caddyfile
  with `caddy validate`, and smoke-tests the live stack on every push/PR —
  keep it green.
