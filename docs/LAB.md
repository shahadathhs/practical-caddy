# LAB — the walkthrough

Five acts, 25 steps. Each step is one self-contained Caddyfile in
`steps/`; switch it live with `make step s=…`; every step's header
comment carries its own probes and expected output. This file holds the
map and the walkthroughs.

## The map

| Act                    | Steps | Topic                                                                                                                                                                                                         |
| ---------------------- | ----- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| I — the surface        | 01–03 | respond/file_server · matchers & handle · reverse_proxy + X-Forwarded-For                                                                                                                                     |
| II — the balancing act | 04–15 | random default · round_robin · weighted · least_conn · random_choose · identity family (hash/cookie) · composable fallbacks · passive health · active health · retries · the hold pattern · dynamic upstreams |
| III — the curtain      | 16–18 | `caddy adapt` (the JSON underneath) · the admin API · logs & metrics                                                                                                                                          |
| IV — TLS               | 19–22 | `tls internal` + mTLS · real ACME locally (Pebble) · on-demand TLS · the fleet sharing one cert store                                                                                                         |
| V — build your own     | 23–25 | xcaddy + caddy-ratelimit · caddy-l4 · `handle_response`                                                                                                                                                       |

The walkthroughs below are the steps that exist. The map above is the
full curriculum — later steps land in place, and the numbers never move.

## Step 01 — hello, Caddy

```bash
make up                                # seeds conf.d/Caddyfile from step 01 and starts the stack
curl -s localhost:8080/hello           # → hello from caddy · step 01
curl -s localhost:8080/                # → the static page from public/index.html
```

Expected:

```
hello from caddy · step 01
<!doctype html> …
```

What to notice:

- how little config this is — no `server {}` blocks, no `listen`, no
  user, no daemon directives
- the site address `:80` means "plain HTTP on this port" — no automatic
  HTTPS is attempted (that's act IV, on purpose)
- directives have a fixed sort order Caddy applies for you; step 02 is
  where you'll care

Re-run the switch to feel the harness (validates first, then a
zero-downtime reload via the admin API):

```bash
make step s=1
```

## Step 02 — matchers and handle

```bash
make step s=2
curl -s localhost:8080/anything               # → fallback: GET /anything
curl -s localhost:8080/api/users              # → matched: /api/* — backends at step 03
curl -s localhost:8080/strip/abc              # → prefix stripped, {path} is /abc
curl -s -A "iPhone" localhost:8080/phone      # → the User-Agent matcher
curl -s -H "Want: truth" localhost:8080/truth # → the expression matcher
```

What to notice: `handle` blocks are mutually exclusive — first match
wins, in the order written; the bare `handle` at the end is the else
branch. `handle_path` strips its prefix before anything inside it runs —
that's why `{path}` reports `/abc` for `/strip/abc`.

## Step 03 — reverse_proxy: the backends enter

```bash
make step s=3
for i in $(seq 1 12); do curl -s localhost:8080; done
```

Expected:

```
api2 · handled 4 · busy 1
x-forwarded-for: 192.168.65.1
api1 · handled 5 · busy 1
x-forwarded-for: 192.168.65.1
…
```

What to notice: all three names appear with **no `lb_policy` at all** —
random is the default (step 04 is about exactly that). The second line of
every body is proof Caddy set X-Forwarded-For automatically: your curl's
docker-network address, appended after stripping any value the client
tried to spoof. nginx needs `proxy_set_header` for this; Caddy does it
unless you say otherwise.

## Step 04 — random, the default

```bash
make step s=4
for i in $(seq 1 99); do curl -s localhost:8080; done | cut -d' ' -f1 | sort | uniq -c
```

Roughly a third each — and different numbers on every run. Run it twice.
That variance is the lesson: random keeps no state, so nothing needs
coordinating, and 99 rolls even out statistically. nginx's default
(round-robin — step 05's exact 1-2-3 cycling) is the deterministic twin.

## Step 05 — round_robin

```bash
make step s=5
for i in $(seq 1 12); do curl -s localhost:8080; done | cut -d' ' -f1 | paste -sd' ' -
```

Expected — identical on every run, even after a fresh reload:

```
api2 api3 api1 api2 api3 api1 api2 api3 api1 api2 api3 api1
```

(the wheel starts one notch in — the counter ticks before it picks; the
lesson is the strict cycle, not the starting slot)

What to notice: run it twice — deterministic, unlike step 04's dice.
nginx's default policy is this one. nginx also keeps round-robin state
per worker (the sibling nginx lab's step 02 exists to fix that with a
shared `zone`); single-process Caddy has no such surprise to fix.

## Step 06 — weighted_round_robin

```bash
make step s=6
for i in $(seq 1 10); do curl -s localhost:8080; done | cut -d' ' -f1 | paste -sd' ' -
```

Expected:

```
api1 api1 api1 api2 api3 api1 api1 api1 api2 api3
```

What to notice: same 60/20/20 share as nginx's `weight=3`, but a
different rhythm — nginx interleaves smoothly, Caddy takes runs of three.
Count it: 6/2/2 out of 10. Bonus experiment in the step header: weight
`0` drains a backend for new requests without deleting its line.

## Step 07 — least_conn

```bash
make step s=7
make slow api=api1 ms=2000
seq 1 36 | xargs -P 12 -I{} curl -s localhost:8080 | cut -d' ' -f1 | grep -v x-forwarded | sort | uniq -c
make normal api=api1
```

Expected — the slow backend keeps only what it was handed when the burst
began; everything after routes around it:

```
 4 api1
16 api2
16 api3
```

What to notice: every policy before this one routed by count; least_conn
routes by load — the "busy" counter in each body is the exact number the
policy reads. Fire only 12 concurrent and the split becomes ~4/4/4: short
bursts end in ties, ties break randomly, and the slow backend gets its
fair share of the pile. least_conn equalizes in-flight work — it does
not starve the slow backend.

## Step 08 — random_choose 2

```bash
make step s=8
for i in $(seq 1 99); do curl -s localhost:8080; done | cut -d' ' -f1 | grep -v x-forwarded | sort | uniq -c
seq 1 99 | xargs -P 6 -I{} curl -s localhost:8080 | cut -d' ' -f1 | grep -v x-forwarded | sort | uniq -c
```

What to notice: the SEQUENTIAL histogram is broken on purpose —
`64 api1 / 0 api2 / 35 api3`. With an idle fleet every candidate ties at
0 in-flight and ties return the first slot of the two-dart reservoir,
which the pool's first upstream occupies two-thirds of the time; the
middle upstream only ever sits in the unreached second slot. Add
concurrency and the same policy evens out (~a third each): the power of
two choices needs real load to compare. A quiet fleet exposes the
tie-breaker, not the algorithm.

## Step 09 — the identity family

```bash
make step s=9
for u in alice bob carol; do for i in 1 2 3; do curl -s -H "X-User-Id: $u" localhost:8080; done; done | cut -d' ' -f1 | grep -v x-forwarded | paste -sd' ' -
make stop s=api2
for u in alice bob carol; do printf '%-6s ' "$u"; curl -s -o /dev/null -w '%{http_code}\n' -H "X-User-Id: $u" localhost:8080; done
make start s=api2
```

Expected: each customer pinned to one backend (deterministic, not
necessarily even — in this mapping alice→api2, bob and carol→api1).
After `make stop s=api2`: **alice 502**, bob 200, carol 200 — the hash
keeps sending alice to her dead home. Failover is the health steps' job
(11–12), not the hash's. Restart api2 and alice returns home.

What to notice: HRW (rendezvous) hashing means the same value always
maps to the same upstream — and when the pool changes, only the removed
upstream's customers re-map. The step header also carries the ip_hash
NAT warning and the cookie-variant try-it (Caddy mints the affinity
cookie itself).

## Step 10 — composable policies

```bash
make step s=10
for i in $(seq 1 6); do curl -s localhost:8080; done | cut -d' ' -f1 | grep -v x-forwarded | paste -sd' ' -
for i in 1 2 3; do curl -s -H "X-User-Id: alice" localhost:8080; done | cut -d' ' -f1 | grep -v x-forwarded | paste -sd' ' -
```

Expected: strangers → `api1 api1 api1 api1 api1 api1` (the `first`
fallback); alice → `api2 api2 api2` (pinned, same home as step 09). Bob
pins to api1 — which is also the strangers' backend: served by identity
and by default on the same upstream.

What to notice: nginx gives you one scheme per upstream block; Caddy
stacks them — `header` primary, `first` fallback, five lines. Real
failover when api1 dies arrives with the health steps (11–12): `first`
can only skip a backend it knows is dead.

## Step 11 — passive health

```bash
make step s=11
make stop s=api2
for i in $(seq 1 12); do curl -s -o /dev/null -w '%{http_code} ' localhost:8080; done; echo
make start s=api2
make sick api=api3
for i in $(seq 1 12); do curl -s -o /dev/null -w '%{http_code} ' localhost:8080; done; echo
make heal api=api3
make slow api=api1 ms=2000
for i in $(seq 1 6); do curl -s -o /dev/null -w '%{time_total}s ' localhost:8080; done; echo
make normal api=api1
```

Expected: exactly one 502 (dying), exactly one 503 (sick), exactly one
2-second response (slow) — then the fleet benches the wounded backend
for `fail_duration`. The trade vs step 13's retries: benching protects
request #2 onward; ONE request always pays for the discovery. The three
experiments use three different backends because a bench lasts the full
30-second memory window.

## Step 12 — active health

```bash
make step s=12
make sick api=api2
sleep 8
for i in $(seq 1 12); do curl -s -o /dev/null -w '%{http_code} ' localhost:8080; done; echo
make heal api=api2
sleep 8
```

Expected: while api2 is sick — **all 200s and no api2 in the bodies**.
The timer asked /health twice, benched api2 before any customer could
pay (step 11's single 503 victim is gone). After healing, two passes
re-admit it and the rotation evens out. nginx open source has no
equivalent — active checks are the nginx-Plus sales pitch, four lines
in Caddy.

## Step 13 — retries, done right

```bash
make step s=13
make stop s=api3
for i in $(seq 1 12); do curl -s -o /dev/null -w '%{http_code} ' localhost:8080; done; echo
make start s=api3
make sick api=api2
for i in $(seq 1 12); do curl -s -o /dev/null -w '%{http_code} ' localhost:8080; done; echo
make heal api=api2
```

Expected: a dead backend costs **zero failures** — dial failures are
safe to repeat, so every method gets retried (rare footnote: random can
re-roll onto the dead backend until attempts run out). A sick backend
costs a third of the requests 503s — a clean 5xx is an answer, not a
failure, and repeating a request the app may have acted on is your
double-charge. The opt-in is `lb_retry_match expression
\`{rp.status_code} in [502, 503, 504]\``— which retries POSTs too,
unless you add`&& {method} == "GET"` yourself.

## Step 14 — the hold pattern

```bash
make step s=14
for i in $(seq 1 25); do curl -s -o /dev/null -w '%{http_code}/%{time_total}s\n' localhost:8080; sleep 0.3; done &
sleep 3; make recreate s=api1; wait
```

Expected: 25/25 **200** — never a 502 — with one request held ~1s (the
recreate window) while the rest answer in milliseconds. The proxy IS
the queue: a redeploy of the only backend is invisible to customers,
bounded by `lb_try_duration`. Hold time is latency, not magic — size
the window to your slowest deploy.

## Step 15 — dynamic upstreams

```bash
make step s=15
docker compose up -d --scale api1=3
sleep 4
for i in $(seq 1 9); do curl -s localhost:8080; done | cut -d' ' -f4 | grep -v x-forwarded | paste -sd' ' -
docker compose up -d --scale api1=1
sleep 4
for i in $(seq 1 6); do curl -s localhost:8080; done | cut -d' ' -f4 | grep -v x-forwarded | paste -sd' ' -
```

Expected: three counters advancing in lockstep (`4 4 10 5 5 11 6 6 12`)
— one DNS name, three live backends, round-robin through them — then
after the scale-down, one counter climbing alone
(`13 14 15 16 17 18`). The pool follows DNS on the refresh timer;
scaling needs no config change and no reload. Caveats: active health
checks don't run for dynamic upstreams — the "who is healthy" question
moves into whatever serves the records (service discovery's real job).

## Step 16 — caddy adapt: the JSON underneath

```bash
make step s=16
curl -s localhost:8080/ && curl -s localhost:8080/api/users | head -1
docker compose exec caddy caddy adapt --config /etc/caddy/Caddyfile --adapter caddyfile --pretty | head -60
docker compose exec caddy sh -c 'caddy adapt --config /etc/caddy/Caddyfile --adapter caddyfile > /tmp/lab.json && caddy validate --config /tmp/lab.json 2>&1 | tail -1'
```

Expected: the behavior unchanged, then the reveal — ten lines of
Caddyfile are 68 lines of JSON: `apps.http.servers.srv0`, matchers as
module objects, `handler: "reverse_proxy"`, `upstreams[].dial` — and no
`selection_policy` block (the absent default, step 04 made visible).
Look for `"group"` on the routes: the handle blocks' mutual exclusion
from step 02 was a route group all along. The final command prints
"Valid configuration" **without an adapter** — the JSON stands alone;
the Caddyfile is for humans, this is what the machine runs.

## Step 17 — the admin API

```bash
make step s=17        # 403 — reloads cannot open the admin endpoint
make boot             # finish the switch: restart caddy on it
curl -s localhost:2019/config/ | head -30
```

Expected: the `make step` refusal IS the first lesson — HTTP 403 "host
not allowed": Caddy refuses to let a POST open its own control plane to
the network, so admin-endpoint changes are boot-time state. `make boot`
completes the switch. Then: the running config as JSON, from your own
curl.

The reload unmasked, and the zero-drop proof:

```bash
docker compose exec caddy caddy adapt --config /etc/caddy/Caddyfile --adapter caddyfile > /tmp/lab.json
( for i in $(seq 1 60); do curl -s -o /dev/null -w "%{http_code}\n" localhost:8080; done > /tmp/codes.txt ) &
sleep 0.3
curl -s -X POST localhost:2019/load -H "Content-Type: application/json" --data-binary @/tmp/lab.json
wait; sort /tmp/codes.txt | uniq -c
```

Verified result: the POST lands mid-stream and **60/60 requests return
200** — the atomic swap is invisible to customers. POST the variant
from the step header and `/ping` appears on the live server with no
file and no reload command — full config replacement over plain HTTP,
which is also the security warning. Leaving this step:
`make step s=… && make boot`.

## Step 18 — logs and metrics

```bash
make step s=18
curl -s localhost:8080/metrics | grep upstreams_healthy
make sick api=api2 && sleep 10
curl -s localhost:8080/metrics | grep 'upstream="api2'
make heal api=api2 && sleep 10
for i in 1 2 3; do curl -s -o /dev/null localhost:8080; done
docker compose logs caddy --tail=2
```

Verified: traffic proxies; `/metrics` served **on the site** (the
standard Prometheus pattern — no admin dance, a plain reload step);
`make sick` flips `caddy_reverse_proxy_upstreams_healthy{upstream="api2:3000"}`
to **0** within two check intervals, heal returns it to 1 — and the
checker narrates itself in the logs ("status code out of tolerances" →
"host is up"). The access log: one structured JSON event per request.

Two gotchas the step teaches from its own drafting: a bare `metrics`
directive serves the registry at EVERY path (the reverse_proxy
vanished behind it until a path matcher was added), and the access log
records the request side only — who served it stays in the bodies and
the gauge.

## Step 19 — tls internal

```bash
make step s=19
curl -k https://localhost:8443
docker compose exec caddy cat /data/caddy/pki/authorities/local/root.crt > /tmp/root.crt
curl --cacert /tmp/root.crt https://localhost:8443
curl -s -o /dev/null -w '%{http_code} → %{redirect_url}\n' http://localhost:8080
```

Verified: same fleet, same balancing — but the door is TLS now. The
root lives in the `caddy_data` volume (`/data/caddy/pki/...`) with its
intermediate; `--cacert` turns "-k, trust me" into a real verified
chain. The HTTP door answers **308 → https** — auto-HTTPS appeared the
moment the site had a name. The mTLS variant in the step header was
verified live too: `trust_pool file /tls/client-ca.crt` +
`mode require_and_verify` — no client cert, no service; with
`--cert`/`--key`, full mutual TLS. (The lab's TLS door is :8443;
compose publishes the container's :443 there.)

## Step 20 — real ACME, locally

```bash
make acme
make step s=20
sleep 12
curl --cacert tls/pebble-root.pem --resolve caddy.lab:8443:127.0.0.1 https://caddy.lab:8443
docker compose logs caddy | grep -iE 'key authentication|authorization finalized|certificate obtained' | tail -3
```

Verified: the full ACME protocol, live — Caddy serves the HTTP-01 key
to pebble (via challtestsrv's DNS → the proxy's static address), the
authorization goes **valid**, the order finalizes, and
`certificate obtained successfully … issuer=pebble:14000-dir`. The curl
verifies the issued chain (`leaf ← Pebble Intermediate ← Pebble Root`)
against `tls/pebble-root.pem` and gets a backend body.

Two traps the step teaches: pebble's default **validation ports are
5002/5001**, not 80/443 (fixed by `acme/pebble.json`), and there are
**two different roots** — the minica that signs pebble's own API (what
`acme_ca_root` trusts) and the ephemeral root that signs issued
certificates (fetched from pebble's management API `/roots/0`, what
your curl trusts). Issuance takes ~11s: pebble's retryAfter delays are
real. Restart pebble and the ephemeral root — and every issued cert —
is dead; `make acme` refetches.

## Step 21 — on-demand TLS

```bash
make step s=21
curl -s "localhost:8080/ask?domain=welcome.lab"; echo
curl -s -o /dev/null -w '%{http_code}\n' "localhost:8080/ask?domain=stranger.lab"
docker compose exec caddy cat /data/caddy/pki/authorities/local/root.crt > /tmp/root.crt
curl --cacert /tmp/root.crt --resolve welcome.lab:8443:127.0.0.1 https://welcome.lab:8443
curl --cacert /tmp/root.crt --resolve stranger.lab:8443:127.0.0.1 https://stranger.lab:8443
docker compose logs caddy | grep -i obtained | tail -1
```

Verified: the ask gate is a plain route — `welcome.lab` → "allowed",
`stranger.lab` → 403. The first curl to welcome.lab mints a certificate
FROM THE INTERNAL CA AT HANDSHAKE TIME (the internal CA is fast, so the
proof is the log's timestamp — obtained at your curl, not at the
reload); stranger.lab's handshake fails outright — no cert, none
issued. The gate itself is one CEL expression on the query parameter:
your policy, your route, your decision.

## Step 22 — the fleet

```bash
make step s=22
make fleet
docker compose exec caddy cat /data/caddy/pki/authorities/local/root.crt > /tmp/root.crt
curl --cacert /tmp/root.crt https://localhost:8443
curl --cacert /tmp/root.crt https://localhost:8444
echo | openssl s_client -connect localhost:8443 -servername localhost 2>/dev/null | openssl x509 -noout -serial
echo | openssl s_client -connect localhost:8444 -servername localhost 2>/dev/null | openssl x509 -noout -serial
docker compose logs caddy2 2>&1 | grep -ci obtain || true
```

Verified: one root verifies both doors; the two proxies serve
**literally the same certificate** (identical serial
`1C8755DE…`), and caddy2 issued **zero** — it found the shared
`caddy_data` store and served what caddy had minted. The production
caveat is in the step header: real fleets use storage backends built
for concurrency (the Redis/S3 modules — custom builds, act V) or
on-demand issuance (step 21) deduplicating at the edge.

## Step 23 — xcaddy: the server is a build

```bash
make xcaddy          # first build: a few minutes
make custom          # step 23's door: :8085
seq 1 30 | xargs -P 10 -I{} curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8085 | sort | uniq -c
```

Verified: **5 × 200, 25 × 429** — the arithmetic of `window 1s /
events 5 / one bucket` to the request (nginx's sibling lab tells the
same story: 11 pass, 19 rejected). Stock Caddy has no rate limiting at
all — it is a module (github.com/mholt/caddy-ratelimit), compiled in
by xcaddy; `make xcaddy` builds the official image with your own
binary swapped in. The `# MODULES:` header line opts this step out of
`make validate-steps` — the stock binary rejects the directive, which
is the point; it validates on the build that can run it.

## Step 24 — caddy-l4: routing below HTTP

```bash
make xcaddy        # already built for step 23 — same image
make l4
curl -s localhost:8086/api1/one
curl -s localhost:8086/api2/two
curl -s localhost:8086/whatever
```

Verified: three answers from three backends — `api1`, `api2`, `api3` —
chosen by a proxy that never parsed a single request line. The
`http` matcher sniffs the first bytes of the raw TCP stream
(independent packet parsing) and exposes the ordinary matcher modules
at the _connection_ level; the `proxy` handler then pipes bytes
uninspected. The production pattern (in the step header) is the same
shape with `tls sni` — encrypted passthrough routing, one listener,
many protocols.

## Step 25 — handle_response: the maintenance page

```bash
make step s=25
make sick api=api2
for i in $(seq 1 12); do curl -s -o /dev/null -w '%{http_code} ' localhost:8080; done; echo
make heal api=api2
```

Verified: `200 200 503 200 503 …` — requests the random policy sent to
the sick backend get the maintenance page INSTEAD of the raw 503
("the fleet is having a moment — try again shortly"), the rest get
their backends, and the failure status stays an honest 503. The
boundary, verified too: a DEAD backend's 502 is the proxy's own error,
not a backend answer — `handle_response` rightly ignores it (that is
`handle_errors`' job). Sick answers; dead errors: two different tools.

---

The lab is complete: 25 steps, five acts, one binary — from a
four-line Caddyfile to a proxy you compiled yourself.

## How a step switch works

`make step s=…` → `scripts/step.sh`:

1. copy `steps/NN-*.caddyfile` over `conf.d/Caddyfile` (a backup is kept)
2. `caddy validate` inside the running container — a rejected config
   never reaches the server (rollback, previous step stays active)
3. `caddy reload` — an HTTP POST to the admin API, no dropped connections

The whole directory `conf.d/` is bind-mounted into the container as
`/etc/caddy`, which is why swapping the file needs no restart.

## The experiment knobs

| Knob                    | Command                                                                                     | Used by steps  |
| ----------------------- | ------------------------------------------------------------------------------------------- | -------------- |
| slow a backend          | `make slow api=api1 ms=2000` (undo: `make normal api=api1`)                                 | 07, 11         |
| sick / heal a backend   | `make sick api=api2` / `make heal api=api2`                                                 | 11, 12, 13     |
| kill / revive a backend | `make stop s=api2` / `make start s=api2`                                                    | 13, 14         |
| watch who serves what   | `for i in $(seq 1 12); do curl -s localhost:8080; done \| cut -d' ' -f1 \| sort \| uniq -c` | most of act II |

`make slow` recreates the container (counter restarts, sick state is
lost); `make sick`/`heal` flip a marker file inside the running container
(counter survives).
