#!/usr/bin/env bash
# The Quiet Home Server Handbook — Chapter 5
# File: companion-repo/05-tailscale-network/verify-tailnet-direct.sh
# Run from an admin laptop on the Tailnet to verify direct WireGuard
# UDP connectivity, Split-DNS resolution, and ACL port isolation.

set -euo pipefail

SERVER_TS_IP="${1:-100.64.0.10}"
TEST_HOST="${2:-vault.home.example.com}"
BLOCKED_PORT="${3:-5432}"

printf "==> [1/4] Checking local Tailscale daemon health...\n"
if ! command -v tailscale >/dev/null 2>&1; then
  printf "ERROR: tailscale CLI not found in PATH.\n" >&2
  exit 1
fi
tailscale status >/dev/null
printf "    OK: Local tailscaled is active.\n\n"

printf "==> [2/4] Running NAT traversal & UDP check (netcheck)...\n"
NETCHECK_OUT="$(tailscale netcheck 2>&1 || true)"
printf "%s\n" "${NETCHECK_OUT}" \
  | grep -E "UDP|IPv4|Nearest DERP" || true
# 中文：here-string 替代管道，避免 pipefail 下 grep -q 的竞态告警。
if ! grep -q "UDP: true" <<< "${NETCHECK_OUT}"; then
  printf "WARN: Local network blocks outbound UDP; DERP relay likely.\n"
fi
printf "\n"

printf "==> [3/4] Testing direct WireGuard path to %s...\n" \
  "${SERVER_TS_IP}"
PING_OUT="$(tailscale ping --c 5 --until-direct "${SERVER_TS_IP}" 2>&1 \
  || true)"
printf "%s\n" "${PING_OUT}"

# 中文：here-string 替代管道，避免 pipefail 下 grep -q 的竞态告警。
if grep -q "via [0-9]" <<< "${PING_OUT}"; then
  printf "    OK: Direct peer-to-peer UDP tunnel established!\n\n"
elif grep -q "is local" <<< "${PING_OUT}"; then
  printf "    OK: Running directly on target node (%s).\n\n" \
    "${SERVER_TS_IP}"
else
  printf "WARN: Traffic stayed on DERP relay. Check double-NAT,\n" >&2
  printf "      UDP port 41641 firewall rules, or strict Wi-Fi.\n\n" >&2
fi

printf "==> [4/4] Verifying Split-DNS (%s) & port policy...\n" \
  "${TEST_HOST}"
if command -v getent >/dev/null 2>&1; then
  RESOLVED="$(getent hosts "${TEST_HOST}" \
    | awk '{print $1}' | head -n1)"
elif command -v dscacheutil >/dev/null 2>&1; then
  RESOLVED="$(dscacheutil -q host -a name "${TEST_HOST}" \
    | awk '/ip_address:/ {print $2; exit}')"
else
  RESOLVED=""
fi

if [[ -n "${RESOLVED}" ]]; then
  printf "    DNS: %s -> %s\n" "${TEST_HOST}" "${RESOLVED}"
else
  printf "    INFO: %s not yet configured in Split-DNS.\n" \
    "${TEST_HOST}"
fi

if command -v nc >/dev/null 2>&1; then
  if nc -z -w 2 "${SERVER_TS_IP}" "${BLOCKED_PORT}" 2>/dev/null; then
    printf "FAIL: Database port %s is reachable on %s!\n" \
      "${BLOCKED_PORT}" "${SERVER_TS_IP}" >&2
    exit 1
  else
    printf "    OK: Raw port %s is blocked on %s as expected.\n" \
      "${BLOCKED_PORT}" "${SERVER_TS_IP}"
  fi
fi

printf "\nAll Tailnet verification checks completed.\n"
