#!/usr/bin/env bash
# The Quiet Home Server Handbook — Chapter 3
# File: companion-repo/03-storage-layout/init-homelab-dirs.sh
# Bootstrap the three-tier storage layout.
# Supports Track A (Ubuntu 24.04 LTS) and Track B (macOS + OrbStack)

set -euo pipefail

OS_TYPE="$(uname -s)"
HOMELAB_USER="${HOMELAB_USER:-ops}"

if [[ "${OS_TYPE}" == "Linux" ]]; then
  HOMELAB_ROOT="${HOMELAB_ROOT:-/srv/homelab}"
  TANK_ROOT="${TANK_ROOT:-/mnt/tank}"

  # 中文注释：优先按 HOMELAB_USER 的真实 UID/GID 设置属主，缺失才回退 1000:1000。
  if [[ -z "${TARGET_UID:-}" ]]; then
    if id "${HOMELAB_USER}" >/dev/null 2>&1; then
      TARGET_UID="$(id -u "${HOMELAB_USER}")"
    else
      TARGET_UID=1000
    fi
  fi
  if [[ -z "${TARGET_GID:-}" ]]; then
    if id "${HOMELAB_USER}" >/dev/null 2>&1; then
      TARGET_GID="$(id -g "${HOMELAB_USER}")"
    else
      TARGET_GID=1000
    fi
  fi

  # 中文注释：Linux 下 /mnt/tank 挂载点与 /srv/homelab 属主需要 root；
  # 非 root 调用时自动通过 sudo 重入，避免建到一半因 EACCES 退出。
  if [[ "${EUID}" -ne 0 ]]; then
    if [[ "${HOMELAB_REEXEC:-0}" == "1" ]]; then
      echo "ERROR: sudo re-exec did not grant root privileges." >&2
      exit 1
    fi
    if ! command -v sudo >/dev/null 2>&1; then
      echo "ERROR: Run this script as root (sudo is not installed)." >&2
      exit 1
    fi
    echo "==> Root privileges required on Linux; re-running with sudo..."
    exec sudo env \
      HOMELAB_REEXEC=1 \
      HOMELAB_USER="${HOMELAB_USER}" \
      HOMELAB_ROOT="${HOMELAB_ROOT}" \
      TANK_ROOT="${TANK_ROOT}" \
      TARGET_UID="${TARGET_UID}" \
      TARGET_GID="${TARGET_GID}" \
      bash "$0" "$@"
  fi
elif [[ "${OS_TYPE}" == "Darwin" ]]; then
  HOMELAB_ROOT="${HOMELAB_ROOT:-/Users/ops/homelab}"
  TANK_ROOT="${TANK_ROOT:-/Volumes/Tank}"
  TARGET_UID="$(id -u)"
  TARGET_GID="$(id -g)"
else
  echo "Unsupported OS: ${OS_TYPE}" >&2
  exit 1
fi

echo "==> Bootstrapping Tier 1 & Tier 2 at ${HOMELAB_ROOT}"
# 中文注释：Vaultwarden 与 Jellyfin 以 1000:1000 运行，必须预建 bind mount
# 目录，否则 Docker 会以 root:root 自动创建，容器内写入失败。
APP_DATA_DIRS=(
  "${HOMELAB_ROOT}/appdata"
  "${HOMELAB_ROOT}/appdata/vaultwarden"
  "${HOMELAB_ROOT}/appdata/jellyfin"
  "${HOMELAB_ROOT}/appdata/jellyfin/config"
  "${HOMELAB_ROOT}/appdata/jellyfin/cache"
)
mkdir -p \
  "${HOMELAB_ROOT}/stacks/"{core,jellyfin,immich,vaultwarden} \
  "${HOMELAB_ROOT}/stacks/"{paperless-ngx,local-ai,observability} \
  "${APP_DATA_DIRS[@]}" \
  "${HOMELAB_ROOT}/secrets" \
  "${HOMELAB_ROOT}/scripts"

chmod 755 "${HOMELAB_ROOT}" \
  "${HOMELAB_ROOT}/stacks" \
  "${APP_DATA_DIRS[@]}" \
  "${HOMELAB_ROOT}/scripts"
chmod 700 "${HOMELAB_ROOT}/secrets"

if [[ "${OS_TYPE}" == "Linux" ]]; then
  chown -R "${TARGET_UID}:${TARGET_GID}" "${HOMELAB_ROOT}"
fi

echo "==> Checking Tier 3 bulk mount at ${TANK_ROOT}"
if [[ "${OS_TYPE}" == "Linux" ]]; then
  if ! mountpoint -q "${TANK_ROOT}"; then
    echo "ERROR: ${TANK_ROOT} is not a mounted filesystem." >&2
    echo "Mount your external drive before creating bulk dirs." >&2
    exit 1
  fi
elif [[ "${OS_TYPE}" == "Darwin" ]]; then
  if [[ ! -d "${TANK_ROOT}" ]]; then
    echo "ERROR: ${TANK_ROOT} does not exist." >&2
    exit 1
  fi
  VOL_DEV="$(stat -f '%d' /Volumes)"
  TANK_DEV="$(stat -f '%d' "${TANK_ROOT}")"
  if [[ "${VOL_DEV}" == "${TANK_DEV}" ]]; then
    echo "ERROR: ${TANK_ROOT} resides on the boot SSD!" >&2
    echo "Remove stub dir and remount external APFS volume." >&2
    exit 1
  fi
fi

mkdir -p \
  "${TANK_ROOT}/media/"{movies,tv,music} \
  "${TANK_ROOT}/photos" \
  "${TANK_ROOT}/paperless/"{media,export} \
  "${TANK_ROOT}/consume" \
  "${TANK_ROOT}/timemachine" \
  "${TANK_ROOT}/backups"

if [[ "${OS_TYPE}" == "Linux" ]]; then
  chown -R "${TARGET_UID}:${TARGET_GID}" "${TANK_ROOT}"
fi

echo "==> Storage hierarchy ready."
