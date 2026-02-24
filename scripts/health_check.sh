#!/usr/bin/env bash
set -euo pipefail

# --- Load thresholds ---
CONFIG_FILE="${CONFIG_FILE:-config/thresholds.conf}"
if [[ ! -f "$CONFIG_FILE" ]]; then
  echo "Config file not found: $CONFIG_FILE"
  exit 1
fi

# shellcheck disable=SC1090
source "$CONFIG_FILE"

LOG_DIR="${LOG_DIR:-logs}"
mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/health_$(date +%F).log"

timestamp() { date "+%Y-%m-%d %H:%M:%S"; }

log() {
  echo "$(timestamp) | $*" | tee -a "$LOG_FILE"
}

# --- Metrics ---
CPU_LOAD_1M=$(awk '{print $1}' /proc/loadavg)
CPU_CORES=$(nproc)
CPU_LOAD_PCT=$(awk -v l="$CPU_LOAD_1M" -v c="$CPU_CORES" 'BEGIN { printf "%.0f", (l/c)*100 }')

MEM_USED_PCT=$(free | awk '/Mem:/ { printf "%.0f", ($3/$2)*100 }')
DISK_USED_PCT=$(df -P / | awk 'NR==2 { gsub("%","",$5); print $5 }')

# --- Services check (optional) ---
SERVICE_STATUS="SKIPPED"
if [[ -n "${CHECK_SERVICE:-}" ]]; then
  if systemctl is-active --quiet "$CHECK_SERVICE"; then
    SERVICE_STATUS="ACTIVE"
  else
    SERVICE_STATUS="INACTIVE"
  fi
fi

log "CPU load: ${CPU_LOAD_1M} (cores: ${CPU_CORES}) approx ${CPU_LOAD_PCT}%"
log "Memory used: ${MEM_USED_PCT}%"
log "Disk used (/): ${DISK_USED_PCT}%"
log "Service (${CHECK_SERVICE:-none}): ${SERVICE_STATUS}"

# --- Threshold checks ---
ALERTS=0

if (( CPU_LOAD_PCT > CPU_LOAD_THRESHOLD )); then
  log "ALERT: CPU load percentage ${CPU_LOAD_PCT}% > threshold ${CPU_LOAD_THRESHOLD}%"
  ALERTS=$((ALERTS+1))
fi

if (( MEM_USED_PCT > MEM_THRESHOLD )); then
  log "ALERT: Memory ${MEM_USED_PCT}% > threshold ${MEM_THRESHOLD}%"
  ALERTS=$((ALERTS+1))
fi

if (( DISK_USED_PCT > DISK_THRESHOLD )); then
  log "ALERT: Disk ${DISK_USED_PCT}% > threshold ${DISK_THRESHOLD}%"
  ALERTS=$((ALERTS+1))
fi

if [[ "$SERVICE_STATUS" == "INACTIVE" ]]; then
  log "ALERT: Service ${CHECK_SERVICE} is not running"
  ALERTS=$((ALERTS+1))
fi

if (( ALERTS == 0 )); then
  log "STATUS: OK ✅"
else
  log "STATUS: Issues detected ❗ (${ALERTS} alert(s))"
fi
