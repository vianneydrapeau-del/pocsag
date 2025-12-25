#!/usr/bin/env bash
set -euo pipefail

APP_DIR="/opt/pocsag-app"
USER_NAME="${SUDO_USER:-$USER}"

echo "=== POCSAG install ==="
echo "User: $USER_NAME"
echo "Install dir: $APP_DIR"

if [[ $EUID -ne 0 ]]; then
  echo "❌ Lance avec sudo: sudo ./install.sh"
  exit 1
fi

echo "[1/7] Packages système..."
apt-get update
apt-get install -y \
  python3 python3-venv python3-pip \
  git curl rsync \
  rtl-sdr sox multimon-ng

echo "[2/7] Blacklist driver DVB (sinon RTL-SDR indisponible)..."
cat >/etc/modprobe.d/rtl-sdr-blacklist.conf <<'EOF'
blacklist dvb_usb_rtl28xxu
blacklist rtl2832
blacklist rtl2830
EOF
# Décharge si déjà chargé (ok si ça échoue)
modprobe -r dvb_usb_rtl28xxu rtl2832 rtl2830 2>/dev/null || true

echo "[3/7] Droits USB RTL-SDR (udev)..."
cat >/etc/udev/rules.d/20-rtl-sdr.rules <<'EOF'
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0bda", ATTRS{idProduct}=="2838", MODE:="0666"
EOF
udevadm control --reload-rules
udevadm trigger

echo "[4/7] Copie du projet dans $APP_DIR..."
mkdir -p "$APP_DIR"
rsync -a --delete --exclude ".git" --exclude "data" ./ "$APP_DIR/"
mkdir -p "$APP_DIR/data"
chown -R "$USER_NAME:$USER_NAME" "$APP_DIR"
chmod +x "$APP_DIR/pocsag_rtl.sh" || true

echo "[5/7] Python venv + deps..."
python3 -m venv "$APP_DIR/venv"
"$APP_DIR/venv/bin/pip" install --upgrade pip
if [[ -f "$APP_DIR/requirements.txt" ]]; then
  "$APP_DIR/venv/bin/pip" install -r "$APP_DIR/requirements.txt"
else
  "$APP_DIR/venv/bin/pip" install fastapi "uvicorn[standard]" requests
fi

echo "[6/7] Installation systemd..."
install -m 0644 "$APP_DIR/systemd/pocsag-api.service" /etc/systemd/system/pocsag-api.service
install -m 0644 "$APP_DIR/systemd/pocsag-rtl.service" /etc/systemd/system/pocsag-rtl.service

# Remplace __USER__ si présent
sed -i "s/__USER__/$USER_NAME/g" /etc/systemd/system/pocsag-api.service
sed -i "s/__USER__/$USER_NAME/g" /etc/systemd/system/pocsag-rtl.service

systemctl daemon-reload

echo "[7/7] Enable + start..."
systemctl enable --now pocsag-api.service
systemctl enable --now pocsag-rtl.service

echo "✅ Install terminé."
echo "UI: http://$(hostname -I | awk '{print $1}'):8000/"
echo "Logs API: sudo journalctl -u pocsag-api.service -f"
echo "Logs RTL: sudo journalctl -u pocsag-rtl.service -f"
