# Changelog

Newest first. Each entry names the file, what changed, and whether a
database schema or any manual step is involved. The book's procedures do
not change when a pin moves; read the note before you bump a tag.

## [Unreleased]

### Repository

- Added `.github/workflows/ci.yml`: every push and pull request now runs the
  README's verification automatically — YAML / JSON-with-comments / `bash -n` /
  plist parsing, `docker compose config` on every Compose stack, `caddy validate`
  for both Caddyfiles (Tier 1 on the stock `caddy:2-alpine` image, Tier 2 on the
  DNS-01 image built from `06-caddy-https/Dockerfile`), plus placeholder and
  privacy audits over every file. No database schema or manual step is
  involved; the commands are the same ones listed under *Verify the Repository
  Before You Deploy* in the README.

## [1.0.0] — 2026-12 — First edition

Initial release matching the first edition of *The Quiet Home Server
Handbook* (45 files, both hardware tracks). Every image tag below was
current and working when the manuscript was validated in December 2026:

| Component | Pin |
|---|---|
| Caddy | 2.11 (DNS-01 image built in Chapter 6) |
| Jellyfin | 10.10.6 |
| Immich | v1.132.3 |
| Vaultwarden | 1.33.2 |
| Paperless-ngx | 2.14.7 |
| Ollama | 0.5.11 |
| Open WebUI | v0.5.18 |
| Uptime Kuma | 1.23.16 |
| Beszel | 0.9.1 (hub and agent) |
| PostgreSQL / Redis | postgres:16.8-alpine, redis:7.4-alpine |

### Errata

None reported yet. Found a mistake in the printed text? Open an Issue with
the chapter and page number; confirmed errata are listed here under the
chapter number and fixed in the repository file when one is involved.
