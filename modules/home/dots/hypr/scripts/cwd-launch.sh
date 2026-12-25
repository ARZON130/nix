#!/usr/bin/env bash
# Launch Alacritty or Nautilus inheriting the current working directory (CWD)
# of the focused terminal window (via /proc/<pid>/task/*/children, zero pgrep forks).
# Usage:
#   cwd-launch.sh terminal   -> opens Alacritty in active CWD (fallback $HOME)
#   cwd-launch.sh files      -> opens Nautilus in active CWD (fallback $HOME)
#   cwd-launch.sh print      -> prints resolved CWD to stdout
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

mode="${1:-terminal}"

newest_child() {
  local parent_pid="$1"
  local best=""
  local children_file child
  for children_file in /proc/"$parent_pid"/task/*/children; do
    [ -r "$children_file" ] || continue
    read -ra children < "$children_file" || true
    for child in "${children[@]}"; do
      if [ -n "$child" ] && [ "$child" -gt "${best:-0}" ] 2>/dev/null; then
        best="$child"
      fi
    done
  done
  printf '%s' "$best"
}

has_pty() {
  local pid="$1" stat rest _state _ppid _pgrp _sess tty_nr
  [ -r "/proc/$pid/stat" ] || return 1
  IFS= read -r stat < "/proc/$pid/stat" 2>/dev/null || return 1
  rest="${stat##*) }"
  read -r _state _ppid _pgrp _sess tty_nr _ <<< "$rest"
  [ "${tty_nr:-0}" -ne 0 ] 2>/dev/null
}

resolve_active_cwd() {
  local win_pid="" cur_pid="" next_pid="" candidate="" exe="" depth=0

  if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    win_pid="$(timeout 1.2 hyprctl activewindow -j 2>/dev/null | jq -r '.pid // empty' 2>/dev/null || true)"
  fi

  if [ -n "$win_pid" ] && [ -d "/proc/$win_pid" ]; then
    exe="$(readlink -f "/proc/$win_pid/exe" 2>/dev/null || true)"
    case "$exe" in
      */alacritty|*/kitty|*/foot|*/wezterm-gui|*/ghostty|*/rio)
        cur_pid="$win_pid"
        while [ "$depth" -lt 6 ]; do
          next_pid="$(newest_child "$cur_pid")"
          [ -n "$next_pid" ] || break
          if has_pty "$next_pid"; then
            cur_pid="$next_pid"
            local c_cwd
            c_cwd="$(readlink -f "/proc/$cur_pid/cwd" 2>/dev/null || true)"
            [ -d "$c_cwd" ] && candidate="$c_cwd"
          else
            break
          fi
          depth=$((depth + 1))
        done
        ;;
      *)
        # Generic fallback for any terminal emulator: check if direct child leads a PTY session
        next_pid="$(newest_child "$win_pid")"
        if [ -n "$next_pid" ] && has_pty "$next_pid"; then
          local c_cwd
          c_cwd="$(readlink -f "/proc/$next_pid/cwd" 2>/dev/null || true)"
          [ -d "$c_cwd" ] && candidate="$c_cwd"
        fi
        ;;
    esac
  fi

  if [ -n "$candidate" ] && [ -d "$candidate" ]; then
    printf '%s' "$candidate"
  else
    printf '%s' "$HOME"
  fi
}

spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1
  else
    nohup "$@" </dev/null >/dev/null 2>&1 &
  fi
}

target_dir="$(resolve_active_cwd)"

case "$mode" in
  print)
    printf '%s\n' "$target_dir"
    ;;
  files|nautilus)
    spawn_detached nautilus "$target_dir"
    ;;
  terminal|alacritty|*)
    spawn_detached alacritty --working-directory "$target_dir"
    ;;
esac
