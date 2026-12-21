#!/bin/bash
# =====================================================================
#  Instalasi lengkap di Raspberry Pi baru:
#    - PCB QC Tester v3.3       (~/PCBTester)
#    - Locker Cell Tester       (~/LockerCellTester)
#    - SPN Test Launcher        (~/spn-launcher)  -> menu pilih service + tombol "Keluar Service"
#
#  Pemakaian (sebagai user desktop, bukan login root):
#    cd ~ && git clone https://github.com/dhickywahyu/File-Testing-SPN.git
#    sudo bash ~/File-Testing-SPN/install-spn-tester.sh
#    sudo reboot
#
#  Opsional - remote dari jaringan/lokasi lain lewat Tailscale (nama mesin unik per Raspi):
#    sudo bash ~/File-Testing-SPN/install-spn-tester.sh --tailscale spn-tester-02
#  Installer menampilkan link login Tailscale -> buka & setujui dengan akun tailnet yang sama.
#
#  Aman dijalankan ulang (mis. untuk update setelah git pull).
#  Folder tujuan yang sudah ada dicadangkan dulu ke <folder>.bak-<tanggal>.
# =====================================================================
set -e
TS_NAME=""
while [ $# -gt 0 ]; do
  case "$1" in
    --tailscale) TS_NAME="${2:-}"; shift 2 || shift ;;
    --tailscale=*) TS_NAME="${1#*=}"; shift ;;
    *) echo "Opsi tidak dikenal: $1"; exit 1 ;;
  esac
done
if [ -n "$TS_NAME" ] && ! echo "$TS_NAME" | grep -Eq '^[a-z0-9][a-z0-9-]{0,62}$'; then
  echo "Nama Tailscale tidak valid: '$TS_NAME' (pakai huruf kecil, angka, tanda -)"; exit 1
fi
if [ "$(id -u)" != 0 ] || [ -z "$SUDO_USER" ] || [ "$SUDO_USER" = root ]; then
  echo "Jalankan dari user desktop dengan sudo:  sudo bash $0"
  exit 1
fi
REPO="$(cd "$(dirname "$0")" && pwd)"
USER_NAME="$SUDO_USER"
USER_HOME="$(getent passwd "$USER_NAME" | cut -d: -f6)"
STAMP="$(date +%Y%m%d-%H%M%S)"

copy_app() {   # copy_app <folder di repo> <folder tujuan>
  local src="$REPO/$1" dst="$USER_HOME/$2"
  if [ "$(realpath -m "$src")" = "$(realpath -m "$dst")" ]; then
    echo "   $2 sudah di tempatnya"
    return
  fi
  if [ -d "$dst" ]; then
    # data hasil pengujian & pengaturan lokal dipertahankan
    for keep in raspi/settings.json raspi/reports raspi/logs; do
      if [ -e "$dst/$keep" ]; then mkdir -p "/tmp/spn-keep-$2/$(dirname "$keep")"; cp -a "$dst/$keep" "/tmp/spn-keep-$2/$keep"; fi
    done
    mv "$dst" "$dst.bak-$STAMP"
    echo "   $2 lama dicadangkan ke $2.bak-$STAMP"
  fi
  cp -a "$src" "$dst"
  if [ -d "/tmp/spn-keep-$2" ]; then cp -a "/tmp/spn-keep-$2/." "$dst/"; rm -rf "/tmp/spn-keep-$2"; fi
  find "$dst" -name __pycache__ -prune -exec rm -rf {} +
  chown -R "$USER_NAME":"$USER_NAME" "$dst"
  echo "   $2 -> $dst"
}

echo "=== [1/5] Salin program ke $USER_HOME"
copy_app PCBTester PCBTester
copy_app LockerCellTester LockerCellTester
copy_app spn-launcher spn-launcher
chmod +x "$USER_HOME"/PCBTester/raspi/*.sh "$USER_HOME"/LockerCellTester/raspi/*.sh \
         "$USER_HOME"/spn-launcher/*.sh "$USER_HOME"/spn-launcher/launcher.py

echo "=== [2/5] Paket, I2C (RTC), UART (RS485), config.txt  [installer PCB Tester]"
bash "$USER_HOME/PCBTester/raspi/install.sh"

echo "=== [3/5] Locker Cell Tester: grup dialout & Chromium"
usermod -aG dialout,gpio,i2c "$USER_NAME" 2>/dev/null || usermod -aG dialout "$USER_NAME"
command -v chromium >/dev/null 2>&1 || command -v chromium-browser >/dev/null 2>&1 || \
  apt-get install -y chromium || apt-get install -y chromium-browser || true
rm -f "$USER_HOME/.config/autostart/locker-kiosk.desktop"

echo "=== [4/5] SPN Test Launcher (unit service, izin polkit, shortcut desktop/menu/taskbar)"
bash "$USER_HOME/spn-launcher/install-launcher.sh"

echo "=== [5/5] Remote Tailscale"
if [ -n "$TS_NAME" ]; then
  command -v tailscale >/dev/null 2>&1 || curl -fsSL https://tailscale.com/install.sh | sh
  systemctl enable --now tailscaled
  echo "   Buka link login yang muncul di bawah, setujui dengan akun tailnet Anda."
  tailscale up --hostname="$TS_NAME" || tailscale set --hostname="$TS_NAME"
  tailscale ip -4 2>/dev/null | sed 's/^/   IP Tailscale: /' || true
  echo "   Di admin console Tailscale: matikan 'Key expiry' untuk $TS_NAME."
else
  echo "   dilewati (tambahkan --tailscale <nama-mesin> untuk mengaktifkan)"
fi

echo
echo "================================================================"
echo " Selesai. REBOOT sekarang agar I2C/UART/overlay aktif:  sudo reboot"
echo " Setelah reboot: klik ikon 'SPN Test Launcher' di desktop."
echo " Tidak ada service yang berjalan otomatis saat boot."
echo "================================================================"
