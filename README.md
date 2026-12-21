# The Quiet Home Server Handbook — Companion Repository

Every configuration file, script, and command in ***The Quiet Home Server
Handbook: Build a Silent, Low-Power Apple Silicon & Mini PC Home Lab with
Docker, Tailscale, Caddy, Jellyfin, Vaultwarden, Local AI, and Automated
3-2-1 Backups*** (Rowan Hale, Quiet Stack Press) lives in this repository.
It is free, MIT-licensed, and it always will be: nothing in the book is
gated behind a sign-up, an e-mail form, or a purchase.

The book is available on Amazon in Kindle and paperback editions.

<!-- After the book is live, link the sentence above:
     [available on Amazon](https://www.amazon.com/dp/YOUR_ASIN) in Kindle and paperback editions. -->

## Known Issues & Errata (2026-12-21)

A repository audit on 2026-12-21 found issues that could break a fresh
deployment or weaken the security baseline. They are fixed on `main` in the
2026-12-21 errata update (PR #2, merged 2026-12-21); pull the latest
`main` before following the Quick Start below.

| ID | Area | Fix |
|---|---|---|
| R-01 | Jellyfin port binding | Jellyfin now consumes `HOST_LAN_IP` from its `.env` instead of a hardcoded LAN IP |
| R-02 | Directory bootstrap | `init-homelab-dirs.sh` re-runs with sudo on Linux and derives ownership from `HOMELAB_USER` |
| R-03 | UID 1000 app data | `init-homelab-dirs.sh` pre-creates `appdata/vaultwarden` and `appdata/jellyfin/{config,cache}` |
| R-04 | Secret hygiene | README Rule 2 now states what `${VAR:?}` really checks, and `scripts/check-secrets.sh` rejects remaining `CHANGE_ME_*` values |
| R-05 | SSH AllowUsers | The installer rewrites `AllowUsers` to `HOMELAB_USER` instead of always allowing `ops` |
| R-06 | UID 1000 conflict | The bootstrap detects an existing UID 1000 account before calling `useradd -u 1000` |
| R-07 | sshd drop-in ordering | The drop-in is installed as `00-homelab.conf` so `50-cloud-init.conf` cannot take precedence |
| R-08 | Tier-1 edge | Added `docker-compose.tier1.yml` with a stock Caddy image, 8443-8448 published only on `HOST_TAILSCALE_IP`, the tailscaled socket mount, and no Cloudflare token; LAN access is limited to `lan_or_tailnet` apps |
| B-01 | Tier-1 source guard | `Caddyfile.tier1-tsnet` now imports `tailnet_only` / `lan_or_tailnet` on every site (443/8448 tailnet-only), and `docker-compose.tier1.yml` binds all ports to `HOST_TAILSCALE_IP` (PR #2, merged 2026-12-21) |
| E-01 | 书稿对齐：Tier-1 默认仅走 Tailnet | 书稿第 5 章 §5.6、第 6 章 §6.1–§6.2 与 §6.5、第 7 章 §7.2 描述的是含局域网访问的 Tier-1 用法；配套仓库默认收紧为 `docker-compose.tier1.yml` 端口绑定 `HOST_TAILSCALE_IP`、`Caddyfile.tier1-tsnet` 全站点带 `tailnet_only`/`lan_or_tailnet` 守卫。需要局域网暴露时按下方说明改回 `HOST_LAN_IP` 并自担风险（PR #2 之后，2026-12-21） |
| R-09 | Backup/restore failures | Backup and restore drills fail non-zero when Docker or a PostgreSQL dump is missing; the bootstrap adds the operator to the `docker` group |
| R-10 | Upgrade rollback | A failed image pull restores the previous `.env` tag before exiting |
| R-11 | Backup lock | The backup lock moved from `/tmp` to `${HOMELAB_ROOT}/appdata/.restic.lock` |
| R-12 | Support links | Removed the 404 Discussions link and direct setup questions to Issues |
| R-13 | File headers | Missing handbook chapter/path headers were added and the README wording now matches the JSON exception |
| R-14 | CI depth | CI carries Chinese explanation comments, runs ShellCheck on every shell script, and tests the secret gate |

### Tier-1 默认仅走 Tailnet（书稿对齐，2026-12-21）

书稿第 5 章 §5.6、第 6 章 §6.1–§6.2 与 §6.5、第 7 章 §7.2 描述的是含局域网访问的 Tier-1 用法（第 6 章 §6.2 的 `docker run -p 443:443 -p 8443-8448:8443-8448` 未限定宿主监听地址，且原 Tier-1 `Caddyfile` 没有来源守卫）。配套仓库从本勘误起**默认只走 Tailnet**：`docker-compose.tier1.yml` 将 443 与 8443–8448 全部绑定到 `HOST_TAILSCALE_IP`，`Caddyfile.tier1-tsnet` 的 7 个站点均带 `tailnet_only` / `lan_or_tailnet` 守卫（443/8448 为 `tailnet_only`，8443–8447 为 `lan_or_tailnet`）。

如果你确实需要局域网访问（例如第 5 章 §5.6 与第 7 章 §7.2 的电视场景）：

1. 在 `stacks/core/.env` 中把 `HOST_TAILSCALE_IP` 那一行改为 `HOST_LAN_IP=<本机局域网地址>`（或同时保留两行，并把 `HOST_LAN_IP` 写成局域网地址）。
2. 把 `docker-compose.tier1.yml` 四条 `ports` 前缀 `${HOST_TAILSCALE_IP:?Set HOST_TAILSCALE_IP in .env}` 改为 `${HOST_LAN_IP:?Set HOST_LAN_IP in .env}`，让端口真正监听在局域网地址。
3. 调整 `Caddyfile` 守卫：8443–8447 已使用 `import lan_or_tailnet`；若也要把 443（Vaultwarden）或 8448（Beszel）暴露给局域网，把对应站点的 `import tailnet_only` 改为 `import lan_or_tailnet`（建议保持 `tailnet_only`）。

这样做会把对应端口暴露给局域网内所有设备并绕过 Tailnet ACL，**风险由读者自行承担**；仅在可信局域网中临时使用，或继续采用书稿第 6 章 §6.3–§6.4 的 Tier-2 `lan_or_tailnet` 方案。

Every handbook file is sanitized (only RFC-reserved placeholders, never a
real address, hostname, account, or key) and machine-validated: YAML and JSON
parse, every Compose file passes `docker compose config`, every shell
script passes `bash -n` and ShellCheck, the Caddyfiles pass `caddy validate`,
the launchd plist passes `plutil -lint`.

---

## Quick Start

From a clone of this repository, the repository checks take three commands.
They need Python 3 (for an isolated test environment) and no Docker daemon,
host changes, or secrets:

```bash
# Install
python3 -m venv .venv && .venv/bin/python -m pip install --no-cache-dir pyyaml

# Run
./scripts/privacy-audit.sh

# Test
.venv/bin/python -m unittest discover -s tests -v
```

The audit prints `privacy audit: ... 0 hit(s)` and exits `0`; the tests print
`OK`. For the full syntax, Compose, and Caddy verification see *Verify the
Repository Before You Deploy* below.

---

## Deploy the Stacks (Track A — Linux Mini PC)

Run these from a clone of this repository on the server, in order. Steps
0–2 assume the host is prepared as described in Chapters 2–3 of the book.

```bash
# 0. Prepare the host (Chapter 2) and storage (Chapter 3) scripts first.
sudo HOMELAB_USER=ops bash 02-host-bootstrap/linux-headless-harden.sh
sudo HOMELAB_USER=ops TARGET_UID=1000 TARGET_GID=1000 bash 03-storage-layout/init-homelab-dirs.sh
install -m 0755 03-storage-layout/verify-mounts.sh /srv/homelab/scripts/
bash /srv/homelab/scripts/verify-mounts.sh

# 1. Install the Docker log-rotation defaults and the shared proxy network.
sudo install -m 0644 04-compose-foundation/daemon.json /etc/docker/daemon.json
sudo systemctl restart docker
docker network create --subnet 172.20.0.0/24 homelab_proxy

# 2. Copy each stack into place (hidden .env.example files travel with /. ).
for stack in core jellyfin immich vaultwarden paperless-ngx local-ai observability; do
  install -d "/srv/homelab/stacks/${stack}"
done
cp -R 06-caddy-https/. /srv/homelab/stacks/core/
cp -R 07-daily-stack/jellyfin/. /srv/homelab/stacks/jellyfin/
cp -R 07-daily-stack/immich/. /srv/homelab/stacks/immich/
cp -R 07-daily-stack/vaultwarden/. /srv/homelab/stacks/vaultwarden/
cp -R 07-daily-stack/paperless-ngx/. /srv/homelab/stacks/paperless-ngx/
cp 08-local-ai/docker-compose.linux.yml /srv/homelab/stacks/local-ai/docker-compose.yml
cp 08-local-ai/ollama-env-tuning.conf 08-local-ai/.env.example /srv/homelab/stacks/local-ai/
cp 09-observability/docker-compose.yml 09-observability/.env.example /srv/homelab/stacks/observability/
install -m 0755 09-observability/stack-health-check.sh \
  09-observability/safe-upgrade-rollback.sh scripts/check-secrets.sh /srv/homelab/scripts/
# In every stack directory:
#   cp .env.example .env && chmod 600 .env   (edit every CHANGE_ME_* value)
# Edge flavor (choose one in /srv/homelab/stacks/core/):
#   Tier 2 (default, wildcard domain): docker-compose.yml + Caddyfile (needs CF_API_TOKEN)
#   Tier 1 (.ts.net, stock Caddy): set HOST_TAILSCALE_IP in core/.env, cp Caddyfile.tier1-tsnet Caddyfile,
#     and remove/replace the unused CF_API_TOKEN line so the secret gate passes; then use -f docker-compose.tier1.yml

# 3. Refuse placeholders, then build and start the edge, app stacks, observability.
bash /srv/homelab/scripts/check-secrets.sh /srv/homelab/stacks
(cd /srv/homelab/stacks/core && docker compose up -d --build)
# Tier 1 instead: (cd /srv/homelab/stacks/core && docker compose -f docker-compose.tier1.yml up -d)
for stack in jellyfin immich vaultwarden paperless-ngx local-ai observability; do
  (cd "/srv/homelab/stacks/${stack}" && docker compose up -d)
done

# 4. Install the nightly backup (Chapter 10) and run the restore drill.
install -m 0755 10-backups-dr/restic-backup.sh 10-backups-dr/restore-drill.sh /srv/homelab/scripts/
install -m 0644 10-backups-dr/restic-excludes.txt /srv/homelab/scripts/
install -m 0600 /dev/null /srv/homelab/secrets/restic.env   # then paste restic.env.example values
sudo cp 10-backups-dr/homelab-backup.service 10-backups-dr/homelab-backup.timer /etc/systemd/system/
sudo systemctl enable --now homelab-backup.timer
bash /srv/homelab/scripts/restore-drill.sh run local

# 5. Audit everything from one place.
bash /srv/homelab/scripts/stack-health-check.sh
```

### Track B — Apple Silicon Mac

The same files, with the differences listed under *Two Hardware Tracks*
below: the stack root is `/Users/ops/homelab` instead of `/srv/homelab`,
bulk storage is `/Volumes/Tank`, Ollama runs natively for Metal and the
Compose file is `08-local-ai/docker-compose.macos-hybrid.yml`, and the
nightly backup is scheduled by `10-backups-dr/com.example.homelab-backup.plist`
(launchd) instead of the systemd timer. Chapter 2's
`02-host-bootstrap/macos-pmset-headless.sh` replaces the Linux bootstrap
script.

## Verify the Repository Before You Deploy

Run from the repository root. The first block needs only Python 3 with
PyYAML and, on macOS, `plutil`; the second needs the Docker CLI (no daemon
required) and works on a throwaway copy so no `.env` is created here.

```bash
# 1. Syntax gate: YAML / JSON-with-comments / shell / plist (about one second).
python3 -c "import yaml,sys; [yaml.safe_load(open(f)) for f in sys.argv[1:]]" \
  0*/docker-compose*.yml 0*/*/docker-compose*.yml 04-compose-foundation/docker-compose.template.yml \
  && python3 -c "import json,re,sys; [json.loads(re.sub(r',(\s*[}\]])', r'\1', re.sub(r'//[^\n]*', '', open(f).read()))) for f in sys.argv[1:]]" \
  05-tailscale-network/tailnet-policy.hujson \
  && for f in 0*/*.sh; do bash -n "$f"; done \
  && plutil -lint 10-backups-dr/com.example.homelab-backup.plist \
  && echo "syntax OK"

# 2. Compose interpolation + schema on a scratch copy (Docker CLI, no daemon).
tmp="$(mktemp -d)"; cp -R . "$tmp/repo"; cd "$tmp/repo"
for d in 04-compose-foundation 06-caddy-https 07-daily-stack/* 08-local-ai 09-observability; do
  [ -f "$d/.env.example" ] && cp "$d/.env.example" "$d/.env"
done
for f in 0*/docker-compose*.yml 0*/*/docker-compose*.yml 04-compose-foundation/docker-compose.template.yml; do
  docker compose -f "$f" config --quiet || echo "FAILED: $f"
done && echo "compose OK"; cd - >/dev/null; rm -rf "$tmp"

# 3. Optional: Caddy. The stock binary validates Tier 1; Tier 2 needs the DNS
#    plugin image built in Chapter 6. A "not formatted" notice is cosmetic.
caddy validate --adapter caddyfile --config 06-caddy-https/Caddyfile.tier1-tsnet
```

The same checks (plus placeholder and privacy audits) run automatically on
every push and pull request through [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

## What Is Where (Chapter → Directory Map)

| Chapter | Directory | Deploy target on the host | What you get |
|---|---|---|---|
| 1 | `01-tco-worksheet/` | — | 3-year wall-wattage electricity and SaaS payback worksheet |
| 2 | `02-host-bootstrap/` | `~/.ssh/authorized_keys`, `/etc/ssh/sshd_config.d/00-homelab.conf` | Headless hardening, power-loss auto-boot, sleep prevention, UPS shutdown |
| 3 | `03-storage-layout/` | `/etc/fstab`, `/etc/samba/smb.conf`, `/mnt/tank` | UUID mounts, three-tier directory bootstrap, SMB/Time Machine share, mount guard |
| 4 | `04-compose-foundation/` | `/etc/docker/daemon.json`, per-stack `.env` | Compose v2 template with healthchecks, log caps, secret hygiene |
| 5 | `05-tailscale-network/` | Mesh admin console ACL editor | Least-privilege ACL policy, direct-connection and Split-DNS verifier |
| 6 | `06-caddy-https/` | `/srv/homelab/stacks/core/` | Choose one edge: Tier-1 `.ts.net` Caddyfile + `docker-compose.tier1.yml`, or Tier-2 DNS-01 `Dockerfile` + wildcard `Caddyfile` + `docker-compose.yml` |
| 7 | `07-daily-stack/` | `/srv/homelab/stacks/{jellyfin,immich,vaultwarden,paperless-ngx}/` | Production stacks for media, photos, passwords, documents |
| 8 | `08-local-ai/` | `/srv/homelab/stacks/local-ai/` | Ollama + Open WebUI, memory-ceiling tuning (Linux and macOS variants) |
| 9 | `09-observability/` | `/srv/homelab/stacks/observability/` | Uptime Kuma + Beszel, schema-aware upgrade/rollback, whole-lab health check |
| 10 | `10-backups-dr/` | `/srv/homelab/scripts/`, `secrets/restic.env`, systemd timer / launchd plist | Quiesced DB dumps, dual-target encrypted Restic backup, restore fire drill, recovery card |

Every handbook file that supports comments (all files under `01-` through
`10-` except the plain-JSON `04-compose-foundation/daemon.json`) opens with
two comment lines naming its chapter and its path in this repository
(`# File: companion-repo/<directory>/<file>`), after a shebang or XML
declaration where one is required, exactly as the book reproduces it. If a
line wraps on your e-reader, download the file instead of retyping it.

## Two Hardware Tracks

| | Track A — Linux Mini PC | Track B — Apple Silicon |
|---|---|---|
| OS | Ubuntu Server 24.04 LTS, headless | macOS, headless, OrbStack |
| Stack root | `/srv/homelab` | `/Users/ops/homelab` |
| Bulk storage | `/mnt/tank` (ext4/XFS, `fstab` UUID + `nofail`) | `/Volumes/Tank` (APFS) |
| Ollama | Container (`08-local-ai/docker-compose.linux.yml`) | Native `brew install ollama` + `docker-compose.macos-hybrid.yml` |
| Nightly backup timer | `homelab-backup.timer` | `com.example.homelab-backup.plist` |
| Jellyfin transcoding | Intel QuickSync via `/dev/dri` | Direct Play (comment out `group_add`/`devices`) |

## Sanitization & Placeholder Convention

| Placeholder | Purpose | RFC / Standard |
|---|---|---|
| `home.example.com` | Base private domain for internal HTTPS subdomains | RFC 2606 |
| `quiet-srv.tailnet-example.ts.net` | Native Tailscale HTTPS name (Tier 1) | RFC 2606 |
| `192.168.1.50` | Static DHCP address of the home server on the LAN | RFC 1918 |
| `192.168.1.1` | Residential router / gateway | RFC 1918 |
| `100.64.0.10` | Tailnet (mesh VPN) address of the home server | RFC 6598 |
| `172.20.0.0/24` | `homelab_proxy` user-defined Docker bridge | Docker docs |
| `100.100.100.100` | Mesh DNS resolver address | Vendor constant |
| `ops` (`UID 1000`, `GID 1000`) | Non-root administrative service user | POSIX |
| `/srv/homelab` | Canonical stack root on Linux Mini PCs (`/Users/ops/homelab` on macOS) | FHS 3.0 |
| `/mnt/tank` | Bulk capacity tier (`/Volumes/Tank` on macOS) | — |
| `CHANGE_ME_*` | Secrets you must replace in a `chmod 600` `.env` before `docker compose up` | Security baseline |
| `ops@example.com` | Account contact e-mail | RFC 2606 |

Replace every `CHANGE_ME_*` value and the `192.168.1.x` / `home.example.com`
placeholders with your own before deploying. Nothing here has ever contained a
real address, hostname, account, or key.

## Secret Hygiene Rules

1. `cp .env.example .env && chmod 600 .env` in every stack; `.env` is never committed.
2. Required variables use the `${VAR:?message}` form, which only rejects an
   unset or empty variable; it does not detect placeholder values. Before the
   first `docker compose up`, run
   `bash /srv/homelab/scripts/check-secrets.sh /srv/homelab/stacks` (from
   `scripts/check-secrets.sh`): it exits non-zero while any `.env` still
   contains a `CHANGE_ME_*` value, and CI self-tests that gate.
3. Values containing `$` (Argon2 hashes in `vaultwarden/.env`) stay single-quoted.
4. The Restic repository password and cloud keys are kept **outside** the server
   (printed recovery card, `10-backups-dr/emergency-recovery-card-template.md`).

## Staying Current (Errata and Updates)

Image tags are pinned to the versions validated at press time (the Preface
table in the book, December 2026). When a pin needs to move, or a reader
reports an error in a file, the change lands in two places:

- [Releases](../../releases) — one note per change: what moved, whether a
  database schema is involved, and the exact upgrade step. Use
  **Watch → Custom → Releases** to be notified without leaving GitHub.
- [CHANGELOG.md](CHANGELOG.md) — the running list, newest first.

Errata for the printed text are listed in the changelog under the matching
chapter number. The book's procedures do not go stale when a version number
does; read the release note before you bump a tag.

## Support

- Bug in a file here? Open an [Issue](../../issues/new/choose) with the
  chapter number and the exact command you ran.
- Question about your setup? Open an [Issue](../../issues/new/choose) with
  the feature-request template and the details of your setup. Please redact
  domains, IP addresses, and keys before posting.
- Found a typo in the book? Issues are fine for those too; they are
  collected into the changelog.

## License & Trademarks

Templates are released under the [MIT License](LICENSE) for readers of the
book. All product names are used for identification only and remain the
property of their respective owners; this repository is not affiliated with
any vendor.

<!--
Optional (paste only once the product page exists; the book itself never
links here, per the KDP content guidelines):

## Pro Kit (optional)

The free repository is the whole book. The **Pro Kit** adds automation and
operational extras the book stops short of: an interactive initializer that
writes every `.env` with generated secrets and validates each stack, ready-made
Grafana/Prometheus dashboards and alert rules, multi-node Tailscale ACL
templates with policy tests, a disaster-recovery drill suite with reports, and
safe upgrade automation with rollback. One payment, 12 months of updates,
household license: [Pro Kit](CREEM_CHECKOUT_URL).
-->
