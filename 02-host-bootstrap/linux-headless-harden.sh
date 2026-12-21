#!/usr/bin/env bash
# The Quiet Home Server Handbook — Chapter 2
# File: companion-repo/02-host-bootstrap/linux-headless-harden.sh
# Track A (Ubuntu Server 24.04 LTS) idempotent headless bootstrap.
#
# Usage:
#   sudo HOMELAB_USER=ops bash linux-headless-harden.sh

set -euo pipefail

HOMELAB_USER="${HOMELAB_USER:-ops}"
HOMELAB_ROOT="${HOMELAB_ROOT:-/srv/homelab}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SSHD_DROPIN="/etc/ssh/sshd_config.d/00-homelab.conf"
SSHD_TEMPLATE="${SCRIPT_DIR}/sshd_config.d-00-homelab.conf"
SSHD_OLD_DROPIN="/etc/ssh/sshd_config.d/99-homelab.conf"

# 中文注释：校验/创建管理员账号；若 UID 1000 已被安装器首用户占用，
# 明确报错并提示复用或改名，避免 useradd -u 1000 在 set -e 下半途退出。
ensure_admin_user() {
  if ! id "${HOMELAB_USER}" >/dev/null 2>&1; then
    local existing_uid1000
    existing_uid1000="$(getent passwd 1000 | cut -d: -f1 || true)"
    if [[ -n "${existing_uid1000}" ]]; then
      echo "ERROR: UID 1000 is already used by user '${existing_uid1000}'." >&2
      echo "Re-run with HOMELAB_USER=${existing_uid1000} (reuse that user)," >&2
      echo "or remove/rename it before creating '${HOMELAB_USER}'." >&2
      return 1
    fi
    useradd -m -u 1000 -s /bin/bash -G sudo "${HOMELAB_USER}"
    echo "    Created user '${HOMELAB_USER}' (UID 1000)."
  else
    usermod -aG sudo "${HOMELAB_USER}"
    echo "    User '${HOMELAB_USER}' exists ($(id "${HOMELAB_USER}"))."
  fi

  # 中文注释：把运维账号加入 docker 组，避免定时备份读不到 docker.sock；
  # Docker 尚未安装时提示后续补执行，不阻断脚本。
  if getent group docker >/dev/null 2>&1; then
    if [[ " $(id -nG "${HOMELAB_USER}") " != *" docker "* ]]; then
      usermod -aG docker "${HOMELAB_USER}"
      echo "    Added '${HOMELAB_USER}' to group 'docker' (re-login required)."
    fi
  else
    echo "    NOTE: group 'docker' not present yet; after installing Docker run:"
    echo "      sudo usermod -aG docker ${HOMELAB_USER}"
  fi
}

# 中文注释：安装 sshd drop-in 时把 AllowUsers 改写为 HOMELAB_USER，
# 避免仓库默认 'ops' 覆盖自定义用户名，重载 sshd 后把管理员锁在门外。
render_sshd_dropin() {
  local target="$1"
  local allow_users_line="AllowUsers ${HOMELAB_USER}"

  if [[ -f "${SSHD_TEMPLATE}" ]]; then
    sed -E "s|^[[:space:]]*AllowUsers[[:space:]]+.*|${allow_users_line}|" \
      "${SSHD_TEMPLATE}" > "${target}"
  else
    cat > "${target}" <<EOF
PermitRootLogin no
PubkeyAuthentication yes
AuthorizedKeysFile .ssh/authorized_keys
AuthenticationMethods publickey
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitEmptyPasswords no
AllowUsers ${HOMELAB_USER}
X11Forwarding no
AllowAgentForwarding no
MaxAuthTries 3
LoginGraceTime 30
ClientAliveInterval 60
ClientAliveCountMax 3
EOF
  fi
  if ! grep -q '^AllowUsers ' "${target}"; then
    printf '\n%s\n' "${allow_users_line}" >> "${target}"
  fi
  chmod 0644 "${target}"
}

main() {
  if [[ "${EUID}" -ne 0 ]]; then
    echo "ERROR: Run this script with sudo or as root." >&2
    exit 1
  fi

  echo "==> [1/6] Verifying administrative user '${HOMELAB_USER}'..."
  ensure_admin_user || exit 1

  USER_HOME="$(getent passwd "${HOMELAB_USER}" | cut -d: -f6)"
  AUTH_KEYS="${USER_HOME}/.ssh/authorized_keys"

  if [[ ! -s "${AUTH_KEYS}" ]]; then
    echo "ERROR: ${AUTH_KEYS} is missing or empty." >&2
    echo "Copy your Ed25519 public key first before locking down SSH:" >&2
    echo "  ssh-copy-id -i ~/.ssh/id_ed25519.pub" >&2
    echo "      ${HOMELAB_USER}@192.168.1.50" >&2
    exit 1
  fi

  chmod 0700 "${USER_HOME}/.ssh"
  chmod 0600 "${AUTH_KEYS}"
  chown -R "${HOMELAB_USER}:${HOMELAB_USER}" "${USER_HOME}/.ssh"

  echo "==> [2/6] Installing headless operational packages..."
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    ethtool \
    git \
    htop \
    jq \
    nut \
    openssh-server \
    powertop \
    smartmontools \
    unattended-upgrades

  echo "==> [3/6] Applying OpenSSH drop-in hardening..."
  mkdir -p /etc/ssh/sshd_config.d
  # 中文注释：旧的 99-homelab.conf 会和 00-homelab.conf 并存并被后者抢先生效，
  # 安装时一并清理，确保只有一份 AllowUsers 策略。
  rm -f "${SSHD_OLD_DROPIN}"
  local tmp_dropin
  tmp_dropin="$(mktemp)"
  render_sshd_dropin "${tmp_dropin}"
  install -m 0644 -o root -g root "${tmp_dropin}" "${SSHD_DROPIN}"
  rm -f "${tmp_dropin}"

  mkdir -p /run/sshd
  sshd -t
  systemctl reload ssh

  echo "==> [4/6] Disabling systemd suspend, hibernate, and idle sleep..."
  systemctl mask \
    sleep.target \
    suspend.target \
    hibernate.target \
    hybrid-sleep.target

  mkdir -p /etc/systemd/logind.conf.d
  cat >/etc/systemd/logind.conf.d/99-headless.conf <<'EOF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
IdleAction=ignore
EOF
  systemctl restart systemd-logind

  echo "==> [5/6] Configuring unattended security updates..."
  cat >/etc/apt/apt.conf.d/52unattended-upgrades-homelab <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
EOF

  echo "==> [6/6] Initializing directory tree under ${HOMELAB_ROOT}..."
  install -d -m 0755 -o "${HOMELAB_USER}" -g "${HOMELAB_USER}" \
    "${HOMELAB_ROOT}" \
    "${HOMELAB_ROOT}/stacks" \
    "${HOMELAB_ROOT}/appdata" \
    "${HOMELAB_ROOT}/scripts"
  install -d -m 0700 -o "${HOMELAB_USER}" -g "${HOMELAB_USER}" \
    "${HOMELAB_ROOT}/secrets"

  echo ""
  echo "Headless bootstrap complete."
  echo "KEEP THIS TERMINAL OPEN and test login from a second window now:"
  echo "  ssh -i ~/.ssh/id_ed25519 ${HOMELAB_USER}@192.168.1.50"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
