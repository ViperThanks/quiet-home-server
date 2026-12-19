#!/usr/bin/env bash
# init-homelab-dirs.sh — Bootstrap the three-tier storage layout
# Supports Track A (Ubuntu 24.04 LTS) and Track B (macOS + OrbStack)

set -euo pipefail

OS_TYPE="$(uname -s)"

if [[ "${OS_TYPE}" == "Linux" ]]; then
  HOMELAB_ROOT="${HOMELAB_ROOT:-/srv/homelab}"
  TANK_ROOT="${TANK_ROOT:-/mnt/tank}"
  TARGET_UID="${TARGET_UID:-1000}"
  TARGET_GID="${TARGET_GID:-1000}"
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
mkdir -p \
  "${HOMELAB_ROOT}/stacks/"{core,jellyfin,immich,vaultwarden} \
  "${HOMELAB_ROOT}/stacks/"{paperless-ngx,local-ai,observability} \
  "${HOMELAB_ROOT}/appdata" \
  "${HOMELAB_ROOT}/secrets" \
  "${HOMELAB_ROOT}/scripts"

chmod 755 "${HOMELAB_ROOT}" \
  "${HOMELAB_ROOT}/stacks" \
  "${HOMELAB_ROOT}/appdata" \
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
