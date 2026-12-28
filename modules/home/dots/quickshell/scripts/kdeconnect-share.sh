#!/usr/bin/env bash
# Fast file sharing from PC to the first paired & reachable KDE Connect phone.
# Usage:
#   kdeconnect-share.sh [file1 file2 ...]  -> sends files immediately
#   kdeconnect-share.sh                    -> opens a zenity file picker
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

LOCK_FILE="/tmp/arzon-kdeconnect-share.lock"
if command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK_FILE"
  flock -n 9 || exit 0
fi

notify() {
  local urgency="${1:-low}" title="$2" body="$3"
  notify-send -u "$urgency" -h boolean:transient:true -a "Phone Share" "$title" "$body" 2>/dev/null || true
}

# Read Silent Transfers & Phone Share Backend preferences (kdeconnect | taildrop)
SILENT_TRANSFER=true
SHARE_BACKEND="kdeconnect"
TAILDROP_PEER=""
PREFS_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/arzon/qs-prefs.json"
if [ -r "$PREFS_FILE" ] && command -v jq >/dev/null 2>&1; then
  IFS=$'\x1f' read -r pref_val pref_backend pref_peer < <(
    jq -r '[
      (if has("kdeSilentTransfer") then (.kdeSilentTransfer | tostring) else "true" end),
      (.phoneShareBackend // "kdeconnect"),
      (.taildropDefaultPeer // "")
    ] | join("\u001f")' "$PREFS_FILE" 2>/dev/null || true
  )
  [ "${pref_val:-true}" = "false" ] && SILENT_TRANSFER=false
  [ "${pref_backend:-kdeconnect}" = "taildrop" ] && SHARE_BACKEND="taildrop"
  TAILDROP_PEER="${pref_peer:-}"
fi

if [ "$SHARE_BACKEND" = "taildrop" ]; then
  if ! command -v tailscale >/dev/null 2>&1; then
    notify low "Taildrop" "tailscale CLI is not installed."
    exit 1
  fi

  target_peer="$TAILDROP_PEER"
  if [ -z "$target_peer" ] && command -v jq >/dev/null 2>&1; then
    target_peer="$(timeout 2.5 tailscale status --json 2>/dev/null | jq -r '
      [ (.Peer // {}) | to_entries[].value | select(.Online == true) ]
      | .[0]
      | ((.DNSName // "" | sub("\\.$"; "") | split(".")[0]) | select(length > 0))
        // (.HostName | select(. != "" and . != "device-of-shared-to-user"))
        // (.TailscaleIPs[0] // "")
    ' 2>/dev/null || true)"
  fi

  if [ -z "$target_peer" ]; then
    notify normal "Taildrop" "No online Tailscale peer found."
    exit 1
  fi

  files=()
  if [ "$#" -gt 0 ]; then
    for arg in "$@"; do
      [ -e "$arg" ] && files+=("$arg")
    done
  else
    if ! command -v zenity >/dev/null 2>&1; then
      notify low "Taildrop" "zenity file picker is not installed."
      exit 1
    fi
    selected="$(zenity --file-selection --multiple --separator=$'\n' --title="Taildrop to ${target_peer}" 2>/dev/null || true)"
    [ -z "$selected" ] && exit 0
    while IFS= read -r line; do
      [ -n "$line" ] && [ -e "$line" ] && files+=("$line")
    done <<< "$selected"
  fi

  if [ "${#files[@]}" -eq 0 ]; then
    notify low "Taildrop" "No valid files selected to send."
    exit 0
  fi

  if timeout 60 tailscale file cp -- "${files[@]}" "${target_peer}:" </dev/null >/dev/null 2>&1; then
    if [ "${#files[@]}" -eq 1 ]; then
      notify low "Sent via Taildrop" "1 file → ${target_peer}"
    else
      notify low "Sent via Taildrop" "${#files[@]} files → ${target_peer}"
    fi
    exit 0
  else
    notify critical "Taildrop" "Failed to send files to ${target_peer}."
    exit 1
  fi
fi

if ! command -v kdeconnect-cli >/dev/null 2>&1; then
  notify low "KDE Connect" "kdeconnect-cli is not installed yet. Run nixos-rebuild switch first."
  exit 1
fi

# Ensure kdeconnectd is running before querying paired devices
if ! pgrep -x kdeconnectd >/dev/null 2>&1; then
  for kcd in \
    "$(command -v kdeconnectd 2>/dev/null || true)" \
    /run/current-system/sw/libexec/kdeconnectd \
    "/etc/profiles/per-user/$USER/libexec/kdeconnectd"; do
    if [ -n "$kcd" ] && [ -x "$kcd" ]; then
      setsid -f "$kcd" </dev/null >/dev/null 2>&1 8>&- 9>&-
      sleep 0.6
      break
    fi
  done
fi

dev_id=""
dev_name=""
dev_line="$(timeout 3 kdeconnect-cli -a --id-name-only 2>/dev/null | head -n 1 || true)"
if [ -n "$dev_line" ]; then
  IFS=' ' read -r dev_id dev_name <<< "$dev_line"
fi
[ -z "$dev_name" ] && dev_name="Phone"

if [ -z "$dev_id" ]; then
  notify normal "KDE Connect" "No paired and reachable phone found on the local network."
  exit 1
fi

files=()
if [ "$#" -gt 0 ]; then
  for arg in "$@"; do
    [ -e "$arg" ] && files+=("$arg")
  done
else
  if ! command -v zenity >/dev/null 2>&1; then
    notify low "KDE Connect" "Zenity file picker is not installed yet. Run nixos-rebuild switch first."
    exit 1
  fi
  selected="$(zenity --file-selection --multiple --separator=$'\n' --title="Send to ${dev_name} (KDE Connect)" 2>/dev/null || true)"
  [ -z "$selected" ] && exit 0
  while IFS= read -r line; do
    [ -n "$line" ] && [ -e "$line" ] && files+=("$line")
  done <<< "$selected"
fi

if [ "${#files[@]}" -eq 0 ]; then
  notify low "KDE Connect" "No valid files selected to send."
  exit 0
fi

sent=0
failed=0
last_base=""
for f in "${files[@]}"; do
  if timeout 15 kdeconnect-cli -d "$dev_id" --share "$f" </dev/null >/dev/null 2>&1; then
    sent=$((sent + 1))
    last_base="$(basename "$f")"
  else
    failed=$((failed + 1))
  fi
done

if [ "$sent" -eq 1 ] && [ "$failed" -eq 0 ]; then
  if [ "$SILENT_TRANSFER" = true ]; then
    notify low "Sent to ${dev_name}" "1 file sent"
  else
    notify low "Sent to ${dev_name}" "${last_base}"
  fi
elif [ "$sent" -gt 1 ] && [ "$failed" -eq 0 ]; then
  notify low "Sent to ${dev_name}" "${sent} files sent"
elif [ "$sent" -gt 0 ]; then
  notify normal "Partially sent to ${dev_name}" "${sent} sent, ${failed} failed"
else
  notify critical "Phone Share" "Failed to send files to ${dev_name}."
  exit 1
fi
