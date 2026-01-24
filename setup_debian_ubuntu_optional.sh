#!/usr/bin/env bash
set -euo pipefail

# Debian 12+ / Ubuntu optional server setup (interactive)
# - Prints IPv4/IPv6 info (gateway/prefix/address-space)
# - Provides temporary IPv6 config commands
# - Optional tasks: swap, create user+SSH key, Docker, nvm, Miniconda, Go, Rust
#
# Safety:
# - MUST be run as root
# - Does NOT modify sshd_config (only prints suggestions)

log()  { printf "\n[%s] %s\n" "$(date +'%F %T')" "$*"; }
warn() { printf "\n[WARN] %s\n" "$*" >&2; }
die()  { printf "\n[ERR ] %s\n" "$*" >&2; exit 1; }

need_cmd() { command -v "$1" >/dev/null 2>&1; }

confirm() {
  local q="$1"
  local ans
  read -r -p "${q} [y/N]: " ans
  case "${ans:-}" in
    y|Y|yes|YES) return 0 ;;
    *) return 1 ;;
  esac
}

require_root() {
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    die "This script must be run as root. Use: sudo -i  OR  su -"
  fi
}

default_target_user() {
  # Best-effort default non-root target user for per-user installs.
  # Priority:
  #  1) SUDO_USER (if present and non-root)
  #  2) logname (if present and non-root)
  #  3) First "normal" user from /etc/passwd (uid>=1000, home under /home, shell not nologin/false)
  local u=""

  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
    if id "${SUDO_USER}" >/dev/null 2>&1; then
      echo "${SUDO_USER}"
      return 0
    fi
  fi

  u="$(logname 2>/dev/null || true)"
  if [[ -n "${u}" && "${u}" != "root" ]]; then
    if id "${u}" >/dev/null 2>&1; then
      echo "${u}"
      return 0
    fi
  fi

  u="$(awk -F: '($3>=1000)&&($6 ~ /^\/home\//)&&($7 !~ /(nologin|false)$/){print $1; exit}' /etc/passwd 2>/dev/null || true)"
  if [[ -n "${u}" && "${u}" != "root" ]]; then
    if id "${u}" >/dev/null 2>&1; then
      echo "${u}"
      return 0
    fi
  fi

  return 1
}

run_as_user() {
  # usage: run_as_user <username> <command-string>
  local user="$1"
  local cmd="$2"
  id "$user" >/dev/null 2>&1 || die "User not found: $user"

  # Use bash explicitly for portability/consistency.
  su - "$user" -s /bin/bash -c "$cmd"
}

apt_install_if_missing() {
  # usage: apt_install_if_missing "curl python3 ca-certificates"
  local missing=()
  local p

  for p in $1; do
    if ! dpkg -s "$p" >/dev/null 2>&1; then
      missing+=("$p")
    fi
  done

  if (( ${#missing[@]} == 0 )); then
    return 0
  fi

  echo "Missing packages: ${missing[*]}"
  if confirm "Install missing packages via apt-get?"; then
    apt-get update -y
    apt-get install -y "${missing[@]}"
    return 0
  fi

  return 1
}

detect_default_iface_v4() {
  ip -o route show default 2>/dev/null | awk '{print $5; exit}'
}

detect_default_iface_v6() {
  ip -6 -o route show default 2>/dev/null | awk '{print $5; exit}'
}

print_ip_info() {
  need_cmd ip || die "Missing 'ip' command (iproute2). Install: apt-get install -y iproute2"

  log "OS info"
  if [[ -f /etc/os-release ]]; then
    # shellcheck source=/dev/null
    . /etc/os-release
    echo "Detected OS: ${PRETTY_NAME:-unknown} (ID=${ID:-?} VERSION_ID=${VERSION_ID:-?})"
  fi

  log "Network info (local)"
  local iface4 iface6
  iface4="$(detect_default_iface_v4 || true)"
  iface6="$(detect_default_iface_v6 || true)"

  echo "Default IPv4 interface: ${iface4:-<none>}"
  echo "Default IPv6 interface: ${iface6:-<none>}"

  echo
  echo "Local IPv4 (global):"
  ip -o -4 addr show scope global | awk '{print "  -", $2, $4}' || true

  echo
  echo "Local IPv6 (global):"
  ip -o -6 addr show scope global | awk '{print "  -", $2, $4}' || true

  # IPv6 gateway
  local v6_gw
  v6_gw="$(ip -6 route show default 2>/dev/null | awk '/default/ {for(i=1;i<=NF;i++) if($i=="via") {print $(i+1); exit}}' || true)"
  echo
  echo "IPv6 default gateway: ${v6_gw:-<none>}"

  # Prefer prefix from route table on default IPv6 iface (handles addr=/128 but on-link route=/64)
  local v6_prefix=""
  if [[ -n "${iface6:-}" ]]; then
    v6_prefix="$(ip -6 route show dev "$iface6" 2>/dev/null \
      | awk '$1 ~ /\// && $1 != "default" && $1 !~ /^fe80:/ {print $1; exit}' || true)"
  fi

  # Fallback to the first global address prefix
  if [[ -z "${v6_prefix:-}" ]]; then
    v6_prefix="$(ip -o -6 addr show scope global 2>/dev/null | awk 'NR==1{print $4; exit}' || true)"
  fi

  echo "IPv6 subnet/prefix (best effort): ${v6_prefix:-<none>}"

  if [[ -n "${v6_prefix:-}" ]]; then
    apt_install_if_missing "python3" >/dev/null 2>&1 || true
    if need_cmd python3; then
      python3 - <<'PY' "$v6_prefix"
import sys, re
p = sys.argv[1]
m = re.search(r'/(\d+)$', p)
if not m:
    print('IPv6 prefix parse failed:', p)
    sys.exit(0)
plen = int(m.group(1))
host_bits = 128 - plen
count = 1 << host_bits
note = ''
if plen == 128:
    note = ' (prefix /128: only 1 address; usually no extra allocatable space)'
elif plen == 96:
    note = ' (prefix /96: theoretical 2^32; real usability depends on provider routing/ND)'
elif plen == 64:
    note = ' (prefix /64: typical; real usability depends on provider policy)'
print(f'IPv6 available addresses in this prefix (theoretical): 2^{host_bits} = {count}{note}')
PY
    else
      warn "python3 not available; skip IPv6 address count."
    fi
  fi

  echo
  echo "Temporary IPv6 config commands (example):"
  cat <<'EOF'
  # Add an IPv6 address (temporary, until reboot)
  ip -6 addr add <IPv6_ADDRESS>/<PREFIXLEN> dev <IFACE>

  # Add/replace default route (gateway)
  ip -6 route replace default via <IPV6_GATEWAY> dev <IFACE>

  # Optional DNS (if using systemd-resolved)
  # resolvectl dns <IFACE> 2001:4860:4860::8888 2606:4700:4700::1111
EOF

  if confirm "Also try to detect public IPv4/IPv6 via external service (ifconfig.co)?"; then
    apt_install_if_missing "curl ca-certificates" >/dev/null 2>&1 || {
      warn "curl not installed; skip public IP detection."
      return 0
    }
    echo
    echo "Public IPv4: $(curl -4 -fsS --max-time 5 https://ifconfig.co 2>/dev/null || echo '<failed>')"
    echo "Public IPv6: $(curl -6 -fsS --max-time 5 https://ifconfig.co 2>/dev/null || echo '<failed>')"
  fi
}

############################################
# 1) Swap: size = RAM*1, cap 8GB; if RAM > 8GB -> skip
############################################

get_mem_gb() {
  local mem_kb mem_mb
  mem_kb="$(awk '/MemTotal/ {print $2}' /proc/meminfo)"
  mem_mb=$((mem_kb / 1024))
  echo $((mem_mb / 1024))
}

get_mem_mb() {
  awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo
}

get_active_swap_total_mb() {
  # Sum of active swap (MB). Uses /proc/swaps size (kB).
  awk 'NR>1{sum+=$3} END{print int(sum/1024)}' /proc/swaps 2>/dev/null
}

has_non_swapfile_active_swap() {
  # Returns 0 if there is any active swap NOT /swapfile
  awk 'NR>1 && $1 != "/swapfile"{found=1} END{exit found?0:1}' /proc/swaps 2>/dev/null
}

remove_swapfile_fstab_entry() {
  if grep -qE '^\s*/swapfile\s+' /etc/fstab; then
    cp "/etc/fstab" "/etc/fstab.bak.$(date +%Y%m%d%H%M%S)"
    grep -vE '^\s*/swapfile\s+' /etc/fstab > "/tmp/fstab.$$"
    cat "/tmp/fstab.$$" > /etc/fstab
    rm -f "/tmp/fstab.$$"
  fi
}

calc_swap_mb() {
  local mem_gb swap_mb
  mem_gb="$(get_mem_gb)"

  if (( mem_gb > 8 )); then
    echo "0"
    return
  fi

  swap_mb=$((mem_gb * 1024))
  if (( swap_mb > 8192 )); then
    swap_mb=8192
  fi
  if (( swap_mb < 512 )); then
    swap_mb=512
  fi
  echo "$swap_mb"
}

add_swap_if_needed() {
  local swapfile="/swapfile"
  local swap_mb mem_mb
  swap_mb="$(calc_swap_mb)"
  mem_mb="$(get_mem_mb)"

  if [[ "$swap_mb" == "0" ]]; then
    log "RAM > 8GB, per requirement: skip swap creation."
    return
  fi

  if swapon --show | awk 'NR>1{found=1} END{exit found?0:1}'; then
    local active_swap_mb
    active_swap_mb="$(get_active_swap_total_mb)"

    if (( active_swap_mb < mem_mb )); then
      warn "Swap (${active_swap_mb}MB) is smaller than physical RAM (${mem_mb}MB)."
      swapon --show || true

      if confirm "Remove existing swap and recreate it?"; then
        if has_non_swapfile_active_swap; then
          warn "Detected active swap entries not at ${swapfile}. Not touching swap automatically."
          return
        fi

        swapoff "${swapfile}" 2>/dev/null || true
        rm -f "${swapfile}" || true
        remove_swapfile_fstab_entry
      else
        log "Keep existing swap."
        return
      fi
    else
      log "Swap already enabled (>= RAM), skip."
      swapon --show
      return
    fi
  fi

  if [[ -f "$swapfile" ]]; then
    warn "$swapfile exists but swap not active."
    if confirm "Delete existing $swapfile and recreate swap?"; then
      swapoff "${swapfile}" 2>/dev/null || true
      rm -f "${swapfile}" || true
      remove_swapfile_fstab_entry
    else
      return
    fi
  fi

  local input_mb
  read -r -p "Enter swap size in MB (e.g. 2048): " input_mb
  [[ "${input_mb:-}" =~ ^[0-9]+$ ]] || die "Invalid swap size: must be an integer MB value."
  (( input_mb > 0 )) || die "Invalid swap size: must be > 0."
  if ! confirm "Create ${input_mb}MB swap at ${swapfile}?"; then
    log "User cancelled swap creation."
    return
  fi
  swap_mb="$input_mb"

  # Disk check: keep at least 1GB free after creating swap
  local avail_kb need_kb
  avail_kb="$(df --output=avail -k / | awk 'NR==2{print $1}')"
  need_kb=$((swap_mb * 1024 + 1024 * 1024))

  if (( avail_kb < need_kb )); then
    warn "Not enough disk space for ${swap_mb}MB swap (need swap+1GB buffer). Available: $((avail_kb/1024))MB"
    return
  fi

  log "Creating swap: ${swap_mb}MB at ${swapfile}"
  if need_cmd fallocate; then
    fallocate -l "${swap_mb}M" "$swapfile" || true
  fi

  if [[ ! -f "$swapfile" || ! -s "$swapfile" ]]; then
    warn "fallocate failed, fallback to dd (slower)"
    dd if=/dev/zero of="$swapfile" bs=1M count="$swap_mb" status=progress
  fi

  chmod 600 "$swapfile"
  mkswap "$swapfile"
  swapon "$swapfile"

  if ! grep -qE '^\s*/swapfile\s+' /etc/fstab; then
    printf '%s\n' '/swapfile none swap sw 0 0' >> /etc/fstab
  fi

  log "Swap enabled:"
  swapon --show
  free -h || true
}

############################################
# 2) User + SSH key login (NO sshd_config changes)
############################################

create_user_with_ssh_key_no_hardening() {
  local username pubkey
  read -r -p "Enter new username to create: " username
  [[ -n "${username:-}" ]] || die "Username cannot be empty."

  if id "$username" >/dev/null 2>&1; then
    warn "User $username already exists. Will configure SSH key."
  else
    useradd -m -s /bin/bash "$username"
    if getent group sudo >/dev/null 2>&1; then
      usermod -aG sudo "$username"
    else
      warn "Group 'sudo' not found. User created without sudo group membership."
    fi
    log "User created: $username"
  fi

  echo "Paste SSH public key (single line, e.g. ssh-ed25519 AAAA... comment):"
  read -r pubkey
  [[ -n "${pubkey:-}" ]] || die "Public key cannot be empty."

  local ssh_dir="/home/${username}/.ssh"
  mkdir -p "$ssh_dir"
  chmod 700 "$ssh_dir"
  printf '%s\n' "$pubkey" > "${ssh_dir}/authorized_keys"
  chmod 600 "${ssh_dir}/authorized_keys"
  chown -R "${username}:${username}" "$ssh_dir"

  log "SSH key configured for user: $username"

  echo
  echo "NOTE: This script does NOT change /etc/ssh/sshd_config."
  echo "Suggestion (manual): after you verify key login works, consider hardening SSH."
  echo "Test from your local machine:"
  echo "  ssh ${username}@<server_ip>"
}

############################################
# 3) Docker official install
############################################

install_docker_official() {
  apt_install_if_missing "ca-certificates curl" || die "Need curl/ca-certificates for Docker install."
  apt-get update -y

  log "Installing Docker using official convenience script (get.docker.com)"
  curl -fsSL https://get.docker.com | sh

  systemctl enable --now docker 2>/dev/null || true

  local docker_user
  local default_user=""
  default_user="$(default_target_user || true)"
  read -r -p "Which user to add into docker group? (blank = ${default_user:-<must specify>}): " docker_user
  docker_user="${docker_user:-$default_user}"
  [[ -n "${docker_user:-}" ]] || die "No default user detected. Please enter a non-root user to add to docker group."
  [[ "${docker_user}" != "root" ]] || die "Refusing to target root. Please enter a non-root user."

  if ! id "$docker_user" >/dev/null 2>&1; then
    warn "User not found: $docker_user (skip usermod)"
    return
  fi

  groupadd -f docker
  usermod -aG docker "$docker_user"
  log "Added $docker_user to docker group. Re-login required."
  docker --version || true
}

############################################
# 4) NVM latest 3 versions (choose) - per-user
############################################

install_nvm_choose_version() {
  apt_install_if_missing "curl ca-certificates python3" || die "Need curl/python3 for nvm version selection."

  local target_user
  local default_user=""
  default_user="$(default_target_user || true)"
  read -r -p "Install nvm for which user? (blank = ${default_user:-<must specify>}): " target_user
  target_user="${target_user:-$default_user}"
  [[ -n "${target_user:-}" ]] || die "No default user detected. Please enter a non-root user for nvm install."
  [[ "${target_user}" != "root" ]] || die "Refusing to install nvm for root by default. Please enter a non-root user."
  id "$target_user" >/dev/null 2>&1 || die "User not found: $target_user"

  log "Fetching latest 3 nvm tags from GitHub..."
  local tags_json
  tags_json="$(curl -fsSL "https://api.github.com/repos/nvm-sh/nvm/tags?per_page=3")"

  mapfile -t versions < <(python3 - <<'PY' "$tags_json"
import json, sys
data = json.loads(sys.argv[1])
for item in data[:3]:
    print(item["name"])
PY
)

  (( ${#versions[@]} > 0 )) || die "Failed to fetch nvm versions."

  echo "Select one nvm version to install:"
  local i
  for i in "${!versions[@]}"; do
    printf "  %d) %s\n" $((i+1)) "${versions[$i]}"
  done

  local choice
  read -r -p "Enter choice [1-${#versions[@]}] (default 1): " choice
  choice="${choice:-1}"
  [[ "$choice" =~ ^[0-9]+$ ]] || die "Invalid choice."
  (( choice >= 1 && choice <= ${#versions[@]} )) || die "Choice out of range."

  local ver="${versions[$((choice-1))]}"
  log "Installing nvm ${ver} for user ${target_user}"

  run_as_user "$target_user" "curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/${ver}/install.sh | bash"

  echo
  echo "After install (as ${target_user}):"
  echo "  source ~/.nvm/nvm.sh"
  echo "  nvm --version"
}

############################################
# 5) Miniconda
############################################

miniconda_url() {
  local arch
  arch="$(uname -m)"
  case "$arch" in
    x86_64) echo "https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-x86_64.sh" ;;
    aarch64|arm64) echo "https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-aarch64.sh" ;;
    *) die "Unsupported arch for Miniconda: $arch" ;;
  esac
}

install_miniconda() {
  apt_install_if_missing "curl ca-certificates" || die "Need curl for Miniconda download."

  local url tmp
  url="$(miniconda_url)"
  tmp="/tmp/miniconda.sh"

  log "Downloading Miniconda: $url"
  curl -fsSL "$url" -o "$tmp"
  chmod +x "$tmp"

  echo "Install mode:"
  echo "  1) Per-user (recommended) -> \$HOME/miniconda3"
  echo "  2) System-wide -> /opt/miniconda3"
  local mode
  read -r -p "Choose [1/2] (default 1): " mode
  mode="${mode:-1}"

  if [[ "$mode" == "2" ]]; then
    mkdir -p /opt
    bash -c "'$tmp' -b -p /opt/miniconda3"
    log "Miniconda installed to /opt/miniconda3"
    echo "Add to PATH (system-wide):"
    echo "  echo 'export PATH=/opt/miniconda3/bin:\$PATH' > /etc/profile.d/miniconda.sh"
  else
    local target_user
    local default_user=""
    default_user="$(default_target_user || true)"
    read -r -p "Install for which user? (blank = ${default_user:-<must specify>}): " target_user
    target_user="${target_user:-$default_user}"
    [[ -n "${target_user:-}" ]] || die "No default user detected. Please enter a non-root user for Miniconda install."
    [[ "${target_user}" != "root" ]] || die "Refusing to install Miniconda for root by default. Please enter a non-root user."
    id "$target_user" >/dev/null 2>&1 || die "User not found: $target_user"

    run_as_user "$target_user" "bash '$tmp' -b -p \"\$HOME/miniconda3\""
    log "Miniconda installed to /home/${target_user}/miniconda3"
    echo "Add to PATH (for that user):"
    echo "  echo 'export PATH=\$HOME/miniconda3/bin:\$PATH' >> ~/.bashrc"
  fi
}

############################################
# 6) Golang (latest stable)
############################################

go_arch() {
  local arch
  arch="$(uname -m)"
  case "$arch" in
    x86_64) echo "amd64" ;;
    aarch64|arm64) echo "arm64" ;;
    *) die "Unsupported arch for Go: $arch" ;;
  esac
}

install_golang() {
  apt_install_if_missing "curl ca-certificates" || die "Need curl for Go download."

  local ver arch url tmp
  arch="$(go_arch)"
  ver="$(curl -fsSL https://go.dev/VERSION?m=text | head -n1)"
  [[ -n "$ver" ]] || die "Failed to detect latest Go version."

  url="https://go.dev/dl/${ver}.linux-${arch}.tar.gz"
  tmp="/tmp/go.tgz"

  log "Downloading Go: $url"
  curl -fsSL "$url" -o "$tmp"

  log "Installing Go to /usr/local/go"
  rm -rf /usr/local/go
  tar -C /usr/local -xzf "$tmp"

  cat >/etc/profile.d/golang.sh <<'EOF'
export PATH=/usr/local/go/bin:$PATH
EOF

  log "Go installed:"
  /usr/local/go/bin/go version || true
}

############################################
# 7) Rust (rustup) - per-user
############################################

install_rust() {
  apt_install_if_missing "curl ca-certificates" || die "Need curl for rustup install."

  local target_user
  local default_user=""
  default_user="$(default_target_user || true)"
  read -r -p "Install Rust for which user? (blank = ${default_user:-<must specify>}): " target_user
  target_user="${target_user:-$default_user}"
  [[ -n "${target_user:-}" ]] || die "No default user detected. Please enter a non-root user for Rust install."
  [[ "${target_user}" != "root" ]] || die "Refusing to install Rust for root by default. Please enter a non-root user."
  id "$target_user" >/dev/null 2>&1 || die "User not found: $target_user"

  log "Installing rustup for user ${target_user}"
  run_as_user "$target_user" "curl -fsSL https://sh.rustup.rs | sh -s -- -y"

  echo "After install (as ${target_user}):"
  echo "  source ~/.cargo/env"
  echo "  rustc --version"
}

main() {
  require_root
  print_ip_info

  if confirm "1) Add swap (RAM<=8GB only; size=RAM*1; cap 8GB; checks disk space)?"; then
    add_swap_if_needed
  fi

  if confirm "2) Create a normal user and enable SSH key login (NO sshd_config changes)?"; then
    create_user_with_ssh_key_no_hardening
  fi

  if confirm "3) Install Docker using official get.docker.com script?"; then
    install_docker_official
  fi

  if confirm "4) Install nvm (choose from latest 3 versions)?"; then
    install_nvm_choose_version
  fi

  if confirm "5) Install Miniconda?"; then
    install_miniconda
  fi

  if confirm "6) Install Golang (latest stable) system-wide?"; then
    install_golang
  fi

  if confirm "7) Install Rust (rustup) for a user?"; then
    install_rust
  fi

  log "All selected operations finished."
}

main "$@"
