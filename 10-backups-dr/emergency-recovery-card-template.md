# The Quiet Home Server Handbook — Chapter 10
# File: companion-repo/10-backups-dr/emergency-recovery-card-template.md

# Emergency Recovery & Zero-Lock-In Exit Card (Print & Seal Offline)

> **CRITICAL RULE**: Print this completed 1-page sheet and store it in a
> sealed physical envelope (fireproof safe or trusted family binder).
> **Never** store your only copy of the Restic repository password or
> cloud bucket keys inside your self-hosted Vaultwarden instance.

---

## 1. Where the Server Lives & Graceful Shutdown

- **Physical Location**: Living room media shelf (black mini PC / Mac
  mini labeled `quiet-srv`, plugged into the UPS battery outlet).
- **Does Home Wi-Fi Depend on This Box?**: **No.** Home internet and
  Wi-Fi run independently on the main router (`192.168.1.1`). Unplugging
  this server will **not** break household internet.
- **Safe Power-Down**: Short-press the front power button once and wait
  30 seconds (or run `ssh ops@192.168.1.50 "sudo poweroff"`).

---

## 2. Bootstrap Credentials (Kept Outside the Server)

| System | Endpoint / Account | Secret / Recovery Reference |
|---|---|---|
| Host OS Admin (`ops`) | LAN `192.168.1.50` / Tailnet `100.64.0.10` | Passphrase: `______________________` |
| Restic Encryption Key | Decrypts USB + Cloud Backups | `CHANGE_ME_RESTIC_KEY` (write ink copy) |
| Local Backup Drive | USB-C SSD (`/mnt/backup-usb/restic-repo`) | Attached to rear USB3 port (labeled `BACKUP`) |
| Offsite Cloud Bucket | Backblaze B2 / S3: `example-vault` | Key ID: `__________________________` |
| Offsite Cloud Secret | Read/Recovery Application Key | App Key: `_________________________` |
| Tailscale Mesh Admin | `login.tailscale.com` (`ops@example.com`) | Recovery Code: `___________________` |
| Domain & DNS (`home.example.com`) | Registrar login (`ops@example.com`) | 2FA Backup Code: `_________________` |

---

## 3. The 30-Minute Zero-Lock-In Family Exit Playbook

If the primary operator is unavailable and you want to move all family
photos, documents, and passwords back to ordinary laptops or commercial
services **without maintaining Docker**:

### A. Recover All Family Photos (Plain JPEG / HEIC / RAW Files)
1. **Fastest Path (No Commands Needed)**: Unplug the external data SSD
   (`Tank`) from the server and plug it into a computer (Linux reads
   `ext4` natively; macOS reads `APFS` natively). Browse directly to
   `photos/library/` — every photo and video is stored as a normal,
   unencrypted folder hierarchy by year and month.
2. **From Cloud or Backup USB (If Hardware Is Lost)**: Install `restic`
   on any Mac, Windows, or Linux laptop (`brew install restic` or
   download from `restic.net`), enter the Restic Encryption Key from
   Section 2 above, and restore directly to an external drive:
   ```bash
   export RESTIC_PASSWORD="WRITE_KEY_FROM_SECTION_2"
   export AWS_ACCESS_KEY_ID="WRITE_KEY_ID_FROM_SECTION_2"
   export AWS_SECRET_ACCESS_KEY="WRITE_APP_KEY_FROM_SECTION_2"
   B2_REPO="s3:https://s3.us-west-004.backblazeb2.com/example-vault"
   restic -r "$B2_REPO" restore latest \
     --target ~/Desktop/Recovered-Family-Data
   ```

### B. Export Passwords Out of Vaultwarden
1. If `https://vault.home.example.com` is still online, open the
   Bitwarden desktop/web app -> **Tools -> Export Vault -> `.json`**.
   That file imports directly into Bitwarden Cloud, 1Password, or Apple
   Passwords in under two minutes.
2. If the server died, run `./restore-drill.sh run remote` on any laptop
   with Docker installed using the restored `vaultwarden.sqlite3` file
   from `Recovered-Family-Data`, log into `http://127.0.0.1:18080`, and
   export the `.json` vault cleanly.

---

*Last Verified Fire-Drill Date*: `2026-____-____`  
*Verified By*: `______________________`
