#!/bin/bash

TIME_VAL=$(date +"%H:%M:%S")
HOST_VAL=$(hostname -s)

MAIL_FLAG=""
if [ -n "$MAIL" ] && [ -f "$MAIL" ]; then
  MAIL_COUNT=$(grep -c '^From:' "$MAIL" 2> /dev/null)
  [ "${MAIL_COUNT:-0}" -gt 0 ] && MAIL_FLAG="*"
fi

if [ "$(uname)" = "Darwin" ]; then
  PAGE_SIZE=$(pagesize)
  VM_STATE=$(vm_stat)
  # Active + Wired pages
  ACTIVE=$(echo "$VM_STATE" | awk '/Pages active/ {print $3}' | tr -d '.')
  WIRED=$(echo "$VM_STATE" | awk '/Pages wired down/ {print $4}' | tr -d '.')
  NUMFMT_BIN=$(command -v numfmt || command -v gnumfmt || echo "cat")
  MAIN_MEMORY=$(awk -v a="$ACTIVE" -v w="$WIRED" -v p="$PAGE_SIZE" 'BEGIN { print (a+w)*p }' | "$NUMFMT_BIN" --to=iec)

  SWAP_USED=$(sysctl -n vm.swapusage | awk '{print $6}')
  MEM_VAL="mem:${MAIN_MEMORY}  swp:${SWAP_USED}"

  CPU_VAL=$(top -l 1 -n 0 | awk '/CPU usage/ { printf("cpu:%d/%d/%d", $3, $5, $7) }')
  DISK_FREE=$(df -h / | awk 'NR==2 {print $4}')
  DISK_VAL="disk:${DISK_FREE}"
else
  MAIN_MEMORY=$(awk '/MemAvailable/ { print $2*1024 }' /proc/meminfo | numfmt --to=iec)
  SWAP_MEMORY=$(awk '/SwapFree/ { print $2*1024 }' /proc/meminfo | numfmt --to=iec)
  MEM_VAL="mem:${MAIN_MEMORY}  swp:${SWAP_MEMORY}"

  # Instant CPU load average (1m/5m/15m) without 1-second sleep
  CPU_VAL=$(awk '{ printf("load:%s/%s/%s", $1, $2, $3) }' /proc/loadavg)
  DISK_FREE=$(df -h / | awk 'NR==2 {print $4}')
  DISK_VAL="disk:${DISK_FREE}"
fi

echo "│  ${DISK_VAL}  │  ${MEM_VAL}  │  ${CPU_VAL}  │  ${TIME_VAL}  │  ${HOST_VAL}${MAIL_FLAG}  "
