#!/usr/bin/env bash
# The Quiet Home Server Handbook — Chapter 2
# File: companion-repo/02-host-bootstrap/macos-pmset-headless.sh
# Track B (Apple Silicon macOS) headless power and directory bootstrap.
#
# Usage:
#   sudo HOMELAB_USER=ops bash macos-pmset-headless.sh

set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: This script is exclusively for macOS (Track B)." >&2
  exit 1
fi

if [[ "${EUID}" -ne 0 ]]; then
  echo "ERROR: Run this script with sudo." >&2
  exit 1
fi

HOMELAB_USER="${HOMELAB_USER:-ops}"
HOMELAB_ROOT="/Users/${HOMELAB_USER}/homelab"

echo "==> [1/4] Locking macOS power management for 24/7 uptime..."
pmset -a \
  sleep 0 \
  disksleep 0 \
  displaysleep 5 \
  powernap 0 \
  standby 0 \
  autopoweroff 0 \
  womp 1 \
  autorestart 1 \
  tcpkeepalive 1

echo "==> [2/4] Setting USB UPS graceful shutdown thresholds..."
# Shut down cleanly at 25% UPS battery, after 5 minutes on battery,
# or when the estimated runtime falls to 5 minutes.
pmset -u haltlevel 25 haltafter 5 haltremain 5

echo "==> [3/4] Checking FileVault pre-boot status..."
FV_STATUS="$(fdesetup status || true)"
echo "    ${FV_STATUS}"
# 中文：here-string 替代管道，避免 pipefail 下 grep -q 的竞态告警。
if grep -q "FileVault is On" <<< "${FV_STATUS}"; then
  echo "    WARNING: FileVault is enabled on the boot volume."
  echo "    After a cold power loss, Apple Silicon pauses at the"
  echo "    pre-boot unlock screen before networking or sshd starts."
  echo "    unlock screen before networking or sshd starts."
  echo "    Attach an IP-KVM (JetKVM/NanoKVM), or keep secrets on an"
  echo "    encrypted APFS data volume instead."
fi

echo "==> [4/4] Initializing ${HOMELAB_ROOT} directory structure..."
if id "${HOMELAB_USER}" >/dev/null 2>&1; then
  install -d -m 0755 -o "${HOMELAB_USER}" -g staff \
    "${HOMELAB_ROOT}" \
    "${HOMELAB_ROOT}/stacks" \
    "${HOMELAB_ROOT}/appdata" \
    "${HOMELAB_ROOT}/scripts"
  install -d -m 0700 -o "${HOMELAB_USER}" -g staff \
    "${HOMELAB_ROOT}/secrets"
  echo "    Prepared ${HOMELAB_ROOT}/{stacks,appdata,secrets,scripts}."
else
  echo "    Skipping directory init: user '${HOMELAB_USER}' not found."
fi

echo ""
echo "==> Active Power & UPS Profile:"
pmset -g custom
echo ""
pmset -g ups || true
