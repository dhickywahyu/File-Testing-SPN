#!/bin/bash
# =====================================================================
#  Instalasi PCB QC Tester di Raspberry Pi 4B (Raspberry Pi OS Bullseye/Bookworm/Trixie)
#  Jalankan dari folder raspi:   bash install.sh
# =====================================================================
set -e
APP_DIR="$(cd "$(dirname "$0")" && pwd)"
USER_NAME="${SUDO_USER:-$USER}"
USER_HOME="$(getent passwd "$USER_NAME" | cut -d: -f6)"

echo ">> [1/6] Paket Python"
sudo apt-get update
sudo apt-get install -y python3-lgpio python3-serial i2c-tools || true
sudo apt-get install -y python3-smbus2 || sudo apt-get install -y python3-smbus || true
python3 -c "import smbus2" 2>/dev/null || python3 -c "import smbus" 2>/dev/null || \
    sudo pip3 install --break-system-packages smbus2

echo ">> [2/6] Aktifkan I2C (RTC) dan UART hardware (RS485), matikan serial console"
sudo raspi-config nonint do_i2c 0
if sudo raspi-config nonint do_serial_hw 0 2>/dev/null; then
    sudo raspi-config nonint do_serial_cons 1
else
    sudo raspi-config nonint do_serial 2        # raspi-config versi lama: 2 = hardware ON, console OFF
fi

CONFIG=/boot/firmware/config.txt; [ -f "$CONFIG" ] || CONFIG=/boot/config.txt
echo ">> [3/6] Menyesuaikan $CONFIG"
[ -f "$CONFIG.bak-pcbtester" ] || sudo cp "$CONFIG" "$CONFIG.bak-pcbtester"
# UART PL011 yang stabil di GPIO14/15 untuk RS485; Bluetooth TETAP aktif (dipindah ke mini-UART)
sudo sed -i 's/^dtoverlay=disable-bt$/dtoverlay=miniuart-bt/' "$CONFIG"
grep -q '^dtoverlay=miniuart-bt' "$CONFIG" || echo 'dtoverlay=miniuart-bt' | sudo tee -a "$CONFIG" >/dev/null
# clock inti dikunci agar baud mini-UART (Bluetooth) stabil
grep -q '^core_freq_min=500' "$CONFIG" || echo 'core_freq_min=500' | sudo tee -a "$CONFIG" >/dev/null
sudo systemctl enable bluetooth 2>/dev/null || true
sudo systemctl enable hciuart 2>/dev/null || true
# GPIO 7,8,9,10 dipakai sebagai input -> SPI0 harus OFF
sudo sed -i 's/^dtparam=spi=on/#dtparam=spi=on  # dimatikan oleh PCB tester (GPIO7-10 dipakai input)/' "$CONFIG"
# GPIO4 dipakai relay -> 1-Wire harus OFF
sudo sed -i 's/^dtoverlay=w1-gpio/#dtoverlay=w1-gpio  # dimatikan oleh PCB tester (GPIO4 dipakai relay)/' "$CONFIG"
# RTC DS3231 dikenali kernel (jam sistem otomatis dari RTC saat boot), sama seperti Raspi tester lama
grep -q '^dtparam=i2c_arm=on' "$CONFIG" || echo 'dtparam=i2c_arm=on' | sudo tee -a "$CONFIG" >/dev/null
grep -q '^dtoverlay=i2c-rtc,ds3231' "$CONFIG" || echo 'dtoverlay=i2c-rtc,ds3231' | sudo tee -a "$CONFIG" >/dev/null
grep -q '^enable_uart=1' "$CONFIG" || echo 'enable_uart=1' | sudo tee -a "$CONFIG" >/dev/null
# GPIO18-21 dipakai -> audio I2S tidak boleh aktif
sudo sed -i 's/^dtparam=i2s=on/#dtparam=i2s=on  # dimatikan oleh PCB tester/' "$CONFIG"

echo ">> [4/6] Service systemd pcb-tester (TIDAK jalan saat boot - dijalankan lewat SPN Test Launcher)"
sudo tee /etc/systemd/system/pcb-tester.service >/dev/null <<EOF
# Dijalankan/dihentikan oleh SPN Test Launcher. TIDAK aktif otomatis saat boot (tanpa [Install]).
[Unit]
Description=PCB QC Tester v3.3 (web UI port 8080)
After=network.target time-sync.target

[Service]
ExecStart=/usr/bin/python3 $APP_DIR/app.py
WorkingDirectory=$APP_DIR
# root: perlu untuk menyetel jam sistem dari RTC
User=root
# on-failure: restart bila crash, tidak restart setelah "Keluar Service" (exit 0)
Restart=on-failure
RestartSec=2
TimeoutStopSec=8
EOF
sudo rm -f /etc/systemd/system/multi-user.target.wants/pcb-tester.service
sudo systemctl daemon-reload

echo ">> [5/6] UI dibuka lewat SPN Test Launcher (autostart kiosk lama dihapus)"
chmod +x "$APP_DIR/kiosk.sh"
rm -f "$USER_HOME/.config/autostart/pcb-tester-kiosk.desktop"
sudo chown -R "$USER_NAME":"$USER_NAME" "$APP_DIR"

echo ">> [6/6] Selesai. REBOOT diperlukan agar I2C/UART/overlay aktif:  sudo reboot"
echo "   Setelah reboot: buka SPN Test Launcher di desktop lalu pilih PCB QC Tester."
echo "   Log program:  journalctl -u pcb-tester -f"
