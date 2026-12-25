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

# Read Silent File Transfers preference (defaults to true for discreet path-free feedback)
SILENT_TRANSFER=true
PREFS_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/arzon/qs-prefs.json"
if [ -r "$PREFS_FILE" ] && command -v jq >/dev/null 2>&1; then
  pref_val="$(jq -r 'if has("kdeSilentTransfer") then (.kdeSilentTransfer | tostring) else "true" end' "$PREFS_FILE" 2>/dev/null || echo true)"
  [ "$pref_val" = "false" ] && SILENT_TRANSFER=false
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

dev_id="$(timeout 3 kdeconnect-cli -a --id-only 2>/dev/null | head -n 1 || true)"
dev_name="$(timeout 3 kdeconnect-cli -a --name-only 2>/dev/null | head -n 1 || true)"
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
