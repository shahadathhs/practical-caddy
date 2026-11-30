<div align="center">

# practical-caddy

**A proxy you can actually watch think.**

Three backends. One Caddy. Twenty-five Caddyfiles you hot-swap while it runs —
routing, every load-balancing policy, passive **and** active health checks,
retries, a redeploy nobody notices — live, in Docker Compose, under your own
curls.

[![CI](https://github.com/shahadathhs/practical-caddy/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/shahadathhs/practical-caddy/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![caddy](https://img.shields.io/badge/caddy-2.11-1F88C7)](https://caddyserver.com)
[![code style: caddy fmt](https://img.shields.io/badge/code_style-caddy_fmt-1F88C7)](https://caddyserver.com/docs/command-line#caddy-fmt)

[Quick start](#-quick-start) · [Step gallery](#-step-gallery) ·
[Walkthrough](docs/LAB.md) · [Concepts](docs/BASICS.md)

</div>

---

## Ninety-nine curls, and a starvation

Step 08 enables `random_choose 2` — the power-of-two-choices: throw two
random darts, keep the less loaded hit. Fire 99 requests one at a time:

```console
$ for i in $(seq 1 99); do curl -s localhost:8080; done | cut -d' ' -f1 | sort | uniq -c
  64 api1
   0 api2
  35 api3
```

**api2 got zero.** Under a policy whose whole job is spreading load. Idle
backends tie at 0 in-flight, ties return the first slot of the two-dart
reservoir, and the middle upstream can only ever land in the slot that is
never reached — fire the same 99 concurrently and the spread evens out.
Caddy's own docs don't mention this; the lab caught it by running the probe.

That's the level this lab works at: every concept becomes something you
_run, watch, and explain_ — including the ones the documentation glosses
over.

```text
                      ┌─────────────┐
  requests ─────────▶ │ caddy :80   │ ──┬──▶ api1 :3000
    :8080  (the proxy)└─────────────┘   ├──▶ api2 :3000    backends live on a
                                        └──▶ api3 :3000    private network —
                                                          only caddy is
                                                          reachable from outside
```

## What you'll walk away with

- **Every balancing policy Caddy ships** — random, round-robin, weighted,
  least_conn, random_choose, the identity family — with the trade-offs
  measured under your own curls
- **The tie-breaker quirk above** — and why power-of-two-choices needs
  real load to work
- **Three stickiness philosophies** — hash a header the client already
  has, hash the client IP (and its NAT trap), or mint your own affinity
  cookie — plus rendezvous hashing: kill a backend, only its customers
  re-map
- **Passive vs active health** — one victim vs zero victims; the
  four-line config nginx open source can't write
- **Retries and idempotency** — dial failures retry every method; a clean
  5xx never retries by default, because repeating a request the app may
  have acted on is how double-charges happen
- **The hold pattern** — redeploy the _only_ backend and watch 25/25
  requests come back 200
- **Dynamic upstreams** — the pool follows DNS: scale the service, the
  balancer's pool grows, no config change

## 🚀 Quick start

```bash
git clone https://github.com/shahadathhs/practical-caddy.git
cd practical-caddy

make setup          # prerequisites + deps + the stack, up and answering
make step s=8       # hot-swap the live Caddyfile… and probe it:
for i in $(seq 1 99); do curl -s localhost:8080; done | cut -d' ' -f1 | grep -v x-forwarded | sort | uniq -c
```

Requirements: **Docker** and **curl**. Node/pnpm are only needed for the
repo's own lint/format tooling — the backends run inside `node:26-alpine`
containers. `make setup` is OS-aware (macOS auto-installs, Linux prints
exact commands, Windows → WSL2).

## 🧪 Step gallery

Twenty-five self-contained Caddyfiles in [`steps/`](steps/) — each one a
complete config with its probe commands and expected outcome in the
header. Switch live; the running Caddy is never restarted.

| #   | Step                       | `make step s=…` | What you'll see                                                |
| --- | -------------------------- | --------------- | -------------------------------------------------------------- |
| 01  | [Hello, Caddy][s1]         | `s=1`           | a site block, two routes — and the leading-slash gotcha        |
| 02  | [Matchers & handle][s2]    | `s=2`           | path/header/expression matchers; `handle_path` strips          |
| 03  | [reverse_proxy][s3]        | `s=3`           | the backends enter: all three serve, X-Forwarded-For set       |
| 04  | [random][s4]               | `s=4`           | the default policy: dice-roll spread, different every run      |
| 05  | [round_robin][s5]          | `s=5`           | the deterministic twin — identical sequence, every run         |
| 06  | [weighted_round_robin][s6] | `s=6`           | `3 1 1` → runs of three (nginx interleaves; Caddy bursts)      |
| 07  | [least_conn][s7]           | `s=7`           | slow api1: sustained load routes around it; bursts tie         |
| 08  | [random_choose][s8]        | `s=8`           | two darts: idle fleet starves the middle backend (above)       |
| 09  | [Identity family][s9]      | `s=9`           | same customer, same backend — and the hash doesn't do health   |
| 10  | [Composable fallback][s10] | `s=10`          | pinned-by-header, strangers fall to `first` — five lines       |
| 11  | [Passive health][s11]      | `s=11`          | one victim, then benching: dead, sick, and slow all caught     |
| 12  | [Active health][s12]       | `s=12`          | zero victims — checks fire before any customer pays            |
| 13  | [Retries][s13]             | `s=13`          | dial failures retry everything; clean 5xx never (default)      |
| 14  | [Hold pattern][s14]        | `s=14`          | redeploy the ONLY backend: 25/25 × 200, one request held       |
| 15  | [Dynamic upstreams][s15]   | `s=15`          | the pool follows DNS: scale 3 → three counters; scale 1 → one  |
| 16  | [caddy adapt][s16]         | `s=16`          | ten Caddyfile lines → 68 of JSON; route groups unmasked        |
| 17  | [Admin API][s17]           | `s=17`          | the reload is a POST; 60/200s mid-swap; live config changes    |
| 18  | [Logs & metrics][s18]      | `s=18`          | sick → the health gauge flips to 0; JSON access logs           |
| 19  | [tls internal][s19]        | `s=19`          | Caddy is its own CA; --cacert verifies; mTLS variant           |
| 20  | [Real ACME][s20]           | `s=20`          | Pebble issues over a real HTTP-01; two roots, two jobs         |
| 21  | [On-demand TLS][s21]       | `s=21`          | certs minted at the handshake, gated by your own ask route     |
| 22  | [The fleet][s22]           | `s=22`          | two proxies, one root, the SAME certificate (identical serial) |
| 23  | [xcaddy][s23]              | `make custom`   | 5 × 200, 25 × 429 — rate limiting you compiled in yourself     |
| 24  | [caddy-l4][s24]            | `make l4`       | bytes routed by sniffed path — no HTTP ever parsed             |
| 25  | [handle_response][s25]     | `s=25`          | sick backends answer with your maintenance page, not raw 5xx   |

[s1]: steps/01-hello.caddyfile
[s2]: steps/02-matchers.caddyfile
[s3]: steps/03-reverse-proxy.caddyfile
[s4]: steps/04-random.caddyfile
[s5]: steps/05-round-robin.caddyfile
[s6]: steps/06-weighted.caddyfile
[s7]: steps/07-least-conn.caddyfile
[s8]: steps/08-random-choose.caddyfile
[s9]: steps/09-identity.caddyfile
[s10]: steps/10-fallback.caddyfile
[s11]: steps/11-passive-health.caddyfile
[s12]: steps/12-active-health.caddyfile
[s13]: steps/13-retries.caddyfile
[s14]: steps/14-hold.caddyfile
[s15]: steps/15-dynamic.caddyfile
[s16]: steps/16-adapt.caddyfile
[s17]: steps/17-admin.caddyfile
[s18]: steps/18-metrics.caddyfile
[s19]: steps/19-internal-ca.caddyfile
[s20]: steps/20-pebble.caddyfile
[s21]: steps/21-on-demand.caddyfile
[s22]: steps/22-fleet.caddyfile
[s23]: steps/23-ratelimit.caddyfile
[s24]: steps/24-l4.caddyfile
[s25]: steps/25-handle-response.caddyfile

**The walkthrough with real captured output for every step is
[docs/LAB.md](docs/LAB.md).**

Beyond config switching, the backends are controllable on purpose:

```bash
make slow api=api1 ms=2000    # a deliberately slow backend  (steps 07, 11)
make sick api=api2            # a broken backend: every path 503 (steps 11–13)
make heal api=api2            # …and it's back
make stop s=api2              # a dead backend               (steps 09, 13)
make start s=api2             # …and it's back
```

## 🔁 How switching works

Caddy loads exactly one file, `conf.d/Caddyfile` — [`conf.d/`](conf.d) is
bind-mounted into the container as `/etc/caddy`, so swapping the file
needs no restart. [`make step s=…`](scripts/step.sh) then:

1. **copies** the chosen step over `conf.d/Caddyfile`,
2. **validates** — `caddy validate`; a rejected config never reaches the
   running Caddy (the previous step stays active — rollback is built in),
3. **reloads** — `caddy reload`: an HTTP POST to Caddy's admin API on
   `:2019`. New requests get the new config, in-flight requests finish
   on the old one, no dropped connections.

The active config and the delay overrides are runtime state — gitignored,
so `git status` stays clean while you experiment, and `make up` re-seeds
step 01 from scratch.

## ⚙️ Commands

| Make                        | What it does                                       |
| --------------------------- | -------------------------------------------------- |
| `make setup`                | first-time: prerequisites + deps + stack           |
| `make up` / `make down`     | start / stop the lab                               |
| `make step s=…`             | switch the active step (full path or `s=3`)        |
| `make reset`                | back to step 01                                    |
| `make stop s=api2`          | stop one backend (failover demos)                  |
| `make start s=api2`         | start it again                                     |
| `make slow api=… ms=…`      | artificial backend delay (`make normal` undoes)    |
| `make sick` / `make heal`   | break a backend (every path 503) / fix it          |
| `make recreate s=api1`      | force-recreate one backend (the hold demo)         |
| `make boot`                 | finish a step switch that changes the admin port   |
| `make logs s=caddy`         | tail a service's logs                              |
| `make fmt`                  | `caddy fmt` — Caddy's own formatter, every step    |
| `make lint` / `make format` | prettier (docs + config; Caddyfiles use caddy fmt) |
| `make validate-steps`       | `caddy validate` over every step Caddyfile         |
| `make check`                | all quality gates (the CI gate)                    |
| `make help`                 | list all targets                                   |

## 📁 Repo layout

```
practical-caddy/
├── api/              # server.js — the one backend file (identity via NAME env)
├── public/           # static root for the file_server steps
├── conf.d/           # the ACTIVE config (Caddyfile — generated, gitignored)
├── steps/            # the lab: 15 self-contained Caddyfiles, numbered
├── scripts/          # step.sh (switch+reload) · slow.sh · flip.sh · setup.sh
├── compose.yaml      # api1–api3 (no published ports) + caddy (:8080, admin :2019 loopback)
├── docs/             # BASICS · LAB
└── .github/          # CI: lint + caddy validate on every Caddyfile + live smoke
```

## 📚 Docs

| Doc                              | Contents                                         |
| -------------------------------- | ------------------------------------------------ |
| [docs/LAB.md](docs/LAB.md)       | the full walkthrough — every step, real output   |
| [docs/BASICS.md](docs/BASICS.md) | the Caddy mental model: JSON, admin API, modules |

## 🏆 Challenges

After the twenty-five steps, three extensions (all against your own stack):

1. **A fourth backend** — add `api4` (compose + step 09's config), keep
   the `header` policy, and count which customers switch homes when the
   rendezvous-hashed pool grows.
2. **Forge an affinity cookie** — switch step 09 to `lb_policy cookie`,
   then compute the HMAC for a chosen backend and set the cookie
   yourself (the Caddy docs show the recipe) — you become a pinned
   customer by hand.
3. **Gate the retries** — add the `lb_retry_match` expression that
   retries 5xx responses for GETs only, and verify POSTs still fail
   honestly.

## 🤝 Contributing

PRs and issues are welcome — open an issue first for bigger step ideas.
CI must stay green: it lints, validates every step Caddyfile with
`caddy validate`, and smoke-tests the live stack on every push.

## 🙏 Acknowledgements

- [Caddy](https://caddyserver.com) — the [reverse_proxy
  docs](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy)
  behind every balancing step in this lab
- [Docker](https://www.docker.com/) — the whole lab is one
  `docker compose up`

## 📄 License

[MIT](LICENSE) © shahadathhs
