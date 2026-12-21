"""Regression tests for the 2026-12-21 audit review fixes (R-01 to R-14).

中文说明：这些测试只用临时 fixture 目录与假命令（fake bin），不会触碰真实主机、
Docker daemon 状态或任何部署/备份/升级脚本的目标目录。脚本行为测试通过把
bash 脚本指向临时 PATH 下的假命令执行，确保修复在 CI（ubuntu-latest）和
本地 macOS 上都能复现修复前的红灯。
"""
import json
import os
import re
import shutil
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
CHAPTER_DIRS = sorted(
    path
    for path in ROOT.iterdir()
    if path.is_dir() and re.match(r"^\d{2}-", path.name)
)


def run_command(args, env=None, cwd=None, timeout=30):
    merged = os.environ.copy()
    if env:
        merged.update({key: str(value) for key, value in env.items()})
    return subprocess.run(
        [str(arg) for arg in args],
        cwd=str(cwd or ROOT),
        env=merged,
        text=True,
        capture_output=True,
        timeout=timeout,
    )


def write_fake_bin(bin_dir, name, body):
    path = Path(bin_dir) / name
    path.write_text(
        "#!/usr/bin/env bash\nset -euo pipefail\n" + textwrap.dedent(body).lstrip(),
        encoding="utf-8",
    )
    path.chmod(0o755)
    return path


class ComposeAndSecretGateTests(unittest.TestCase):
    def compose_files(self):
        files = sorted(ROOT.rglob("docker-compose*.yml"))
        return [path for path in files if ".git" not in path.parts]

    def test_r01_jellyfin_port_uses_host_lan_ip_env_var(self):
        path = ROOT / "07-daily-stack" / "jellyfin" / "docker-compose.yml"
        text = path.read_text(encoding="utf-8")
        self.assertIn("${HOST_LAN_IP:?Set HOST_LAN_IP in .env}:8096:8096", text)
        self.assertNotIn("192.168.1.50", text)

        env_path = ROOT / "07-daily-stack" / "jellyfin" / ".env.example"
        self.assertRegex(env_path.read_text(encoding="utf-8"), r"(?m)^HOST_LAN_IP=192\.168\.1\.50$")

    def test_r01_compose_foundation_env_has_no_unused_network_vars(self):
        text = (ROOT / "04-compose-foundation" / ".env.example").read_text(encoding="utf-8")
        for var in ("HOST_LAN_IP", "HOST_TAILSCALE_IP", "BASE_DOMAIN"):
            self.assertNotRegex(text, rf"(?m)^{var}=")

    def test_r01_all_non_edge_published_ports_bind_loopback_or_lan_var(self):
        for path in self.compose_files():
            rel = path.relative_to(ROOT).as_posix()
            if rel.startswith("06-caddy-https/"):
                continue
            doc = yaml.safe_load(path.read_text(encoding="utf-8"))
            for service_name, service in doc.get("services", {}).items():
                for port in service.get("ports", []) or []:
                    with self.subTest(file=rel, service=service_name, port=port):
                        self.assertRegex(
                            str(port),
                            r"^(127\.0\.0\.1|\$\{HOST_LAN_IP:\?[^}]+\}):",
                            f"unsafe port binding in {rel}",
                        )

    def test_r04_required_secret_interpolations_keep_colon_question_guard(self):
        expectations = {
            "04-compose-foundation/docker-compose.template.yml": ["DB_PASSWORD"],
            "06-caddy-https/docker-compose.yml": ["CF_API_TOKEN"],
            "07-daily-stack/immich/docker-compose.yml": ["DB_PASSWORD"],
            "07-daily-stack/paperless-ngx/docker-compose.yml": [
                "PAPERLESS_DB_PASS",
                "PAPERLESS_SECRET",
            ],
            "08-local-ai/docker-compose.linux.yml": ["WEBUI_SECRET_KEY"],
            "08-local-ai/docker-compose.macos-hybrid.yml": ["WEBUI_SECRET_KEY"],
            "09-observability/docker-compose.yml": ["BESZEL_SSH_PUBKEY"],
        }
        for rel, variables in expectations.items():
            text = (ROOT / rel).read_text(encoding="utf-8")
            for variable in variables:
                with self.subTest(file=rel, variable=variable):
                    self.assertIn(f"${{{variable}:?", text)
                    self.assertNotIn(f"${{{variable}:-", text)

        template = (ROOT / "04-compose-foundation" / "docker-compose.template.yml").read_text(
            encoding="utf-8"
        )
        self.assertEqual(template.count("${DB_PASSWORD:?Set DB_PASSWORD in .env}"), 2)

    def test_r04_check_secrets_script_rejects_placeholders_and_ignores_comments(self):
        script = ROOT / "scripts" / "check-secrets.sh"
        self.assertTrue(script.is_file())
        with tempfile.TemporaryDirectory() as tmp:
            stack_root = Path(tmp) / "stacks"
            stack = stack_root / "demo"
            stack.mkdir(parents=True)
            env_file = stack / ".env"
            env_file.write_text(
                "# CHANGE_ME_NOTE is only a comment\n"
                "# DB_PASSWORD=CHANGE_ME_OLD_VALUE\n"
                "DB_PASSWORD=CHANGE_ME_DB_PASS\n",
                encoding="utf-8",
            )
            failed = run_command(["bash", script, stack_root])
            self.assertNotEqual(failed.returncode, 0)
            self.assertIn("CHANGE_ME_DB_PASS", failed.stdout)
            self.assertIn("placeholder", failed.stderr)

            env_file.write_text(
                "# CHANGE_ME_NOTE is only a comment\n"
                "# DB_PASSWORD=CHANGE_ME_OLD_VALUE\n"
                "DB_PASSWORD=cleanvalue\n",
                encoding="utf-8",
            )
            passed = run_command(["bash", script, stack_root])
            self.assertEqual(passed.returncode, 0, passed.stderr)
            self.assertIn("0 placeholder values", passed.stdout)

    def test_r04_check_secrets_catches_embedded_salt_placeholder(self):
        script = ROOT / "scripts" / "check-secrets.sh"
        with tempfile.TemporaryDirectory() as tmp:
            stack_root = Path(tmp) / "stacks"
            stack = stack_root / "vaultwarden"
            stack.mkdir(parents=True)
            (stack / ".env").write_text(
                "ADMIN_TOKEN='$argon2id$v=19$m=65540,t=3,p=4$CHANGE_ME_SALT_HASH'\n",
                encoding="utf-8",
            )
            result = run_command(["bash", script, stack_root])
            self.assertNotEqual(result.returncode, 0)

    def test_r04_readme_secret_rule_matches_real_mechanism(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("only rejects an\n   unset or empty variable", readme)
        self.assertIn("scripts/check-secrets.sh", readme)
        self.assertNotIn("still in place", readme)
        self.assertIn("check-secrets.sh /srv/homelab/stacks", readme)

    def test_r08_tier1_compose_is_stock_caddy_with_8443_ports_and_socket(self):
        path = ROOT / "06-caddy-https" / "docker-compose.tier1.yml"
        text = path.read_text(encoding="utf-8")
        doc = yaml.safe_load(text)
        caddy = doc["services"]["caddy"]
        self.assertEqual(caddy["image"], "caddy:2.11-alpine")
        self.assertNotIn("build", caddy)
        self.assertNotIn("CF_API_TOKEN", text)
        host_var = "${HOST_TAILSCALE_IP:?Set HOST_TAILSCALE_IP in .env}"
        self.assertEqual(
            caddy["ports"],
            [
                f"{host_var}:443:443",
                f"{host_var}:443:443/udp",
                f"{host_var}:8443-8448:8443-8448",
                f"{host_var}:8443-8448:8443-8448/udp",
            ],
        )
        for port in caddy["ports"]:
            self.assertIn(host_var, str(port))
        caddyfile = (
            ROOT / "06-caddy-https" / "Caddyfile.tier1-tsnet"
        ).read_text(encoding="utf-8")
        self.assertIn("import tailnet_only", caddyfile)
        self.assertIn("import lan_or_tailnet", caddyfile)
        env_example = (
            ROOT / "06-caddy-https" / ".env.example"
        ).read_text(encoding="utf-8")
        self.assertRegex(env_example, r"(?m)^HOST_TAILSCALE_IP=100\.64\.0\.10$")

        socket_mounts = [
            volume
            for volume in caddy["volumes"]
            if isinstance(volume, dict)
            and volume.get("target") == "/var/run/tailscale/tailscaled.sock"
        ]
        self.assertEqual(len(socket_mounts), 1)
        self.assertEqual(
            socket_mounts[0].get("source"), "/var/run/tailscale/tailscaled.sock"
        )
        self.assertTrue(socket_mounts[0].get("read_only"))
        self.assertIn("docker-compose.tier1.yml", (ROOT / "README.md").read_text(encoding="utf-8"))


class HostBootstrapFixTests(unittest.TestCase):
    def test_r02_init_dirs_reexecs_with_sudo_on_linux_non_root(self):
        if os.geteuid() == 0:
            self.skipTest("root cannot exercise the non-root re-exec branch")
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            fake_bin = tmp_path / "bin"
            fake_bin.mkdir()
            write_fake_bin(fake_bin, "uname", 'printf "Linux\\n"')
            write_fake_bin(
                fake_bin,
                "sudo",
                'printf "%s\\n" "$@" > "${SUDO_LOG}"\nexit 0\n',
            )
            sudo_log = tmp_path / "sudo.log"
            script = ROOT / "03-storage-layout" / "init-homelab-dirs.sh"
            result = run_command(
                ["bash", script],
                env={
                    "PATH": f"{fake_bin}:/usr/bin:/bin:/usr/sbin:/sbin",
                    "SUDO_LOG": sudo_log,
                    "HOMELAB_ROOT": tmp_path / "homelab",
                    "TANK_ROOT": tmp_path / "tank",
                },
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            args = sudo_log.read_text(encoding="utf-8").splitlines()
            self.assertIn("HOMELAB_REEXEC=1", args)
            self.assertIn(f"HOMELAB_ROOT={tmp_path / 'homelab'}", args)
            self.assertIn(f"TANK_ROOT={tmp_path / 'tank'}", args)
            self.assertIn("bash", args)
            self.assertIn(str(script), args)
            self.assertFalse((tmp_path / "homelab").exists())

    def test_r03_init_dirs_precreates_uid1000_appdata_dirs(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            fake_bin = tmp_path / "bin"
            fake_bin.mkdir()
            write_fake_bin(fake_bin, "uname", 'printf "Darwin\\n"')
            home = tmp_path / "homelab"
            script = ROOT / "03-storage-layout" / "init-homelab-dirs.sh"
            result = run_command(
                ["bash", script],
                env={
                    "PATH": f"{fake_bin}:/usr/bin:/bin:/usr/sbin:/sbin",
                    "HOMELAB_ROOT": home,
                    "TANK_ROOT": tmp_path / "missing-tank",
                },
            )
            self.assertNotEqual(result.returncode, 0)
            for relative in (
                "appdata/vaultwarden",
                "appdata/jellyfin/config",
                "appdata/jellyfin/cache",
            ):
                with self.subTest(path=relative):
                    self.assertTrue((home / relative).is_dir())

    def test_r03_uid1000_services_have_precreated_host_dirs(self):
        init_text = (
            ROOT / "03-storage-layout" / "init-homelab-dirs.sh"
        ).read_text(encoding="utf-8")
        for rel in ("vaultwarden", "jellyfin/config", "jellyfin/cache"):
            self.assertIn(f"appdata/{rel}", init_text)
        self.assertIn('chown -R "${TARGET_UID}:${TARGET_GID}" "${HOMELAB_ROOT}"', init_text)

    def test_r05_render_dropin_rewrites_allow_users_to_homelab_user(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "00-homelab.conf"
            result = run_command(
                [
                    "bash",
                    "-c",
                    'set -euo pipefail; source "$1"; HOMELAB_USER="alice"; render_sshd_dropin "$2"',
                    "_",
                    ROOT / "02-host-bootstrap" / "linux-headless-harden.sh",
                    out,
                ]
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            rendered = out.read_text(encoding="utf-8")
            self.assertIn("AllowUsers alice", rendered)
            self.assertNotIn("AllowUsers ops", rendered)
            self.assertIn("PasswordAuthentication no", rendered)

    def test_r05_render_dropin_falls_back_when_repo_template_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "00-homelab.conf"
            result = run_command(
                [
                    "bash",
                    "-c",
                    'set -euo pipefail; source "$1"; SSHD_TEMPLATE="/nonexistent"; '
                    'HOMELAB_USER="bob"; render_sshd_dropin "$2"',
                    "_",
                    ROOT / "02-host-bootstrap" / "linux-headless-harden.sh",
                    out,
                ]
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            rendered = out.read_text(encoding="utf-8")
            self.assertIn("AllowUsers bob", rendered)
            self.assertIn("PermitRootLogin no", rendered)

    def fake_admin_env(self, tmp_path, user_exists, uid1000_taken, docker_group):
        fake_bin = tmp_path / "bin"
        fake_bin.mkdir()
        write_fake_bin(
            fake_bin,
            "id",
            """
            if [ "${FAKE_USER_EXISTS:-0}" = "1" ]; then
              if [ "${1:-}" = "-u" ]; then printf '1000\\n'; exit 0; fi
              if [ "${1:-}" = "-g" ]; then printf '1000\\n'; exit 0; fi
              if [ "${1:-}" = "-nG" ]; then printf 'ops sudo\\n'; exit 0; fi
              printf 'uid=1000(ops) gid=1000(ops)\\n'; exit 0
            fi
            exit 1
            """,
        )
        write_fake_bin(
            fake_bin,
            "getent",
            """
            if [ "${1:-}" = "passwd" ] && [ "${2:-}" = "1000" ] && [ "${FAKE_UID1000_TAKEN:-1}" = "1" ]; then
              printf 'ubuntu:x:1000:1000::/tmp:/bin/bash\\n'
              exit 0
            fi
            if [ "${1:-}" = "group" ] && [ "${2:-}" = "docker" ] && [ "${FAKE_DOCKER_GROUP:-1}" = "1" ]; then
              printf 'docker:x:999:\\n'
              exit 0
            fi
            exit 1
            """,
        )
        for command in ("useradd", "usermod"):
            write_fake_bin(
                fake_bin,
                command,
                f'printf "%s %s\\n" "{command}" "$*" >> "${{CMD_LOG}}"\nexit 0\n',
            )
        cmd_log = tmp_path / "commands.log"
        env = {
            "PATH": f"{fake_bin}:/usr/bin:/bin:/usr/sbin:/sbin",
            "CMD_LOG": cmd_log,
            "FAKE_USER_EXISTS": "1" if user_exists else "0",
            "FAKE_UID1000_TAKEN": "1" if uid1000_taken else "0",
            "FAKE_DOCKER_GROUP": "1" if docker_group else "0",
        }
        return env, cmd_log

    def run_ensure_admin_user(self, env):
        return run_command(
            [
                "bash",
                "-c",
                'set -euo pipefail; source "$1"; HOMELAB_USER="ops"; ensure_admin_user',
                "_",
                ROOT / "02-host-bootstrap" / "linux-headless-harden.sh",
            ],
            env=env,
        )

    def test_r06_useradd_uid1000_conflict_is_detected_before_useradd(self):
        with tempfile.TemporaryDirectory() as tmp:
            env, cmd_log = self.fake_admin_env(
                Path(tmp), user_exists=False, uid1000_taken=True, docker_group=False
            )
            result = self.run_ensure_admin_user(env)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("UID 1000 is already used", result.stderr)
            self.assertIn("ubuntu", result.stderr)
            self.assertFalse(cmd_log.exists())

    def test_r06_useradd_success_path_and_docker_group_note(self):
        with tempfile.TemporaryDirectory() as tmp:
            env, cmd_log = self.fake_admin_env(
                Path(tmp), user_exists=False, uid1000_taken=False, docker_group=False
            )
            result = self.run_ensure_admin_user(env)
            self.assertEqual(result.returncode, 0, result.stderr)
            logged = cmd_log.read_text(encoding="utf-8")
            self.assertIn("useradd -m -u 1000 -s /bin/bash -G sudo ops", logged)
            self.assertIn("usermod -aG docker ops", result.stdout)

    def test_r09_existing_user_is_added_to_docker_group(self):
        with tempfile.TemporaryDirectory() as tmp:
            env, cmd_log = self.fake_admin_env(
                Path(tmp), user_exists=True, uid1000_taken=True, docker_group=True
            )
            result = self.run_ensure_admin_user(env)
            self.assertEqual(result.returncode, 0, result.stderr)
            logged = cmd_log.read_text(encoding="utf-8")
            self.assertIn("usermod -aG sudo ops", logged)
            self.assertIn("usermod -aG docker ops", logged)

    def test_r07_sshd_dropin_is_00_and_old_name_is_migrated(self):
        self.assertTrue(
            (ROOT / "02-host-bootstrap" / "sshd_config.d-00-homelab.conf").is_file()
        )
        self.assertFalse(
            (ROOT / "02-host-bootstrap" / "sshd_config.d-99-homelab.conf").exists()
        )
        script = (
            ROOT / "02-host-bootstrap" / "linux-headless-harden.sh"
        ).read_text(encoding="utf-8")
        self.assertIn("/etc/ssh/sshd_config.d/00-homelab.conf", script)
        self.assertIn("rm -f \"${SSHD_OLD_DROPIN}\"", script)
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("/etc/ssh/sshd_config.d/00-homelab.conf", readme)
        self.assertNotIn("/etc/ssh/sshd_config.d/99-homelab.conf", readme)


class BackupRestoreUpgradeTests(unittest.TestCase):
    def test_r09_r11_restic_backup_fails_when_docker_unavailable_and_locks_under_homelab(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            home = tmp_path / "homelab"
            (home / "secrets").mkdir(parents=True)
            (home / "scripts").mkdir()
            (home / "scripts" / "restic-excludes.txt").write_text("", encoding="utf-8")
            (home / "secrets" / "restic.env").write_text(
                "RESTIC_PASSWORD='CHANGE_ME_RESTIC_KEY'\n"
                "LOCAL_REPO=/mnt/backup-usb/restic-repo\n"
                "REMOTE_REPO='s3:https://example.com/vault'\n",
                encoding="utf-8",
            )
            fake_bin = tmp_path / "bin"
            fake_bin.mkdir()
            write_fake_bin(
                fake_bin,
                "docker",
                """
                if [ "${1:-}" = "info" ]; then
                  printf 'permission denied\\n' >&2
                  exit 1
                fi
                exit 0
                """,
            )
            write_fake_bin(fake_bin, "mountpoint", "exit 0")
            write_fake_bin(
                fake_bin,
                "flock",
                'printf "%s\\n" "$*" >> "${FLOCK_LOG}"\nexit 0\n',
            )
            flock_log = tmp_path / "flock.log"
            result = run_command(
                ["bash", ROOT / "10-backups-dr" / "restic-backup.sh"],
                env={
                    "PATH": f"{fake_bin}:/usr/bin:/bin:/usr/sbin:/sbin",
                    "HOMELAB_ROOT": home,
                    "PHOTOS_DIR": home / "photos",
                    "FLOCK_LOG": flock_log,
                },
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("docker daemon is unavailable", result.stdout + result.stderr)
            self.assertIn("-n 9", flock_log.read_text(encoding="utf-8"))
            self.assertTrue((home / "appdata" / ".restic.lock").exists())
            script = (
                ROOT / "10-backups-dr" / "restic-backup.sh"
            ).read_text(encoding="utf-8")
            self.assertNotIn("/tmp/homelab-restic.lock", script)
            self.assertIn('LOCK_FILE="${HOMELAB_ROOT}/appdata/.restic.lock"', script)

    def test_r09_restic_backup_fails_when_docker_ps_errors(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            home = tmp_path / "homelab"
            (home / "secrets").mkdir(parents=True)
            (home / "scripts").mkdir()
            (home / "scripts" / "restic-excludes.txt").write_text("", encoding="utf-8")
            (home / "secrets" / "restic.env").write_text(
                "RESTIC_PASSWORD='CHANGE_ME_RESTIC_KEY'\n"
                "LOCAL_REPO=/mnt/backup-usb/restic-repo\n"
                "REMOTE_REPO='s3:https://example.com/vault'\n",
                encoding="utf-8",
            )
            fake_bin = tmp_path / "bin"
            fake_bin.mkdir()
            write_fake_bin(
                fake_bin,
                "docker",
                """
                if [ "${1:-}" = "info" ]; then exit 0; fi
                if [ "${1:-}" = "ps" ]; then
                  printf 'cannot list containers\\n' >&2
                  exit 1
                fi
                exit 0
                """,
            )
            write_fake_bin(fake_bin, "mountpoint", "exit 0")
            write_fake_bin(fake_bin, "flock", "exit 0")
            result = run_command(
                ["bash", ROOT / "10-backups-dr" / "restic-backup.sh"],
                env={
                    "PATH": f"{fake_bin}:/usr/bin:/bin:/usr/sbin:/sbin",
                    "HOMELAB_ROOT": home,
                    "PHOTOS_DIR": home / "photos",
                },
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("docker ps failed", result.stdout + result.stderr)

    def setup_restore_drill(self, tmp_path, with_pg_dump, docker_fail=False):
        home = tmp_path / "homelab"
        (home / "secrets").mkdir(parents=True)
        (home / "stacks" / "immich").mkdir(parents=True)
        (home / "secrets" / "restic.env").write_text(
            "RESTIC_PASSWORD='CHANGE_ME_RESTIC_KEY'\n"
            "LOCAL_REPO=/mnt/backup-usb/restic-repo\n"
            "REMOTE_REPO='s3:https://example.com/vault'\n",
            encoding="utf-8",
        )
        fake_bin = tmp_path / "bin"
        fake_bin.mkdir()
        write_fake_bin(
            fake_bin,
            "docker",
            """
            if [ "${1:-}" = "info" ]; then
              if [ "${FAKE_DOCKER_FAIL:-0}" = "1" ]; then
                printf 'docker unavailable\\n' >&2
                exit 1
              fi
              exit 0
            fi
            exit 0
            """,
        )
        write_fake_bin(
            fake_bin,
            "restic",
            """
            target=""
            while [ "$#" -gt 0 ]; do
              case "$1" in
                --target) target="$2"; shift 2 ;;
                *) shift ;;
              esac
            done
            mkdir -p "${target}${FAKE_RESTORE_HOME}/appdata/db-dumps"
            printf 'sqlite-data' > "${target}${FAKE_RESTORE_HOME}/appdata/db-dumps/vaultwarden.sqlite3"
            if [ "${FAKE_WITH_PG:-0}" = "1" ]; then
              printf 'CREATE TABLE probe (id integer);\\n' | gzip -9 > "${target}${FAKE_RESTORE_HOME}/appdata/db-dumps/immich_postgres.sql.gz"
            fi
            exit 0
            """,
        )
        write_fake_bin(fake_bin, "sqlite3", 'printf "ok\\n"')
        write_fake_bin(fake_bin, "curl", "exit 0")
        write_fake_bin(fake_bin, "sleep", "exit 0")
        drill_dir = Path(tempfile.mkdtemp(prefix="homelab-restore-drill-", dir="/tmp"))
        self.addCleanup(shutil.rmtree, drill_dir, True)
        env = {
            "PATH": f"{fake_bin}:/usr/bin:/bin:/usr/sbin:/sbin",
            "HOMELAB_ROOT": home,
            "DRILL_DIR": drill_dir,
            "FAKE_RESTORE_HOME": home,
            "FAKE_WITH_PG": "1" if with_pg_dump else "0",
            "FAKE_DOCKER_FAIL": "1" if docker_fail else "0",
        }
        return env

    def test_r09_restore_drill_fails_when_immich_dump_is_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = self.setup_restore_drill(Path(tmp), with_pg_dump=False)
            result = run_command(
                ["bash", ROOT / "10-backups-dr" / "restore-drill.sh", "run", "local"],
                env=env,
            )
            self.assertNotEqual(result.returncode, 0)
            combined = result.stdout + result.stderr
            self.assertIn("Postgres snapshot missing", combined)
            self.assertNotIn("FIRE DRILL PASSED", combined)

    def test_r09_restore_drill_passes_when_immich_dump_is_present(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = self.setup_restore_drill(Path(tmp), with_pg_dump=True)
            result = run_command(
                ["bash", ROOT / "10-backups-dr" / "restore-drill.sh", "run", "local"],
                env=env,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("Immich Postgres dump valid", result.stdout)
            self.assertIn("FIRE DRILL PASSED", result.stdout)

    def test_r09_restore_drill_fails_when_docker_unavailable(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = self.setup_restore_drill(
                Path(tmp), with_pg_dump=True, docker_fail=True
            )
            result = run_command(
                ["bash", ROOT / "10-backups-dr" / "restore-drill.sh", "run", "local"],
                env=env,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("docker daemon is unavailable", result.stdout + result.stderr)

    def test_s03_restore_drill_rejects_unsafe_drill_dir(self):
        script = ROOT / "10-backups-dr" / "restore-drill.sh"
        with tempfile.TemporaryDirectory() as tmp:
            victim = Path(tempfile.mkdtemp(prefix="homelab-victim-", dir="/tmp"))
            self.addCleanup(shutil.rmtree, victim, True)
            for bad_value in (
                "",
                "relative/drill",
                f"/tmp/../tmp/{victim.name}",
            ):
                with self.subTest(value=bad_value):
                    result = run_command(
                        ["bash", script, "cleanup"],
                        env={"HOMELAB_ROOT": Path(tmp) / "homelab", "DRILL_DIR": bad_value},
                    )
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("ERROR: DRILL_DIR", result.stderr)
                    self.assertTrue(victim.is_dir(), "malicious DRILL_DIR was cleaned")

    def test_s03_drill_dir_resolver_rejects_root_and_traversal(self):
        script = ROOT / "10-backups-dr" / "restore-drill.sh"
        body = (
            'source "$1"; '
            'for bad in "/" "" ".." "/tmp/../etc" "relative/path" "/var/tmp/should-reject"; do '
            'if resolve_drill_dir "$bad" >/dev/null; then echo "accepted:$bad"; exit 1; fi; '
            'done'
        )
        result = run_command(["bash", "-c", body, "_", script])
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        valid = run_command(
            [
                "bash",
                "-c",
                'source "$1"; resolve_drill_dir "/tmp/restore-drill-subdir"',
                "_",
                script,
            ]
        )
        self.assertEqual(valid.returncode, 0, valid.stderr)
        self.assertRegex(valid.stdout.strip(), r"^(/private)?/tmp/restore-drill-subdir$")

    def setup_upgrade_fixture(self, tmp_path, fail_on):
        stack = tmp_path / "stack"
        stack.mkdir()
        (stack / "docker-compose.yml").write_text(
            "services:\n  app:\n    image: example/app:${IMMICH_VERSION}\n",
            encoding="utf-8",
        )
        (stack / ".env").write_text("IMMICH_VERSION=v1.0.0\n", encoding="utf-8")
        fake_bin = tmp_path / "bin"
        fake_bin.mkdir()
        write_fake_bin(
            fake_bin,
            "docker",
            f"""
            if [ "${{FAKE_FAIL_STAGE:-{fail_on}}}" = "pull" ] && [[ "$*" == *"compose pull"* ]]; then
              printf 'pull failed\\n' >&2
              exit 1
            fi
            if [ "${{FAKE_FAIL_STAGE:-{fail_on}}}" = "up" ] && [[ "$*" == *"compose up"* ]] && [ ! -f "${{FAKE_UP_FAILED_MARKER}}" ]; then
              : > "${{FAKE_UP_FAILED_MARKER}}"
              printf 'up failed\\n' >&2
              exit 1
            fi
            if [[ "$*" == *" images"* ]]; then
              printf 'example/app:v1.0.0\\n'
            fi
            exit 0
            """,
        )
        env = {
            "PATH": f"{fake_bin}:/usr/bin:/bin:/usr/sbin:/sbin",
            "HOMELAB_ROOT": tmp_path / "homelab",
            "HOMELAB_SNAP_ROOT": tmp_path / "snapshots",
            "FAKE_UP_FAILED_MARKER": tmp_path / "up-failed.marker",
        }
        return stack, env

    def test_r10_upgrade_pull_failure_restores_previous_env_tag(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            stack, env = self.setup_upgrade_fixture(tmp_path, fail_on="pull")
            result = run_command(
                [
                    "bash",
                    ROOT / "09-observability" / "safe-upgrade-rollback.sh",
                    "upgrade",
                    stack,
                    "IMMICH_VERSION",
                    "v9.9.9",
                ],
                env=env,
            )
            self.assertNotEqual(result.returncode, 0)
            env_text = (stack / ".env").read_text(encoding="utf-8")
            self.assertIn("IMMICH_VERSION=v1.0.0", env_text)
            self.assertNotIn("v9.9.9", env_text)
            self.assertIn("restoring previous .env", result.stdout + result.stderr)
            snapshot_dirs = list((tmp_path / "snapshots").iterdir())
            self.assertEqual(len(snapshot_dirs), 1)
            self.assertIn(
                "IMMICH_VERSION=v1.0.0",
                (snapshot_dirs[0] / ".env").read_text(encoding="utf-8"),
            )

    def test_r10_upgrade_up_failure_triggers_full_rollback(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            stack, env = self.setup_upgrade_fixture(tmp_path, fail_on="up")
            result = run_command(
                [
                    "bash",
                    ROOT / "09-observability" / "safe-upgrade-rollback.sh",
                    "upgrade",
                    stack,
                    "IMMICH_VERSION",
                    "v9.9.9",
                ],
                env=env,
            )
            self.assertNotEqual(result.returncode, 0)
            env_text = (stack / ".env").read_text(encoding="utf-8")
            self.assertIn("IMMICH_VERSION=v1.0.0", env_text)
            self.assertNotIn("v9.9.9", env_text)
            combined = result.stdout + result.stderr
            self.assertIn("rolling back", combined)
            self.assertIn("ROLLBACK COMPLETE", combined)

    def test_r10_upgrade_success_still_updates_env_tag(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            stack, env = self.setup_upgrade_fixture(tmp_path, fail_on="none")
            result = run_command(
                [
                    "bash",
                    ROOT / "09-observability" / "safe-upgrade-rollback.sh",
                    "upgrade",
                    stack,
                    "IMMICH_VERSION",
                    "v9.9.9",
                ],
                env=env,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("IMMICH_VERSION=v9.9.9", (stack / ".env").read_text(encoding="utf-8"))


class CaddyAndDocumentationTests(unittest.TestCase):
    def test_r14_caddy_tailnet_guards_import_tailnet_only(self):
        text = (ROOT / "06-caddy-https" / "Caddyfile").read_text(encoding="utf-8")
        tier2_guards = {
            "@vault": "tailnet_only",
            "@metrics": "tailnet_only",
            "@media": "lan_or_tailnet",
            "@photos": "lan_or_tailnet",
            "@docs": "lan_or_tailnet",
            "@ai": "lan_or_tailnet",
            "@status": "lan_or_tailnet",
        }
        for matcher, snippet in tier2_guards.items():
            match = re.search(
                r"handle\s+" + re.escape(matcher) + r"\s*\{(.*?)\}", text, re.S
            )
            self.assertIsNotNone(match, f"missing handle {matcher}")
            body = match.group(1)
            self.assertIn(f"import {snippet}", body)
            other = "lan_or_tailnet" if snippet == "tailnet_only" else "tailnet_only"
            self.assertNotIn(other, body)

        tier1 = (
            ROOT / "06-caddy-https" / "Caddyfile.tier1-tsnet"
        ).read_text(encoding="utf-8")
        self.assertIn("(tailnet_only)", tier1)
        self.assertIn("(lan_or_tailnet)", tier1)
        site_blocks = re.findall(
            r"(https://[^\s{]+)\s*\{(.*?)\n\}", tier1, re.S
        )
        self.assertEqual(len(site_blocks), 7)
        for address, body in site_blocks:
            with self.subTest(address=address):
                self.assertRegex(body, r"import\s+(tailnet_only|lan_or_tailnet)")
                if address.endswith(".ts.net") or address.endswith(":8448"):
                    self.assertIn("import tailnet_only", body)
                    self.assertNotIn("lan_or_tailnet", body)
                else:
                    self.assertIn("import lan_or_tailnet", body)
                    self.assertNotIn("tailnet_only", body)

        # 中文：守卫语义在 snippet 正文里，必须钉住两份 Caddyfile 的
        # remote_ip matcher、Tailnet 网段、not 取反与 abort 动作。
        for rel in (
            "06-caddy-https/Caddyfile",
            "06-caddy-https/Caddyfile.tier1-tsnet",
        ):
            text = (ROOT / rel).read_text(encoding="utf-8")
            tailnet = re.search(r"\(tailnet_only\)\s*\{(.*?)\n\}", text, re.S)
            lan = re.search(r"\(lan_or_tailnet\)\s*\{(.*?)\n\}", text, re.S)
            with self.subTest(file=rel):
                self.assertIsNotNone(tailnet, f"missing (tailnet_only) in {rel}")
                self.assertIsNotNone(lan, f"missing (lan_or_tailnet) in {rel}")
                tailnet_body = tailnet.group(1)
                lan_body = lan.group(1)
                self.assertIn(
                    "@not_tailnet not remote_ip 100.64.0.0/10 172.20.0.1",
                    tailnet_body,
                )
                self.assertIn("100.64.0.0/10", tailnet_body)
                self.assertNotIn("192.168.1.", tailnet_body)
                self.assertRegex(tailnet_body, r"abort\s+@not_tailnet")
                self.assertIn(
                    "@not_private not remote_ip 100.64.0.0/10 192.168.1.0/24 172.20.0.1",
                    lan_body,
                )
                self.assertIn("100.64.0.0/10", lan_body)
                self.assertRegex(lan_body, r"abort\s+@not_private")

    def test_s04_caddy_adapt_compiles_remote_ip_guards(self):
        caddy = shutil.which("caddy")
        if not caddy:
            self.skipTest("caddy binary is not available in PATH")

        def collect_guards(node, found):
            if isinstance(node, dict):
                match = node.get("match")
                handle = node.get("handle")
                if isinstance(match, list) and isinstance(handle, list):
                    for matcher in match:
                        if not isinstance(matcher, dict):
                            continue
                        for negated in matcher.get("not", []) or []:
                            if not isinstance(negated, dict):
                                continue
                            remote_ip = negated.get("remote_ip")
                            if not isinstance(remote_ip, dict):
                                continue
                            ranges = frozenset(remote_ip.get("ranges", []))
                            aborted = any(
                                isinstance(item, dict)
                                and item.get("handler") == "static_response"
                                and item.get("abort") is True
                                for item in handle
                            )
                            found.append((ranges, aborted))
                for value in node.values():
                    collect_guards(value, found)
            elif isinstance(node, list):
                for value in node:
                    collect_guards(value, found)

        expected_tailnet = frozenset({"100.64.0.0/10", "172.20.0.1"})
        expected_lan = frozenset({"100.64.0.0/10", "192.168.1.0/24", "172.20.0.1"})
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            for rel in (
                "06-caddy-https/Caddyfile",
                "06-caddy-https/Caddyfile.tier1-tsnet",
            ):
                config = ROOT / rel
                result = run_command(
                    [caddy, "adapt", "--adapter", "caddyfile", "--config", config]
                )
                if result.returncode != 0 and "dns.providers.cloudflare" in result.stderr:
                    # 中文：本机 stock caddy 未编入 DNS-01 插件；仅在临时副本中
                    # 去掉 tls{} 块后做 adapt，站点路由与 remote_ip 守卫保持原样。
                    sanitized = re.sub(
                        r"\n  tls \{\n.*?\n  \}\n",
                        "\n",
                        config.read_text(encoding="utf-8"),
                        count=1,
                        flags=re.S,
                    )
                    self.assertNotEqual(sanitized, config.read_text(encoding="utf-8"))
                    adapted_config = tmp_path / f"{config.name}.adapt"
                    adapted_config.write_text(sanitized, encoding="utf-8")
                    result = run_command(
                        [
                            caddy,
                            "adapt",
                            "--adapter",
                            "caddyfile",
                            "--config",
                            adapted_config,
                        ]
                    )
                self.assertEqual(result.returncode, 0, result.stderr)
                doc = json.loads(result.stdout)
                guards = []
                collect_guards(doc, guards)
                with self.subTest(file=rel):
                    self.assertEqual(
                        sum(1 for ranges, _ in guards if ranges == expected_tailnet), 2
                    )
                    self.assertEqual(
                        sum(1 for ranges, _ in guards if ranges == expected_lan), 5
                    )
                    self.assertEqual(len(guards), 7)
                    self.assertTrue(all(aborted for _, aborted in guards))
                    self.assertIn("100.64.0.0/10", result.stdout)

    def test_r12_readme_has_no_dead_discussions_link(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertNotIn("[Discussions]", readme)
        self.assertNotIn("../../discussions", readme)
        self.assertIn("Issues", readme)

    def test_r13_handbook_files_have_chapter_and_path_headers(self):
        checked = 0
        for chapter in CHAPTER_DIRS:
            for path in sorted(chapter.rglob("*")):
                if not path.is_file() or any(
                    part in {".git", "__pycache__"} for part in path.parts
                ):
                    continue
                rel = path.relative_to(ROOT).as_posix()
                if rel == "04-compose-foundation/daemon.json":
                    continue
                checked += 1
                head = "\n".join(path.read_text(encoding="utf-8").splitlines()[:8])
                with self.subTest(path=rel):
                    self.assertIn(f"File: companion-repo/{rel}", head)
                    self.assertIn("The Quiet Home Server Handbook — Chapter", head)
        self.assertGreaterEqual(checked, 42)

    def test_r13_readme_documents_daemon_json_exception(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("04-compose-foundation/daemon.json", readme)
        self.assertIn("after a shebang or XML", readme)

    def test_r14_ci_has_chinese_comments_shellcheck_and_secret_gate(self):
        ci = (ROOT / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")
        self.assertRegex(ci, r"[\u4e00-\u9fff]")
        self.assertIn("shellcheck", ci)
        self.assertIn("scripts/check-secrets.sh", ci)
        self.assertIn("ShellCheck", ci)
        self.assertIn("Secret placeholder gate self-test", ci)
        self.assertIn('./scripts/check-secrets.sh "$scratch"', ci)

    def test_s01_new_and_changed_files_have_chinese_comments(self):
        for rel in (
            "scripts/check-secrets.sh",
            "06-caddy-https/docker-compose.tier1.yml",
            "02-host-bootstrap/macos-pmset-headless.sh",
            "05-tailscale-network/verify-tailnet-direct.sh",
            "09-observability/stack-health-check.sh",
        ):
            with self.subTest(path=rel):
                text = (ROOT / rel).read_text(encoding="utf-8")
                self.assertRegex(text, r"[\u4e00-\u9fff]")

    def test_readme_errata_section_lists_all_audit_items(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("Known Issues & Errata (2026-12-21)", readme)
        section = readme.split("## Known Issues & Errata (2026-12-21)", 1)[1].split(
            "\n## ", 1
        )[0]
        for number in range(1, 15):
            self.assertIn(f"R-{number:02d}", section)
        self.assertIn("2026-12-21", section)
        self.assertIn("PR #", section)


if __name__ == "__main__":
    unittest.main()
