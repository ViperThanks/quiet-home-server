#!/usr/bin/env bash
# The Quiet Home Server Handbook — Chapter 9
# File: companion-repo/09-observability/safe-upgrade-rollback.sh
# Schema-aware upgrade & atomic rollback.
# Usage:
#   ./safe-upgrade-rollback.sh upgrade <stack_dir> <env_key> <new_tag>
#   ./safe-upgrade-rollback.sh rollback <snapshot_dir>
set -euo pipefail

HOMELAB_ROOT="${HOMELAB_ROOT:-/srv/homelab}"
SNAP_ROOT="${HOMELAB_SNAP_ROOT:-${HOMELAB_ROOT}/appdata/snapshots}"

usage() {
  cat <<'EOF'
Usage:
  safe-upgrade-rollback.sh upgrade <stack_dir> <env_key> <new_tag>
  safe-upgrade-rollback.sh rollback <snapshot_dir>

Examples:
  ./safe-upgrade-rollback.sh upgrade \
    /srv/homelab/stacks/immich IMMICH_VERSION v1.132.3
  ./safe-upgrade-rollback.sh rollback \
    /srv/homelab/appdata/snapshots/immich-20260510-091500
EOF
  exit 1
}

log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

snapshot_databases() {
  local stack_dir="$1"
  local snap_dir="$2"
  local ctrs
  ctrs="$(docker compose -f "$stack_dir/docker-compose.yml" \
    ps -q 2>/dev/null || true)"

  for cid in $ctrs; do
    local cname img
    cname="$(docker inspect --format '{{.Name}}' "$cid" | sed 's|^/||')"
    img="$(docker inspect --format '{{.Config.Image}}' "$cid")"
    case "$img" in
      *postgres*|*pgvecto*|*tensorchord*|*vectorchord*)
        log "Dumping PostgreSQL container: $cname"
        local pg_user
        pg_user="$(docker exec "$cname" printenv POSTGRES_USER || true)"
        docker exec "$cname" sh -c \
          "pg_dumpall --clean --if-exists -U '${pg_user:-postgres}'" \
          > "$snap_dir/pg-${cname}.sql"
        printf '%s\n' "$cname" > "$snap_dir/pg_container.txt"
        ;;
    esac
  done

  local stack_name
  stack_name="$(basename "$stack_dir")"
  local search_dirs=("${HOMELAB_ROOT}/appdata/${stack_name}")
  if [ "$stack_name" = "observability" ]; then
    search_dirs+=("${HOMELAB_ROOT}/appdata/uptime-kuma")
  fi
  local appdata_dir
  for appdata_dir in "${search_dirs[@]}"; do
    if [ -d "$appdata_dir" ]; then
      find "$appdata_dir" -maxdepth 2 -type f \
        \( -name '*.sqlite3' -o -name 'kuma.db' \) 2>/dev/null | \
      while IFS= read -r dbfile; do
        local base
        base="$(basename "$dbfile")"
        log "Snapshotting SQLite file: $dbfile"
        sqlite3 "$dbfile" ".timeout 5000" \
          ".backup '${snap_dir}/sqlite-${base}'"
        printf '%s|%s\n' "$dbfile" "sqlite-${base}" \
          >> "$snap_dir/sqlite_map.txt"
      done
    fi
  done
}

wait_for_stack_health() {
  local stack_dir="$1"
  local max_wait="${2:-90}"
  local elapsed=0

  while [ "$elapsed" -lt "$max_wait" ]; do
    local bad=0
    local cids
    cids="$(docker compose -f "$stack_dir/docker-compose.yml" ps -q)"
    for cid in $cids; do
      local state health
      state="$(docker inspect --format '{{.State.Status}}' "$cid")"
      local fmt='{{if .State.Health}}{{.State.Health.Status}}'
      fmt="${fmt}{{else}}none{{end}}"
      health="$(docker inspect --format "$fmt" "$cid")"
      if [ "$state" != "running" ]; then
        bad=1
      elif [ "$health" != "none" ] && [ "$health" != "healthy" ]; then
        bad=1
      fi
    done
    if [ "$bad" -eq 0 ]; then
      return 0
    fi
    sleep 5
    elapsed=$((elapsed + 5))
  done
  return 1
}

cmd_upgrade() {
  local stack_dir="$1"
  local env_key="$2"
  local new_tag="$3"
  local stack_name ts snap_dir

  [ -f "$stack_dir/docker-compose.yml" ] || {
    log "ERROR: Missing $stack_dir/docker-compose.yml"
    exit 1
  }
  [ -f "$stack_dir/.env" ] || {
    log "ERROR: Missing $stack_dir/.env"
    exit 1
  }

  stack_name="$(basename "$stack_dir")"
  ts="$(date '+%Y%m%d-%H%M%S')"
  snap_dir="${SNAP_ROOT}/${stack_name}-${ts}"
  mkdir -p "$snap_dir"
  chmod 700 "$snap_dir"

  log "Step 1/5: Saving config + quiesced DB snapshot to $snap_dir"
  printf '%s\n' "$stack_dir" > "$snap_dir/stack_dir.txt"
  cp -p "$stack_dir/docker-compose.yml" "$snap_dir/docker-compose.yml"
  cp -p "$stack_dir/.env" "$snap_dir/.env"
  docker compose -f "$stack_dir/docker-compose.yml" images \
    > "$snap_dir/images-before.txt"
  snapshot_databases "$stack_dir" "$snap_dir"

  log "Step 2/5: Updating ${env_key}=${new_tag} in $stack_dir/.env"
  if grep -q "^${env_key}=" "$stack_dir/.env"; then
    sed -i.bak "s|^${env_key}=.*|${env_key}=${new_tag}|" \
      "$stack_dir/.env"
    rm -f "$stack_dir/.env.bak"
  else
    log "ERROR: Key ${env_key} not found in $stack_dir/.env"
    exit 1
  fi

  log "Step 3/5: Pulling pinned images and recreating containers"
  # 中文注释：先 pull 新镜像；失败时立即把 .env 恢复为旧 tag，避免下次
  # 任意 docker compose up 意外升级到未拉取的新版本。
  if ! (cd "$stack_dir" && docker compose pull); then
    log "ERROR: Image pull failed; restoring previous .env from $snap_dir"
    cp -p "$snap_dir/.env" "$stack_dir/.env"
    exit 1
  fi
  if ! (cd "$stack_dir" && docker compose up -d); then
    log "ERROR: Container recreation failed; rolling back..."
    cmd_rollback "$snap_dir"
    exit 1
  fi

  log "Step 4/5: Waiting up to 90s for container healthchecks"
  if wait_for_stack_health "$stack_dir" 90; then
    log "SUCCESS: Stack '$stack_name' healthy on ${new_tag}."
    log "Rollback point preserved at: $snap_dir"
  else
    log "WARNING: Healthcheck failed! Triggering Step 5 rollback..."
    cmd_rollback "$snap_dir"
    exit 1
  fi
}

cmd_rollback() {
  local snap_dir="$1"
  [ -f "$snap_dir/stack_dir.txt" ] || {
    log "ERROR: Invalid snapshot directory: $snap_dir"
    exit 1
  }
  local stack_dir
  stack_dir="$(cat "$snap_dir/stack_dir.txt")"

  log "Stopping stack at $stack_dir to halt writes"
  (cd "$stack_dir" && docker compose stop)

  log "Restoring previous docker-compose.yml and .env tags"
  cp -p "$snap_dir/docker-compose.yml" "$stack_dir/docker-compose.yml"
  cp -p "$snap_dir/.env" "$stack_dir/.env"

  if [ -f "$snap_dir/sqlite_map.txt" ]; then
    while IFS='|' read -r target backup_name; do
      log "Restoring SQLite snapshot to $target"
      rm -f "${target}-wal" "${target}-shm"
      cp -p "${snap_dir}/${backup_name}" "$target"
    done < "$snap_dir/sqlite_map.txt"
  fi

  if [ -f "$snap_dir/pg_container.txt" ]; then
    local pg_cname
    pg_cname="$(cat "$snap_dir/pg_container.txt")"
    log "Starting database container $pg_cname for schema restore"
    (cd "$stack_dir" && docker compose up -d)
    sleep 8
    docker compose -f "$stack_dir/docker-compose.yml" ps --services | \
    while IFS= read -r svc; do
      case "$svc" in
        *postgres*|*db*) ;;
        *) (cd "$stack_dir" && docker compose stop "$svc") ;;
      esac
    done
    log "Replaying pre-upgrade SQL dump into $pg_cname"
    docker exec -i "$pg_cname" sh -c \
      'psql -U "${POSTGRES_USER:-postgres}"' \
      < "$snap_dir/pg-${pg_cname}.sql" >/dev/null
  fi

  log "Starting full stack on rolled-back version"
  (cd "$stack_dir" && docker compose up -d)
  if wait_for_stack_health "$stack_dir" 90; then
    log "ROLLBACK COMPLETE: Stack restored to pre-upgrade state."
  else
    log "ERROR: Stack unhealthy after rollback. Check logs manually."
    exit 1
  fi
}

[ "$#" -ge 2 ] || usage
case "$1" in
  upgrade)
    [ "$#" -eq 4 ] || usage
    cmd_upgrade "$2" "$3" "$4"
    ;;
  rollback)
    [ "$#" -eq 2 ] || usage
    cmd_rollback "$2"
    ;;
  *)
    usage
    ;;
esac
