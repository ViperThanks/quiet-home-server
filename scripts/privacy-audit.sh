#!/usr/bin/env bash
# Repository privacy audit: fails when the current tree contains credential-like
# strings, non-placeholder IP addresses, private hostnames, or personal paths.
# Dependency-free; uses only bash + Python 3 standard library.
set -euo pipefail

if ! command -v python3 >/dev/null 2>&1; then
  echo "privacy audit: python3 is required" >&2
  exit 2
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

exec python3 - "$ROOT" <<'PY'
import os
import re
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()
self_path = (root / "scripts" / "privacy-audit.sh").resolve()

SKIP_DIRS = {
    ".git",
    ".venv",
    "__pycache__",
    ".pytest_cache",
    "node_modules",
    "dist",
    "build",
    "target",
}

# Only RFC / documentation placeholders listed in the README table are allowed.
ALLOWED_IPV4 = {
    "0.0.0.0",
    "1.1.1.1",
    "8.8.8.8",
    "9.9.9.9",
    "100.64.0.0",
    "100.64.0.10",
    "100.100.100.100",
    "127.0.0.1",
    "127.0.0.11",
    "172.20.0.0",
    "172.20.0.1",
    "192.168.1.0",
    "192.168.1.1",
    "192.168.1.50",
}

IPV4_RE = re.compile(r"\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b")

ALLOWED_TAILNET_SUFFIX = ".tailnet-example.ts.net"

PATTERNS = [
    ("private-key-material", re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----")),
    ("github-token", re.compile(r"\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})\b")),
    ("aws-access-key-id", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("slack-token", re.compile(r"\bxox[baprs]-[A-Za-z0-9-]{10,}\b")),
    ("google-api-key", re.compile(r"\bAIza[0-9A-Za-z_-]{35}\b")),
    ("stripe-live-key", re.compile(r"\b[sr]k_live_[0-9A-Za-z]{20,}\b")),
    ("openai-style-key", re.compile(r"\bsk-[A-Za-z0-9_-]{20,}\b")),
    ("tailscale-auth-key", re.compile(r"\btskey-auth-[A-Za-z0-9-]{10,}\b")),
    ("jwt", re.compile(r"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b")),
    ("bearer-token", re.compile(r"\bBearer\s+[A-Za-z0-9._-]{20,}\b")),
    ("tailnet-hostname", re.compile(r"(?<![\w.-])[A-Za-z0-9][A-Za-z0-9.-]*\.ts\.net\b", re.IGNORECASE)),
    ("hostname", re.compile(r"\b(?:viperthanks|vipermac-mini)\b", re.IGNORECASE)),
    ("personal-path", re.compile(r"(?<![\w.-])/(?:Users|home)/(?!ops(?:/|$))[A-Za-z0-9_.-]+")),
    ("email-not-example", re.compile(r"[\w.+-]+@(?!example\.com\b)[A-Za-z0-9.-]+\.[A-Za-z]{2,}")),
    ("launchd-label", re.compile(r"<key>Label</key>\s*<string>(?!com\.example\.)[^<]+</string>")),
]

CREDENTIAL_RE = re.compile(
    r"(?i)\b(api[_-]?key|token|secret|password|passwd|pwd|access[_-]?key)\b"
    r"\s*[:=]\s*['\"]?([A-Za-z0-9_\-+/=]{12,})"
)
PLACEHOLDER_PREFIXES = (
    "CHANGE_ME",
    "YOUR_",
    "EXAMPLE",
    "PLACEHOLDER",
    "REPLACE",
    "WRITE_KEY",
    "SAMPLE",
)


def is_placeholder(value):
    upper = value.upper()
    return any(upper.startswith(prefix) for prefix in PLACEHOLDER_PREFIXES) or "CHANGE_ME" in upper


def redact(rule, match):
    value = match.group(0)
    if rule == "personal-path":
        home = "/Users" if value.startswith("/Users/") else "/home"
        return f"{home}/<redacted>"
    if rule == "tailnet-hostname":
        return "<redacted>.ts.net"
    if rule == "hostname":
        return f"{value[:1]}***"
    if rule == "email-not-example":
        domain = value.split("@", 1)[1]
        return f"***@{domain[:1]}***"
    if rule == "launchd-label":
        return "<key>Label</key><string><redacted></string>"
    if rule == "private-key-material":
        return "-----BEGIN <redacted> PRIVATE KEY-----"
    return f"{value[:4]}***"


def scan_dir(rel_dir):
    return rel_dir not in SKIP_DIRS


hits = 0
scanned = 0

for dirpath, dirnames, filenames in os.walk(root):
    dirnames[:] = sorted(d for d in dirnames if scan_dir(d))
    for filename in sorted(filenames):
        path = Path(dirpath) / filename
        rel_parts = path.relative_to(root).parts
        if any(part in SKIP_DIRS for part in rel_parts):
            continue
        if path.resolve() == self_path or not path.is_file():
            continue
        try:
            raw = path.read_bytes()
        except OSError:
            continue
        if b"\x00" in raw:
            continue
        text = raw.decode("utf-8", errors="replace")
        rel = path.relative_to(root).as_posix()
        scanned += 1

        def report(line_no, rule, masked):
            global hits
            hits += 1
            print(f"{rel}:{line_no}: {rule}: {masked}")

        for rule, regex in PATTERNS:
            for match in regex.finditer(text):
                if rule == "tailnet-hostname":
                    host = match.group(0).lower()
                    if host == ALLOWED_TAILNET_SUFFIX.lstrip(".") or host.endswith(ALLOWED_TAILNET_SUFFIX):
                        continue
                if rule == "email-not-example" and match.group(0).lower().endswith("@example.com"):
                    continue
                line_no = text.count("\n", 0, match.start()) + 1
                report(line_no, rule, redact(rule, match))

        for match in CREDENTIAL_RE.finditer(text):
            value = match.group(2)
            if is_placeholder(value):
                continue
            line_no = text.count("\n", 0, match.start()) + 1
            report(line_no, "credential-assignment", f"{match.group(1)}=<redacted>")

        for match in IPV4_RE.finditer(text):
            ip = match.group(0)
            if ip in ALLOWED_IPV4:
                continue
            parts = ip.split(".")
            line_no = text.count("\n", 0, match.start()) + 1
            report(line_no, "non-placeholder-ipv4", f"{parts[0]}.{parts[1]}.x.x")

print(f"privacy audit: {scanned} file(s) scanned, {hits} hit(s)")
sys.exit(1 if hits else 0)
PY
