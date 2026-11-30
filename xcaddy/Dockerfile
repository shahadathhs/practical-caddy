# Build a Caddy with modules the stock binary doesn't ship — the whole
# point of xcaddy: the server is a BUILD, not a product (step 23's
# rate limiting and step 24's layer-4 routing are modules, not
# features).
#
#   make xcaddy        → practical-caddy/caddy-custom (this file)
#
# The version matches the pinned caddy:2.11-alpine the lab runs, and
# the runtime stage IS that image with our binary swapped in — same
# entrypoint, same defaults, same conventions.
FROM golang:1.26-alpine AS builder
RUN apk add --no-cache git ca-certificates
RUN go install github.com/caddyserver/xcaddy/cmd/xcaddy@latest
WORKDIR /src
RUN xcaddy build v2.11.9 \
    --with github.com/mholt/caddy-ratelimit \
    --with github.com/mholt/caddy-l4

FROM caddy:2.11-alpine
COPY --from=builder /src/caddy /usr/bin/caddy
