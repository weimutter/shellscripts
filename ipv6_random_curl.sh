#!/usr/bin/env bash
set -euo pipefail

PROG=$(basename "$0")

usage() {
    cat <<'USAGE'
Usage: $PROG --prefix PREFIX --url URL [options]

Required:
  -p, --prefix PREFIX   IPv6 /64 prefix (e.g. 2001:db8:1234:abcd or 2001:db8:1234:abcd::/64)
  -u, --url URL         Target URL to request

Options:
  -i, --iface IFACE     Network interface (auto-detects IPv6 default route)
  -t, --interval SEC    Interval between requests (default: 60)
  -c, --count N         Number of requests (default: 1)
      --loop            Run forever (ignores --count)
      --connect-timeout SEC  Curl connect timeout (default: 5)
      --max-time SEC         Curl total timeout (default: 15)
      --header VALUE    Extra HTTP header (repeatable)
      --user-agent UA   Custom user-agent string
      --keep            Keep assigned IPv6 addresses (no cleanup)
      --dry-run         Print actions without executing
      --log FILE        Append logs to file
  -h, --help            Show this help message

Examples:
  $PROG -p 2001:db8:1234:abcd::/64 -u https://example.com --count 10 --interval 30
  $PROG -p 2001:db8:1234:abcd -u https://example.com --loop --iface eth0
  # Cron (every 5 minutes, single request)
  */5 * * * * /data/shellscripts/ipv6_random_curl.sh -p 2001:db8:1234:abcd -u https://example.com --count 1
USAGE
}

log() {
    local message="$*"
    local ts
    ts=$(date '+%Y-%m-%d %H:%M:%S')
    if [[ -n "$LOG_FILE" ]]; then
        echo "[$ts] $message" >> "$LOG_FILE"
    else
        echo "[$ts] $message"
    fi
}

die() {
    echo "ERROR: $*" >&2
    exit 1
}

require_value() {
    local opt="$1"
    local val="${2:-}"
    if [[ -z "$val" ]]; then
        die "Missing value for $opt"
    fi
}

PREFIX=""
URL=""
IFACE=""
INTERVAL=60
COUNT=1
LOOP=0
CONNECT_TIMEOUT=5
MAX_TIME=15
KEEP_ADDR=0
DRY_RUN=0
LOG_FILE=""
USER_AGENT=""
HEADERS=()
CURRENT_ADDR=""

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -p|--prefix)
                require_value "$1" "${2:-}"
                PREFIX="$2"
                shift 2
                ;;
            -u|--url)
                require_value "$1" "${2:-}"
                URL="$2"
                shift 2
                ;;
            -i|--iface)
                require_value "$1" "${2:-}"
                IFACE="$2"
                shift 2
                ;;
            -t|--interval)
                require_value "$1" "${2:-}"
                INTERVAL="$2"
                shift 2
                ;;
            -c|--count)
                require_value "$1" "${2:-}"
                COUNT="$2"
                shift 2
                ;;
            --loop)
                LOOP=1
                shift
                ;;
            --connect-timeout)
                require_value "$1" "${2:-}"
                CONNECT_TIMEOUT="$2"
                shift 2
                ;;
            --max-time)
                require_value "$1" "${2:-}"
                MAX_TIME="$2"
                shift 2
                ;;
            --header)
                require_value "$1" "${2:-}"
                HEADERS+=("$2")
                shift 2
                ;;
            --user-agent)
                require_value "$1" "${2:-}"
                USER_AGENT="$2"
                shift 2
                ;;
            --keep)
                KEEP_ADDR=1
                shift
                ;;
            --dry-run)
                DRY_RUN=1
                shift
                ;;
            --log)
                require_value "$1" "${2:-}"
                LOG_FILE="$2"
                shift 2
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                die "Unknown option: $1"
                ;;
        esac
    done
}

normalize_prefix() {
    local input="$1"
    input="${input%/64}"
    if [[ "$input" == *"::"* ]]; then
        input="${input%%::}"
    fi
    input="${input%:}"
    if [[ ! "$input" =~ ^([0-9a-fA-F]{1,4}:){3}[0-9a-fA-F]{1,4}$ ]]; then
        die "Prefix must be 4 hextets (first /64), e.g. 2001:db8:1234:abcd or 2001:db8:1234:abcd::/64"
    fi
    echo "${input,,}"
}

pick_iface() {
    if [[ -n "$IFACE" ]]; then
        return 0
    fi
    IFACE=$(ip -6 route show default 2>/dev/null | awk 'NR==1{print $5}')
    if [[ -z "$IFACE" ]]; then
        die "Unable to detect IPv6 default interface. Use --iface."
    fi
}

random_host() {
    local rand_hex
    rand_hex=$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')
    if [[ ${#rand_hex} -ne 16 ]]; then
        die "Failed to generate random host bits"
    fi
    echo "${rand_hex:0:4}:${rand_hex:4:4}:${rand_hex:8:4}:${rand_hex:12:4}"
}

cleanup_addr() {
    if [[ $KEEP_ADDR -eq 1 ]]; then
        return 0
    fi
    if [[ -n "$CURRENT_ADDR" ]]; then
        ip -6 addr del "$CURRENT_ADDR/64" dev "$IFACE" 2>/dev/null || true
        CURRENT_ADDR=""
    fi
}

main() {
    parse_args "$@"

    if [[ -z "$PREFIX" || -z "$URL" ]]; then
        usage
        exit 1
    fi
    if [[ $EUID -ne 0 ]]; then
        die "Run as root to add/remove IPv6 addresses"
    fi
    if ! command -v ip >/dev/null 2>&1; then
        die "Missing required command: ip"
    fi
    if ! command -v curl >/dev/null 2>&1; then
        die "Missing required command: curl"
    fi
    if ! command -v od >/dev/null 2>&1; then
        die "Missing required command: od"
    fi

    if [[ ! "$INTERVAL" =~ ^[0-9]+$ || ! "$COUNT" =~ ^[0-9]+$ ]]; then
        die "--interval and --count must be positive integers"
    fi
    if [[ $INTERVAL -lt 1 ]]; then
        die "--interval must be >= 1"
    fi

    if [[ $LOOP -eq 1 ]]; then
        COUNT=0
    fi

    PREFIX=$(normalize_prefix "$PREFIX")
    pick_iface

    if ! ip -6 addr show dev "$IFACE" | grep -qi "$PREFIX"; then
        log "Warning: prefix $PREFIX not found on $IFACE; ensure the /64 is routed to this interface"
    fi

    trap cleanup_addr EXIT

    local remaining=$COUNT
    while :; do
        local host
        host=$(random_host)
        local addr="${PREFIX}:${host}"
        CURRENT_ADDR="$addr"

        if [[ $DRY_RUN -eq 1 ]]; then
            log "DRY RUN: ip -6 addr add $addr/64 dev $IFACE"
            log "DRY RUN: curl -6 --interface $addr $URL"
        else
            if ! ip -6 addr add "$addr/64" dev "$IFACE" preferred_lft 300 valid_lft 600 2>/dev/null; then
                ip -6 addr replace "$addr/64" dev "$IFACE" preferred_lft 300 valid_lft 600
            fi

            local curl_args=("-6" "--interface" "$addr" "--connect-timeout" "$CONNECT_TIMEOUT" "--max-time" "$MAX_TIME")
            for header in "${HEADERS[@]}"; do
                curl_args+=("-H" "$header")
            done
            if [[ -n "$USER_AGENT" ]]; then
                curl_args+=("-A" "$USER_AGENT")
            fi
            curl_args+=("$URL")

            set +e
            curl "${curl_args[@]}"
            local curl_status=$?
            set -e

            if [[ $curl_status -ne 0 ]]; then
                log "curl failed (exit $curl_status) for $addr"
            else
                log "curl ok via $addr"
            fi
        fi

        cleanup_addr

        if [[ $COUNT -ne 0 ]]; then
            remaining=$((remaining - 1))
            if [[ $remaining -le 0 ]]; then
                break
            fi
        fi

        sleep "$INTERVAL"
    done
}

main "$@"
