# Changelog

Newest first. Each entry names the file, what changed, and whether a
database schema or any manual step is involved. The book's procedures do
not change when a pin moves; read the note before you bump a tag.

## [Unreleased]

### Audit fixes (2026-12-21)

- Fixed the 2026-12 R1 audit items R-01 through R-14: Jellyfin now reads
  `HOST_LAN_IP` from its `.env`; Linux directory bootstrap re-runs with sudo
  and pre-creates UID 1000 appdata directories; README Rule 2 matches the real
  `${VAR:?}` behavior and `scripts/check-secrets.sh` rejects remaining
  `CHANGE_ME_*` values; the sshd drop-in is installed as `00-homelab.conf`
  with `AllowUsers` rewritten to `HOMELAB_USER`; the bootstrap detects UID
  1000 conflicts and adds the operator to the `docker` group; Tier 1 gains
  `06-caddy-https/docker-compose.tier1.yml`; backup/restore drills fail
  non-zero on Docker or PostgreSQL dump failures; failed upgrades restore
  the previous `.env`; the backup lock moved under `HOMELAB_ROOT/appdata`;
  dead Discussions/support links and missing handbook file headers were
  fixed; CI now runs ShellCheck and self-tests the secret gate. No database
  schema change and no manual migration step; existing deployments only need
  to pull `main` and copy the updated stack files.

### Repository

- Added `.github/workflows/ci.yml`: every push and pull request now runs the
  README's verification automatically — YAML / JSON-with-comments / `bash -n` /
  plist parsing, `docker compose config` on every Compose stack, `caddy validate`
  for both Caddyfiles (Tier 1 on the stock `caddy:2-alpine` image, Tier 2 on the
  DNS-01 image built from `06-caddy-https/Dockerfile`), plus placeholder and
  privacy audits over every file. No database schema or manual step is
  involved; the commands are the same ones listed under *Verify the Repository
  Before You Deploy* in the README.

### Foundation

- Added `scripts/privacy-audit.sh`: dependency-free scan for credential-like
  strings, non-placeholder IP addresses, private hostnames, and personal paths;
  exits non-zero and prints redacted `file:line` hits.
- Added `tests/test_structure.py` smoke tests (chapter directories, README
  internal links, YAML/JSON parsing) runnable with
  `python3 -m unittest discover -s tests -v`.
- Added repository foundation docs and templates: `AGENTS.md`,
  `docs/RELEASING.md` (semver tag and changelog flow), `.github/release.yml`,
  `.github/ISSUE_TEMPLATE/bug_report.md`, `.github/ISSUE_TEMPLATE/feature_request.md`,
  and `.github/pull_request_template.md`.
- Extended `.gitignore` for environment variants, databases, key material,
  build outputs, caches, and editor state.
- Extended `.github/workflows/ci.yml` with lightweight `test` and
  `privacy-audit` jobs and pip caching; the existing `verify` job is unchanged
  in scope.
- Added a README Quick Start with install, run, and test commands; handbook
  content under `01-tco-worksheet/` through `10-backups-dr/` is unchanged.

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
