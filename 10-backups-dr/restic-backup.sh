#!/usr/bin/env bash
# The Quiet Home Server Handbook — Chapter 10
# File: companion-repo/10-backups-dr/restic-backup.sh
# Quiesced DB dumps + dual-target Restic 3-2-1.
set -euo pipefail

HOMELAB_ROOT="${HOMELAB_ROOT:-/srv/homelab}"
PHOTOS_DIR="${PHOTOS_DIR:-/mnt/tank/photos}"
PAPERLESS_DIR="${PAPERLESS_DIR:-/mnt/tank/paperless}"
ENV_FILE="${HOMELAB_ROOT}/secrets/restic.env"
EXCLUDES_FILE="${HOMELAB_ROOT}/scripts/restic-excludes.txt"
DUMP_DIR="${HOMELAB_ROOT}/appdata/db-dumps"
# 中文注释：锁文件放在 HOMELAB_ROOT/appdata 下，避免 systemd PrivateTmp
# 把定时任务与手工运行的 /tmp 隔离开，导致两个备份并发执行。
LOCK_FILE="${HOMELAB_ROOT}/appdata/.restic.lock"

log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

[ -f "$ENV_FILE" ] || {
  log "ERROR: Missing secrets file $ENV_FILE"
  exit 1
}
# shellcheck disable=SC1090
source "$ENV_FILE"

: "${RESTIC_PASSWORD:?Set RESTIC_PASSWORD in restic.env}"
: "${LOCAL_REPO:?Set LOCAL_REPO in restic.env}"
: "${REMOTE_REPO:?Set REMOTE_REPO in restic.env}"
export RESTIC_PASSWORD

# Prevent overlapping backup/prune runs across Linux and macOS
mkdir -p "$(dirname "$LOCK_FILE")"
if command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK_FILE"
  flock -n 9 || {
    log "Backup already running (flock held); exiting."
    exit 0
  }
else
  if ! mkdir "${LOCK_FILE}.d" 2>/dev/null; then
    log "Backup already running (lockdir exists); exiting."
    exit 0
  fi
  trap 'rmdir "${LOCK_FILE}.d" 2>/dev/null || true' EXIT
fi

# Guard against writing to an unmounted USB backup path
LOCAL_MOUNT_PARENT="$(dirname "$LOCAL_REPO")"
if command -v mountpoint >/dev/null 2>&1; then
  mountpoint -q "$LOCAL_MOUNT_PARENT" || {
    log "ERROR: Local USB target $LOCAL_MOUNT_PARENT is not mounted!"
    exit 1
  }
else
  [ -d "$LOCAL_MOUNT_PARENT" ] || {
    log "ERROR: Local USB path $LOCAL_MOUNT_PARENT does not exist!"
    exit 1
  }
fi

mkdir -p "$DUMP_DIR"
chmod 700 "$DUMP_DIR"

# 中文注释：docker 不可用时必须非零退出，不能把失败当成“容器不存在”
# 静默跳过而继续上报“备份干净完成”。
if ! docker info >/dev/null 2>&1; then
  log "ERROR: docker daemon is unavailable; cannot dump PostgreSQL containers."
  exit 1
fi

log "Step 1/5: Creating consistent online database snapshots"
if ! docker_containers="$(docker ps --format '{{.Names}}')"; then
  log "ERROR: docker ps failed; refusing to report a clean backup."
  exit 1
fi
for pg_ctr in immich_postgres paperless_postgres; do
  if grep -qx "$pg_ctr" <<< "$docker_containers"; then
    log "Dumping PostgreSQL container: $pg_ctr"
    docker exec "$pg_ctr" sh -c \
      'pg_dumpall --clean --if-exists -U "${POSTGRES_USER:-postgres}"' \
      | gzip -9 > "${DUMP_DIR}/${pg_ctr}.sql.gz.tmp"
    mv "${DUMP_DIR}/${pg_ctr}.sql.gz.tmp" \
      "${DUMP_DIR}/${pg_ctr}.sql.gz"
  fi
done

declare_sqlite_backups=(
  "${HOMELAB_ROOT}/appdata/vaultwarden/db.sqlite3:vaultwarden.sqlite3"
  "${HOMELAB_ROOT}/appdata/uptime-kuma/kuma.db:uptime-kuma.sqlite3"
)
for pair in "${declare_sqlite_backups[@]}"; do
  src="${pair%%:*}"
  dst="${pair##*:}"
  if [ -f "$src" ]; then
    log "Snapshotting SQLite database: $src"
    sqlite3 "$src" ".timeout 5000" \
      ".backup '${DUMP_DIR}/${dst}.tmp'"
    mv "${DUMP_DIR}/${dst}.tmp" "${DUMP_DIR}/${dst}"
  fi
done

run_restic_target() {
  local label="$1"
  local repo="$2"

  local backup_paths=(
    "${HOMELAB_ROOT}/stacks"
    "${HOMELAB_ROOT}/appdata"
    "$PHOTOS_DIR"
  )
  if [ -d "$PAPERLESS_DIR" ]; then
    backup_paths+=("$PAPERLESS_DIR")
  fi

  log "Backing up to ${label} (${repo})"
  restic -r "$repo" backup \
    "${backup_paths[@]}" \
    --exclude-caches \
    --exclude-file="$EXCLUDES_FILE" \
    --tag nightly

  log "Applying retention policy on ${label}"
  restic -r "$repo" forget \
    --keep-daily 7 \
    --keep-weekly 4 \
    --keep-monthly 6 \
    --prune

  if [ "$(date +%u)" -eq 7 ]; then
    log "Sunday integrity audit (10% data subset) on ${label}"
    restic -r "$repo" check --read-data-subset=10%
  fi
}

log "Step 2/5: Running local encrypted backup (Copy 1)"
run_restic_target "local-usb" "$LOCAL_REPO"

log "Step 3/5: Running offsite cloud backup (Copy 2)"
run_restic_target "offsite-cloud" "$REMOTE_REPO"

log "Step 4/5: Cleaning temporary uncompressed artifacts"
chmod 600 "${DUMP_DIR}"/* 2>/dev/null || true

log "Step 5/5: Pinging Dead Man's Switch heartbeat URLs"
if [ -n "${EXTERNAL_HEARTBEAT_URL:-}" ]; then
  curl -fsS -m 10 --retry 3 "$EXTERNAL_HEARTBEAT_URL" >/dev/null
fi
if [ -n "${KUMA_PUSH_URL:-}" ]; then
  curl -fsS -m 10 --retry 2 "$KUMA_PUSH_URL" >/dev/null
fi

log "Nightly 3-2-1 backup completed cleanly."
