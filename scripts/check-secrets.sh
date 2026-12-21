#!/usr/bin/env bash
# The Quiet Home Server Handbook — Chapter 4
# File: companion-repo/scripts/check-secrets.sh
# Pre-deploy secret gate: refuse to continue while any stack .env still
# contains a CHANGE_ME placeholder. Commented lines are ignored.
#
# Usage: scripts/check-secrets.sh [stack_root]
# 中文：部署前守卫——任一 stack 的 .env 仍含 CHANGE_ME 即拒绝；注释行忽略；
# 找不到 .env 视为配置错误（exit 2）；根目录不存在同样 exit 2。
set -euo pipefail

STACK_ROOT="${1:-/srv/homelab/stacks}"

if [[ ! -d "${STACK_ROOT}" ]]; then
  echo "secret gate: stack root not found: ${STACK_ROOT}" >&2
  exit 2
fi

found_any=0
hits=0
while IFS= read -r env_file; do
  [[ -n "${env_file}" ]] || continue
  found_any=$((found_any + 1))
  while IFS= read -r match; do
    [[ -n "${match}" ]] || continue
    echo "[FAIL] ${env_file}:${match}"
    hits=$((hits + 1))
  done < <(grep -nE '^[[:space:]]*[^#[:space:]][^=]*=.*CHANGE_ME' "${env_file}" || true)
done < <(find "${STACK_ROOT}" -maxdepth 2 -type f -name '.env' | LC_ALL=C sort)

if [[ "${found_any}" -eq 0 ]]; then
  echo "secret gate: no .env files found under ${STACK_ROOT}" >&2
  exit 2
fi
if [[ "${hits}" -gt 0 ]]; then
  echo "secret gate: ${hits} placeholder value(s) remain; edit the .env files before deploying." >&2
  exit 1
fi

echo "secret gate: ${found_any} .env file(s) checked, 0 placeholder values."
