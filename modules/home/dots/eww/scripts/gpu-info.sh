#!/usr/bin/env bash
# Collects GPU, CPU temperature, memory, and root disk metrics as JSON for Eww.
# Returns cached telemetry immediately when arzon-sys is closed to avoid idle nvidia-smi wakeups.
set -u
export LC_NUMERIC=C

OPEN_WIN_FILE="/tmp/arzon-open-win"
CACHE_FILE="/tmp/arzon-cache-gpu.json"

open_win=""
[ -r "$OPEN_WIN_FILE" ] && IFS= read -r open_win < "$OPEN_WIN_FILE"
if [ "$open_win" != "arzon-sys" ] && [ -s "$CACHE_FILE" ]; then
  cat "$CACHE_FILE"
  exit 0
fi

# === GPU Telemetry (NVIDIA / AMD sysfs) ===
gpu_name="GPU"
gpu_util=0
gpu_temp=0
cpu_temp=0

if command -v nvidia-smi >/dev/null 2>&1; then
  nv_line="$(timeout 2 nvidia-smi --query-gpu=name,utilization.gpu,temperature.gpu --format=csv,noheader,nounits 2>/dev/null | head -n 1 || true)"
  if [ -n "$nv_line" ]; then
    IFS=',' read -r gname gutil gtemp <<< "$nv_line"
    gpu_name="$(printf '%s' "${gname:-NVIDIA}" | sed 's/NVIDIA GeForce //; s/^[[:space:]]*//')"
    gpu_util="$(printf '%s' "${gutil:-0}" | tr -dc '0-9')"
    gpu_temp="$(printf '%s' "${gtemp:-0}" | tr -dc '0-9')"
  fi
fi

if [ "$gpu_name" = "GPU" ]; then
  for card in /sys/class/drm/card[0-9]/device; do
    if [ -f "$card/gpu_busy_percent" ]; then
      gpu_name="AMD Radeon"
      gpu_util="$(tr -dc '0-9' < "$card/gpu_busy_percent" 2>/dev/null || echo 0)"
      for t in "$card"/hwmon/hwmon*/temp1_input; do
        if [ -f "$t" ]; then
          raw="$(tr -dc '0-9' < "$t" 2>/dev/null || echo '')"
          [ -n "$raw" ] && gpu_temp=$((10#$raw / 1000))
          break
        fi
      done
      break
    fi
  done
fi

# === CPU Temperature (hwmon) ===
for hw in /sys/class/hwmon/hwmon*; do
  name="$(cat "$hw/name" 2>/dev/null || echo '')"
  case "$name" in
    k10temp|zenpower|coretemp|cpu_thermal)
      for t in "$hw"/temp1_input "$hw"/temp2_input; do
        if [ -f "$t" ]; then
          raw="$(tr -dc '0-9' < "$t" 2>/dev/null || echo '')"
          if [ -n "$raw" ] && [ "$((10#$raw))" -gt 0 ]; then
            cpu_temp=$((10#$raw / 1000))
            break 2
          fi
        fi
      done
      ;;
  esac
done

# === Memory Usage (/proc/meminfo) ===
ram_pct=0
ram_label="0.0 GiB / 0.0 GiB"
if [ -r /proc/meminfo ]; then
  IFS='|' read -r ram_pct ram_label <<< "$(awk '
    /^MemTotal:/     { total = $2 }
    /^MemAvailable:/ { avail = $2 }
    END {
      if (total > 0) {
        used = total - avail
        if (used < 0) used = 0
        pct = int((used * 100 / total) + 0.5)
        printf "%d|%.1f GiB / %.1f GiB", pct, used / 1048576, total / 1048576
      } else {
        printf "0|0.0 GiB / 0.0 GiB"
      }
    }
  ' /proc/meminfo)"
fi

# === Root Disk Usage (/) ===
disk_pct=0
disk_label="0.0 GiB / 0.0 GiB"
if command -v df >/dev/null 2>&1; then
  IFS='|' read -r disk_pct disk_label <<< "$(timeout 2 df -B1 / 2>/dev/null | awk '
    NR == 2 && $2 > 0 {
      total = $2; used = $3
      pct = int((used * 100 / total) + 0.5)
      printf "%d|%.1f GiB / %.1f GiB", pct, used / 1073741824, total / 1073741824
    }
  ')"
  [ -z "$disk_pct" ] && disk_pct=0
  [ -z "$disk_label" ] && disk_label="0.0 GiB / 0.0 GiB"
fi

# === JSON Output & Cache ===
out="$(jq -cn \
  --arg gname "${gpu_name:-GPU}" \
  --argjson gutil "${gpu_util:-0}" \
  --argjson gtemp "${gpu_temp:-0}" \
  --argjson ctemp "${cpu_temp:-0}" \
  --argjson ram_pct "${ram_pct:-0}" \
  --arg ram_label "$ram_label" \
  --argjson disk_pct "${disk_pct:-0}" \
  --arg disk_label "$disk_label" \
  '{
    gpu_name:$gname,
    gpu_util:$gutil,
    gpu_temp:$gtemp,
    cpu_temp:$ctemp,
    ram_pct:$ram_pct,
    ram_label:$ram_label,
    disk_pct:$disk_pct,
    disk_label:$disk_label
  }')"

printf '%s\n' "$out" > "${CACHE_FILE}.tmp.$$" && mv -f "${CACHE_FILE}.tmp.$$" "$CACHE_FILE"
printf '%s\n' "$out"
