# The Quiet Home Server Handbook — Chapter 6 (Tier 2: DNS-01 Builder)
# File: companion-repo/06-caddy-https/Dockerfile
#
# Compiles Caddy 2.11 from official source with a single DNS-01 plugin.
# Swap "cloudflare" for porkbun, desec, route53, or hetzner as needed:
# https://github.com/caddy-dns

FROM caddy:2.11-builder AS builder

RUN xcaddy build \
    --with github.com/caddy-dns/cloudflare

FROM caddy:2.11-alpine

COPY --from=builder /usr/bin/caddy /usr/bin/caddy
