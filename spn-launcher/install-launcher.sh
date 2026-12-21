#!/bin/bash
# =====================================================================
#  Instalasi SPN Test Launcher di Raspberry Pi
#  Jalankan:   sudo bash ~/spn-launcher/install-launcher.sh
#  Aman dijalankan ulang (mis. setelah menambah unit baru di folder units/).
# =====================================================================
set -e
if [ "$(id -u)" != 0 ]; then echo "Jalankan dengan sudo:  sudo bash $0"; exit 1; fi
APP_DIR="$(cd "$(dirname "$0")" && pwd)"
USER_NAME="${SUDO_USER:?Jalankan lewat sudo dari user desktop, bukan login root}"
USER_HOME="$(getent passwd "$USER_NAME" | cut -d: -f6)"
USER_ID="$(id -u "$USER_NAME")"
as_user() { sudo -u "$USER_NAME" "$@"; }

echo ">> [1/5] Unit systemd service pengujian (tidak aktif saat boot)"
for f in "$APP_DIR"/units/*.service; do
  [ -e "$f" ] || continue
  unit="$(basename "$f")"
  sed -e "s#@HOME@#$USER_HOME#g" -e "s#@USER@#$USER_NAME#g" "$f" > "/etc/systemd/system/$unit"
  echo "   - $unit"
done
systemctl daemon-reload
# matikan auto-start saat boot untuk semua service tester (pola *-tester.service)
for u in $(systemctl list-unit-files --type=service --no-legend '*-tester.service' | awk '{print $1}'); do
  systemctl disable "$u" >/dev/null 2>&1 || true
  systemctl stop "$u" >/dev/null 2>&1 || true
  rm -f "/etc/systemd/system/multi-user.target.wants/$u"
done
systemctl daemon-reload

echo ">> [2/5] Izin polkit: $USER_NAME boleh start/stop *-tester.service tanpa password"
mkdir -p /etc/polkit-1/rules.d
cat > /etc/polkit-1/rules.d/50-spn-launcher.rules <<EOF
// SPN Test Launcher: user desktop boleh menjalankan/menghentikan service pengujian (*-tester.service)
polkit.addRule(function(action, subject) {
    if (action.id == "org.freedesktop.systemd1.manage-units" && subject.user == "$USER_NAME") {
        var unit = action.lookup("unit");
        var verb = action.lookup("verb");
        if (unit && /^[A-Za-z0-9_.-]+-tester\.service\$/.test(unit) &&
            (verb == "start" || verb == "stop" || verb == "restart")) {
            return polkit.Result.YES;
        }
    }
});
EOF
chmod 644 /etc/polkit-1/rules.d/50-spn-launcher.rules

echo ">> [3/5] Hapus kiosk otomatis lama (PCB/Locker) dari autostart desktop"
mkdir -p "$USER_HOME/.config/autostart-disabled"
for k in pcb-tester-kiosk locker-kiosk locker-tester-kiosk; do
  if [ -f "$USER_HOME/.config/autostart/$k.desktop" ]; then
    mv "$USER_HOME/.config/autostart/$k.desktop" "$USER_HOME/.config/autostart-disabled/"
  fi
done
pkill -u "$USER_NAME" -f "[c]hromium.*(pcb|locker)-kiosk-chromium" 2>/dev/null || true

echo ">> [4/5] Shortcut desktop, menu aplikasi & taskbar"
chmod +x "$APP_DIR/launcher.py"
DESKTOP_FILE="[Desktop Entry]
Type=Application
Name=SPN Test Launcher
GenericName=Pilih service pengujian
Comment=Pilih dan jalankan service pengujian (PCB Tester, Locker Cell Tester, ...)
Exec=/usr/bin/python3 $APP_DIR/launcher.py
Icon=$APP_DIR/icon.svg
Terminal=false
Categories=Utility;Development;
StartupNotify=false"
as_user mkdir -p "$USER_HOME/.local/share/applications" "$USER_HOME/Desktop"
echo "$DESKTOP_FILE" | as_user tee "$USER_HOME/.local/share/applications/spn-launcher.desktop" >/dev/null
echo "$DESKTOP_FILE" | as_user tee "$USER_HOME/Desktop/spn-launcher.desktop" >/dev/null
chmod +x "$USER_HOME/Desktop/spn-launcher.desktop" "$USER_HOME/.local/share/applications/spn-launcher.desktop"
# klik ikon desktop langsung jalan (tanpa dialog "jalankan/buka?")
LIBFM="$USER_HOME/.config/libfm/libfm.conf"
as_user mkdir -p "$(dirname "$LIBFM")"
if [ -f "$LIBFM" ] && grep -q '^quick_exec=' "$LIBFM"; then
  sed -i 's/^quick_exec=.*/quick_exec=1/' "$LIBFM"
elif [ -f "$LIBFM" ] && grep -q '^\[config\]' "$LIBFM"; then
  sed -i '/^\[config\]/a quick_exec=1' "$LIBFM"
else
  printf '[config]\nquick_exec=1\n' | as_user tee -a "$LIBFM" >/dev/null
fi
# taskbar (wf-panel-pi): tambahkan ikon launcher di sebelah ikon menu
PANEL="$USER_HOME/.config/wf-panel-pi/wf-panel-pi.ini"
if [ -d /etc/xdg/wf-panel-pi ] || [ -f "$PANEL" ]; then
  as_user mkdir -p "$(dirname "$PANEL")"
  if [ ! -s "$PANEL" ]; then
    DEF="$(grep '^launchers=' /etc/xdg/wf-panel-pi/wf-panel-pi.ini 2>/dev/null | head -1 | cut -d= -f2-)"
    printf '[panel]\nlaunchers=%s\n' "${DEF:-x-www-browser pcmanfm x-terminal-emulator}" | as_user tee "$PANEL" >/dev/null
  fi
  if ! grep -q 'spn-launcher' "$PANEL"; then
    if grep -q '^launchers=' "$PANEL"; then
      sed -i 's/^launchers=/launchers=spn-launcher /' "$PANEL"
    else
      printf '[panel]\nlaunchers=spn-launcher x-www-browser pcmanfm x-terminal-emulator\n' >> "$PANEL"
    fi
  fi
  chown "$USER_NAME":"$USER_NAME" "$PANEL"
fi
chown -R "$USER_NAME":"$USER_NAME" "$APP_DIR" "$USER_HOME/.config/libfm" "$USER_HOME/.config/autostart-disabled"

echo ">> [5/5] Cek"
for f in "$APP_DIR"/units/*.service; do
  u="$(basename "$f")"
  printf "   %-24s boot=%-9s aktif=%s\n" "$u" "$(systemctl is-enabled "$u" 2>/dev/null || true)" "$(systemctl is-active "$u" 2>/dev/null || true)"
done
echo
echo "Selesai. Buka 'SPN Test Launcher' dari ikon desktop atau menu aplikasi."
echo "Menambah service baru: lihat $APP_DIR/README.md"
