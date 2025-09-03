#!/usr/bin/env bash
set -euo pipefail

USAGE="Usage: $(basename "$0") [-p PORT] [-w WHITELIST] [--no-keepalive] [--interval SECONDS] [--count NUM] [-y]
  -w, --whitelist  Comma-separated IPs to whitelist for fail2ban (e.g. 1.2.3.4,10.0.0.0/8)"

PORT=22
ENABLE_KEEPALIVE=1
INTERVAL=60
COUNT=99999
AUTO_YES=0
WHITELIST=""
SSHD_CONF=/etc/ssh/sshd_config
BACKUP_SUFFIX="$(date +%s)"

die(){ echo "$*" >&2; exit 1; }

if [ "$EUID" -ne 0 ]; then
  exec sudo bash "$0" "$@"
fi

while [ $# -gt 0 ]; do
  case "$1" in
    -p|--port) PORT="$2"; shift 2;;
    -w|--whitelist) WHITELIST="$2"; shift 2;;
    --no-keepalive) ENABLE_KEEPALIVE=0; shift;;
    --interval) INTERVAL="$2"; shift 2;;
    --count) COUNT="$2"; shift 2;;
    -y|--yes) AUTO_YES=1; shift;;
    -h|--help) echo "$USAGE"; exit 0;;
    *) die "Unknown arg: $1";;
  esac
done

if [ ! -f "$SSHD_CONF" ]; then
  die "sshd config not found at $SSHD_CONF"
fi

echo "This will update $SSHD_CONF to set Port=$PORT"
if [ "$ENABLE_KEEPALIVE" -eq 1 ]; then
  echo "Setting ClientAliveInterval=$INTERVAL and ClientAliveCountMax=$COUNT to reduce disconnects"
else
  echo "Keepalive configuration will not be modified (--no-keepalive)"
fi

if [ "$AUTO_YES" -ne 1 ]; then
  read -p "Proceed? (type 'yes' to continue) " CONF
  [ "$CONF" = "yes" ] || die "Aborted"
fi

echo "Backing up $SSHD_CONF -> ${SSHD_CONF}.bak.$BACKUP_SUFFIX"
cp -a "$SSHD_CONF" "${SSHD_CONF}.bak.$BACKUP_SUFFIX"

upsert() {
  local key="$1" value="$2"
  if grep -q -E "^[#[:space:]]*${key}[[:space:]]" "$SSHD_CONF"; then
    sed -i.bak -E "s|^[#[:space:]]*${key}[[:space:]]+.*|${key} ${value}|" "$SSHD_CONF"
  else
    echo "${key} ${value}" >> "$SSHD_CONF"
  fi
}

upsert Port "$PORT"
if [ "$ENABLE_KEEPALIVE" -eq 1 ]; then
  upsert ClientAliveInterval "$INTERVAL"
  upsert ClientAliveCountMax "$COUNT"
  upsert TCPKeepAlive yes
fi

echo "Attempting to open firewall port $PORT (if ufw or firewall-cmd present)"
if command -v ufw >/dev/null 2>&1; then
  ufw allow "${PORT}/tcp" || echo "ufw failed or not enabled"
fi
if command -v firewall-cmd >/dev/null 2>&1; then
  firewall-cmd --permanent --add-port="${PORT}/tcp" && firewall-cmd --reload || echo "firewall-cmd failed"
fi

echo "Ensuring fail2ban is installed and configured for SSH (will create /etc/fail2ban/jail.d/sshd_local.conf)"
if command -v fail2ban-server >/dev/null 2>&1; then
  echo "fail2ban already installed"
else
  if command -v apt-get >/dev/null 2>&1; then
    apt-get update && apt-get install -y fail2ban || echo "apt-get install fail2ban failed"
  elif command -v yum >/dev/null 2>&1; then
    yum install -y epel-release || true
    yum install -y fail2ban || echo "yum install fail2ban failed"
  elif command -v dnf >/dev/null 2>&1; then
    dnf install -y fail2ban || echo "dnf install fail2ban failed"
  elif command -v pacman >/dev/null 2>&1; then
    pacman -Sy --noconfirm fail2ban || echo "pacman install failed"
  else
    echo "Package manager not found; please install fail2ban manually"
  fi
fi

F2B_JAIL_DIR=/etc/fail2ban/jail.d
F2B_LOCAL="$F2B_JAIL_DIR/sshd_local.conf"
mkdir -p "$F2B_JAIL_DIR"
 
# prepare ignoreip: include localhost and any user-provided whitelist (comma-separated)
if [ -n "${WHITELIST:-}" ]; then
  WL_FORMATTED=$(echo "$WHITELIST" | tr ',' ' ')
  IGNOREIP="127.0.0.1 ::1 $WL_FORMATTED"
else
  IGNOREIP="127.0.0.1 ::1"
fi

cat > "$F2B_LOCAL" <<EOF
[sshd]
enabled = true
port    = $PORT
logpath = %(sshd_log)s
ignoreip = $IGNOREIP
maxretry = 5
bantime  = 600
EOF

echo "Reloading/restarting fail2ban"
if command -v systemctl >/dev/null 2>&1; then
  systemctl restart fail2ban 2>/dev/null || systemctl reload fail2ban 2>/dev/null || echo "failed to restart/reload fail2ban with systemctl"
else
  service fail2ban restart 2>/dev/null || echo "failed to restart fail2ban service"
fi

echo "Restarting SSH service"
if systemctl list-units --type=service --all | grep -q -E 'sshd|ssh.service'; then
  (systemctl restart sshd 2>/dev/null || systemctl restart ssh) || die "Failed to restart via systemctl"
else
  service ssh restart 2>/dev/null || service sshd restart 2>/dev/null || die "Failed to restart ssh service"
fi

echo "Done. New SSH port: $PORT"
if [ "$ENABLE_KEEPALIVE" -eq 1 ]; then
  echo "Keepalive settings: ClientAliveInterval=$INTERVAL ClientAliveCountMax=$COUNT"
fi
echo "If you changed the port from 22, test connecting before closing existing sessions:"
echo "  ssh -p $PORT user@host"