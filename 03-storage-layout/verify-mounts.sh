#!/usr/bin/env bash
# The Quiet Home Server Handbook — Chapter 3
# File: companion-repo/03-storage-layout/verify-mounts.sh
# Pre-flight mount & phantom-stub guard.
# Run before starting Docker stacks after reboot or power recovery.

set -euo pipefail

OS_TYPE="$(uname -s)"
MAX_BOOT_PCT="${MAX_BOOT_PCT:-85}"

fail() {
  echo "[MOUNT-GUARD FAIL] $*" >&2
  exit 1
}

if [[ "${OS_TYPE}" == "Linux" ]]; then
  TANK_ROOT="${TANK_ROOT:-/mnt/tank}"
  HOMELAB_ROOT="${HOMELAB_ROOT:-/srv/homelab}"

  [[ -d "${HOMELAB_ROOT}/appdata" ]] || \
    fail "Missing ${HOMELAB_ROOT}/appdata"

  mountpoint -q "${TANK_ROOT}" || \
    fail "${TANK_ROOT} is NOT mounted. Refusing to start containers."

  FSTYPE="$(findmnt -n -o FSTYPE --target "${TANK_ROOT}")"
  case "${FSTYPE}" in
    ext4|xfs|btrfs|zfs) ;;
    *) fail "Unsafe filesystem '${FSTYPE}' on ${TANK_ROOT}" ;;
  esac

  BOOT_PCT="$(df -P "${HOMELAB_ROOT}" \
    | awk 'NR==2 {gsub(/%/,"",$5); print $5}')"
elif [[ "${OS_TYPE}" == "Darwin" ]]; then
  TANK_ROOT="${TANK_ROOT:-/Volumes/Tank}"
  HOMELAB_ROOT="${HOMELAB_ROOT:-/Users/ops/homelab}"

  [[ -d "${HOMELAB_ROOT}/appdata" ]] || \
    fail "Missing ${HOMELAB_ROOT}/appdata"

  # Detect the classic macOS '/Volumes/Tank 1' phantom-stub collision
  if [[ -d "${TANK_ROOT} 1" ]]; then
    fail "Collision '${TANK_ROOT} 1' detected! Stop containers," \
      "eject '${TANK_ROOT} 1', remove local stub '${TANK_ROOT}'," \
      "and remount the external APFS drive."
  fi

  [[ -d "${TANK_ROOT}" ]] || \
    fail "External volume ${TANK_ROOT} is not present."

  VOL_DEV="$(stat -f '%d' /Volumes)"
  TANK_DEV="$(stat -f '%d' "${TANK_ROOT}")"
  if [[ "${VOL_DEV}" == "${TANK_DEV}" ]]; then
    fail "${TANK_ROOT} is a plain folder on the internal SSD!"
  fi

  BOOT_PCT="$(df -P "${HOMELAB_ROOT}" \
    | awk 'NR==2 {gsub(/%/,"",$5); print $5}')"
else
  fail "Unsupported operating system: ${OS_TYPE}"
fi

if (( BOOT_PCT >= MAX_BOOT_PCT )); then
  fail "Boot SSD usage is ${BOOT_PCT}% (threshold: ${MAX_BOOT_PCT}%)."
fi

[[ -w "${TANK_ROOT}" ]] || \
  fail "${TANK_ROOT} is not writable by user $(id -un)."

echo "[MOUNT-GUARD OK] ${TANK_ROOT} mounted and writable;" \
  "boot SSD at ${BOOT_PCT}%."
