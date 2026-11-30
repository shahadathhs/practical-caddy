# BASICS — the Caddy mental model

Caddy is one Go binary that speaks HTTP. Everything in this lab is a
detail of that sentence — and three of those details are load-bearing.
Hold onto them and every step's config will read as obvious rather than
magic.

## Idea 1 — the Caddyfile is sugar; JSON is the config

What Caddy actually runs is a JSON document: apps → servers → routes →
handlers, all of them **modules** with IDs like `http.handlers.reverse_proxy`
or `http.matchers.path`. The Caddyfile is a friendly skin over that JSON:
`caddy` always _adapts_ it first (`caddy adapt --pretty` shows you the
result), and `caddy validate`, `caddy reload`, `caddy run` all accept
either format.

Practical consequences you'll meet in this lab:

- directive order: the Caddyfile sorts directives into a fixed, sane order
  for you (`respond` before `file_server`, etc.) — step 02 makes this
  visible
- anything the Caddyfile syntax can't express is still expressible in JSON
  — step 16 drops the sugar and runs the JSON directly
- errors are module-level: a rejected config names the exact module that
  refused it

## Idea 2 — the admin API is the control plane

Caddy listens on `localhost:2019` (inside the container; the lab publishes
it to your loopback only). It speaks a small REST API:

- `GET /config/` — dump the running config as JSON
- `POST /load` — atomically replace it: **zero dropped connections**
- `GET /metrics` — Prometheus metrics

`caddy reload` is just a client of that endpoint — an HTTP POST. This is
what `make step` uses: copy → validate → reload, with rollback if
validation fails. nginx needs signals and shared memory dances to do the
same; Caddy does it over HTTP.

## Idea 3 — the binary is a build

Caddy has almost no compile-time-optional features — and everything else
is a module you compile in with **xcaddy**. Rate limiting (step 23) and
layer-4 proxying (step 24) are not features Caddy "has"; they are modules
the community ships and _you build in_. The server you run is a build
with the parts list you chose.

## Automatic HTTPS — the flag we plant now

Say a site address that isn't `:port` — like `example.com` — and Caddy
manages certificates for it: ACME issuance, renewal, redirect-to-HTTPS,
no cron jobs. It can also mint certificates from its own **internal CA**
(`tls internal`), issue on demand at handshake time, or share one cert
store across a fleet. The lab stays plain HTTP (`:80` blocks) until act
IV, where a real local ACME server (Pebble) joins the stack and none of
your real domains or rate limits are at risk.

## The cast

Identical to the sibling nginx lab — same three backends, same one door:

- `api1`, `api2`, `api3` — one plain-Node file (`api/server.js`),
  identity from the `NAME` env var, **no published ports**
- `caddy` — the only door: `localhost:8080` → `:80` in the container
- probe commands count who served what: bodies are "name first", so
  `curl … | cut -d' ' -f1 | sort | uniq -c` is the lab's heartbeat

Two upgrades over the nginx cast, for the balancing act:

- `/health` is **flippable**: `make sick api=api2` → the WHOLE backend
  answers 503 on every path (instant, a marker file — no restart),
  `make heal api=api2` → 200 again. Active checks watch `/health`;
  passive health and retries watch the 5xx responses on real traffic.
- every body carries a **busy count** (in-flight requests right now), so
  `least_conn` and power-of-two-choices become visible in the probe output
