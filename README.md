# File Testing SPN

Program pengujian untuk Raspberry Pi 4B, ditambah backup file dari Raspi **raspi-testing-pcb** (`/home/pi`).

## Instal di Raspberry Pi baru (PCB Tester + Locker Cell Tester + SPN Test Launcher)

Diuji di Raspberry Pi OS **Trixie** (Debian 13, desktop Wayland). Juga mendukung Bookworm dan Bullseye.
Jalankan sebagai user desktop (bukan login root). Raspi harus terhubung ke internet untuk `apt`.

```bash
cd ~ && git clone https://github.com/dhickywahyu/File-Testing-SPN.git
```
```bash
sudo bash ~/File-Testing-SPN/install-spn-tester.sh
```
```bash
sudo reboot
```

Setelah reboot, klik ikon **SPN Test Launcher** di desktop. Ikon yang sama juga ada di menu aplikasi dan di taskbar. Lalu pilih service.

Yang dipasang oleh `install-spn-tester.sh`:

| Langkah | Isi |
|---|---|
| Salin program | `~/PCBTester`, `~/LockerCellTester`, `~/spn-launcher`. Folder lama dicadangkan ke `*.bak-<tanggal>`; `settings.json`, `reports/` dan `logs/` lama dipertahankan |
| Sistem (installer PCB Tester) | Paket Python (lgpio, serial, smbus2), I2C + overlay RTC DS3231, UART PL011 di GPIO14/15 untuk RS485 (Bluetooth tetap aktif lewat `miniuart-bt`, serial console dimatikan), SPI0/1-Wire/I2S OFF. Backup config: `config.txt.bak-pcbtester` |
| Locker Cell Tester | User masuk grup `dialout`, Chromium dipasang bila belum ada |
| SPN Test Launcher | Unit `pcb-tester` & `locker-tester` (**tidak** aktif saat boot), izin polkit start/stop `*-tester.service` tanpa password, shortcut desktop/menu/taskbar |

**Update di Raspi yang sudah terpasang:** jalankan `cd ~/File-Testing-SPN && git pull`, lalu jalankan lagi `install-spn-tester.sh`.

### Remote dari lokasi/jaringan lain (Tailscale)

Semua Raspi dan laptop masuk satu jaringan privat Tailscale (terenkripsi WireGuard). Tidak perlu IP publik
atau port forwarding, dan tetap jalan di belakang NAT/4G. Tiap Raspi diakses dengan nama tetap, misalnya
`ssh testingpcb@spn-tester-01`. Raspberry Pi Connect tetap bisa dipakai sebagai cadangan.

1. **Laptop:** install Tailscale, lalu login dengan akun tailnet.
2. **Raspi baru:** tambahkan `--tailscale <nama-mesin>` saat instalasi. Pakai nama unik dengan huruf kecil, angka, dan `-`:
   ```bash
   sudo bash ~/File-Testing-SPN/install-spn-tester.sh --tailscale spn-tester-02
   ```
   Buka link login yang muncul, lalu setujui. Untuk Raspi yang sudah terpasang, cukup jalankan:
   ```bash
   curl -fsSL https://tailscale.com/install.sh | sh && sudo tailscale up --hostname=spn-tester-02
   ```
3. **Admin console Tailscale** → Machines → `...` → **Disable key expiry** untuk tiap Raspi, supaya
   tidak terputus sendiri.
4. **SSH key** laptop pengelola dimasukkan ke `~/.ssh/authorized_keys` user desktop Raspi (hanya *public key*).
   Login lalu memakai key, tanpa password.

Akses hanya untuk perangkat yang login ke tailnet yang sama. Perangkat bisa dicabut kapan saja dari admin console.

### Cara kerja

- Tidak ada service yang berjalan saat Raspi menyala.
- Launcher menampilkan daftar service. Memilih satu service akan menghentikan service lain, karena semuanya memakai port 8080 dan serial yang sama.
- Di setiap service ada tombol **Keluar Service**. Tekan sekali, lalu pilih **Ya, keluar** di dialog konfirmasi. Service berhenti dan layar kembali ke desktop.
- Menambah service baru (10–20+): lihat `spn-launcher/README.md`.

## Isi repo

| Folder / file | Keterangan |
|---|---|
| `install-spn-tester.sh` | Installer lengkap untuk Raspi baru |
| `spn-launcher/` | SPN Test Launcher: menu pilih service, tombol Keluar Service bersama, installer |
| `PCBTester/` | PCB QC Tester v3.3 (`pcb-tester.service`) + sketch ESP32-S3 lawan RS485 |
| `LockerCellTester/` | Locker Cell Tester + firmware ESP32 (`locker-tester.service`) |
| `LockerCellTester.bak-20260923-195528/` | Backup lama LockerCellTester |
| `spn-advertisement/`, `spn-testingdisplay/`, `spn-testingpcb3.0/`, `spn-testingpcb4.0/`, `testingpcb3.2/`, `test-relay/`, `test-serial/`, `restart_project/` | Proyek & skrip testing lain (backup) |
| `setup_rtc.sh` | Skrip setup RTC lama (tidak diperlukan oleh PCB Tester) |
| `system-config/systemd/` | Unit systemd. `pcb-tester` & `locker-tester` sama dengan `spn-launcher/units/` (dipasang oleh installer) |
| `system-config/boot/` | `config.txt` & `cmdline.txt` dari Raspi lama (referensi saja) |

**Tidak ikut di-backup:**
- OS, `.platformio` (toolchain), cache/config desktop, `venv`, `__pycache__`, `.pio`, `.ssh`.
- `spn-gate/` dan `spn-dds-hardware/`, karena keduanya repo private perusahaan. Clone langsung dari
  `github.com/soulparking/spn-gate` branch `master` dan `github.com/soulparking/spn-dds-hardware`
  branch `dev/panel-dispenser-pro`. File `.env` spn-gate dibuat ulang dari `.env.example`.
