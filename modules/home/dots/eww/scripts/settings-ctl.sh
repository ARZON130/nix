#!/usr/bin/env bash
# Central settings manager for Arzon Hub: persists JSON state under ~/.local/state/arzon,
# decouples Bar Layout (preset) from Color Scheme (color_scheme), generates runtime overrides
# for Eww, Rofi, Polybar, Dunst, Picom, and X11/GTK cursors, and reloads services cleanly.
set -u
export LC_NUMERIC=C
export LC_TIME=en_US.UTF-8
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

# === Paths & Defaults ===
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
SETTINGS_FILE="$STATE_DIR/settings.json"
THEME_SCSS="$STATE_DIR/theme.scss"
ROFI_COLORS="$STATE_DIR/rofi-colors.rasi"
POLYBAR_OVR="$STATE_DIR/polybar-override.ini"
PICOM_OVR="$STATE_DIR/picom-override.conf"
DUNST_THEME="$STATE_DIR/dunst-theme.conf"
DUNST_DROPIN_DIR="$HOME/.config/dunst/dunstrc.d"
BAR_COLORS_ENV="$STATE_DIR/bar-colors.env"
TAB_FILE="$STATE_DIR/settings-tab"
SIDEBAR_FILE="$STATE_DIR/settings-sidebar"
SEQ_PREFIX="/tmp/arzon-settings-seq"
LOCK_FILE="/tmp/arzon-settings.lock"
POLYBAR_LOCK="/tmp/arzon-polybar.lock"
PICOM_LOCK="/tmp/arzon-picom.lock"
EWW_CFG="$HOME/.config/eww"
POLYBAR_CFG="$HOME/.config/polybar/main/config.ini"
THEME_SCSS_CHANGED=false

mkdir -p "$STATE_DIR"

DEFAULTS_JSON='{
  "preset": "minimal",
  "color_scheme": "editorial",
  "ws_style": "dots",
  "show_tray": false,
  "show_cpu": true,
  "show_memory": true,
  "show_disk": true,
  "show_media": true,
  "telemetry_zones": {
    "cpu": "right",
    "memory": "right",
    "disk": "right",
    "media": "center"
  },
  "telemetry_order": ["cpu", "memory", "disk", "media"],
  "media_island": true,
  "font_family": "JetBrainsMono Nerd Font",
  "glass_opacity": 88,
  "border_radius": 12,
  "anim_duration": 140,
  "clock_24h": true,
  "clock_seconds": false,
  "date_format": "dd/mm",
  "cursor_theme": "Bibata-Modern-Classic",
  "cursor_size": 24,
  "use_wallpaper_colors": false,
  "wallpaper_source": "",
  "wallpaper_palette": {}
}'

# === Locking & Atomic File Helpers ===
acquire_lock() {
  if command -v flock >/dev/null 2>&1; then
    exec 9>"$LOCK_FILE"
    flock -w 4 9 || exit 0
  fi
}

acquire_shared_lock() {
  if command -v flock >/dev/null 2>&1; then
    exec 9>"$LOCK_FILE"
    flock -s -w 2 9 || exit 0
  fi
}

write_settings_atomic() {
  local content="$1"
  local tmp
  tmp="$(mktemp "${SETTINGS_FILE}.tmp.XXXXXX")" || return 1
  if printf '%s\n' "$content" | jq -ce 'select(type == "object")' > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    mv -f "$tmp" "$SETTINGS_FILE"
    return 0
  fi
  rm -f "$tmp"
  return 1
}

write_file_atomic() {
  local target="$1"
  local tmp
  tmp="$(mktemp "${target}.tmp.XXXXXX")" || return 1
  if cat > "$tmp" && [ -s "$tmp" ]; then
    mv -f "$tmp" "$target"
    return 0
  fi
  rm -f "$tmp"
  return 1
}

ensure_settings() {
  local merged cur_norm
  if [ -s "$SETTINGS_FILE" ] && jq -e 'type == "object"' "$SETTINGS_FILE" >/dev/null 2>&1; then
    cur_norm="$(jq -c '.' "$SETTINGS_FILE" 2>/dev/null || true)"
    merged="$(jq -cn --argjson def "$DEFAULTS_JSON" --slurpfile cur "$SETTINGS_FILE" '
      ($cur[0] // {}) as $c |
      ($def * $c)
      | if .preset == "editorial" then .preset = "minimal" else . end
      | if ($c.color_scheme == null) then
          .color_scheme = (if ($c.use_wallpaper_colors == true) then "wallpaper" else ($c.preset // "editorial") end)
        else . end
      | if (.telemetry_order | type) != "array" or (.telemetry_order | length) != 4 then
          .telemetry_order = ["cpu", "memory", "disk", "media"]
        else . end
      | .telemetry_zones = {
          cpu: (if (($c.telemetry_zones.cpu // "") | IN("left","center","right")) then $c.telemetry_zones.cpu else "right" end),
          memory: (if (($c.telemetry_zones.memory // "") | IN("left","center","right")) then $c.telemetry_zones.memory else "right" end),
          disk: (if (($c.telemetry_zones.disk // "") | IN("left","center","right")) then $c.telemetry_zones.disk else "right" end),
          media: (if (($c.telemetry_zones.media // "") | IN("left","center","right")) then $c.telemetry_zones.media else "center" end)
        }
    ' 2>/dev/null || true)"
    if [ -n "$merged" ] && [ "$merged" != "$cur_norm" ]; then
      write_settings_atomic "$merged"
    fi
  else
    merged="$(jq -cn --argjson def "$DEFAULTS_JSON" '$def')"
    write_settings_atomic "$merged"
  fi
}

clamp() {
  local val="${1:-}" min="$2" max="$3"
  val="$(printf '%.0f' "$val" 2>/dev/null || echo "$min")"
  case "$val" in
    ''|*[!0-9-]*) val="$min" ;;
  esac
  [ "$val" -lt "$min" ] && val="$min"
  [ "$val" -gt "$max" ] && val="$max"
  printf '%s' "$val"
}

hex_to_rgb_csv() {
  local hex="${1#\#}"
  awk -v h="$hex" 'BEGIN {
    if (length(h) != 6) h = "1a1b26"
    printf "%d, %d, %d", strtonum("0x" substr(h,1,2)), strtonum("0x" substr(h,3,2)), strtonum("0x" substr(h,5,2))
  }'
}

# === State, Bar Layout & Decoupled Color Scheme Loader ===
load_vars() {
  local readonly_mode="${1:-false}"
  if [ "$readonly_mode" != "true" ]; then
    ensure_settings
  fi
  if [ ! -s "$SETTINGS_FILE" ] || ! jq -e 'type == "object"' "$SETTINGS_FILE" >/dev/null 2>&1; then
    ensure_settings
  fi

  PRESET="$(jq -r '.preset // "minimal"' "$SETTINGS_FILE")"
  [ "$PRESET" = "editorial" ] && PRESET="minimal"
  COLOR_SCHEME="$(jq -r '.color_scheme // "editorial"' "$SETTINGS_FILE")"
  WS_STYLE="$(jq -r '.ws_style // "dots"' "$SETTINGS_FILE")"
  SHOW_TRAY="$(jq -r 'if .show_tray == true then true else false end' "$SETTINGS_FILE")"
  SHOW_CPU="$(jq -r 'if .show_cpu == null then true else .show_cpu end' "$SETTINGS_FILE")"
  SHOW_MEM="$(jq -r 'if .show_memory == null then true else .show_memory end' "$SETTINGS_FILE")"
  SHOW_DISK="$(jq -r 'if .show_disk == null then true else .show_disk end' "$SETTINGS_FILE")"
  SHOW_MEDIA="$(jq -r 'if .show_media == null then true else .show_media end' "$SETTINGS_FILE")"
  ZONE_CPU="$(jq -r '.telemetry_zones.cpu // "right"' "$SETTINGS_FILE")"
  ZONE_MEM="$(jq -r '.telemetry_zones.memory // "right"' "$SETTINGS_FILE")"
  ZONE_DISK="$(jq -r '.telemetry_zones.disk // "right"' "$SETTINGS_FILE")"
  ZONE_MEDIA="$(jq -r '.telemetry_zones.media // "center"' "$SETTINGS_FILE")"
  case "$ZONE_CPU" in left|center|right) ;; *) ZONE_CPU="right" ;; esac
  case "$ZONE_MEM" in left|center|right) ;; *) ZONE_MEM="right" ;; esac
  case "$ZONE_DISK" in left|center|right) ;; *) ZONE_DISK="right" ;; esac
  case "$ZONE_MEDIA" in left|center|right) ;; *) ZONE_MEDIA="center" ;; esac
  TELEMETRY_ORDER="$(jq -r '(.telemetry_order // ["cpu","memory","disk","media"]) | join(" ")' "$SETTINGS_FILE")"
  MEDIA_ISLAND="$(jq -r 'if .media_island == null then true else .media_island end' "$SETTINGS_FILE")"
  FONT_FAMILY="$(jq -r '.font_family // "JetBrainsMono Nerd Font"' "$SETTINGS_FILE" | LC_ALL=C tr -cd ' -~')"
  [ -z "$FONT_FAMILY" ] && FONT_FAMILY="JetBrainsMono Nerd Font"
  GLASS_OPACITY="$(clamp "$(jq -r '.glass_opacity // 88' "$SETTINGS_FILE")" 60 100)"
  BORDER_RADIUS="$(clamp "$(jq -r '.border_radius // 12' "$SETTINGS_FILE")" 0 20)"
  ANIM_DURATION="$(clamp "$(jq -r '.anim_duration // 140' "$SETTINGS_FILE")" 60 300)"
  CLOCK_24H="$(jq -r 'if .clock_24h == null then true else .clock_24h end' "$SETTINGS_FILE")"
  CLOCK_SECONDS="$(jq -r 'if .clock_seconds == null then false else .clock_seconds end' "$SETTINGS_FILE")"
  DATE_FORMAT="$(jq -r '.date_format // "dd/mm"' "$SETTINGS_FILE")"
  CURSOR_THEME="$(jq -r '.cursor_theme // "Bibata-Modern-Classic"' "$SETTINGS_FILE" | LC_ALL=C tr -cd 'A-Za-z0-9._-')"
  [ -z "$CURSOR_THEME" ] && CURSOR_THEME="Bibata-Modern-Classic"
  CURSOR_SIZE="$(clamp "$(jq -r '.cursor_size // 24' "$SETTINGS_FILE")" 16 48)"
  USE_WALL="$(jq -r 'if .use_wallpaper_colors == null then false else .use_wallpaper_colors end' "$SETTINGS_FILE")"
  WALL_SRC="$(jq -r '.wallpaper_source // ""' "$SETTINGS_FILE")"

  # --- 1. Bar Layout Geometry (independent of color scheme!) ---
  case "$PRESET" in
    warm)
      BAR_H="30pt"; HUION_H="26pt"; OFFSET_X="15"; OFFSET_Y="8"; BAR_W="100%:-30" ;;
    islands)
      BAR_H="29pt"; HUION_H="25pt"; OFFSET_X="15"; OFFSET_Y="8"; BAR_W="100%:-30" ;;
    hud)
      BAR_H="29pt"; HUION_H="25pt"; OFFSET_X="18"; OFFSET_Y="8"; BAR_W="100%:-36" ;;
    *)
      PRESET="minimal"
      BAR_H="30pt"; HUION_H="26pt"; OFFSET_X="15"; OFFSET_Y="8"; BAR_W="100%:-30" ;;
  esac

  # --- 2. Color Scheme Palette (imported from Colorschemes.js + Arzon classics) ---
  case "$COLOR_SCHEME" in
    gruvbox)
      BG_HEX="282828"; SURF_HEX="3c3836"; SURF_HOV_HEX="504945"; BORDER_BASE="504945"
      FG_HEX="#ebdbb2"; MUTED_HEX="#a89984"; ACCENT_HEX="#fabd2f"; ACCENT_FG="#282828"
      BLUE_HEX="#83a598"; CYAN_HEX="#8ec07c"; GREEN_HEX="#b8bb26"; PURPLE_HEX="#d3869b"; ALERT_HEX="#fb4934"
      ;;
    nord)
      BG_HEX="2e3440"; SURF_HEX="3b4252"; SURF_HOV_HEX="434c5e"; BORDER_BASE="4c566a"
      FG_HEX="#d8dee9"; MUTED_HEX="#9aa5b8"; ACCENT_HEX="#88c0d0"; ACCENT_FG="#2e3440"
      BLUE_HEX="#81a1c1"; CYAN_HEX="#8fbcbb"; GREEN_HEX="#a3be8c"; PURPLE_HEX="#b48ead"; ALERT_HEX="#bf616a"
      ;;
    tokyonight)
      BG_HEX="1a1b26"; SURF_HEX="24283b"; SURF_HOV_HEX="323854"; BORDER_BASE="3b4261"
      FG_HEX="#c0caf5"; MUTED_HEX="#7982a9"; ACCENT_HEX="#7aa2f7"; ACCENT_FG="#1a1b26"
      BLUE_HEX="#7aa2f7"; CYAN_HEX="#7dcfff"; GREEN_HEX="#9ece6a"; PURPLE_HEX="#bb9af7"; ALERT_HEX="#f7768e"
      ;;
    everforest)
      BG_HEX="2d353b"; SURF_HEX="343f44"; SURF_HOV_HEX="414e54"; BORDER_BASE="475258"
      FG_HEX="#d3c6aa"; MUTED_HEX="#9da9a0"; ACCENT_HEX="#a7c080"; ACCENT_FG="#2d353b"
      BLUE_HEX="#7fbbb3"; CYAN_HEX="#83c092"; GREEN_HEX="#a7c080"; PURPLE_HEX="#d699b6"; ALERT_HEX="#e67e80"
      ;;
    catppuccin)
      BG_HEX="1e1e2e"; SURF_HEX="2a2b3d"; SURF_HOV_HEX="36384f"; BORDER_BASE="45475a"
      FG_HEX="#cdd6f4"; MUTED_HEX="#9399b2"; ACCENT_HEX="#89b4fa"; ACCENT_FG="#1e1e2e"
      BLUE_HEX="#89b4fa"; CYAN_HEX="#94e2d5"; GREEN_HEX="#a6e3a1"; PURPLE_HEX="#cba6f7"; ALERT_HEX="#f38ba8"
      ;;
    solarized)
      BG_HEX="002b36"; SURF_HEX="073642"; SURF_HOV_HEX="114654"; BORDER_BASE="586e75"
      FG_HEX="#eee8d5"; MUTED_HEX="#93a1a1"; ACCENT_HEX="#268bd2"; ACCENT_FG="#002b36"
      BLUE_HEX="#268bd2"; CYAN_HEX="#2aa198"; GREEN_HEX="#859900"; PURPLE_HEX="#6c71c4"; ALERT_HEX="#dc322f"
      ;;
    rose-pine)
      BG_HEX="191724"; SURF_HEX="1f1d2e"; SURF_HOV_HEX="2d2a42"; BORDER_BASE="403d52"
      FG_HEX="#e0def4"; MUTED_HEX="#908caa"; ACCENT_HEX="#9ccfd8"; ACCENT_FG="#191724"
      BLUE_HEX="#9ccfd8"; CYAN_HEX="#ebbcba"; GREEN_HEX="#31748f"; PURPLE_HEX="#c4a7e7"; ALERT_HEX="#eb6f92"
      ;;
    monochrome)
      BG_HEX="121212"; SURF_HEX="1c1c1c"; SURF_HOV_HEX="2c2c2c"; BORDER_BASE="444444"
      FG_HEX="#e6e6e6"; MUTED_HEX="#9a9a9a"; ACCENT_HEX="#d8d8d8"; ACCENT_FG="#121212"
      BLUE_HEX="#bdbdbd"; CYAN_HEX="#d0d0d0"; GREEN_HEX="#a8a8a8"; PURPLE_HEX="#c4c4c4"; ALERT_HEX="#e05d5d"
      ;;
    ayu)
      BG_HEX="0b0e14"; SURF_HEX="131721"; SURF_HOV_HEX="1f2533"; BORDER_BASE="272d38"
      FG_HEX="#bfbdb6"; MUTED_HEX="#78828c"; ACCENT_HEX="#e6b450"; ACCENT_FG="#0b0e14"
      BLUE_HEX="#73b8ff"; CYAN_HEX="#95e6cb"; GREEN_HEX="#73d066"; PURPLE_HEX="#dfbfff"; ALERT_HEX="#f07171"
      ;;
    moonfly)
      BG_HEX="080808"; SURF_HEX="181818"; SURF_HOV_HEX="262626"; BORDER_BASE="323437"
      FG_HEX="#bdbdbd"; MUTED_HEX="#949494"; ACCENT_HEX="#80a0ff"; ACCENT_FG="#080808"
      BLUE_HEX="#80a0ff"; CYAN_HEX="#79dac8"; GREEN_HEX="#8cc85f"; PURPLE_HEX="#cf87e8"; ALERT_HEX="#ff5d5d"
      ;;
    warm)
      BG_HEX="1a1614"; SURF_HEX="2a231f"; SURF_HOV_HEX="3c322c"; BORDER_BASE="e0b86c"
      FG_HEX="#e6dfd5"; MUTED_HEX="#b3a695"; ACCENT_HEX="#dfa65a"; ACCENT_FG="#1a1614"
      BLUE_HEX="#7899ab"; CYAN_HEX="#7ab3a8"; GREEN_HEX="#95ab7b"; PURPLE_HEX="#a98dc4"; ALERT_HEX="#d96b52"
      ;;
    islands)
      BG_HEX="0d1017"; SURF_HEX="181d29"; SURF_HOV_HEX="272f40"; BORDER_BASE="94bef0"
      FG_HEX="#e2e8f5"; MUTED_HEX="#919db5"; ACCENT_HEX="#7cb7ff"; ACCENT_FG="#0d1017"
      BLUE_HEX="#7cb7ff"; CYAN_HEX="#6fd4db"; GREEN_HEX="#8fd19a"; PURPLE_HEX="#b89cf0"; ALERT_HEX="#eb6363"
      ;;
    *)
      BG_HEX="0a0a0b"; SURF_HEX="161516"; SURF_HOV_HEX="262424"; BORDER_BASE="d7cfc5"
      FG_HEX="#d7cfc5"; MUTED_HEX="#9b948b"; ACCENT_HEX="#ded6cc"; ACCENT_FG="#0a0a0b"
      BLUE_HEX="#88a9d4"; CYAN_HEX="#8dc4c7"; GREEN_HEX="#98b88a"; PURPLE_HEX="#b39cd0"; ALERT_HEX="#e2342a"
      ;;
  esac

  BG_RGB="$(hex_to_rgb_csv "$BG_HEX")"
  SURF_RGB="$(hex_to_rgb_csv "$SURF_HEX")"
  SURF_HOV_RGB="$(hex_to_rgb_csv "$SURF_HOV_HEX")"
  BORDER_RGB="$(hex_to_rgb_csv "$BORDER_BASE")"
  ACCENT_RGB="$(hex_to_rgb_csv "$ACCENT_HEX")"
  BORDER_HEX="3c${BORDER_BASE}"
  SEP_HEX="44${BORDER_BASE}"
  LAUNCHER_HEX="$ACCENT_HEX"
  PILL_HEX="2c${ACCENT_HEX#\#}"
  FOCUSED_FG="$ACCENT_HEX"
  FOCUSED_BG="#2c${ACCENT_HEX#\#}"
  FOCUSED_UL="$ACCENT_HEX"

  # Overlay dynamic wallpaper palette when enabled or when color_scheme == wallpaper
  if { [ "$USE_WALL" = "true" ] || [ "$COLOR_SCHEME" = "wallpaper" ]; } && jq -e '.wallpaper_palette.bg_hex' "$SETTINGS_FILE" >/dev/null 2>&1; then
    BG_RGB="$(jq -r '.wallpaper_palette.bg_rgb' "$SETTINGS_FILE")"
    BG_HEX="$(jq -r '.wallpaper_palette.bg_hex' "$SETTINGS_FILE")"
    SURF_RGB="$(jq -r '.wallpaper_palette.surf_rgb' "$SETTINGS_FILE")"
    SURF_HOV_RGB="$(jq -r '.wallpaper_palette.surf_hov_rgb' "$SETTINGS_FILE")"
    BORDER_RGB="$(jq -r '.wallpaper_palette.border_rgb' "$SETTINGS_FILE")"
    BORDER_HEX="$(jq -r '.wallpaper_palette.border_hex' "$SETTINGS_FILE")"
    SEP_HEX="$(jq -r '.wallpaper_palette.sep_hex' "$SETTINGS_FILE")"
    FG_HEX="$(jq -r '.wallpaper_palette.fg_hex' "$SETTINGS_FILE")"
    MUTED_HEX="$(jq -r '.wallpaper_palette.muted_hex' "$SETTINGS_FILE")"
    ACCENT_HEX="$(jq -r '.wallpaper_palette.accent_hex' "$SETTINGS_FILE")"
    ACCENT_RGB="$(jq -r '.wallpaper_palette.accent_rgb' "$SETTINGS_FILE")"
    ACCENT_FG="$(jq -r '.wallpaper_palette.accent_fg' "$SETTINGS_FILE")"
    LAUNCHER_HEX="$ACCENT_HEX"
    PILL_HEX="2c${ACCENT_HEX#\#}"
    FOCUSED_FG="$ACCENT_HEX"
    FOCUSED_BG="#2c${ACCENT_HEX#\#}"
    FOCUSED_UL="$ACCENT_HEX"
    BLUE_HEX="$(jq -r '.wallpaper_palette.blue_hex' "$SETTINGS_FILE")"
    CYAN_HEX="$(jq -r '.wallpaper_palette.cyan_hex' "$SETTINGS_FILE")"
    GREEN_HEX="$(jq -r '.wallpaper_palette.green_hex' "$SETTINGS_FILE")"
    PURPLE_HEX="$(jq -r '.wallpaper_palette.purple_hex' "$SETTINGS_FILE")"
    ALERT_HEX="$(jq -r '.wallpaper_palette.alert_hex' "$SETTINGS_FILE")"
  fi

  # Always guarantee high-contrast text (#111111) on light/neutral accents (incl. B&W wallpapers)
  ACCENT_FG="$(awk -v h="${ACCENT_HEX#\#}" 'BEGIN {
    if (length(h) != 6) { print "#111111"; exit }
    r = strtonum("0x" substr(h,1,2)) / 255.0
    g = strtonum("0x" substr(h,3,2)) / 255.0
    b = strtonum("0x" substr(h,5,2)) / 255.0
    lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
    print (lum > 0.36 ? "#111111" : "#f4f1ec")
  }')"
}

list_installed_cursors() {
  local seen="" dir name list="[]"
  for dir in \
    /etc/profiles/per-user/"$USER"/share/icons/*/cursors \
    /run/current-system/sw/share/icons/*/cursors \
    "$HOME"/.icons/*/cursors; do
    [ -d "$dir" ] || continue
    name="$(basename "$(dirname "$dir")")"
    case "$name" in
      *-Right|default|hicolor) continue ;;
    esac
    case " $seen " in
      *" $name "*) continue ;;
    esac
    seen="$seen $name"
    list="$(jq -cn --argjson arr "$list" --arg n "$name" '$arr + [$n]')"
  done
  printf '%s' "$list"
}

emit_settings_json() {
  local readonly_mode="${1:-false}"
  load_vars "$readonly_mode"
  local wall_label="Active theme (${COLOR_SCHEME})"
  if [ "$USE_WALL" = "true" ] || [ "$COLOR_SCHEME" = "wallpaper" ]; then
    if [ -n "$WALL_SRC" ]; then
      wall_label="$(basename "$WALL_SRC")"
    else
      wall_label="Active wallpaper"
    fi
  fi

  local cursors_json
  cursors_json="$(list_installed_cursors)"

  jq -cn \
    --slurpfile cur "$SETTINGS_FILE" \
    --arg accent "$ACCENT_HEX" \
    --arg blue "$BLUE_HEX" \
    --arg cyan "$CYAN_HEX" \
    --arg green "$GREEN_HEX" \
    --arg purple "$PURPLE_HEX" \
    --arg alert "$ALERT_HEX" \
    --arg wall_label "$wall_label" \
    --argjson cursors "$cursors_json" \
    '($cur[0] // {}) as $s |
    {
      cpu: (if (($s.telemetry_zones.cpu // "") | IN("left","center","right")) then $s.telemetry_zones.cpu else "right" end),
      memory: (if (($s.telemetry_zones.memory // "") | IN("left","center","right")) then $s.telemetry_zones.memory else "right" end),
      disk: (if (($s.telemetry_zones.disk // "") | IN("left","center","right")) then $s.telemetry_zones.disk else "right" end),
      media: (if (($s.telemetry_zones.media // "") | IN("left","center","right")) then $s.telemetry_zones.media else "center" end)
    } as $zones |
    ($s.telemetry_order // ["cpu","memory","disk","media"]) as $raw_ord |
    (($raw_ord | map(select(. == "cpu" or . == "memory" or . == "disk" or . == "media"))) + ["cpu","memory","disk","media"] | unique_by(.) |
      reduce ($raw_ord + ["cpu","memory","disk","media"])[] as $x ([]; if (. | index($x)) == null and ($x == "cpu" or $x == "memory" or $x == "disk" or $x == "media") then . + [$x] else . end)) as $keys |
    [
      $keys[] as $k |
      {
        key: $k,
        zone: $zones[$k],
        toggle_key: (if $k == "cpu" then "show_cpu" elif $k == "memory" then "show_memory" elif $k == "disk" then "show_disk" else "show_media" end),
        short: (if $k == "cpu" then "CPU" elif $k == "memory" then "Memory" elif $k == "disk" then "Disk" else "Media" end),
        title: (if $k == "cpu" then "CPU Usage" elif $k == "memory" then "Memory" elif $k == "disk" then "Root Disk (/)" else "MPRIS Media" end),
        subtitle: (if $k == "cpu" then "Tabular CPU percentage" elif $k == "memory" then "Tabular RAM usage" elif $k == "disk" then "Root partition usage" else "Active player controls" end),
        active: (if $k == "cpu" then (if $s.show_cpu == null then true else $s.show_cpu end) elif $k == "memory" then (if $s.show_memory == null then true else $s.show_memory end) elif $k == "disk" then (if $s.show_disk == null then true else $s.show_disk end) else (if $s.show_media == null then true else $s.show_media end) end)
      }
    ] as $titems |
    ($titems | map(select(.active and .zone == "left") | .short) | if length > 0 then join(" · ") else "None" end) as $sum_l |
    ($titems | map(select(.active and .zone == "center") | .short) | if length > 0 then join(" · ") else "None" end) as $sum_c |
    ($titems | map(select(.active and .zone == "right") | .short) | if length > 0 then join(" · ") else "None" end) as $sum_r |
    ($titems | map(select(.active | not) | .short) | if length > 0 then join(" · ") else "None" end) as $sum_h |
    $s + {
      telemetry_zones: $zones,
      telemetry_summary_left: $sum_l,
      telemetry_summary_center: $sum_c,
      telemetry_summary_right: $sum_r,
      telemetry_summary_hidden: $sum_h,
      palette_accent: $accent,
      palette_blue: $blue,
      palette_cyan: $cyan,
      palette_green: $green,
      palette_purple: $purple,
      palette_alert: $alert,
      wallpaper_label: $wall_label,
      telemetry_items: $titems,
      available_cursors: $cursors
    }'
}

push_eww_state() {
  timeout 2 eww -c "$EWW_CFG" update "settings_data=$(emit_settings_json true)" >/dev/null 2>&1 || true
}

# === Config Generators (Rofi, Eww, Polybar, Dunst, Picom, Cursor) ===
generate_rofi_colors() {
  local alpha surf_alpha hover_alpha tile_radius inner_radius
  alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { printf "%.2f", o / 100 }')"
  surf_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v=(o/100)-0.06; if(v<0.58) v=0.58; printf "%.2f", v }')"
  hover_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v=(o/100)+0.06; if(v>0.98) v=0.98; printf "%.2f", v }')"
  tile_radius=$(( BORDER_RADIUS > 2 ? BORDER_RADIUS - 2 : BORDER_RADIUS ))
  inner_radius=$(( BORDER_RADIUS > 4 ? BORDER_RADIUS - 4 : BORDER_RADIUS ))

  write_file_atomic "$ROFI_COLORS" <<EOF
/* Auto-generated by settings-ctl.sh */
* {
    bg: rgba(${BG_RGB}, ${alpha});
    bg-input: rgba(${SURF_RGB}, ${surf_alpha});
    bg-card: rgba(${SURF_RGB}, ${surf_alpha});
    bg-selected: rgba(${SURF_HOV_RGB}, ${hover_alpha});
    border-col: rgba(${BORDER_RGB}, 0.22);
    border-soft: rgba(${BORDER_RGB}, 0.12);
    fg: ${FG_HEX};
    muted: ${MUTED_HEX};
    accent: ${ACCENT_HEX};
    accent-fg: ${ACCENT_FG};
    accent-tint: rgba(${ACCENT_RGB}, 0.18);
    blue: ${BLUE_HEX};
    cyan: ${CYAN_HEX};
    green: ${GREEN_HEX};
    purple: ${PURPLE_HEX};
    alert: ${ALERT_HEX};

    arzon-radius: ${BORDER_RADIUS}px;
    arzon-tile-radius: ${tile_radius}px;
    arzon-inner-radius: ${inner_radius}px;
    arzon-font: "${FONT_FAMILY} Medium 10";
    arzon-font-bold: "${FONT_FAMILY} Bold 11";
}
EOF
}

generate_theme_scss() {
  load_vars
  local alpha surf_alpha hover_alpha tile_radius inner_radius old_hash="" new_hash=""
  [ -f "$THEME_SCSS" ] && old_hash="$(sha256sum "$THEME_SCSS" 2>/dev/null | cut -d' ' -f1)"
  alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { printf "%.2f", o / 100 }')"
  surf_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v=(o/100)-0.08; if(v<0.55) v=0.55; printf "%.2f", v }')"
  hover_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v=(o/100)+0.06; if(v>0.98) v=0.98; printf "%.2f", v }')"
  tile_radius=$(( BORDER_RADIUS > 2 ? BORDER_RADIUS - 2 : BORDER_RADIUS ))
  inner_radius=$(( BORDER_RADIUS > 4 ? BORDER_RADIUS - 4 : BORDER_RADIUS ))

  write_file_atomic "$THEME_SCSS" <<EOF
/* Auto-generated by settings-ctl.sh - 100% ASCII only */
\$arzon-bg: rgba(${BG_RGB}, ${alpha});
\$arzon-surface: rgba(${SURF_RGB}, ${surf_alpha});
\$arzon-surface-hover: rgba(${SURF_HOV_RGB}, ${hover_alpha});
\$arzon-border: rgba(${BORDER_RGB}, 0.16);
\$arzon-border-soft: rgba(${BORDER_RGB}, 0.09);
\$arzon-fg: ${FG_HEX};
\$arzon-muted: ${MUTED_HEX};
\$arzon-accent: ${ACCENT_HEX};
\$arzon-accent-fg: ${ACCENT_FG};
\$arzon-accent-tint: rgba(${ACCENT_RGB}, 0.18);
\$arzon-accent-border: rgba(${ACCENT_RGB}, 0.55);
\$arzon-blue: ${BLUE_HEX};
\$arzon-cyan: ${CYAN_HEX};
\$arzon-green: ${GREEN_HEX};
\$arzon-purple: ${PURPLE_HEX};
\$arzon-alert: ${ALERT_HEX};
\$arzon-font: "${FONT_FAMILY}";
\$arzon-radius: ${BORDER_RADIUS}px;
\$arzon-tile-radius: ${tile_radius}px;
\$arzon-inner-radius: ${inner_radius}px;
EOF
  [ -f "$THEME_SCSS" ] && new_hash="$(sha256sum "$THEME_SCSS" 2>/dev/null | cut -d' ' -f1)"
  if [ "$old_hash" != "$new_hash" ]; then
    THEME_SCSS_CHANGED=true
  else
    THEME_SCSS_CHANGED=false
  fi
  generate_rofi_colors
}

generate_bar_colors_env() {
  load_vars
  write_file_atomic "$BAR_COLORS_ENV" <<EOF
ARZON_FG='${FG_HEX}'
ARZON_MUTED='${MUTED_HEX}'
ARZON_ACCENT='${ACCENT_HEX}'
ARZON_BLUE='${BLUE_HEX}'
ARZON_CYAN='${CYAN_HEX}'
ARZON_GREEN='${GREEN_HEX}'
ARZON_PURPLE='${PURPLE_HEX}'
ARZON_ALERT='${ALERT_HEX}'
ARZON_SEP='#${SEP_HEX}'
ARZON_MEDIA_ISLAND='${MEDIA_ISLAND}'
ARZON_MEDIA_ZONE='${ZONE_MEDIA}'
EOF
}

generate_polybar_override() {
  load_vars
  generate_bar_colors_env

  local hex_alpha bar_bg huion_radius hud_radius
  local left_mods center_mods right_mods sys_right
  local left_static="" center_static="" right_static=""
  local left_media="" center_media="" right_media=""
  local center_static_cnt=0
  local island_left_r="" island_center_m="" island_right_l="" island_right_r=""
  local hud_left_w hud_left_m hud_center_w hud_center_ox hud_center_m hud_right_m
  local center_w center_ox time_fmt date_part full_date tray_suffix=""
  local ws_foc ws_occ ws_emp ws_urg
  local ws_foc_fg ws_foc_bg ws_foc_ul ws_foc_font ws_foc_pad
  local ws_occ_fg ws_occ_font ws_emp_fg ws_emp_font
  local ws_urg_fg ws_urg_ul ws_urg_font ws_pad

  hex_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { printf "%02x", int((o * 255 / 100) + 0.5) }')"
  bar_bg="#${hex_alpha}${BG_HEX}"
  huion_radius=$(( BORDER_RADIUS > 2 ? BORDER_RADIUS - 2 : BORDER_RADIUS ))
  hud_radius=$(( BORDER_RADIUS < 14 ? 15 : BORDER_RADIUS ))

  ws_emp_fg="#70${MUTED_HEX#\#}"

  # Compact proportional workspace styles (10-12pt, zero giant bubble or solid square block)
  case "$WS_STYLE" in
    numbers)
      ws_foc='"%name%"'
      ws_occ='"%name%"'
      ws_emp='"%name%"'
      ws_urg='"%name%"'
      ws_foc_fg="${ACCENT_HEX}"
      ws_foc_bg="#00000000"
      ws_foc_ul="${ACCENT_HEX}"
      ws_foc_font="2"
      ws_foc_pad="2"
      ws_occ_fg="${FG_HEX}"
      ws_occ_font="1"
      ws_emp_font="1"
      ws_urg_fg="${ALERT_HEX}"
      ws_urg_ul="${ALERT_HEX}"
      ws_urg_font="2"
      ws_pad="2"
      ;;
    pill)
      ws_foc='"━━"'
      ws_occ='"•"'
      ws_emp='"·"'
      ws_urg='"━━"'
      ws_foc_fg="${ACCENT_HEX}"
      ws_foc_bg="#00000000"
      ws_foc_ul="#00000000"
      ws_foc_font="3"
      ws_foc_pad="1"
      ws_occ_fg="${FG_HEX}"
      ws_occ_font="3"
      ws_emp_font="3"
      ws_urg_fg="${ALERT_HEX}"
      ws_urg_ul="#00000000"
      ws_urg_font="3"
      ws_pad="1"
      ;;
    *)
      # Clean Dots (default): subtle vertically aligned circles
      ws_foc='"●"'
      ws_occ='"•"'
      ws_emp='"·"'
      ws_urg='"●"'
      ws_foc_fg="${ACCENT_HEX}"
      ws_foc_bg="#00000000"
      ws_foc_ul="#00000000"
      ws_foc_font="3"
      ws_foc_pad="1"
      ws_occ_fg="${FG_HEX}"
      ws_occ_font="3"
      ws_emp_font="3"
      ws_urg_fg="${ALERT_HEX}"
      ws_urg_ul="#00000000"
      ws_urg_font="3"
      ws_pad="1"
      ;;
  esac

  [ "$SHOW_TRAY" = "true" ] && tray_suffix=" tray"

  # Route enabled telemetry modules in user-defined telemetry_order into their Left / Center / Right zone
  local mod
  for mod in $TELEMETRY_ORDER; do
    case "$mod" in
      cpu)
        if [ "$SHOW_CPU" = "true" ]; then
          case "$ZONE_CPU" in
            left)   left_static="${left_static} cpu" ;;
            center) center_static="${center_static} cpu"; center_static_cnt=$((center_static_cnt + 1)) ;;
            *)      right_static="${right_static} cpu" ;;
          esac
        fi
        ;;
      memory)
        if [ "$SHOW_MEM" = "true" ]; then
          case "$ZONE_MEM" in
            left)   left_static="${left_static} memory" ;;
            center) center_static="${center_static} memory"; center_static_cnt=$((center_static_cnt + 1)) ;;
            *)      right_static="${right_static} memory" ;;
          esac
        fi
        ;;
      disk)
        if [ "$SHOW_DISK" = "true" ]; then
          case "$ZONE_DISK" in
            left)   left_static="${left_static} filesystem" ;;
            center) center_static="${center_static} filesystem"; center_static_cnt=$((center_static_cnt + 1)) ;;
            *)      right_static="${right_static} filesystem" ;;
          esac
        fi
        ;;
      media)
        if [ "$SHOW_MEDIA" = "true" ]; then
          case "$ZONE_MEDIA" in
            left)   left_media="media" ;;
            center) center_media="media" ;;
            *)      right_media="media" ;;
          esac
        fi
        ;;
    esac
  done

  left_static="${left_static# }"
  center_static="${center_static# }"
  right_static="${right_static# }"

  # Left zone: [nix-logo] [workspaces] [window-title] (+ Left telemetry)
  left_mods="launcher bspwm xwindow"
  [ -n "$left_static" ] && left_mods="${left_mods} sep ${left_static}"
  [ -n "$left_media" ] && left_mods="${left_mods} ${left_media}"

  island_left_r="${left_static}"
  if [ -n "$left_media" ]; then
    island_left_r="${island_left_r:+${island_left_r} }${left_media}"
  fi
  hud_left_m="${left_mods}"
  if [ -n "$left_static" ] || [ -n "$left_media" ]; then
    hud_left_w="580"
  else
    hud_left_w="430"
  fi

  # Center zone: [clock] (+ Center telemetry)
  center_mods="date"
  [ -n "$center_static" ] && center_mods="${center_mods} sep ${center_static}"
  [ -n "$center_media" ] && center_mods="${center_mods} ${center_media}"
  island_center_m="${center_mods}"
  hud_center_m="${center_mods}"

  center_w=$(( 250 + center_static_cnt * 85 ))
  hud_center_w=$(( 270 + center_static_cnt * 85 ))
  if [ -n "$center_media" ]; then
    center_w=$(( center_w + 190 ))
    hud_center_w=$(( hud_center_w + 190 ))
  fi
  [ "$center_w" -gt 610 ] && center_w=610
  [ "$hud_center_w" -gt 610 ] && hud_center_w=610
  center_ox=$(( (1920 - center_w) / 2 ))
  hud_center_ox=$(( (1920 - hud_center_w) / 2 ))

  # Right zone: (Right telemetry) + [volume] [notifications] [control] [power] (+ tray)
  sys_right="pulseaudio notif control power${tray_suffix}"
  if [ -n "$right_static" ] && [ -n "$right_media" ]; then
    right_mods="${right_media} ${right_static} sep ${sys_right}"
    island_right_l="${right_media} ${right_static}"
  elif [ -n "$right_static" ]; then
    right_mods="${right_static} sep ${sys_right}"
    island_right_l="${right_static}"
  elif [ -n "$right_media" ]; then
    right_mods="${right_media} ${sys_right}"
    island_right_l="${right_media}"
  else
    right_mods="${sys_right}"
    island_right_l=""
  fi
  island_right_r="${sys_right}"
  hud_right_m="${right_mods}"

  if [ "$CLOCK_24H" = "true" ]; then
    if [ "$CLOCK_SECONDS" = "true" ]; then time_fmt="%H:%M:%S"; else time_fmt="%H:%M"; fi
  else
    if [ "$CLOCK_SECONDS" = "true" ]; then time_fmt="%I:%M:%S %p"; else time_fmt="%I:%M %p"; fi
  fi

  case "$DATE_FORMAT" in
    "dd/mm/yy") date_part="%d/%m/%y" ;;
    "ddd")      date_part="%a %d/%m" ;;
    "iso")      date_part="%Y-%m-%d" ;;
    "off")      date_part="" ;;
    *)          date_part="%d/%m" ;;
  esac

  if [ -n "$date_part" ]; then
    full_date="${time_fmt}  |  ${date_part}"
  else
    full_date="${time_fmt}"
  fi

  write_file_atomic "$POLYBAR_OVR" <<EOF
; Auto-generated by settings-ctl.sh
[theme]
bg = ${bar_bg}
bg-pill = #${PILL_HEX}
border = #${BORDER_HEX}
sep = #${SEP_HEX}
fg = ${FG_HEX}
muted = ${MUTED_HEX}
accent = ${ACCENT_HEX}
launcher = ${LAUNCHER_HEX}
focused-fg = ${FOCUSED_FG}
focused-bg = ${FOCUSED_BG}
focused-ul = ${FOCUSED_UL}
blue = ${BLUE_HEX}
cyan = ${CYAN_HEX}
green = ${GREEN_HEX}
purple = ${PURPLE_HEX}
alert = ${ALERT_HEX}

width = ${BAR_W}
height = ${BAR_H}
huion-height = ${HUION_H}
offset-x = ${OFFSET_X}
offset-y = ${OFFSET_Y}
radius = ${BORDER_RADIUS}
huion-radius = ${huion_radius}
hud-radius = ${hud_radius}

center-width = ${center_w}
center-offset-x = ${center_ox}
hud-left-width = ${hud_left_w}
hud-center-width = ${hud_center_w}
hud-center-offset-x = ${hud_center_ox}

font-0 = "${FONT_FAMILY}:style=Medium:size=9.5;2"
font-1 = "${FONT_FAMILY}:style=Bold:size=10;2"
font-2 = "JetBrainsMono Nerd Font:style=Regular:size=11;2"
font-3 = "${FONT_FAMILY}:style=Medium:size=9.5:fontfeatures=tnum;2"
font-4 = "JetBrainsMono Nerd Font Propo:style=Bold:size=13.5;3"
font-5 = "Noto Sans CJK JP:style=Medium:size=9.5;2"

ws-focused = ${ws_foc}
ws-occupied = ${ws_occ}
ws-empty = ${ws_emp}
ws-urgent = ${ws_urg}
ws-focused-fg = ${ws_foc_fg}
ws-focused-bg = ${ws_foc_bg}
ws-focused-ul = ${ws_foc_ul}
ws-focused-font = ${ws_foc_font}
ws-focused-padding = ${ws_foc_pad}
ws-occupied-fg = ${ws_occ_fg}
ws-occupied-font = ${ws_occ_font}
ws-empty-fg = ${ws_emp_fg}
ws-empty-font = ${ws_emp_font}
ws-urgent-fg = ${ws_urg_fg}
ws-urgent-ul = ${ws_urg_ul}
ws-urgent-font = ${ws_urg_font}
ws-padding = ${ws_pad}

modules-left = ${left_mods}
modules-center = ${center_mods}
modules-right = ${right_mods}

island-left-right = ${island_left_r}
island-center-modules = ${island_center_m}
island-right-left = ${island_right_l}
island-right-right = ${island_right_r}

hud-left-modules = ${hud_left_m}
hud-center-modules = ${hud_center_m}
hud-right-modules = ${hud_right_m}

date-format = ${full_date}
cpu-format = %{A1:\$HOME/.config/eww/scripts/popup-toggle.sh arzon-sys cpu:}%{T3}%{F${BLUE_HEX}}%{F-}%{T-} <label>%{A}
memory-format = %{A1:\$HOME/.config/eww/scripts/popup-toggle.sh arzon-sys memory:}%{T3}%{F${GREEN_HEX}}󰍛%{F-}%{T-} <label>%{A}
date-format-full = %{A1:\$HOME/.config/eww/scripts/popup-toggle.sh arzon-cal:}%{T3}%{F${ACCENT_HEX}}󰥔%{F-}%{T-} <label>%{A}
fs-format = %{A1:\$HOME/.config/eww/scripts/popup-toggle.sh arzon-sys disk:}%{A3:alacritty -e yazi "\$HOME" &:}%{T3}%{F${PURPLE_HEX}}󰋊%{F-}%{T-} <label-mounted>%{A}%{A}
EOF
}

generate_dunst_override() {
  load_vars
  local hex_alpha dunst_bg dunst_crit_bg
  hex_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { printf "%02x", int((o * 255 / 100) + 0.5) }')"
  dunst_bg="#${BG_HEX}${hex_alpha}"
  dunst_crit_bg="#${BG_HEX}f2"

  write_file_atomic "$DUNST_THEME" <<EOF
# Auto-generated by settings-ctl.sh
[global]
    font = ${FONT_FAMILY} 9.5
    corner_radius = ${BORDER_RADIUS}
    frame_color = "${ACCENT_HEX}"
    highlight = "${ACCENT_HEX}"
    format = "<span size='85%' foreground='${MUTED_HEX}'>%a</span>\n<b>%s</b>\n%b"

[urgency_low]
    background = "${dunst_bg}"
    foreground = "${MUTED_HEX}"
    frame_color = "${BLUE_HEX}"
    highlight = "${BLUE_HEX}"
    timeout = 5

[urgency_normal]
    background = "${dunst_bg}"
    foreground = "${FG_HEX}"
    frame_color = "${ACCENT_HEX}"
    highlight = "${ACCENT_HEX}"
    timeout = 7

[urgency_critical]
    background = "${dunst_crit_bg}"
    foreground = "${FG_HEX}"
    frame_color = "${ALERT_HEX}"
    highlight = "${ALERT_HEX}"
    timeout = 0
EOF

  mkdir -p "$DUNST_DROPIN_DIR"
  if [ ! -L "$DUNST_DROPIN_DIR/99-arzon-theme.conf" ] || [ "$(readlink "$DUNST_DROPIN_DIR/99-arzon-theme.conf" 2>/dev/null || true)" != "$DUNST_THEME" ]; then
    ln -sfn "$DUNST_THEME" "$DUNST_DROPIN_DIR/99-arzon-theme.conf"
  fi
}

reload_dunst() {
  if command -v dunstctl >/dev/null 2>&1; then
    timeout 2 dunstctl reload >/dev/null 2>&1 || true
  fi
}

apply_cursor() {
  load_vars
  local xres="$HOME/.Xresources"
  local icons_def="$HOME/.icons/default/index.theme"
  mkdir -p "$HOME/.icons/default"

  # Update ~/.Xresources cleanly
  local tmp_x
  tmp_x="$(mktemp "${xres}.tmp.XXXXXX")" || return 0
  if [ -f "$xres" ]; then
    grep -vE '^Xcursor\.(theme|size):' "$xres" > "$tmp_x" 2>/dev/null || true
  fi
  printf 'Xcursor.theme: %s\nXcursor.size: %s\n' "$CURSOR_THEME" "$CURSOR_SIZE" >> "$tmp_x"
  mv -f "$tmp_x" "$xres"
  command -v xrdb >/dev/null 2>&1 && timeout 2 xrdb -merge "$xres" 2>/dev/null || true

  # Update ~/.icons/default/index.theme
  write_file_atomic "$icons_def" <<EOF
[Icon Theme]
Inherits=${CURSOR_THEME}
EOF

  # Update writable GTK3/GTK4 settings.ini (skip read-only nix-store symlinks)
  local gini
  for gini in "$HOME/.config/gtk-3.0/settings.ini" "$HOME/.config/gtk-4.0/settings.ini"; do
    if [ -f "$gini" ] && [ ! -L "$gini" ] && [ -w "$gini" ]; then
      sed -i "s/^gtk-cursor-theme-name=.*/gtk-cursor-theme-name=${CURSOR_THEME}/" "$gini" 2>/dev/null || true
      sed -i "s/^gtk-cursor-theme-size=.*/gtk-cursor-theme-size=${CURSOR_SIZE}/" "$gini" 2>/dev/null || true
    fi
  done

  if command -v gsettings >/dev/null 2>&1; then
    timeout 2 gsettings set org.gnome.desktop.interface cursor-theme "$CURSOR_THEME" 2>/dev/null || true
    timeout 2 gsettings set org.gnome.desktop.interface cursor-size "$CURSOR_SIZE" 2>/dev/null || true
  fi

  command -v xsetroot >/dev/null 2>&1 && timeout 2 xsetroot -cursor_name left_ptr 2>/dev/null || true
}

generate_picom_override() {
  load_vars
  local eww_open eww_close win_open win_close win_geom bar_r eww_r
  eww_open="$(awk -v ms="$ANIM_DURATION" 'BEGIN { v = ms * 0.55; if (v > 110) v = 110; if (v < 60) v = 60; printf "%.2f", v / 1000 }')"
  eww_close="$(awk -v ms="$ANIM_DURATION" 'BEGIN { v = ms * 0.38; if (v > 80) v = 80; if (v < 50) v = 50; printf "%.2f", v / 1000 }')"
  win_open="$(awk -v ms="$ANIM_DURATION" 'BEGIN { printf "%.2f", (ms * 1.15) / 1000 }')"
  win_close="$(awk -v ms="$ANIM_DURATION" 'BEGIN { printf "%.2f", (ms * 0.85) / 1000 }')"
  win_geom="$(awk -v ms="$ANIM_DURATION" 'BEGIN { printf "%.2f", (ms * 1.15) / 1000 }')"
  bar_r="$BORDER_RADIUS"
  eww_r="$BORDER_RADIUS"

  write_file_atomic "$PICOM_OVR" <<EOF
# Auto-generated by settings-ctl.sh
corner-radius = ${BORDER_RADIUS};

rules: ({
  match = "class_g = 'slop' || name = 'slop'";
  blur-background = false;
  shadow = false;
  opacity = 1;
  corner-radius = 0;
  fade = false;
  animations = ();
}, {
  match = "window_type = 'tooltip'";
  fade = false;
  shadow = true;
  opacity = 0.75;
  full-shadow = false;
  corner-radius = 0;
}, {
  match = "window_type = 'menu'";
  fade = true;
  shadow = false;
  opacity = 1;
  full-shadow = false;
  blur-background = true;
  corner-radius = 0;
}, {
  match = "window_type = 'utility'";
  fade = true;
  shadow = false;
  opacity = 1;
  full-shadow = false;
  blur-background = false;
  corner-radius = 0;
}, {
  match = "window_type = 'desktop' || _GTK_FRAME_EXTENTS@";
  blur-background = false;
}, {
  match = "window_type = 'dock' || window_type = 'desktop'";
  corner-radius = 0;
}, {
  match = "class_g = 'firefox' && window_type = 'popup_menu'";
  blur-background = false;
  shadow = false;
}, {
  match = "class_g = 'VSCodium'";
  opacity = 0.95;
}, {
  match = "class_g = 'fl64.exe'";
  opacity = 0.9;
}, {
  match = "class_g = 'conky'";
  blur-background = false;
}, {
  match = "class_g = 'zen' && window_type = 'popup_menu'";
  blur-background = false;
  shadow = false;
}, {
  match = "name = 'Notification' || class_g = 'Conky' || class_g ?= 'Notify-osd' || class_g = 'Cairo-clock' || _GTK_FRAME_EXTENTS@";
  shadow = false;
}, {
  match = "(window_type = 'normal' || window_type = 'dialog' || class_g = 'Rofi') && class_g != 'Dunst' && class_g != 'slop' && !(name ^= 'Eww - arzon-' || class_g ?= 'eww-arzon-')";
  animations = (
    {
      triggers = ["open", "show"];
      preset = "appear";
      duration = ${win_open};
      scale = 0.94;
    },
    {
      triggers = ["close", "hide"];
      preset = "disappear";
      duration = ${win_close};
      scale = 0.94;
    },
    {
      triggers = ["geometry"];
      preset = "geometry-change";
      duration = ${win_geom};
    }
  );
}, {
  match = "class_g = 'Polybar' || class_g = 'polybar'";
  blur-background = true;
  corner-radius = ${bar_r};
  shadow = true;
}, {
  match = "(name ^= 'Eww - arzon-' || class_g ?= 'eww-arzon-') && name != 'Eww - arzon-settings' && !(class_g ?= 'eww-arzon-settings')";
  blur-background = true;
  corner-radius = ${eww_r};
  shadow = true;
  animations = (
    {
      triggers = ["open", "show"];
      preset = "appear";
      duration = ${eww_open};
      scale = 0.98;
    },
    {
      triggers = ["close", "hide"];
      preset = "disappear";
      duration = ${eww_close};
      scale = 0.98;
    }
  );
}, {
  match = "name = 'Eww - arzon-settings' || class_g ?= 'eww-arzon-settings'";
  blur-background = true;
  corner-radius = ${eww_r};
  shadow = true;
  animations = (
    {
      triggers = ["open", "show"];
      preset = "appear";
      duration = ${eww_open};
      scale = 0.99;
    },
    {
      triggers = ["close", "hide"];
      preset = "disappear";
      duration = ${eww_close};
      scale = 0.99;
    }
  );
}, {
  match = "class_g = 'Dunst'";
  blur-background = true;
  corner-radius = ${eww_r};
  shadow = true;
  animations = (
    {
      triggers = ["open", "show"];
      preset = "appear";
      duration = ${eww_open};
      scale = 0.98;
    },
    {
      triggers = ["close", "hide"];
      preset = "disappear";
      duration = ${eww_close};
      scale = 0.98;
    }
  );
}, {
  match = "fullscreen";
  corner-radius = 0;
  shadow = false;
  blur-background = false;
  animations = ();
});
EOF
}

# === Service Reloaders ===
spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- &
  fi
}

is_hdmi1_active() {
  timeout 2 xrandr --query 2>/dev/null | grep -Eq '^HDMI-1 connected.*[0-9]+x[0-9]+\+[0-9]+\+[0-9]+'
}

reload_polybar() {
  load_vars
  exec 8>"$POLYBAR_LOCK"
  flock -w 4 8 || return 0

  # GEMINI.md strict Polybar restart on NixOS
  polybar-msg cmd quit >/dev/null 2>&1 || true
  pkill -f "/bin/polybar " 2>/dev/null || true
  pkill -f "polybar/main/scripts/bar-media.sh" 2>/dev/null || true
  for _ in $(seq 1 25); do
    pgrep -f "/bin/polybar " >/dev/null 2>&1 || break
    sleep 0.1
  done
  if pgrep -f "/bin/polybar " >/dev/null 2>&1; then
    pkill -9 -f "/bin/polybar " 2>/dev/null || true
    sleep 0.1
  fi
  pkill -9 -f "polybar/main/scripts/bar-media.sh" 2>/dev/null || true

  case "$PRESET" in
    islands)
      spawn_detached polybar -q island-left -c "$POLYBAR_CFG"
      spawn_detached polybar -q island-center -c "$POLYBAR_CFG"
      spawn_detached polybar -q island-right -c "$POLYBAR_CFG"
      ;;
    hud)
      spawn_detached polybar -q hud-left -c "$POLYBAR_CFG"
      spawn_detached polybar -q hud-center -c "$POLYBAR_CFG"
      spawn_detached polybar -q hud-right -c "$POLYBAR_CFG"
      ;;
    *)
      spawn_detached polybar -q main -c "$POLYBAR_CFG"
      ;;
  esac

  if is_hdmi1_active; then
    if ! timeout 2 bspc query -D -m HDMI-1 2>/dev/null | grep -q .; then
      timeout 2 bspc monitor HDMI-1 -d 2 >/dev/null 2>&1 || true
    fi
    spawn_detached polybar -q huion -c "$POLYBAR_CFG"
  fi

  exec 8>&-
}

launch_huion_bar() {
  exec 8>"$POLYBAR_LOCK"
  flock -w 4 8 || return 0

  pkill -f "/bin/polybar -q huion " 2>/dev/null || true
  for _ in $(seq 1 20); do
    pgrep -f "/bin/polybar -q huion " >/dev/null 2>&1 || break
    sleep 0.1
  done
  if pgrep -f "/bin/polybar -q huion " >/dev/null 2>&1; then
    pkill -9 -f "/bin/polybar -q huion " 2>/dev/null || true
    sleep 0.1
  fi

  if is_hdmi1_active; then
    if ! timeout 2 bspc query -D -m HDMI-1 2>/dev/null | grep -q .; then
      timeout 2 bspc monitor HDMI-1 -d 2 >/dev/null 2>&1 || true
    fi
    spawn_detached polybar -q huion -c "$POLYBAR_CFG"
  fi

  exec 8>&-
}

restore_settings_ui_state() {
  local keep_polls="${1:-false}"
  local saved_tab="bar" saved_sb=""
  local upd=()
  if [ -r "$TAB_FILE" ]; then
    saved_tab="$(cat "$TAB_FILE" 2>/dev/null || echo bar)"
  fi
  case "$saved_tab" in
    bar|appearance|clock|cursor|hardware) ;;
    *) saved_tab="bar" ;;
  esac
  upd+=("settings_tab=${saved_tab}")

  if [ -r "$SIDEBAR_FILE" ]; then
    saved_sb="$(cat "$SIDEBAR_FILE" 2>/dev/null || true)"
    case "$saved_sb" in
      true|false) upd+=("settings_sidebar_expanded=${saved_sb}") ;;
    esac
  fi

  if [ "$keep_polls" = "true" ]; then
    upd+=("poll_settings=true" "poll_control=true" "poll_bt=true" "poll_gpu=false" "poll_notif=false")
  fi

  timeout 2 eww -c "$EWW_CFG" update "${upd[@]}" >/dev/null 2>&1 || true
}

reload_eww() {
  local force="${1:-false}"
  if ! timeout 2 eww -c "$EWW_CFG" ping >/dev/null 2>&1; then
    return 0
  fi

  if [ "$force" != "true" ] && [ "${THEME_SCSS_CHANGED:-false}" != "true" ]; then
    push_eww_state
    return 0
  fi

  local was_settings_open=false
  if timeout 2 eww -c "$EWW_CFG" active-windows 2>/dev/null | grep -q "^arzon-settings:"; then
    was_settings_open=true
  fi

  timeout 2 eww -c "$EWW_CFG" reload >/dev/null 2>&1 || true
  restore_settings_ui_state "$was_settings_open"
  push_eww_state

  if [ "$was_settings_open" = true ]; then
    if ! timeout 2 eww -c "$EWW_CFG" active-windows 2>/dev/null | grep -q "^arzon-settings:"; then
      local active_mon
      active_mon="$(timeout 2 bspc query -M -m focused --names 2>/dev/null | head -n 1 || echo DP-2)"
      case "$active_mon" in DP-2|HDMI-1) ;; *) active_mon="DP-2" ;; esac
      timeout 2 eww -c "$EWW_CFG" open arzon-settings --screen "$active_mon" --anchor "center" --pos "0x0" >/dev/null 2>&1 || true
      restore_settings_ui_state true
    fi
  fi
}

stop_picom_strict() {
  exec 8>"$PICOM_LOCK"
  flock -w 4 8 || return 0
  pkill -x picom 2>/dev/null || true
  for _ in $(seq 1 20); do
    pgrep -x picom >/dev/null 2>&1 || break
    sleep 0.1
  done
  if pgrep -x picom >/dev/null 2>&1; then
    pkill -9 -x picom 2>/dev/null || true
    sleep 0.1
  fi
  exec 8>&-
}

ensure_picom_strict() {
  exec 8>"$PICOM_LOCK"
  flock -w 4 8 || return 0
  local cnt
  cnt="$(pgrep -xc picom 2>/dev/null || true)"
  [ -z "$cnt" ] && cnt=0
  if [ "$cnt" -eq 1 ]; then
    exec 8>&-
    return 0
  fi
  pkill -x picom 2>/dev/null || true
  for _ in $(seq 1 20); do
    pgrep -x picom >/dev/null 2>&1 || break
    sleep 0.1
  done
  if pgrep -x picom >/dev/null 2>&1; then
    pkill -9 -x picom 2>/dev/null || true
    sleep 0.1
  fi
  spawn_detached picom -b
  for _ in $(seq 1 15); do
    pgrep -x picom >/dev/null 2>&1 && break
    sleep 0.1
  done
  exec 8>&-
}

reload_picom() {
  exec 8>"$PICOM_LOCK"
  flock -w 4 8 || return 0
  if pgrep -x picom >/dev/null 2>&1; then
    pkill -x picom 2>/dev/null || true
    for _ in $(seq 1 20); do
      pgrep -x picom >/dev/null 2>&1 || break
      sleep 0.1
    done
    if pgrep -x picom >/dev/null 2>&1; then
      pkill -9 -x picom 2>/dev/null || true
      sleep 0.1
    fi
    spawn_detached picom -b
  fi
  exec 8>&-
}

# === State Mutation & Apply Routing ===
update_json_key() {
  local key="$1" val="$2" updated=""
  ensure_settings
  case "$key" in
    preset)
      # Bar Layout ONLY: never resets color_scheme or wallpaper palette!
      case "$val" in
        minimal|warm|islands|hud) ;;
        editorial) val="minimal" ;;
        *) val="minimal" ;;
      esac
      updated="$(jq -c --arg v "$val" '.preset = $v' "$SETTINGS_FILE" 2>/dev/null || true)"
      ;;
    color_scheme)
      local uw="false"
      [ "$val" = "wallpaper" ] && uw="true"
      updated="$(jq -c --arg v "$val" --argjson uw "$uw" \
        '.color_scheme = $v | .use_wallpaper_colors = $uw' \
        "$SETTINGS_FILE" 2>/dev/null || true)"
      ;;
    ws_style)
      case "$val" in numbers|dots|pill) ;; *) val="dots" ;; esac
      updated="$(jq -c --arg v "$val" '.ws_style = $v' "$SETTINGS_FILE" 2>/dev/null || true)"
      ;;
    show_tray|show_cpu|show_memory|show_disk|show_media|media_island|clock_24h|clock_seconds|use_wallpaper_colors)
      if [ "$val" = "toggle" ]; then
        updated="$(jq -c --arg k "$key" '.[$k] = ((if .[$k] == null then false else .[$k] end) | not)' \
          "$SETTINGS_FILE" 2>/dev/null || true)"
      else
        local b="false"
        [ "$val" = "true" ] && b="true"
        updated="$(jq -c --arg k "$key" --argjson v "$b" '.[$k] = $v' \
          "$SETTINGS_FILE" 2>/dev/null || true)"
      fi
      ;;
    glass_opacity)
      val="$(clamp "$val" 60 100)"
      updated="$(jq -c --argjson v "$val" '.glass_opacity = $v' "$SETTINGS_FILE" 2>/dev/null || true)"
      ;;
    border_radius)
      val="$(clamp "$val" 0 20)"
      updated="$(jq -c --argjson v "$val" '.border_radius = $v' "$SETTINGS_FILE" 2>/dev/null || true)"
      ;;
    anim_duration)
      val="$(clamp "$val" 60 300)"
      updated="$(jq -c --argjson v "$val" '.anim_duration = $v' "$SETTINGS_FILE" 2>/dev/null || true)"
      ;;
    cursor_size)
      val="$(clamp "$val" 16 48)"
      updated="$(jq -c --argjson v "$val" '.cursor_size = $v' "$SETTINGS_FILE" 2>/dev/null || true)"
      ;;
    cursor_theme|font_family|date_format)
      updated="$(jq -c --arg k "$key" --arg v "$val" '.[$k] = $v' "$SETTINGS_FILE" 2>/dev/null || true)"
      ;;
  esac
  [ -n "$updated" ] && write_settings_atomic "$updated"
}

apply_for_key() {
  local key="$1"
  case "$key" in
    preset|ws_style|show_tray|show_cpu|show_memory|show_disk|show_media|telemetry_zones|telemetry_order|media_island|clock_24h|clock_seconds|date_format)
      generate_polybar_override
      reload_polybar
      push_eww_state
      ;;
    color_scheme|glass_opacity|font_family|use_wallpaper_colors)
      generate_theme_scss
      generate_polybar_override
      generate_dunst_override
      reload_polybar
      reload_dunst
      reload_eww
      ;;
    border_radius)
      generate_theme_scss
      generate_polybar_override
      generate_picom_override
      generate_dunst_override
      reload_polybar
      reload_picom
      reload_dunst
      reload_eww
      ;;
    anim_duration)
      generate_picom_override
      reload_picom
      push_eww_state
      ;;
    cursor_theme|cursor_size)
      apply_cursor
      push_eww_state
      ;;
    *)
      generate_theme_scss
      generate_polybar_override
      generate_picom_override
      generate_dunst_override
      reload_polybar
      reload_picom
      reload_dunst
      reload_eww
      ;;
  esac
}

# === CLI Dispatch ===
cmd="${1:-get}"
case "$cmd" in
  set-tab)
    tab="${2:-bar}"
    case "$tab" in
      bar|appearance|clock|cursor|hardware) ;;
      *) tab="bar" ;;
    esac
    printf '%s\n' "$tab" > "$TAB_FILE"
    timeout 2 eww -c "$EWW_CFG" update "settings_tab=${tab}" >/dev/null 2>&1 || true
    if [ "$tab" = "hardware" ]; then
      spawn_detached timeout 2 eww -c "$EWW_CFG" poll bt_data
      spawn_detached timeout 2 eww -c "$EWW_CFG" poll control_data
    fi
    ;;
  set-sidebar)
    sb="${2:-true}"
    case "$sb" in true|false) ;; *) sb="true" ;; esac
    printf '%s\n' "$sb" > "$SIDEBAR_FILE"
    timeout 2 eww -c "$EWW_CFG" update "settings_sidebar_expanded=${sb}" >/dev/null 2>&1 || true
    ;;
  init)
    acquire_lock
    ensure_settings
    generate_theme_scss
    generate_polybar_override
    generate_picom_override
    generate_dunst_override
    ;;
  launch-bar)
    acquire_lock
    ensure_settings
    generate_polybar_override
    reload_polybar
    ;;
  launch-huion)
    acquire_lock
    ensure_settings
    launch_huion_bar
    ;;
  ensure-picom)
    acquire_lock
    ensure_settings
    generate_picom_override
    ensure_picom_strict
    ;;
  stop-picom)
    acquire_lock
    stop_picom_strict
    ;;
  get)
    acquire_shared_lock
    if [ ! -s "$SETTINGS_FILE" ] || ! jq -e 'type == "object"' "$SETTINGS_FILE" >/dev/null 2>&1; then
      exec 9>&-
      acquire_lock
      ensure_settings
    fi
    emit_settings_json true
    ;;
  set)
    acquire_lock
    key="${2:-}"
    val="${3:-}"
    [ -z "$key" ] && exit 0
    update_json_key "$key" "$val"
    push_eww_state
    apply_for_key "$key"
    ;;
  set-theme)
    acquire_lock
    tid="${2:-editorial}"
    ensure_settings
    if [ "$tid" = "wallpaper" ] && ! jq -e '.wallpaper_palette.bg_hex' "$SETTINGS_FILE" >/dev/null 2>&1; then
      exec 9>&-
      exec "$0" pull-wallpaper
    fi
    update_json_key "color_scheme" "$tid"
    push_eww_state
    apply_for_key "color_scheme"
    ;;
  set-telemetry-zone)
    acquire_lock
    tkey="${2:-}"
    tzone="${3:-}"
    case "$tkey" in cpu|memory|disk|media) ;; *) exit 0 ;; esac
    case "$tzone" in left|center|right) ;; *) exit 0 ;; esac
    ensure_settings
    updated="$(jq -c --arg k "$tkey" --arg z "$tzone" '
      .telemetry_zones = ((.telemetry_zones // {}) + {($k): $z})
    ' "$SETTINGS_FILE" 2>/dev/null || true)"
    [ -n "$updated" ] && write_settings_atomic "$updated"
    push_eww_state
    apply_for_key "telemetry_zones"
    ;;
  move-telemetry)
    acquire_lock
    tkey="${2:-}"
    dir="${3:-up}"
    [ -z "$tkey" ] && exit 0
    ensure_settings
    updated="$(jq -c --arg k "$tkey" --arg d "$dir" '
      (.telemetry_order // ["cpu","memory","disk","media"]) as $arr |
      ($arr | index($k)) as $i |
      if $i == null then .
      elif $d == "up" and $i > 0 then
        .telemetry_order = ($arr[0:$i-1] + [$arr[$i], $arr[$i-1]] + $arr[$i+1:])
      elif $d == "down" and $i < (($arr | length) - 1) then
        .telemetry_order = ($arr[0:$i] + [$arr[$i+1], $arr[$i]] + $arr[$i+2:])
      else . end
    ' "$SETTINGS_FILE" 2>/dev/null || true)"
    [ -n "$updated" ] && write_settings_atomic "$updated"
    push_eww_state
    apply_for_key "telemetry_order"
    ;;
  set-debounced)
    key="${2:-}"
    val="${3:-}"
    [ -z "$key" ] && exit 0
    case "$key" in
      glass_opacity) norm_val="$(clamp "$val" 60 100)" ;;
      border_radius) norm_val="$(clamp "$val" 0 20)" ;;
      anim_duration) norm_val="$(clamp "$val" 60 300)" ;;
      *) norm_val="$val" ;;
    esac

    pending_file="/tmp/arzon-slider-${key}.pending"
    slider_lock="/tmp/arzon-slider-${key}.lock"
    printf '%s\n' "$norm_val" > "$pending_file"

    if command -v flock >/dev/null 2>&1; then
      exec 7>"$slider_lock"
      flock -n 7 || exit 0
    fi

    last_pushed=""
    changed=false
    while true; do
      latest="$(cat "$pending_file" 2>/dev/null || true)"
      [ -z "$latest" ] && break
      if [ "$latest" != "$last_pushed" ]; then
        acquire_lock
        ensure_settings
        cur_val="$(jq -r --arg k "$key" '.[$k] // ""' "$SETTINGS_FILE")"
        if [ "$cur_val" != "$latest" ]; then
          update_json_key "$key" "$latest"
          push_eww_state
          changed=true
        fi
        exec 9>&- 2>/dev/null || true
        last_pushed="$latest"
      fi
      settled=true
      for _ in 1 2 3 4; do
        sleep 0.065
        check_val="$(cat "$pending_file" 2>/dev/null || true)"
        if [ "$check_val" != "$last_pushed" ]; then
          settled=false
          break
        fi
      done
      [ "$settled" = true ] && break
    done

    if [ "$changed" = true ]; then
      acquire_lock
      apply_for_key "$key"
      exec 9>&- 2>/dev/null || true
    fi
    exec 7>&- 2>/dev/null || true
    ;;
  step)
    acquire_lock
    key="${2:-}"
    delta="${3:-0}"
    [ -z "$key" ] && exit 0
    ensure_settings
    raw_cur="$(jq -r --arg k "$key" '.[$k] // 0' "$SETTINGS_FILE")"
    cur="$(clamp "$raw_cur" -9999 9999)"
    delta="$(clamp "$delta" -9999 9999)"
    next=$(( cur + delta ))
    update_json_key "$key" "$next"
    push_eww_state
    seq_file="${SEQ_PREFIX}-${key}"
    seq_id="$$-$(date +%s%N 2>/dev/null || date +%s)"
    printf '%s' "$seq_id" > "$seq_file"
    (
      sleep 0.22
      cur_seq="$(cat "$seq_file" 2>/dev/null || true)"
      if [ "$cur_seq" = "$seq_id" ]; then
        "$0" apply-key "$key" >/dev/null 2>&1
      fi
    ) </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- &
    ;;
  pull-wallpaper)
    acquire_lock
    ensure_settings
    res="$("$EWW_CFG/scripts/wallpaper-colors.sh" "${2:-}" 2>/dev/null || true)"
    if [ -n "$res" ] && printf '%s' "$res" | jq -e '.ok == true' >/dev/null 2>&1; then
      src="$(printf '%s' "$res" | jq -r '.wallpaper_source')"
      acc="$(printf '%s' "$res" | jq -r '.palette.accent_hex')"
      updated="$(jq -c --arg src "$src" --argjson pal "$(printf '%s' "$res" | jq '.palette')" \
        '.color_scheme = "wallpaper" | .use_wallpaper_colors = true | .wallpaper_source = $src | .wallpaper_palette = $pal' \
        "$SETTINGS_FILE" 2>/dev/null || true)"
      if [ -n "$updated" ]; then
        write_settings_atomic "$updated"
        generate_theme_scss
        generate_polybar_override
        generate_dunst_override
        reload_polybar
        reload_dunst
        reload_eww
        notify-send -u low "Theme Synced" "$(basename "$src") · accent ${acc}" 2>/dev/null || true
      fi
    else
      err="$(printf '%s' "$res" | jq -r '.error // "Failed to read wallpaper"' 2>/dev/null || echo "Failed to read wallpaper")"
      notify-send -u low "Wallpaper Theme" "$err" 2>/dev/null || true
    fi
    ;;
  clear-wallpaper)
    acquire_lock
    update_json_key "color_scheme" "editorial"
    push_eww_state
    apply_for_key "color_scheme"
    ;;
  apply-key)
    acquire_lock
    apply_for_key "${2:-all}"
    ;;
  apply)
    acquire_lock
    target="${2:-all}"
    case "$target" in
      eww)    generate_theme_scss; reload_eww true ;;
      bar)    generate_polybar_override; reload_polybar ;;
      picom)  generate_picom_override; reload_picom ;;
      dunst)  generate_dunst_override; reload_dunst ;;
      cursor) apply_cursor ;;
      *)
        generate_theme_scss
        generate_polybar_override
        generate_picom_override
        generate_dunst_override
        apply_cursor
        reload_polybar
        reload_picom
        reload_dunst
        reload_eww true
        ;;
    esac
    ;;
  reset)
    acquire_lock
    write_settings_atomic "$(jq -cn --argjson def "$DEFAULTS_JSON" '$def')"
    generate_theme_scss
    generate_polybar_override
    generate_picom_override
    generate_dunst_override
    apply_cursor
    reload_polybar
    reload_picom
    reload_dunst
    reload_eww
    ;;
esac
