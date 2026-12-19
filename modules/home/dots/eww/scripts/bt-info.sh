#!/usr/bin/env bash
# Queries BlueZ via bluetoothctl and outputs structured JSON for Eww Bluetooth panels.
# Returns cached state immediately when neither arzon-control nor arzon-settings is open.
set -u

OPEN_WIN_FILE="/tmp/arzon-open-win"
CACHE_FILE="/tmp/arzon-cache-bt.json"

open_win=""
[ -r "$OPEN_WIN_FILE" ] && IFS= read -r open_win < "$OPEN_WIN_FILE"
case "$open_win" in
  arzon-control|arzon-settings) ;;
  *)
    if [ -s "$CACHE_FILE" ]; then
      cat "$CACHE_FILE"
      exit 0
    fi
    ;;
esac

emit_cached() {
  local payload="$1"
  printf '%s\n' "$payload" > "${CACHE_FILE}.tmp.$$" && mv -f "${CACHE_FILE}.tmp.$$" "$CACHE_FILE"
  printf '%s\n' "$payload"
}

# === Adapter Detection ===
if ! command -v bluetoothctl >/dev/null 2>&1; then
  emit_cached '{"available":false,"powered":false,"scanning":false,"connected_count":0,"active_name":"Unavailable","devices":[]}'
  exit 0
fi

show_out="$(timeout 2 bluetoothctl show 2>/dev/null || true)"
if [ -z "$show_out" ]; then
  emit_cached '{"available":false,"powered":false,"scanning":false,"connected_count":0,"active_name":"No adapter","devices":[]}'
  exit 0
fi

powered=false
scanning=false
printf '%s\n' "$show_out" | grep -q "Powered: yes" && powered=true
printf '%s\n' "$show_out" | grep -q "Discovering: yes" && scanning=true

if [ "$powered" != true ]; then
  emit_cached '{"available":true,"powered":false,"scanning":false,"connected_count":0,"active_name":"Off","devices":[]}'
  exit 0
fi

# === Collect Connected, Paired & Discovered Devices ===
paired_raw="$(timeout 2 bluetoothctl devices Paired 2>/dev/null || true)"
conn_raw="$(timeout 2 bluetoothctl devices Connected 2>/dev/null || true)"
all_raw=""
if [ "$scanning" = true ]; then
  all_raw="$(timeout 2 bluetoothctl devices 2>/dev/null || true)"
fi

declare -A seen_mac
declare -A is_conn
declare -A is_paired
mac_list=()

while IFS= read -r line; do
  [ -z "$line" ] && continue
  mac="$(printf '%s' "$line" | awk '{print $2}')"
  [ -z "$mac" ] && continue
  is_conn["$mac"]=1
  if [ -z "${seen_mac[$mac]+x}" ]; then
    seen_mac["$mac"]=1
    mac_list+=("$mac")
  fi
done <<< "$conn_raw"

while IFS= read -r line; do
  [ -z "$line" ] && continue
  mac="$(printf '%s' "$line" | awk '{print $2}')"
  [ -z "$mac" ] && continue
  is_paired["$mac"]=1
  if [ -z "${seen_mac[$mac]+x}" ]; then
    seen_mac["$mac"]=1
    mac_list+=("$mac")
  fi
done <<< "$paired_raw"

if [ "$scanning" = true ]; then
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    mac="$(printf '%s' "$line" | awk '{print $2}')"
    name="$(printf '%s' "$line" | cut -d' ' -f3-)"
    [ -z "$mac" ] && continue
    # Skip unnamed MAC-like devices during active discovery
    if [ -z "$name" ] || printf '%s' "$name" | grep -Eq '^([0-9A-Fa-f]{2}[-:]){5}[0-9A-Fa-f]{2}$'; then
      continue
    fi
    if [ -z "${seen_mac[$mac]+x}" ]; then
      seen_mac["$mac"]=1
      mac_list+=("$mac")
    fi
  done <<< "$all_raw"
fi

# === Build Device Payload ===
connected_count=0
active_name=""
devices_json="[]"
count=0

for mac in "${mac_list[@]}"; do
  [ "$count" -ge 8 ] && break
  info="$(timeout 1 bluetoothctl info "$mac" 2>/dev/null || true)"
  name="$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*Alias:[[:space:]]*//p' | head -n 1)"
  [ -z "$name" ] && name="$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*Name:[[:space:]]*//p' | head -n 1)"
  [ -z "$name" ] && name="$mac"

  conn=false
  paired=false
  [ "${is_conn[$mac]:-0}" = "1" ] && conn=true
  [ "${is_paired[$mac]:-0}" = "1" ] && paired=true

  batt="$(printf '%s\n' "$info" | sed -n 's/.*Battery Percentage:.*(\([0-9]\+\)).*/\1%/p' | head -n 1)"
  icon_raw="$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*Icon:[[:space:]]*//p' | head -n 1)"
  glyph="󰂯"
  case "$icon_raw" in
    audio-headset*|audio-headphones*) glyph="󰋋" ;;
    audio-card*) glyph="󰓃" ;;
    input-gaming*) glyph="󰊗" ;;
    input-keyboard*) glyph="󰌌" ;;
    input-mouse*) glyph="󰍽" ;;
    phone*) glyph="󰏲" ;;
  esac

  status_txt="Available"
  if [ "$conn" = true ]; then
    connected_count=$((connected_count + 1))
    [ -z "$active_name" ] && active_name="$name"
    if [ -n "$batt" ]; then
      status_txt="Connected · ${batt}"
    else
      status_txt="Connected"
    fi
  elif [ "$paired" = true ]; then
    status_txt="Saved"
  fi

  devices_json="$(jq -cn \
    --argjson arr "$devices_json" \
    --arg mac "$mac" \
    --arg name "${name:0:24}" \
    --arg glyph "$glyph" \
    --argjson connected "$conn" \
    --argjson paired "$paired" \
    --arg battery "$batt" \
    --arg status "$status_txt" \
    '$arr + [{mac:$mac, name:$name, glyph:$glyph, connected:$connected, paired:$paired, battery:$battery, status:$status}]')"
  count=$((count + 1))
done

# === Summary & Output ===
if [ -z "$active_name" ]; then
  if [ "$scanning" = true ]; then
    active_name="Scanning..."
  else
    active_name="On"
  fi
fi

out="$(jq -cn \
  --argjson powered "$powered" \
  --argjson scanning "$scanning" \
  --argjson connected_count "$connected_count" \
  --arg active_name "${active_name:0:22}" \
  --argjson devices "$devices_json" \
  '{available:true, powered:$powered, scanning:$scanning, connected_count:$connected_count, active_name:$active_name, devices:$devices}')"

emit_cached "$out"
