# practical-caddy

A hands-on Caddy lab: three plain-Node backends and one Caddy in Docker
Compose, with the whole lab as switchable step Caddyfiles in `steps/`.

**The promise:** one binary, from your first Caddyfile to a proxy you compile
yourself — routing, every load-balancing policy, passive **and** active health
checks, retries with idempotency, the admin API, automatic HTTPS against a
local ACME CA, and a build of your own with the modules you chose.

Everything runs in Docker; the host only needs the tooling.

## Quickstart

```bash
make setup                              # first time: prerequisites + deps + stack up
curl -s localhost:8080/hello            # → hello from caddy · step 01
make step s=1                           # switch the active step (s=steps/01-hello.caddyfile works too)
```

## The map — five acts, 25 steps

| Act                    | Steps | What you'll feel                                                                                                                                                                                |
| ---------------------- | ----- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| I — the surface        | 01–03 | `respond`/`file_server`, matchers & `handle`, `reverse_proxy` + X-Forwarded-For defaults                                                                                                        |
| II — the balancing act | 04–15 | random (the default!), round-robin, weighted, least_conn, power-of-two choices, the identity family, composable policies, passive + active health, retries, the hold pattern, dynamic upstreams |
| III — the curtain      | 16–18 | `caddy adapt` — the JSON underneath; the admin API; logs & metrics                                                                                                                              |
| IV — TLS               | 19–22 | internal CA + mTLS, real ACME via a local Pebble, on-demand TLS, the fleet sharing one cert store                                                                                               |
| V — build your own     | 23–25 | xcaddy, caddy-l4, `handle_response`                                                                                                                                                             |

Acts ship as volumes: v1 (acts I–II, steps 01–15) is **complete**; v2
adds the curtain + TLS, v3 the builds. Numbering was fixed from day one
so links never rot.

## Structure

```
practical-caddy/
├── api/            # server.js — THE one backend file (identity via NAME env)
├── public/         # static root for the file_server steps
├── conf.d/         # the active Caddyfile (generated, gitignored)
├── steps/          # the lab as self-contained Caddyfiles, numbered 01–25
├── scripts/        # step.sh (switch+reload), slow.sh, flip.sh, setup.sh
├── compose.yaml    # api1–api3 (no published ports) + caddy (:8080, admin :2019 on loopback)
├── docs/           # BASICS, LAB (TLS and PRODUCTION land with their acts)
└── .github/        # CI: lint + config validation + live stack smoke test
```

Sibling lab: [`practical-load-balancing-using-nginx`](../practical-load-balancing-using-nginx) —
same cast, other engine. Run both and diff the steps: that's the comparison.
