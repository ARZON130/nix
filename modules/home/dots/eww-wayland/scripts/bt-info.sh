#!/usr/bin/env bash
# Wayland-optimized BlueZ poller for Arzon Eww Control Center & Hub.
# - Returns cached JSON in < 3 ms when neither arzon-control nor arzon-settings is open.
# - Uses a fast summary path on arzon-control's "home" page (skips per-device info loops).
# - Runs full device metadata + battery query only on the "bt" subpage or Hub hardware tab,
#   building the JSON array in a single jq pass.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

OPEN_WIN_FILE="/tmp/arzon-open-win"
CONTROL_PAGE_FILE="/tmp/arzon-control-page"
CACHE_FILE="/tmp/arzon-wl-cache-bt.json"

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

if ! command -v bluetoothctl >/dev/null 2>&1; then
  emit_cached '{"available":false,"powered":false,"scanning":false,"connected_count":0,"active_name":"Unavailable","devices":[]}'
  exit 0
fi

show_out="$(timeout 1.5 bluetoothctl show 2>/dev/null || true)"
if [ -z "$show_out" ]; then
  emit_cached '{"available":false,"powered":false,"scanning":false,"connected_count":0,"active_name":"No adapter","devices":[]}'
  exit 0
fi

powered=false
scanning=false
case "$show_out" in *"Powered: yes"*) powered=true ;; esac
case "$show_out" in *"Discovering: yes"*) scanning=true ;; esac

if [ "$powered" != true ]; then
  emit_cached '{"available":true,"powered":false,"scanning":false,"connected_count":0,"active_name":"Off","devices":[]}'
  exit 0
fi

# Determine whether full per-device list is currently visible
control_page="home"
[ -r "$CONTROL_PAGE_FILE" ] && IFS= read -r control_page < "$CONTROL_PAGE_FILE"

need_devices=false
if [ "$open_win" = "arzon-settings" ] || [ "$control_page" = "bt" ]; then
  need_devices=true
fi

conn_raw="$(timeout 1.5 bluetoothctl devices Connected 2>/dev/null || true)"

# Fast path for Control Center home tile (avoids up to 8 bluetoothctl info forks)
if [ "$need_devices" != true ]; then
  connected_count=0
  active_name=""
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    connected_count=$((connected_count + 1))
    if [ -z "$active_name" ]; then
      active_name="${line#Device * }"
    fi
  done <<< "$conn_raw"

  if [ -z "$active_name" ]; then
    [ "$scanning" = true ] && active_name="Scanning..." || active_name="On"
  fi

  prev_devices="[]"
  if [ -s "$CACHE_FILE" ]; then
    prev_devices="$(jq -c '.devices // []' "$CACHE_FILE" 2>/dev/null || echo '[]')"
  fi

  out="$(jq -cn \
    --argjson powered "$powered" \
    --argjson scanning "$scanning" \
    --argjson connected_count "$connected_count" \
    --arg active_name "${active_name:0:22}" \
    --argjson devices "$prev_devices" \
    '{available:true, powered:$powered, scanning:$scanning, connected_count:$connected_count, active_name:$active_name, devices:$devices}')"
  emit_cached "$out"
  exit 0
fi

# Full device list path (Bluetooth subpage or Hub)
paired_raw="$(timeout 1.5 bluetoothctl devices Paired 2>/dev/null || true)"
all_raw=""
[ "$scanning" = true ] && all_raw="$(timeout 1.5 bluetoothctl devices 2>/dev/null || true)"

declare -A seen_mac is_conn is_paired
mac_list=()

while IFS= read -r line; do
  [ -z "$line" ] && continue
  read -r _ mac _ <<< "$line"
  [ -z "$mac" ] && continue
  is_conn["$mac"]=1
  if [ -z "${seen_mac[$mac]+x}" ]; then
    seen_mac["$mac"]=1
    mac_list+=("$mac")
  fi
done <<< "$conn_raw"

while IFS= read -r line; do
  [ -z "$line" ] && continue
  read -r _ mac _ <<< "$line"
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
    read -r _ mac name <<< "$line"
    [ -z "$mac" ] && continue
    if [ -z "$name" ] || [[ "$name" =~ ^([0-9A-Fa-f]{2}[-:]){5}[0-9A-Fa-f]{2}$ ]]; then
      continue
    fi
    if [ -z "${seen_mac[$mac]+x}" ]; then
      seen_mac["$mac"]=1
      mac_list+=("$mac")
    fi
  done <<< "$all_raw"
fi

# Collect up to 8 devices and build the JSON array in a single jq invocation
connected_count=0
active_name=""
tsv_rows=""
count=0

for mac in "${mac_list[@]}"; do
  [ "$count" -ge 8 ] && break
  info="$(timeout 1 bluetoothctl info "$mac" 2>/dev/null || true)"
  name=""
  batt=""
  icon_raw=""
  while IFS= read -r iline; do
    case "$iline" in
      *"Alias: "*)  [ -z "$name" ] && name="${iline#*Alias: }" ;;
      *"Name: "*)   [ -z "$name" ] && name="${iline#*Name: }" ;;
      *"Icon: "*)   [ -z "$icon_raw" ] && icon_raw="${iline#*Icon: }" ;;
      *"Battery Percentage:"*)
        if [[ "$iline" =~ \(([0-9]+)\) ]]; then
          batt="${BASH_REMATCH[1]}%"
        fi
        ;;
    esac
  done <<< "$info"
  [ -z "$name" ] && name="$mac"

  conn=false
  paired=false
  [ "${is_conn[$mac]:-0}" = "1" ] && conn=true
  [ "${is_paired[$mac]:-0}" = "1" ] && paired=true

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
    [ -n "$batt" ] && status_txt="Connected · ${batt}" || status_txt="Connected"
  elif [ "$paired" = true ]; then
    status_txt="Saved"
  fi

  # Strip tabs/newlines before packing TSV row
  clean_name="${name:0:24}"
  clean_name="${clean_name//$'\t'/ }"
  tsv_rows+="${mac}"$'\t'"${clean_name}"$'\t'"${glyph}"$'\t'"${conn}"$'\t'"${paired}"$'\t'"${batt}"$'\t'"${status_txt}"$'\n'
  count=$((count + 1))
done

if [ -z "$active_name" ]; then
  [ "$scanning" = true ] && active_name="Scanning..." || active_name="On"
fi

devices_json="[]"
if [ -n "$tsv_rows" ]; then
  devices_json="$(printf '%s' "$tsv_rows" | jq -Rsc '
    split("\n") | map(select(length > 0) | split("\t") | {
      mac: .[0],
      name: .[1],
      glyph: .[2],
      connected: (.[3] == "true"),
      paired: (.[4] == "true"),
      battery: .[5],
      status: .[6]
    })
  ' 2>/dev/null || echo '[]')"
fi

out="$(jq -cn \
  --argjson powered "$powered" \
  --argjson scanning "$scanning" \
  --argjson connected_count "$connected_count" \
  --arg active_name "${active_name:0:22}" \
  --argjson devices "$devices_json" \
  '{available:true, powered:$powered, scanning:$scanning, connected_count:$connected_count, active_name:$active_name, devices:$devices}')"

emit_cached "$out"
