#!/usr/bin/env bash
# The Quiet Home Server Handbook — Chapter 9
# File: companion-repo/09-observability/stack-health-check.sh
#
# One-shot readiness audit for the whole lab: mounts, Docker, every
# compose stack, HTTPS endpoints through Caddy, disk, backup freshness.
#
# Usage:
#   ./stack-health-check.sh           # human-readable, exit 0 = green
#   ./stack-health-check.sh --quiet   # warnings and failures only
set -euo pipefail

if [ "$(uname -s)" = "Darwin" ]; then
  HOMELAB_ROOT="${HOMELAB_ROOT:-/Users/ops/homelab}"
  TANK_ROOT="${TANK_ROOT:-/Volumes/Tank}"
else
  HOMELAB_ROOT="${HOMELAB_ROOT:-/srv/homelab}"
  TANK_ROOT="${TANK_ROOT:-/mnt/tank}"
fi
STACKS_DIR="${HOMELAB_ROOT}/stacks"
RESTIC_ENV="${HOMELAB_ROOT}/secrets/restic.env"
MAX_DISK_PCT="${MAX_DISK_PCT:-85}"
MAX_BACKUP_AGE_H="${MAX_BACKUP_AGE_H:-36}"
MODE="${1:-}"

FAIL=0
WARN=0
say()  { [ "$MODE" = "--quiet" ] || printf '%s\n' "$*"; }
ok()   { [ "$MODE" = "--quiet" ] || printf '  [ OK ] %s\n' "$*"; }
warn() { WARN=$((WARN + 1)); printf '  [WARN] %s\n' "$*"; }
bad()  { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$*"; }

for bin in docker curl; do
  command -v "$bin" >/dev/null 2>&1 || {
    printf 'ERROR: %s not found in PATH\n' "$bin" >&2
    exit 1
  }
done

# Read one top-level string field from a single-line JSON object.
json_field() {
  local line="$1" key="$2"
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$line" | jq -r ".[\"${key}\"] // empty"
  else
    printf '%s' "$line" | sed -n "s/.*\"${key}\":\"\([^\"]*\)\".*/\1/p"
  fi
}

say "==> [1/6] Storage mounts"
if [ -x "${HOMELAB_ROOT}/scripts/verify-mounts.sh" ]; then
  if "${HOMELAB_ROOT}/scripts/verify-mounts.sh" >/dev/null; then
    ok "verify-mounts.sh passed"
  else
    bad "verify-mounts.sh failed (run it directly for details)"
  fi
else
  warn "verify-mounts.sh not installed under ${HOMELAB_ROOT}/scripts"
fi

say "==> [2/6] Docker daemon and proxy network"
if docker info >/dev/null 2>&1; then
  ok "docker daemon reachable"
else
  bad "docker daemon unreachable"
fi
if docker network inspect homelab_proxy >/dev/null 2>&1; then
  ok "network homelab_proxy exists"
else
  bad "network homelab_proxy missing (Chapter 4, Quick Start step 1)"
fi

say "==> [3/6] Compose stacks (every service running, none unhealthy)"
for compose in "${STACKS_DIR}"/*/docker-compose.yml; do
  [ -f "$compose" ] || continue
  stack="$(basename "$(dirname "$compose")")"
  running=0
  total=0
  ps_json="$(docker compose -f "$compose" ps --all --format json \
    2>/dev/null || true)"
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    total=$((total + 1))
    svc="$(json_field "$line" Service)"
    state="$(json_field "$line" State)"
    status="$(json_field "$line" Status)"
    # 中文：here-string 替代管道，避免 pipefail 下 grep -q 的竞态告警。
    if [ "$state" = "running" ] && \
      ! grep -qiE 'unhealthy|starting' <<< "$status"; then
      running=$((running + 1))
    else
      bad "stack '${stack}' service '${svc}': ${state:-?} ${status}"
    fi
  done <<< "$ps_json"
  if [ "$total" -eq 0 ]; then
    warn "stack '${stack}' has no containers"
  elif [ "$running" -eq "$total" ]; then
    ok "stack '${stack}': ${running}/${total} running and healthy"
  fi
done

say "==> [4/6] HTTPS endpoints via Caddy (loopback, real certs)"
# Caddy's access-tier guards admit 172.20.0.1 (host-originated traffic),
# so each probe resolves the hostname to 127.0.0.1 while still checking
# the real wildcard certificate through SNI. Edit for Tier-1 .ts.net.
probe() {
  local url="$1" label="$2" host code
  host="$(printf '%s' "$url" | sed -E 's#https://([^/]+).*#\1#')"
  code="$(curl -sS -o /dev/null -m 10 -w '%{http_code}' \
    --resolve "${host}:443:127.0.0.1" "$url" 2>/dev/null \
    || printf '000')"
  case "$code" in
    2*|3*) ok "$label [HTTP $code]" ;;
    *) bad "$label [HTTP $code]" ;;
  esac
}
probe https://vault.home.example.com/alive vaultwarden
probe https://media.home.example.com/health jellyfin
probe https://photos.home.example.com/api/server/ping immich
probe https://docs.home.example.com/api/ paperless-ngx
probe https://ai.home.example.com/health open-webui
probe https://status.home.example.com/ uptime-kuma
probe https://metrics.home.example.com/ beszel

say "==> [5/6] Disk headroom"
for mount in "${HOMELAB_ROOT}" "${TANK_ROOT}"; do
  if [ ! -d "$mount" ]; then
    warn "${mount} not present"
    continue
  fi
  pct="$(df -P "$mount" | awk 'NR==2 {gsub(/%/,"",$5); print $5}')"
  if [ "${pct:-0}" -ge "$MAX_DISK_PCT" ]; then
    bad "${mount} at ${pct}% (threshold ${MAX_DISK_PCT}%)"
  else
    ok "${mount} at ${pct}%"
  fi
done

say "==> [6/6] Backup freshness (local restic repository)"
if ! command -v restic >/dev/null 2>&1; then
  warn "restic not installed; skipping"
elif [ ! -f "$RESTIC_ENV" ]; then
  warn "${RESTIC_ENV} missing; skipping"
else
  set +u
  # shellcheck disable=SC1090
  source "$RESTIC_ENV"
  set -u
  export RESTIC_PASSWORD
  snap_json="$(restic -r "$LOCAL_REPO" snapshots latest --json \
    2>/dev/null || true)"
  if [ -z "$snap_json" ]; then
    bad "no snapshot readable from ${LOCAL_REPO}"
  else
    last="$(printf '%s' "$snap_json" | \
      sed -n 's/.*"time":"\([^"]*\)".*/\1/p' | \
      sed -E 's/\.[0-9]+//; s/Z$//')"
    last_epoch="$(date -u -d "$last" +%s 2>/dev/null \
      || date -j -u -f '%Y-%m-%dT%H:%M:%S' "$last" +%s 2>/dev/null \
      || echo 0)"
    if [ "$last_epoch" -eq 0 ]; then
      warn "could not parse snapshot time '${last}'"
    else
      age_h=$(( ($(date +%s) - last_epoch) / 3600 ))
      if [ "$age_h" -ge "$MAX_BACKUP_AGE_H" ]; then
        bad "last snapshot ${age_h}h old (limit ${MAX_BACKUP_AGE_H}h)"
      else
        ok "last snapshot ${age_h}h old"
      fi
    fi
  fi
fi

say ""
say "Summary: ${FAIL} failed, ${WARN} warned"
[ "$FAIL" -eq 0 ]
