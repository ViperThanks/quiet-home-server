# Repository Agent Guide

Repository-level operating notes for contributors and coding agents working in
this checkout. This is a public, English-language companion repository for
*The Quiet Home Server Handbook*: templates, scripts, and documentation only,
with no compiled runtime and no package registry.

## Repository Map

| Path | Responsibility |
|---|---|
| `01-tco-worksheet/` | Three-year wall-wattage and payback worksheet |
| `02-host-bootstrap/` | Headless Linux/macOS bootstrap and sshd drop-in |
| `03-storage-layout/` | fstab example, directory bootstrap, SMB/Time Machine, mount verification |
| `04-compose-foundation/` | Compose v2 template, `.env.example`, Docker log-rotation defaults |
| `05-tailscale-network/` | Tailnet ACL policy (`hujson`) and direct-connection verifier |
| `06-caddy-https/` | Tier-1/Tier-2 Caddyfiles, Tier-2 `Dockerfile`, Compose stack |
| `07-daily-stack/` | Production stacks for Jellyfin, Immich, Vaultwarden, Paperless-ngx |
| `08-local-ai/` | Ollama + Open WebUI Compose variants and tuning config |
| `09-observability/` | Uptime Kuma, Beszel, health check, schema-aware upgrade/rollback |
| `10-backups-dr/` | Restic backup scripts, excludes, systemd units, launchd plist, recovery card |
| `scripts/` | Repository tooling (`privacy-audit.sh`, `check-secrets.sh`) |
| `tests/` | Dependency-light repository smoke and regression tests |
| `docs/` | Contributor and release documentation |
| `.github/` | CI workflow, release-note categories, issue and PR templates |

`README.md` remains the reader-facing entry point; `CHANGELOG.md` tracks
changes and `docs/RELEASING.md` describes version tags.

## Build, Run, and Test

There is no build step and no compiled artifact. The three repository commands
are the same ones listed in the README Quick Start:

```bash
# Install the isolated test environment (PyYAML only)
python3 -m venv .venv && .venv/bin/python -m pip install --no-cache-dir pyyaml

# Run the privacy audit (standard library only, must exit 0)
./scripts/privacy-audit.sh

# Test the repository structure, README links, and YAML/JSON parsing
.venv/bin/python -m unittest discover -s tests -v
```

CI runs the same checks in `.github/workflows/ci.yml` across the `verify`,
`test`, and `privacy-audit` jobs. Do not add Docker image pulls, host changes,
or service restarts to the repository test path.

## Red Lines

- `01-tco-worksheet/` through `10-backups-dr/` are published handbook content.
  Do not rewrite their prose or configuration logic in foundation or tooling
  changes. If you find a suspected privacy leak, report it in the pull request
  body instead of silently editing the document.
- Never commit `.env` files, keys, tokens, passwords, private keys, or real
  infrastructure details. Placeholders stay RFC-reserved (`example.com`,
  documented `ops` user, documented placeholder addresses) and secrets stay
  `CHANGE_ME_*`.
- Keep personal machine paths out of the repository. Documentation uses `~`,
  relative paths, or the documented `ops` placeholder user only.
- Keep English comments and documentation consistent with the public
  repository; do not add local-only agent rule files or editor state.
- Do not bump pinned versions, create tags, or publish releases from a content
  change without following `docs/RELEASING.md`.
- `scripts/privacy-audit.sh` is a required gate; a pull request with hits must
  not merge.
