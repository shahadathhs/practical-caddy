# acme/ — the local certificate authority's fixtures

- `pebble.json` — Pebble's config, with validation ports pinned to 80/443
  (Caddy's real listeners) and DNS via challtestsrv. Mounted into the
  pebble container by compose.yaml.
- `pebble.minica.pem` — Pebble's PUBLIC test root, copied from
  [pebble's repo](https://github.com/letsencrypt/pebble/blob/main/test/certs/pebble.minica.pem).
  It signs pebble's own API TLS, so `acme_ca_root` points here — this is
  what lets Caddy (and `caddy validate`, which mounts this directory)
  trust the CA itself. It only ever trusts a test CA whose private key
  is public by design; if the pebble image ever ships a new one, update
  this fixture.

The root that signs the certificates pebble ISSUES is ephemeral —
regenerated at every pebble launch, fetched at runtime by
`make acme` into `../tls/pebble-root.pem` (gitignored), and used by your
curl's `--cacert`.
