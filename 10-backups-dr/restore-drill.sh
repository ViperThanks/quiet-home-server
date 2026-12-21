#!/usr/bin/env bash
# The Quiet Home Server Handbook — Chapter 10
# File: companion-repo/10-backups-dr/restore-drill.sh
# Isolated bare-metal recovery fire drill.
# Usage:
#   ./restore-drill.sh run [local|remote]
#   ./restore-drill.sh cleanup
set -euo pipefail

HOMELAB_ROOT="${HOMELAB_ROOT:-/srv/homelab}"
ENV_FILE="${HOMELAB_ROOT}/secrets/restic.env"
DRILL_DIR="${DRILL_DIR:-/tmp/restore-drill}"
DRILL_CTR="restore_drill_vw"
DRILL_PORT="18080"

log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

cleanup_drill() {
  log "Removing isolated test container and /tmp/restore-drill..."
  docker rm -f "$DRILL_CTR" >/dev/null 2>&1 || true
  rm -rf "$DRILL_DIR"
  log "Cleanup complete. Production containers were never touched."
}

run_drill() {
  local source_mode="${1:-remote}"
  [ -f "$ENV_FILE" ] || {
    log "ERROR: Missing $ENV_FILE"
    exit 1
  }
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  export RESTIC_PASSWORD

  # 中文注释：docker 不可用时直接非零退出，避免演练脚本静默放行。
  if ! docker info >/dev/null 2>&1; then
    log "ERROR: docker daemon is unavailable; cannot run restore drill."
    exit 1
  fi

  local repo="$REMOTE_REPO"
  if [ "$source_mode" = "local" ]; then
    repo="$LOCAL_REPO"
  fi

  cleanup_drill
  mkdir -p "$DRILL_DIR"
  chmod 700 "$DRILL_DIR"

  log "Step 1/4: Restoring latest snapshot (${source_mode}: ${repo})"
  restic -r "$repo" restore latest \
    --target "$DRILL_DIR" \
    --include "${HOMELAB_ROOT}/appdata/db-dumps" \
    --include "${HOMELAB_ROOT}/appdata/vaultwarden" \
    --include "${HOMELAB_ROOT}/stacks"

  local restored_dumps="${DRILL_DIR}${HOMELAB_ROOT}/appdata/db-dumps"
  local vw_dump="${restored_dumps}/vaultwarden.sqlite3"
  local pg_dump="${restored_dumps}/immich_postgres.sql.gz"

  log "Step 2/4: Auditing restored database integrity"
  [ -f "$vw_dump" ] || {
    log "ERROR: Restored Vaultwarden SQLite snapshot missing!"
    exit 1
  }
  local sqlite_ok
  sqlite_ok="$(sqlite3 "$vw_dump" 'PRAGMA integrity_check;')"
  [ "$sqlite_ok" = "ok" ] || {
    log "ERROR: SQLite integrity check failed: $sqlite_ok"
    exit 1
  }
  log "Vaultwarden SQLite PRAGMA integrity_check: OK"

  # 中文注释：只要部署或快照里存在 Immich 栈，就必须有 PostgreSQL 转储，
  # 缺失时不能跳过并打印 FIRE DRILL PASSED。
  local restored_immich="${DRILL_DIR}${HOMELAB_ROOT}/stacks/immich"
  if [ -d "${HOMELAB_ROOT}/stacks/immich" ] || [ -d "${restored_immich}" ]; then
    [ -f "$pg_dump" ] || {
      log "ERROR: Immich Postgres snapshot missing from restored backup!"
      exit 1
    }
  fi

  if [ -f "$pg_dump" ]; then
    gzip -t "$pg_dump"
    local table_count
    table_count="$(gzip -dc "$pg_dump" \
      | grep -c '^CREATE TABLE' || true)"
    log "Immich Postgres dump valid (${table_count} tables found)"
  fi

  log "Step 3/4: Booting isolated Vaultwarden drill container"
  local vw_data="${DRILL_DIR}/vw-live"
  mkdir -p "$vw_data"
  cp -p "$vw_dump" "${vw_data}/db.sqlite3"
  local att_src="${DRILL_DIR}${HOMELAB_ROOT}/appdata"
  att_src="${att_src}/vaultwarden/attachments"
  if [ -d "$att_src" ]; then
    cp -rp "$att_src" "${vw_data}/"
  fi

  docker run -d \
    --name "$DRILL_CTR" \
    -p "127.0.0.1:${DRILL_PORT}:80" \
    -e SIGNUPS_ALLOWED=false \
    -v "${vw_data}:/data" \
    vaultwarden/server:1.33.2 >/dev/null

  log "Step 4/4: Probing isolated instance on 127.0.0.1:${DRILL_PORT}"
  sleep 4
  curl -fsS "http://127.0.0.1:${DRILL_PORT}/alive" >/dev/null
  log "FIRE DRILL PASSED: HTTP 200 from isolated Vaultwarden!"
  log "SSH tunnel: ssh -L 18080:127.0.0.1:18080 ops@100.64.0.10"
  log "When finished verifying, run: ./restore-drill.sh cleanup"
}

case "${1:-run}" in
  run)     run_drill "${2:-remote}" ;;
  cleanup) cleanup_drill ;;
  *)
    printf 'Usage: %s [run [local|remote] | cleanup]\n' "$0" >&2
    exit 1
    ;;
esac
