#!/usr/bin/env bash
# Interactive NixOS / Home Manager / Flatpak updater launched from Arzon Settings Hub.
# Modes:
#   apps   -> fast user-space update (nix flake update nixpkgs + nixpkgs-unstable,
#             nh home switch for Vesktop, Deadlock Mod Manager & CLI apps, + flatpak update -y)
#   system -> full update (nix flake update, nh os switch, nh home switch, flatpak update -y)
set -euo pipefail
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

MODE="${1:-apps}"
FLAKE_DIR="${NH_FLAKE:-$HOME/arzon130}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
STATE_FILE="$STATE_DIR/last-update.json"
LOCK_FILE="/tmp/arzon-app-updater.lock"

mkdir -p "$STATE_DIR"

C_RESET=$'\033[0m'
C_BOLD=$'\033[1m'
C_CYAN=$'\033[36m'
C_GREEN=$'\033[32m'
C_YELLOW=$'\033[33m'
C_RED=$'\033[31m'
C_DIM=$'\033[2m'

step()  { printf '\n%s%s==> %s%s\n' "$C_BOLD" "$C_CYAN" "$1" "$C_RESET"; }
ok()    { printf '%s✓ %s%s\n' "$C_GREEN" "$1" "$C_RESET"; }
warn()  { printf '%s! %s%s\n' "$C_YELLOW" "$1" "$C_RESET"; }
err()   { printf '%s✗ %s%s\n' "$C_RED" "$1" "$C_RESET"; }

notify_done() {
  local urg="$1" title="$2" body="$3"
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -u "$urg" -a "Arzon Updater" "$title" "$body" </dev/null >/dev/null 2>&1 || true
  fi
}

write_state_atomic() {
  local status="$1" summary="$2"
  local ts epoch tmp
  ts="$(date '+%Y-%m-%d %H:%M')"
  epoch="$(printf '%(%s)T' -1)"
  tmp="$(mktemp "${STATE_FILE}.tmp.XXXXXX")"
  if command -v jq >/dev/null 2>&1; then
    if jq -cn \
      --arg ts "$ts" \
      --argjson epoch "$epoch" \
      --arg mode "$MODE" \
      --arg status "$status" \
      --arg summary "$summary" \
      '{timestamp:$ts, epoch:$epoch, mode:$mode, status:$status, summary:$summary}' \
      > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
      mv -f "$tmp" "$STATE_FILE"
      return 0
    fi
  else
    printf '{"timestamp":"%s","epoch":%s,"mode":"%s","status":"%s","summary":"%s"}\n' \
      "$ts" "$epoch" "$MODE" "$status" "${summary//\"/\'}" > "$tmp" && mv -f "$tmp" "$STATE_FILE" && return 0
  fi
  rm -f "$tmp"
}

PAUSE_ON_EXIT=true
finish_pause() {
  local rc=$?
  if [ "$PAUSE_ON_EXIT" = true ]; then
    printf '\n'
    if [ "$rc" -eq 0 ]; then
      printf '%sDone. Press Enter to close...%s ' "$C_DIM" "$C_RESET"
    else
      printf '%sExited with status %d. Press Enter to close...%s ' "$C_RED" "$rc" "$C_RESET"
    fi
    read -r _ || true
  fi
}
trap finish_pause EXIT

case "$MODE" in
  apps|system) ;;
  *)
    err "Unknown update mode: $MODE (expected 'apps' or 'system')"
    exit 2
    ;;
esac

if command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK_FILE"
  if ! flock -n 9; then
    warn "Another Arzon Updater session is already running."
    exit 0
  fi
fi

if [ ! -f "$FLAKE_DIR/flake.nix" ]; then
  err "Flake directory not found: $FLAKE_DIR"
  write_state_atomic "error" "Flake directory missing ($FLAKE_DIR)"
  exit 1
fi

printf '%s%s=========================================%s\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
if [ "$MODE" = "apps" ]; then
  printf '%s%s  Arzon Updater · Apps (User + Flatpak)%s\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
else
  printf '%s%s  Arzon Updater · Full System + Apps%s\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
fi
printf '%s%s=========================================%s\n' "$C_BOLD" "$C_CYAN" "$C_RESET"

SUMMARY_PARTS=()
HAD_ERROR=false

run_flatpak_update() {
  if ! command -v flatpak >/dev/null 2>&1; then
    return 0
  fi
  local fp_count=0
  fp_count="$(flatpak list --app --columns=application 2>/dev/null | sed '/^$/d' | wc -l || echo 0)"
  if [ "$fp_count" -gt 0 ]; then
    step "Updating Flatpak apps (${fp_count} installed)"
    if flatpak update -y; then
      ok "Flatpak apps updated (${fp_count})"
      SUMMARY_PARTS+=("Flatpak (${fp_count})")
    else
      err "Flatpak update failed"
      HAD_ERROR=true
    fi
  else
    ok "No Flatpak apps installed (skipped)"
  fi
}

report_user_app_versions() {
  local v_ver="" d_ver=""
  if command -v vesktop >/dev/null 2>&1; then
    v_ver="$(readlink -f "$(command -v vesktop)" 2>/dev/null | sed -n 's|.*/[a-z0-9]\{32\}-vesktop-\([^/]*\)/.*|\1|p' || true)"
  fi
  if command -v deadlock-mod-manager >/dev/null 2>&1; then
    d_ver="$(readlink -f "$(command -v deadlock-mod-manager)" 2>/dev/null | sed -n 's|.*/[a-z0-9]\{32\}-deadlock-mod-manager-\([^/]*\)/.*|\1|p' || true)"
  fi
  [ -n "$v_ver" ] && ok "Vesktop active: ${v_ver}"
  [ -n "$d_ver" ] && ok "Deadlock Mod Manager active: ${d_ver}"
}

if [ "$MODE" = "apps" ]; then
  if ! command -v nix >/dev/null 2>&1 || ! command -v nh >/dev/null 2>&1; then
    err "Required tools 'nix' or 'nh' not found on PATH."
    write_state_atomic "error" "Missing nix or nh"
    exit 1
  fi

  step "Updating flake inputs (nixpkgs + nixpkgs-unstable)"
  if nix flake update nixpkgs nixpkgs-unstable --flake "$FLAKE_DIR"; then
    ok "Flake app inputs updated"
  else
    err "nix flake update failed"
    write_state_atomic "error" "Flake input update failed"
    notify_done normal "Update Failed" "nix flake update failed"
    exit 1
  fi

  step "Switching Home Manager user apps (Vesktop, Deadlock Mod Manager, CLI)"
  if nh home switch "$FLAKE_DIR" -c arzon130; then
    ok "Home Manager apps switched"
    SUMMARY_PARTS+=("Vesktop & Deadlock MM")
  else
    err "nh home switch failed"
    HAD_ERROR=true
  fi

  run_flatpak_update
  report_user_app_versions
else
  if ! command -v nix >/dev/null 2>&1 || ! command -v nh >/dev/null 2>&1; then
    err "Required tools 'nix' or 'nh' not found on PATH."
    write_state_atomic "error" "Missing nix or nh"
    exit 1
  fi

  step "Updating all flake inputs (nixpkgs, unstable, home-manager, kernel)"
  if nix flake update --flake "$FLAKE_DIR"; then
    ok "All flake inputs updated"
  else
    err "nix flake update failed"
    write_state_atomic "error" "Flake update failed"
    notify_done normal "System Update Failed" "nix flake update failed"
    exit 1
  fi

  step "Rebuilding NixOS system (kernel, drivers, system services + Home Manager)"
  if nh os switch "$FLAKE_DIR" -H arzon130; then
    ok "NixOS system switched"
    SUMMARY_PARTS+=("NixOS System")
  else
    err "nh os switch failed"
    HAD_ERROR=true
  fi

  if [ "$HAD_ERROR" = false ]; then
    step "Syncing standalone Home Manager profile"
    if nh home switch "$FLAKE_DIR" -c arzon130; then
      ok "Home Manager profile synced"
      SUMMARY_PARTS+=("Home Manager")
    else
      warn "Standalone nh home switch returned an error (system Home Manager already switched)"
    fi
  fi

  run_flatpak_update
  report_user_app_versions
fi

summary_str="Completed"
if [ "${#SUMMARY_PARTS[@]}" -gt 0 ]; then
  summary_str="${SUMMARY_PARTS[0]}"
  for ((i = 1; i < ${#SUMMARY_PARTS[@]}; i++)); do
    summary_str+=" · ${SUMMARY_PARTS[$i]}"
  done
fi

if [ "$HAD_ERROR" = true ]; then
  write_state_atomic "error" "$summary_str (with errors)"
  notify_done normal "Update Finished With Errors" "$summary_str"
  exit 1
else
  write_state_atomic "ok" "$summary_str"
  ok "All steps completed: ${summary_str}"
  notify_done low "Updates Complete" "$summary_str"
fi
