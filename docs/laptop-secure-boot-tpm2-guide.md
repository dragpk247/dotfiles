# ASUS ROG Flow X13 — TPM 2.0 & Secure Boot Walkthrough (Omarchy)

A step-by-step guide (and companion script `omarchy-laptop-secure-boot`) to enable **AMD fTPM 2.0**, **`systemd-boot`**, **Secure Boot**, and the **Reboot to BIOS / Reboot to Windows** menu options on your **ASUS ROG Flow X13** running Omarchy.

---

## Quick Start on the Laptop

```bash
git -C ~/dotfiles pull
omarchy-dotfiles install
omarchy-laptop-secure-boot
```

Useful subcommands:
- `omarchy-laptop-secure-boot` (or `status`) — inspect live TPM 2.0, bootloader, Secure Boot, menu, and `BootOrder` status
- `omarchy-laptop-secure-boot install-menu` — install the `Reboot to BIOS` + `Reboot to Windows` Omarchy System menu entries
- `omarchy-laptop-secure-boot next` — interactive stage-by-stage runner (tells you what's next and prompts before acting)
- `omarchy-laptop-secure-boot finalize` — verify 14/14 checks, sync Windows EFI (if present), fix `BootOrder`, and clean up legacy Limine hooks
- `omarchy-laptop-secure-boot guide` — open this guide right in your terminal

---

## What Gets Configured

- **Omarchy Menu → System:**
  - **Reboot to BIOS** (`omarchy-system firmware`) directly below **Reboot** — no need to hold `Alt`
  - **Reboot to Windows** (`omarchy-reboot-windows`) — auto-shown only when `Windows Boot Manager` exists in UEFI
- **AMD fTPM 2.0:** `/dev/tpm0` and `/dev/tpmrm0` active with SHA-256 PCRs (including PCR 7)
- **Bootloader (`systemd-boot`):** unlocks bootable Btrfs snapshots (**Omarchy Menu → System → Snapshots**)
- **Secure Boot:** `14/14 PASS` on `sudo omarchy-boot-secure status` (Omarchy CA + Microsoft keys enrolled in `db`, `lockdown=integrity`, IOMMU, `kexec` disabled)
- **Windows Dual-Boot (if present):** mirrors `EFI/Microsoft` to `/boot/EFI/Microsoft` (`omarchy-sync-windows-efi`) and keeps `Omarchy Boot` #1 in `efibootmgr`
- **Housekeeping:** removes stale `/etc/pacman.d/hooks/99-limine-fallback.hook` after switching off Limine

---

## Pre-Flight Warning (If Dual-Booting Windows)

Changing TPM or Secure Boot settings alters PCR 7 and can trigger a BitLocker recovery prompt in Windows.

1. Back up your **BitLocker Recovery Key** (Microsoft Account or printed/saved copy) before starting.
2. In Windows (elevated PowerShell), suspend BitLocker:
   ```powershell
   manage-bde -protectors -disable C:
   ```
3. Re-enable BitLocker once Secure Boot is active and you boot back into Windows:
   ```powershell
   manage-bde -protectors -enable C:
   ```

---

## Stage-by-Stage Walkthrough (One Change Per Reboot)

### Stage 0 — Sync Dotfiles & Install Menu Helpers
```bash
git -C ~/dotfiles pull
omarchy-dotfiles install
omarchy-laptop-secure-boot
```
Or install only the menu + scripts without touching anything else:
```bash
omarchy-laptop-secure-boot install-menu
```
Open **Omarchy Menu → System** to confirm **Reboot to BIOS** appears right below **Reboot**. *(If it doesn't appear immediately, run `omarchy-shell restart`.)*

---

### Stage 1 — Enable AMD fTPM 2.0 in ASUS ROG BIOS *(keep Secure Boot OFF)*
1. Reboot into BIOS using **Omarchy Menu → System → Reboot to BIOS** *(or `omarchy-system firmware`, or tap **`F2`** repeatedly at power-on)*.
2. Press **`F7`** to switch to **Advanced Mode**.
3. Check **Advanced → AMD fTPM configuration**:
   - **AMD fTPM switch** → **`Enabled`** (or **`AMD CPU fTPM`**)
4. Also check **Advanced → Trusted Computing** (if shown):
   - **Security Device Support** → **`Enabled`**
5. Press **`F10`** (**Save & Exit → Ok**) and boot back into Omarchy.
6. Verify TPM 2.0 is visible:
   ```bash
   omarchy-laptop-secure-boot
   # or: ls -la /dev/tpm* && cat /sys/class/tpm/tpm0/tpm_version_major
   ```
   *(Expect `/dev/tpm0`, `/dev/tpmrm0`, and version `2`.)*

---

### Stage 2 — Switch Bootloader: Limine → `systemd-boot`
*(Skip if `omarchy-boot-backend` already reports `systemd-boot`.)*
```bash
sudo omarchy-boot-switch
```
Let it complete its staged reboots (`trial` via `BootNext` → `promoted` → `active`).

---

### Stage 3 — Enable Secure Boot via Omarchy's Wizard
1. Run **Omarchy Menu → Setup → Security → Secure Boot** (or `omarchy-setup-security-secure-boot`).
2. When prompted to enter **Setup Mode** in ASUS ROG BIOS:
   - Reboot into BIOS (**`F2`** or **Omarchy Menu → System → Reboot to BIOS**) and press **`F7`** (**Advanced Mode**).
   - Go to **Boot → Secure Boot**:
     - Keep **Secure Boot Control** → **`Disabled`** *(for this boot)*.
     - Set **OS Type** → **`Windows UEFI mode`** *(or **Secure Boot Mode** → **`Custom`** if shown)*.
   - Open **Key Management**:
     - Select **Clear Secure Boot keys** / **Delete all Secure Boot variables** → confirm **`Yes`**.
     - **Important:** If a second popup asks *"Reset/Proceed without saving?"*, choose **`No`** so your changes are saved.
     - Confirm `PK`, `KEK`, `db`, `dbx` all show `0` / **Unloaded** (Setup Mode).
   - Press **`F10`** (**Save & Exit → Ok**) — **do not** boot into Windows from BIOS.
3. Back in Omarchy, the wizard detects `SetupMode=1`, enrolls **Omarchy CA + Microsoft keys**, verifies the signed loader & kernel, and prompts you to reboot into BIOS one last time.
4. In ASUS ROG BIOS (**`F7` → Boot → Secure Boot**):
   - Set **Secure Boot Control** → **`Enabled`**.
   - Press **`F10`** (**Save & Exit → Ok**).

---

### Stage 4 — Verify, Sync Windows (If Present), Fix `BootOrder`, & Clean Up
Back in Omarchy, run:
```bash
omarchy-laptop-secure-boot finalize
```
This guided step will:
1. Run `sudo omarchy-boot-secure status` (confirm **14/14 PASS**).
2. If `Windows Boot Manager` is detected in UEFI, run `omarchy-sync-windows-efi --dry-run` and offer to run `sudo ~/.local/bin/omarchy-sync-windows-efi`.
3. If `Omarchy Boot` is not #1 in `efibootmgr`, offer to run `sudo efibootmgr -o ...` so normal reboots go to `systemd-boot` first.
4. Offer to remove `/etc/pacman.d/hooks/99-limine-fallback.hook` so future `limine` updates cannot overwrite `/boot/EFI/BOOT/BOOTX64.EFI`.

---

### Stage 5 — LUKS Choice & Optional Post-Setup Upgrades
- **LUKS Unlock:** Keeping stock Omarchy LUKS passphrase at boot preserves `omarchy-splash`, `omarchy-snapshot` overlays, and `omarchy-restore` with zero custom initramfs hooks.
- **Optional upgrades once Secure Boot + TPM 2.0 are active:**
  - **TPM-backed SSH & Git signing (`ssh-tpm-agent`):** hardware-bound SSH keys that never touch disk in plaintext.
  - **TPM-sealed local secrets (`systemd-creds`):** `systemd-creds encrypt --with-key=tpm2` sealed to PCR 7.
  - **Firmware updates:** `fwupdmgr refresh && fwupdmgr get-updates`.
  - **If dual-booting Windows:** verify `msinfo32` (*Secure Boot State: On*) and `tpm.msc` (*Specification Version: 2.0*), then re-enable BitLocker (`manage-bde -protectors -enable C:`).

---

## Quick Reference & Recovery

- **Enter ASUS ROG BIOS:** **Omarchy Menu → System → Reboot to BIOS**, `omarchy-system firmware`, `systemd-boot` → *Reboot Into Firmware Interface*, or tap **`F2`** at POST.
- **ASUS one-time boot picker:** tap **`Esc`** during POST.
- **Secure Boot lockup / "Invalid Signature Detected":** enter BIOS (`F2` → `F7`) → **Boot → Secure Boot → Secure Boot Control: `Disabled`**.
- **Limine trial failure:** resets back to Limine automatically; `sudo omarchy-boot-switch revert` rolls back before `active`.
- **After major Windows updates:** re-run `sudo ~/.local/bin/omarchy-sync-windows-efi`.
