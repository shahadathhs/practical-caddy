# conf.d/ — the active Caddyfile lives here

`conf.d/Caddyfile` is the ONE config the running Caddy loads (compose
bind-mounts this directory into the container as `/etc/caddy`). It is
generated state:

- created by `make up` (seeded from step 01) — gitignored
- switched by `make step s=steps/NN-*.caddyfile`, which validates before
  reloading and rolls back on rejection
- never hand-edited, never committed

The step sources live in `steps/`; this directory only ever holds the one
active copy of them.
