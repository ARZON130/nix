#!/usr/bin/env bash
# Dedicated Quickshell controller for Huion Kamvas 13 (HDMI-A-1) + DP-2 (1920x1080@179.96)
# and Drawing Mode (stylus mapping, orientation, display layout & DND).
# Never launches or reloads legacy bar/panel daemons when running under Quickshell.
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
DDC_BUS_CACHE="/tmp/arzon-wl-ddc-buses.cache"
CONTROL_CACHE_FILE="/tmp/arzon-wl-cache-control.json"
DRAWING_MODE_FILE="/tmp/arzon-drawing-mode"
HUION_STATE_FILE="$STATE_DIR/huion-enabled"
HUION_MAPPED_FILE="$STATE_DIR/huion-mapped"
HUION_TABLET_OUT_FILE="$STATE_DIR/huion-tablet-output"
HUION_DISPLAY_MODE_FILE="$STATE_DIR/huion-display-mode"
HUION_ROTATION_FILE="$STATE_DIR/huion-rotation"

DP_SPEC="DP-2,1920x1080@179.96,0x0,1"
HDMI_EXTEND_SPEC="HDMI-A-1,1920x1080@60,auto-right,1"
HDMI_MIRROR_SPEC="HDMI-A-1,1920x1080@60,auto,1,mirror,DP-2"
HDMI_ONLY_SPEC="HDMI-A-1,1920x1080@60,0x0,1"

mkdir -p "$STATE_DIR"

spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1
  else
    nohup "$@" </dev/null >/dev/null 2>&1 &
  fi
}

notify_low() {
  local app="$1" title="$2" body="$3"
  command -v notify-send >/dev/null 2>&1 && \
    spawn_detached timeout 2 notify-send -u low -a "$app" "$title" "$body"
}

invalidate_caches() {
  rm -f "$DDC_BUS_CACHE" "$CONTROL_CACHE_FILE"
}

detect_huion_tablet_name() {
  local name=""
  name="$(timeout 1.5 hyprctl -j devices 2>/dev/null | jq -r '
    (.tablets // []) | map(.name // empty) |
    map(select(test("huion|kamvas|gs1331|stylus|pen"; "i")))[0] //
    (.tablets // [])[0].name // empty
  ' 2>/dev/null || true)"
  [ -n "$name" ] && printf '%s' "$name" || printf 'huion-huion-tablet_gs1331-pen'
}

apply_tablet_output() {
  local out="$1"
  local dev
  dev="$(detect_huion_tablet_name)"
  timeout 1.5 hyprctl --batch "keyword input:tablet:output ${out};keyword device[${dev}]:output ${out}" </dev/null >/dev/null 2>&1
}

apply_tablet_rotation() {
  local deg="$1" trans=0 lh="false" dev
  if [ "$deg" = "180" ]; then
    trans=2
    lh="true"
  fi
  dev="$(detect_huion_tablet_name)"
  timeout 1.5 hyprctl --batch "\
    keyword input:tablet:transform ${trans};\
    keyword input:tablet:left_handed ${lh};\
    keyword device[${dev}]:transform ${trans};\
    keyword device[${dev}]:left_handed ${lh}" </dev/null >/dev/null 2>&1
}

map_huion_to_hdmi() {
  apply_tablet_output "HDMI-A-1"
}

get_hdmi_state() {
  timeout 1.5 hyprctl -j monitors all 2>/dev/null | jq -r '
    map(select(.name == "HDMI-A-1"))[0] |
    if . == null then "missing"
    elif .disabled == true then "disabled"
    else "active" end
  ' 2>/dev/null || printf 'missing'
}

case "${1:-}" in
  huion-toggle)
    hdmi_state="$(get_hdmi_state)"
    if [ "$hdmi_state" = "active" ]; then
      timeout 2 hyprctl keyword monitor "$DP_SPEC" </dev/null >/dev/null 2>&1 || true
      sleep 0.06
      timeout 2 hyprctl keyword monitor "HDMI-A-1,disable" </dev/null >/dev/null 2>&1 || true
      apply_tablet_output "DP-2" || true
      printf 'disabled\n' > "$HUION_STATE_FILE"
      printf 'single\n' > "$HUION_DISPLAY_MODE_FILE"
      printf 'DP-2\n' > "$HUION_TABLET_OUT_FILE"
      printf 'false\n' > "$HUION_MAPPED_FILE"
      rm -f "$DRAWING_MODE_FILE"
      invalidate_caches
      notify_low "Huion Mode" "Huion Mode" "HDMI-A-1 disabled · Stylus moved to DP-2"
    elif [ "$hdmi_state" = "disabled" ]; then
      timeout 2 hyprctl --batch "keyword monitor ${DP_SPEC};keyword monitor ${HDMI_EXTEND_SPEC}" </dev/null >/dev/null 2>&1 || true
      printf 'active\n' > "$HUION_STATE_FILE"
      printf 'extend\n' > "$HUION_DISPLAY_MODE_FILE"
      invalidate_caches
      sleep 0.25
      if map_huion_to_hdmi; then
        printf 'true\n' > "$HUION_MAPPED_FILE"
        printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
      fi
      notify_low "Huion Mode" "Huion Mode" "HDMI-A-1 active · Kamvas 13 mapped to HDMI-A-1"
    else
      notify_low "Huion Mode" "Huion Mode" "HDMI-A-1 cable disconnected"
    fi
    ;;

  huion-map)
    if timeout 1.5 hyprctl -j monitors 2>/dev/null | jq -e 'any(.[]; .name == "HDMI-A-1" and (.disabled | not))' >/dev/null 2>&1; then
      if map_huion_to_hdmi; then
        printf 'true\n' > "$HUION_MAPPED_FILE"
        printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
        invalidate_caches
        notify_low "Huion Mode" "Huion Mode" "Tablet input mapped exclusively to HDMI-A-1"
      else
        notify_low "Huion Mode" "Huion Mode" "Failed to map tablet to HDMI-A-1"
      fi
    else
      notify_low "Huion Mode" "Huion Mode" "Enable HDMI-A-1 display first"
    fi
    ;;

  huion-toggle-output)
    cur_out="$(timeout 1.5 hyprctl -j getoption input:tablet:output 2>/dev/null | jq -r '.str // ""' 2>/dev/null || true)"
    if [ "$cur_out" = "HDMI-A-1" ]; then
      if timeout 1.5 hyprctl -j monitors 2>/dev/null | jq -e 'any(.[]; .name == "DP-2" and (.disabled | not))' >/dev/null 2>&1; then
        next_out="DP-2"
      else
        next_out="HDMI-A-1"
        notify_low "Huion Stylus" "DP-2 Inactive" "Keeping stylus mapped to HDMI-A-1"
      fi
    else
      if timeout 1.5 hyprctl -j monitors 2>/dev/null | jq -e 'any(.[]; .name == "HDMI-A-1" and (.disabled | not))' >/dev/null 2>&1; then
        next_out="HDMI-A-1"
      else
        next_out="DP-2"
        notify_low "Huion Stylus" "HDMI-A-1 Inactive" "Keeping stylus mapped to DP-2"
      fi
    fi
    apply_tablet_output "$next_out" || true
    printf '%s\n' "$next_out" > "$HUION_TABLET_OUT_FILE"
    [ "$next_out" = "HDMI-A-1" ] && printf 'true\n' > "$HUION_MAPPED_FILE" || printf 'false\n' > "$HUION_MAPPED_FILE"
    invalidate_caches
    if command -v notify-send >/dev/null 2>&1; then
      spawn_detached timeout 2 notify-send -u low -t 2000 -a "Huion Stylus" \
        -h "string:x-dunst-stack-tag:arzon-stylus" \
        -h "boolean:transient:true" \
        "Stylus Mapped" "Active output: ${next_out}"
    fi
    ;;

  huion-rotation)
    req="${2:-toggle}"
    if [ "$req" = "toggle" ]; then
      cur_rot="0"
      [ -r "$HUION_ROTATION_FILE" ] && IFS= read -r cur_rot < "$HUION_ROTATION_FILE" || cur_rot="0"
      [ "$cur_rot" = "180" ] && req="0" || req="180"
    fi
    case "$req" in 180) deg="180" ;; *) deg="0" ;; esac
    apply_tablet_rotation "$deg" || true
    printf '%s\n' "$deg" > "$HUION_ROTATION_FILE"
    invalidate_caches
    if [ "$deg" = "180" ]; then
      notify_low "Huion Orientation" "Tablet Rotated 180°" "Left-handed mode active"
    else
      notify_low "Huion Orientation" "Tablet Orientation 0°" "Normal right-handed mode active"
    fi
    ;;

  drawing-mode-toggle)
    if [ ! -f "$DRAWING_MODE_FILE" ]; then
      hdmi_state="$(get_hdmi_state)"
      if [ "$hdmi_state" = "missing" ]; then
        notify_low "Drawing Mode" "Drawing Mode" "HDMI-A-1 cable disconnected"
        invalidate_caches
        exit 0
      fi
      prev_dnd="false"
      command -v dunstctl >/dev/null 2>&1 && [ "$(timeout 1.5 dunstctl is-paused 2>/dev/null || echo false)" = "true" ] && prev_dnd="true"
      prev_tablet="$(timeout 1.5 hyprctl -j getoption input:tablet:output 2>/dev/null | jq -r '.str // ""' 2>/dev/null || true)"
      {
        printf 'prev_hdmi=%s\n' "$hdmi_state"
        printf 'prev_dnd=%s\n' "$prev_dnd"
        printf 'prev_tablet=%s\n' "$prev_tablet"
      } > "$DRAWING_MODE_FILE"

      if [ "$hdmi_state" = "disabled" ]; then
        timeout 2 hyprctl --batch "keyword monitor ${DP_SPEC};keyword monitor ${HDMI_EXTEND_SPEC}" </dev/null >/dev/null 2>&1 || true
        printf 'active\n' > "$HUION_STATE_FILE"
        printf 'extend\n' > "$HUION_DISPLAY_MODE_FILE"
        sleep 0.25
      fi
      if map_huion_to_hdmi; then
        printf 'true\n' > "$HUION_MAPPED_FILE"
        printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
      fi
      invalidate_caches
      notify_low "Drawing Mode" "Drawing Mode Active" "HDMI-A-1 enabled · Stylus locked · DND on"
      sleep 0.12
      command -v dunstctl >/dev/null 2>&1 && timeout 1.5 dunstctl set-paused true </dev/null >/dev/null 2>&1 || true
    else
      prev_hdmi="active"
      prev_dnd="false"
      prev_tablet=""
      while IFS='=' read -r k v; do
        case "$k" in
          prev_hdmi)   prev_hdmi="$v" ;;
          prev_dnd)    prev_dnd="$v" ;;
          prev_tablet) prev_tablet="$v" ;;
        esac
      done < "$DRAWING_MODE_FILE"
      rm -f "$DRAWING_MODE_FILE"

      if [ "$prev_dnd" != "true" ] && command -v dunstctl >/dev/null 2>&1; then
        timeout 1.5 dunstctl set-paused false </dev/null >/dev/null 2>&1 || true
      fi

      if [ "$prev_hdmi" = "disabled" ]; then
        timeout 2 hyprctl keyword monitor "HDMI-A-1,disable" </dev/null >/dev/null 2>&1 || true
        printf 'disabled\n' > "$HUION_STATE_FILE"
        printf 'single\n' > "$HUION_DISPLAY_MODE_FILE"
      fi

      restore_tab="${prev_tablet:-DP-2}"
      [ "$restore_tab" = "[[EMPTY]]" ] && restore_tab="DP-2"
      [ "$prev_hdmi" = "disabled" ] && restore_tab="DP-2"
      apply_tablet_output "$restore_tab" || true
      printf '%s\n' "$restore_tab" > "$HUION_TABLET_OUT_FILE"
      [ "$restore_tab" = "HDMI-A-1" ] && printf 'true\n' > "$HUION_MAPPED_FILE" || printf 'false\n' > "$HUION_MAPPED_FILE"
      invalidate_caches
      notify_low "Drawing Mode" "Drawing Mode Off" "Previous display, stylus (${restore_tab}) & DND restored"
    fi
    ;;

  display-mode)
    mode="${2:-extend}"
    case "$mode" in
      mirror)
        timeout 2 hyprctl --batch "keyword monitor ${DP_SPEC};keyword monitor ${HDMI_MIRROR_SPEC}" </dev/null >/dev/null 2>&1 || true
        printf 'active\n' > "$HUION_STATE_FILE"
        printf 'mirror\n' > "$HUION_DISPLAY_MODE_FILE"
        sleep 0.2
        apply_tablet_output "DP-2" || true
        printf 'false\n' > "$HUION_MAPPED_FILE"
        printf 'DP-2\n' > "$HUION_TABLET_OUT_FILE"
        invalidate_caches
        notify_low "Displays" "Mirror Mode" "HDMI-A-1 mirroring DP-2"
        ;;
      huion-only)
        hdmi_exists="$(timeout 1.5 hyprctl -j monitors all 2>/dev/null | jq -r 'any(.[]; .name == "HDMI-A-1")' 2>/dev/null || echo false)"
        if [ "$hdmi_exists" != "true" ]; then
          notify_low "Displays" "Huion Only" "HDMI-A-1 is not connected"
          invalidate_caches
          exit 0
        fi
        timeout 2 hyprctl keyword monitor "$HDMI_ONLY_SPEC" </dev/null >/dev/null 2>&1 || true
        sleep 0.12
        timeout 2 hyprctl keyword monitor "DP-2,disable" </dev/null >/dev/null 2>&1 || true
        printf 'active\n' > "$HUION_STATE_FILE"
        printf 'huion-only\n' > "$HUION_DISPLAY_MODE_FILE"
        sleep 0.2
        if map_huion_to_hdmi; then
          printf 'true\n' > "$HUION_MAPPED_FILE"
          printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
        fi
        invalidate_caches
        notify_low "Displays" "Huion Only" "HDMI-A-1 active · DP-2 disabled"
        ;;
      *)
        timeout 2 hyprctl --batch "keyword monitor ${DP_SPEC};keyword monitor ${HDMI_EXTEND_SPEC}" </dev/null >/dev/null 2>&1 || true
        printf 'active\n' > "$HUION_STATE_FILE"
        printf 'extend\n' > "$HUION_DISPLAY_MODE_FILE"
        sleep 0.2
        if map_huion_to_hdmi; then
          printf 'true\n' > "$HUION_MAPPED_FILE"
          printf 'HDMI-A-1\n' > "$HUION_TABLET_OUT_FILE"
        fi
        invalidate_caches
        notify_low "Displays" "Extended Layout" "DP-2 (left) + HDMI-A-1 (right)"
        ;;
    esac
    ;;
esac
