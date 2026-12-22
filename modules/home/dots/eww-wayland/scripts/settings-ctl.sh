#!/usr/bin/env bash
# Wayland/Hyprland settings manager for Hub:
# Persists JSON state under ~/.local/state/arzon, generates runtime overrides for
# Eww, Waybar (colors + override CSS + dynamic main/huion JSONC + unified config),
# Alacritty, Rofi, Dunst, GTK3/GTK4 (gtk.css + settings.ini + gsettings live reload),
# and Hyprland (hypr-override.conf), applies live changes, and syncs Eww UI state.
set -u
export LC_NUMERIC=C
export LC_TIME=en_US.UTF-8
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

# Ensure gsettings finds NixOS desktop schemas even in stripped environments
ensure_gsettings_env() {
  local extra="" d
  for d in \
    /nix/store/*-gsettings-desktop-schemas-*/share/gsettings-schemas/* \
    /nix/store/*-gtk+3-*/share/gsettings-schemas/* \
    /run/current-system/sw/share \
    "/etc/profiles/per-user/$USER/share"; do
    [ -d "$d" ] || continue
    case ":${XDG_DATA_DIRS:-}:${extra}:" in *":${d}:"*) continue ;; esac
    extra="${extra:+${extra}:}${d}"
  done
  [ -n "$extra" ] && export XDG_DATA_DIRS="${XDG_DATA_DIRS:+${XDG_DATA_DIRS}:}${extra}"
}
ensure_gsettings_env

# === Paths & Defaults ===
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"
WAYBAR_DIR="$HOME/.config/waybar"
[ -d "$WAYBAR_DIR" ] || WAYBAR_DIR="$HOME/arzon130/modules/home/dots/waybar"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
SETTINGS_FILE="$STATE_DIR/settings.json"
THEME_SCSS="$STATE_DIR/theme.scss"
WAYBAR_COLORS="$STATE_DIR/waybar-colors.css"
WAYBAR_OVR_CSS="$STATE_DIR/waybar-override.css"
WAYBAR_CONFIG_JSON="$STATE_DIR/waybar-config.jsonc"
WAYBAR_MAIN_JSON="$STATE_DIR/waybar-main.jsonc"
WAYBAR_HUION_JSON="$STATE_DIR/waybar-huion.jsonc"
HYPR_OVR="$STATE_DIR/hypr-override.conf"
HYPRLOCK_COLORS="$STATE_DIR/hyprlock-colors.conf"
ALACRITTY_THEME="$STATE_DIR/alacritty-theme.toml"
ROFI_COLORS="$STATE_DIR/rofi-colors.rasi"
ROFI_SKIN_FILE="$STATE_DIR/rofi-skin.rasi"
ROFI_SKINS_DIR="$HOME/.config/rofi/skins"
[ -d "$ROFI_SKINS_DIR" ] || ROFI_SKINS_DIR="$HOME/arzon130/modules/home/dots/rofi/skins"
DUNST_THEME="$STATE_DIR/dunst-theme.conf"
DUNST_DROPIN_DIR="$HOME/.config/dunst/dunstrc.d"
GTK3_DIR="$HOME/.config/gtk-3.0"
GTK4_DIR="$HOME/.config/gtk-4.0"
GTK3_CSS="$GTK3_DIR/gtk.css"
GTK4_CSS="$GTK4_DIR/gtk.css"
GTK3_INI="$GTK3_DIR/settings.ini"
GTK4_INI="$GTK4_DIR/settings.ini"
GTK_THEME_NAME="adw-gtk3-dark"
GTK_ICON_THEME="Papirus-Dark"
BAR_COLORS_ENV="$STATE_DIR/bar-colors.env"
TAB_FILE="$STATE_DIR/settings-tab"
SIDEBAR_FILE="$STATE_DIR/settings-sidebar"
HUION_STATE_FILE="$STATE_DIR/huion-enabled"
HUION_MAPPED_FILE="$STATE_DIR/huion-mapped"
HUION_TABLET_OUT_FILE="$STATE_DIR/huion-tablet-output"
HUION_DISPLAY_MODE_FILE="$STATE_DIR/huion-display-mode"
HUION_ROTATION_FILE="$STATE_DIR/huion-rotation"
GAMEMODE_FILE="/tmp/arzon-gamemode-active"
SEQ_PREFIX="/tmp/arzon-wl-settings-seq"
LOCK_FILE="/tmp/arzon-wl-settings.lock"
WAYBAR_LOCK="/tmp/arzon-wl-waybar.lock"
THEME_SCSS_CHANGED=false

mkdir -p "$STATE_DIR"

DEFAULTS_JSON='{
  "preset": "minimal",
  "bar_position": "top",
  "module_spacing": 4,
  "bar_spacers": {},
  "rofi_skin": "spotlight",
  "color_scheme": "editorial",
  "ws_style": "numbers",
  "show_tray": false,
  "show_cpu": true,
  "show_memory": true,
  "show_disk": true,
  "show_media": true,
  "bar_layout": {
    "left": ["launcher", "workspaces", "window", "cpu", "memory"],
    "center": ["clock"],
    "right": ["media", "disk", "volume", "notif", "control", "power"],
    "hidden": ["tray", "gpu", "temperature", "network", "bluetooth", "brightness"]
  },
  "telemetry_zones": {
    "cpu": "left",
    "memory": "left",
    "disk": "right",
    "media": "right"
  },
  "telemetry_order": ["cpu", "memory", "disk", "media"],
  "media_island": true,
  "font_family": "Fantasque Sans Mono",
  "glass_opacity": 99,
  "border_radius": 14,
  "anim_duration": 140,
  "clock_24h": false,
  "clock_seconds": true,
  "date_format": "ddd",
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
  local content="$1" tmp
  tmp="$(mktemp "${SETTINGS_FILE}.tmp.XXXXXX")" || return 1
  if printf '%s\n' "$content" | jq -ce 'select(type == "object")' > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    mv -f "$tmp" "$SETTINGS_FILE"
    return 0
  fi
  rm -f "$tmp"
  return 1
}

write_file_atomic() {
  local target="$1" tmp
  mkdir -p "$(dirname "$target")"
  tmp="$(mktemp "${target}.tmp.XXXXXX")" || return 1
  if cat > "$tmp" && [ -s "$tmp" ]; then
    mv -f "$tmp" "$target"
    return 0
  fi
  rm -f "$tmp"
  return 1
}

spawn_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&-
  else
    nohup "$@" </dev/null >/dev/null 2>&1 7>&- 8>&- 9>&- &
  fi
}

ensure_settings() {
  local merged cur_norm
  if [ -s "$SETTINGS_FILE" ] && jq -e 'type == "object"' "$SETTINGS_FILE" >/dev/null 2>&1; then
    cur_norm="$(jq -c '.' "$SETTINGS_FILE" 2>/dev/null || true)"
    merged="$(jq -cn --argjson def "$DEFAULTS_JSON" --slurpfile cur "$SETTINGS_FILE" '
      ($cur[0] // {}) as $c |
      ($def * $c)
      | if .preset == "editorial" or .preset == "warm" then .preset = "minimal"
        elif .preset == "hud" then .preset = "islands"
        elif (.preset | IN("minimal","islands","docked","compact","pills") | not) then .preset = "minimal"
        else . end
      | if ((.bar_position // "top") | IN("top","bottom") | not) then .bar_position = "top" else . end
      | if ((.rofi_skin // "spotlight") | IN("spotlight","grid","sidebar","card","compact") | not) then .rofi_skin = "spotlight" else . end
      | .module_spacing = ((.module_spacing // 4) | tonumber? // 4 | floor | if . < 2 then 2 elif . > 20 then 20 else . end)
      | .bar_spacers = (if (.bar_spacers | type) == "object" then .bar_spacers else {} end)
      | if ($c.color_scheme == null) then
          .color_scheme = (if ($c.use_wallpaper_colors == true) then "wallpaper" else ($c.preset // "editorial") end)
        else . end
      | (["launcher","workspaces","window","clock","media","cpu","memory","disk","gpu","temperature","network","bluetooth","brightness","volume","tray","notif","control","power"]) as $all |
        (if ($c.bar_layout | type) == "object" then
          ($c.bar_layout) as $bl |
          reduce (["left","center","right","hidden"][]) as $z ({seen:[], out:{left:[],center:[],right:[],hidden:[]}};
            reduce (($bl[$z] // [])[]) as $m (.;
              if (($m | IN($all[])) or (($m | type) == "string" and ($m | test("^(spacer|divider)#[0-9]+$")))) and ((.seen | index($m)) == null) then
                .seen += [$m] | .out[$z] += [$m]
              else . end
            )
          ) |
          (reduce $all[] as $m (.;
            if (.seen | index($m)) == null then
              .seen += [$m] |
              .out[(if ($m | IN("tray","gpu","temperature","network","bluetooth","brightness")) then "hidden"
                    elif ($m | IN("launcher","workspaces","window","cpu","memory")) then "left"
                    elif $m == "clock" then "center"
                    else "right" end)] += [$m]
            else . end
          )).out
        else
          # Migrate legacy telemetry_zones/show_* cleanly into bar_layout
          ($c.telemetry_zones // {}) as $tz |
          ($c.telemetry_order // ["cpu","memory","disk","media"]) as $to |
          (["cpu","memory","disk","media"]) as $tset |
          (reduce ($to + $tset)[] as $x ([]; if (. | index($x)) == null and ($x | IN($tset[])) then . + [$x] else . end)) as $ord |
          {left: ["launcher","workspaces","window"], center: ["clock"], right: [], hidden: []} |
          (reduce $ord[] as $k (.;
            (if $k == "cpu" then ($c.show_cpu != false)
             elif $k == "memory" then ($c.show_memory != false)
             elif $k == "disk" then ($c.show_disk != false)
             else ($c.show_media != false) end) as $on |
            if $on then
              (if (($tz[$k] // "") | IN("left","center","right")) then $tz[$k]
               elif ($k == "cpu" or $k == "memory") then "left" else "right" end) as $z |
              .[$z] += [$k]
            else
              .hidden += [$k]
            end
          )) |
          .right += ["volume"] |
          (if ($c.show_tray == true) then .right += ["tray"] else .hidden += ["tray"] end) |
          .right += ["notif","control","power"] |
          .hidden += ["gpu","temperature","network","bluetooth","brightness"]
        end) as $layout |
        .bar_layout = $layout |
        .show_tray = (($layout.hidden | index("tray")) == null) |
        .show_cpu = (($layout.hidden | index("cpu")) == null) |
        .show_memory = (($layout.hidden | index("memory")) == null) |
        .show_disk = (($layout.hidden | index("disk")) == null) |
        .show_media = (($layout.hidden | index("media")) == null) |
        .telemetry_zones = {
          cpu: (if ($layout.left | index("cpu")) != null then "left" elif ($layout.center | index("cpu")) != null then "center" elif ($layout.right | index("cpu")) != null then "right" else ($c.telemetry_zones.cpu // "left") end),
          memory: (if ($layout.left | index("memory")) != null then "left" elif ($layout.center | index("memory")) != null then "center" elif ($layout.right | index("memory")) != null then "right" else ($c.telemetry_zones.memory // "left") end),
          disk: (if ($layout.left | index("disk")) != null then "left" elif ($layout.center | index("disk")) != null then "center" elif ($layout.right | index("disk")) != null then "right" else ($c.telemetry_zones.disk // "right") end),
          media: (if ($layout.left | index("media")) != null then "left" elif ($layout.center | index("media")) != null then "center" elif ($layout.right | index("media")) != null then "right" else ($c.telemetry_zones.media // "right") end)
        } |
        .telemetry_order = ([($layout.left + $layout.center + $layout.right + $layout.hidden)[] | select(IN("cpu","memory","disk","media"))])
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
  case "$val" in ''|*[!0-9-]*) val="$min" ;; esac
  [ "$val" -lt "$min" ] && val="$min"
  [ "$val" -gt "$max" ] && val="$max"
  printf '%s' "$val"
}

hex_to_rgb_csv() {
  local hex="${1#\#}"
  awk -v h="$hex" 'BEGIN {
    if (length(h) != 6) h = "0a0a0b"
    printf "%d, %d, %d", strtonum("0x" substr(h,1,2)), strtonum("0x" substr(h,3,2)), strtonum("0x" substr(h,5,2))
  }'
}

rgb_csv_to_hex() {
  awk -F',' '{
    gsub(/[[:space:]]/, "", $1); gsub(/[[:space:]]/, "", $2); gsub(/[[:space:]]/, "", $3)
    printf "%02x%02x%02x", ($1 + 0), ($2 + 0), ($3 + 0)
  }' <<< "$1"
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

cursor_has_hyprcursor() {
  local theme="$1" d
  for d in \
    "$HOME/.icons/$theme" \
    "$HOME/.local/share/icons/$theme" \
    "/etc/profiles/per-user/$USER/share/icons/$theme" \
    "/run/current-system/sw/share/icons/$theme"; do
    if [ -d "$d/hyprcursors" ] && [ -f "$d/manifest.hl" ]; then
      return 0
    fi
  done
  return 1
}

# === State & Decoupled Palette Loader (Single-jq Fast Path) ===
load_vars() {
  local readonly_mode="${1:-false}"
  [ "$readonly_mode" != "true" ] && ensure_settings
  if [ ! -s "$SETTINGS_FILE" ] || ! jq -e 'type == "object"' "$SETTINGS_FILE" >/dev/null 2>&1; then
    ensure_settings
  fi

  local eval_lines
  eval_lines="$(jq -r '
    def b($v; $def): if $v == null then $def else ($v == true) end;
    "PRESET=" + ((.preset // "minimal") | @sh),
    "BAR_POSITION=" + ((.bar_position // "top") | @sh),
    "MODULE_SPACING=" + ((.module_spacing // 4) | tostring),
    "ROFI_SKIN=" + ((.rofi_skin // "spotlight") | @sh),
    "COLOR_SCHEME=" + ((.color_scheme // "editorial") | @sh),
    "WS_STYLE=" + ((.ws_style // "numbers") | @sh),
    "SHOW_TRAY=" + (b(.show_tray; false) | tostring),
    "SHOW_CPU=" + (b(.show_cpu; true) | tostring),
    "SHOW_MEM=" + (b(.show_memory; true) | tostring),
    "SHOW_DISK=" + (b(.show_disk; true) | tostring),
    "SHOW_MEDIA=" + (b(.show_media; true) | tostring),
    "ZONE_CPU=" + ((.telemetry_zones.cpu // "left") | @sh),
    "ZONE_MEM=" + ((.telemetry_zones.memory // "left") | @sh),
    "ZONE_DISK=" + ((.telemetry_zones.disk // "right") | @sh),
    "ZONE_MEDIA=" + ((.telemetry_zones.media // "right") | @sh),
    "TELEMETRY_ORDER=" + (((.telemetry_order // ["cpu","memory","disk","media"]) | join(" ")) | @sh),
    "CLOCK_24H=" + (b(.clock_24h; false) | tostring),
    "CLOCK_SECONDS=" + (b(.clock_seconds; true) | tostring),
    "DATE_FORMAT=" + ((.date_format // "ddd") | @sh),
    "FONT_FAMILY=" + ((.font_family // "Fantasque Sans Mono") | @sh),
    "GLASS_OPACITY=" + ((.glass_opacity // 99) | tostring),
    "BORDER_RADIUS=" + ((.border_radius // 14) | tostring),
    "ANIM_DURATION=" + ((.anim_duration // 140) | tostring),
    "CURSOR_THEME=" + ((.cursor_theme // "Bibata-Modern-Classic") | @sh),
    "CURSOR_SIZE=" + ((.cursor_size // 24) | tostring),
    "USE_WALL=" + (b(.use_wallpaper_colors; false) | tostring),
    "WALL_SRC=" + ((.wallpaper_source // "") | @sh),
    "HAS_WALL_PAL=" + ((.wallpaper_palette.bg_hex != null) | tostring),
    (if .wallpaper_palette.bg_hex != null then
      "WP_BG_RGB=" + ((.wallpaper_palette.bg_rgb // "") | @sh),
      "WP_BG_HEX=" + ((.wallpaper_palette.bg_hex // "") | @sh),
      "WP_SURF_RGB=" + ((.wallpaper_palette.surf_rgb // "") | @sh),
      "WP_SURF_HOV_RGB=" + ((.wallpaper_palette.surf_hov_rgb // "") | @sh),
      "WP_BORDER_RGB=" + ((.wallpaper_palette.border_rgb // "") | @sh),
      "WP_SEP_HEX=" + ((.wallpaper_palette.sep_hex // "") | @sh),
      "WP_FG_HEX=" + ((.wallpaper_palette.fg_hex // "") | @sh),
      "WP_MUTED_HEX=" + ((.wallpaper_palette.muted_hex // "") | @sh),
      "WP_ACCENT_HEX=" + ((.wallpaper_palette.accent_hex // "") | @sh),
      "WP_ACCENT_RGB=" + ((.wallpaper_palette.accent_rgb // "") | @sh),
      "WP_BLUE_HEX=" + ((.wallpaper_palette.blue_hex // "") | @sh),
      "WP_CYAN_HEX=" + ((.wallpaper_palette.cyan_hex // "") | @sh),
      "WP_GREEN_HEX=" + ((.wallpaper_palette.green_hex // "") | @sh),
      "WP_PURPLE_HEX=" + ((.wallpaper_palette.purple_hex // "") | @sh),
      "WP_ALERT_HEX=" + ((.wallpaper_palette.alert_hex // "") | @sh)
    else empty end)
  ' "$SETTINGS_FILE" 2>/dev/null || true)"
  eval "$eval_lines"

  case "$PRESET" in
    minimal|islands|docked|compact|pills) ;;
    hud) PRESET="islands" ;;
    *)   PRESET="minimal" ;;
  esac
  case "$BAR_POSITION" in
    top|bottom) ;;
    *) BAR_POSITION="top" ;;
  esac
  MODULE_SPACING="$(clamp "${MODULE_SPACING:-4}" 2 20)"
  case "$ROFI_SKIN" in
    spotlight|grid|sidebar|card|compact) ;;
    *) ROFI_SKIN="spotlight" ;;
  esac
  FONT_FAMILY="$(printf '%s' "$FONT_FAMILY" | LC_ALL=C tr -cd ' -~')"
  [ -z "$FONT_FAMILY" ] && FONT_FAMILY="Fantasque Sans Mono"
  GLASS_OPACITY="$(clamp "$GLASS_OPACITY" 60 100)"
  BORDER_RADIUS="$(clamp "$BORDER_RADIUS" 0 20)"
  ANIM_DURATION="$(clamp "$ANIM_DURATION" 60 300)"
  CURSOR_THEME="$(printf '%s' "$CURSOR_THEME" | LC_ALL=C tr -cd 'A-Za-z0-9._-')"
  [ -z "$CURSOR_THEME" ] && CURSOR_THEME="Bibata-Modern-Classic"
  CURSOR_SIZE="$(clamp "$CURSOR_SIZE" 16 48)"

  case "$COLOR_SCHEME" in
    gruvbox)
      BG_HEX="282828"; SURF_HEX="3c3836"; SURF_HOV_HEX="504945"; BORDER_BASE="504945"
      FG_HEX="#ebdbb2"; MUTED_HEX="#a89984"; ACCENT_HEX="#fabd2f"; ACCENT_FG="#282828"
      BLUE_HEX="#83a598"; CYAN_HEX="#8ec07c"; GREEN_HEX="#b8bb26"; PURPLE_HEX="#d3869b"; ALERT_HEX="#fb4934" ;;
    nord)
      BG_HEX="2e3440"; SURF_HEX="3b4252"; SURF_HOV_HEX="434c5e"; BORDER_BASE="4c566a"
      FG_HEX="#d8dee9"; MUTED_HEX="#9aa5b8"; ACCENT_HEX="#88c0d0"; ACCENT_FG="#2e3440"
      BLUE_HEX="#81a1c1"; CYAN_HEX="#8fbcbb"; GREEN_HEX="#a3be8c"; PURPLE_HEX="#b48ead"; ALERT_HEX="#bf616a" ;;
    tokyonight)
      BG_HEX="1a1b26"; SURF_HEX="24283b"; SURF_HOV_HEX="323854"; BORDER_BASE="3b4261"
      FG_HEX="#c0caf5"; MUTED_HEX="#7982a9"; ACCENT_HEX="#7aa2f7"; ACCENT_FG="#1a1b26"
      BLUE_HEX="#7aa2f7"; CYAN_HEX="#7dcfff"; GREEN_HEX="#9ece6a"; PURPLE_HEX="#bb9af7"; ALERT_HEX="#f7768e" ;;
    everforest)
      BG_HEX="2d353b"; SURF_HEX="343f44"; SURF_HOV_HEX="414e54"; BORDER_BASE="475258"
      FG_HEX="#d3c6aa"; MUTED_HEX="#9da9a0"; ACCENT_HEX="#a7c080"; ACCENT_FG="#2d353b"
      BLUE_HEX="#7fbbb3"; CYAN_HEX="#83c092"; GREEN_HEX="#a7c080"; PURPLE_HEX="#d699b6"; ALERT_HEX="#e67e80" ;;
    catppuccin)
      BG_HEX="1e1e2e"; SURF_HEX="2a2b3d"; SURF_HOV_HEX="36384f"; BORDER_BASE="45475a"
      FG_HEX="#cdd6f4"; MUTED_HEX="#9399b2"; ACCENT_HEX="#89b4fa"; ACCENT_FG="#1e1e2e"
      BLUE_HEX="#89b4fa"; CYAN_HEX="#94e2d5"; GREEN_HEX="#a6e3a1"; PURPLE_HEX="#cba6f7"; ALERT_HEX="#f38ba8" ;;
    solarized)
      BG_HEX="002b36"; SURF_HEX="073642"; SURF_HOV_HEX="114654"; BORDER_BASE="586e75"
      FG_HEX="#eee8d5"; MUTED_HEX="#93a1a1"; ACCENT_HEX="#268bd2"; ACCENT_FG="#002b36"
      BLUE_HEX="#268bd2"; CYAN_HEX="#2aa198"; GREEN_HEX="#859900"; PURPLE_HEX="#6c71c4"; ALERT_HEX="#dc322f" ;;
    rose-pine)
      BG_HEX="191724"; SURF_HEX="1f1d2e"; SURF_HOV_HEX="2d2a42"; BORDER_BASE="403d52"
      FG_HEX="#e0def4"; MUTED_HEX="#908caa"; ACCENT_HEX="#9ccfd8"; ACCENT_FG="#191724"
      BLUE_HEX="#9ccfd8"; CYAN_HEX="#ebbcba"; GREEN_HEX="#31748f"; PURPLE_HEX="#c4a7e7"; ALERT_HEX="#eb6f92" ;;
    monochrome)
      BG_HEX="121212"; SURF_HEX="1c1c1c"; SURF_HOV_HEX="2c2c2c"; BORDER_BASE="444444"
      FG_HEX="#e6e6e6"; MUTED_HEX="#9a9a9a"; ACCENT_HEX="#d8d8d8"; ACCENT_FG="#121212"
      BLUE_HEX="#bdbdbd"; CYAN_HEX="#d0d0d0"; GREEN_HEX="#a8a8a8"; PURPLE_HEX="#c4c4c4"; ALERT_HEX="#e05d5d" ;;
    ayu)
      BG_HEX="0b0e14"; SURF_HEX="131721"; SURF_HOV_HEX="1f2533"; BORDER_BASE="272d38"
      FG_HEX="#bfbdb6"; MUTED_HEX="#78828c"; ACCENT_HEX="#e6b450"; ACCENT_FG="#0b0e14"
      BLUE_HEX="#73b8ff"; CYAN_HEX="#95e6cb"; GREEN_HEX="#73d066"; PURPLE_HEX="#dfbfff"; ALERT_HEX="#f07171" ;;
    moonfly)
      BG_HEX="080808"; SURF_HEX="181818"; SURF_HOV_HEX="262626"; BORDER_BASE="323437"
      FG_HEX="#bdbdbd"; MUTED_HEX="#949494"; ACCENT_HEX="#80a0ff"; ACCENT_FG="#080808"
      BLUE_HEX="#80a0ff"; CYAN_HEX="#79dac8"; GREEN_HEX="#8cc85f"; PURPLE_HEX="#cf87e8"; ALERT_HEX="#ff5d5d" ;;
    warm)
      BG_HEX="1a1614"; SURF_HEX="2a231f"; SURF_HOV_HEX="3c322c"; BORDER_BASE="e0b86c"
      FG_HEX="#e6dfd5"; MUTED_HEX="#b3a695"; ACCENT_HEX="#dfa65a"; ACCENT_FG="#1a1614"
      BLUE_HEX="#7899ab"; CYAN_HEX="#7ab3a8"; GREEN_HEX="#95ab7b"; PURPLE_HEX="#a98dc4"; ALERT_HEX="#d96b52" ;;
    islands)
      BG_HEX="0d1017"; SURF_HEX="181d29"; SURF_HOV_HEX="272f40"; BORDER_BASE="94bef0"
      FG_HEX="#e2e8f5"; MUTED_HEX="#919db5"; ACCENT_HEX="#7cb7ff"; ACCENT_FG="#0d1017"
      BLUE_HEX="#7cb7ff"; CYAN_HEX="#6fd4db"; GREEN_HEX="#8fd19a"; PURPLE_HEX="#b89cf0"; ALERT_HEX="#eb6363" ;;
    *)
      BG_HEX="0a0a0b"; SURF_HEX="161516"; SURF_HOV_HEX="262424"; BORDER_BASE="d7cfc5"
      FG_HEX="#d7cfc5"; MUTED_HEX="#9b948b"; ACCENT_HEX="#ded6cc"; ACCENT_FG="#0a0a0b"
      BLUE_HEX="#88a9d4"; CYAN_HEX="#8dc4c7"; GREEN_HEX="#98b88a"; PURPLE_HEX="#b39cd0"; ALERT_HEX="#e2342a" ;;
  esac

  BG_RGB="$(hex_to_rgb_csv "$BG_HEX")"
  SURF_RGB="$(hex_to_rgb_csv "$SURF_HEX")"
  SURF_HOV_RGB="$(hex_to_rgb_csv "$SURF_HOV_HEX")"
  BORDER_RGB="$(hex_to_rgb_csv "$BORDER_BASE")"
  ACCENT_RGB="$(hex_to_rgb_csv "$ACCENT_HEX")"
  SEP_HEX="44${BORDER_BASE}"

  if { [ "$USE_WALL" = "true" ] || [ "$COLOR_SCHEME" = "wallpaper" ]; } && [ "${HAS_WALL_PAL:-false}" = "true" ]; then
    BG_RGB="$WP_BG_RGB"; BG_HEX="$WP_BG_HEX"
    SURF_RGB="$WP_SURF_RGB"; SURF_HOV_RGB="$WP_SURF_HOV_RGB"
    SURF_HOV_HEX="$(rgb_csv_to_hex "$SURF_HOV_RGB")"
    BORDER_RGB="$WP_BORDER_RGB"; SEP_HEX="$WP_SEP_HEX"
    FG_HEX="$WP_FG_HEX"; MUTED_HEX="$WP_MUTED_HEX"
    ACCENT_HEX="$WP_ACCENT_HEX"; ACCENT_RGB="$WP_ACCENT_RGB"
    BLUE_HEX="$WP_BLUE_HEX"; CYAN_HEX="$WP_CYAN_HEX"
    GREEN_HEX="$WP_GREEN_HEX"; PURPLE_HEX="$WP_PURPLE_HEX"; ALERT_HEX="$WP_ALERT_HEX"
  fi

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
  local seen="" dir name names=()
  for dir in \
    /etc/profiles/per-user/"$USER"/share/icons/*/cursors \
    /run/current-system/sw/share/icons/*/cursors \
    "$HOME"/.local/share/icons/*/cursors \
    "$HOME"/.icons/*/cursors; do
    [ -d "$dir" ] || continue
    name="$(basename "$(dirname "$dir")")"
    case "$name" in *-Right|default|hicolor) continue ;; esac
    case " $seen " in *" $name "*) continue ;; esac
    seen="$seen $name"
    names+=("$name")
  done
  if [ "${#names[@]}" -eq 0 ]; then
    printf '[]'
  else
    printf '%s\n' "${names[@]}" | jq -R . | jq -cs .
  fi
}

emit_settings_json() {
  local readonly_mode="${1:-false}"
  load_vars "$readonly_mode"
  local wall_label="Active theme (${COLOR_SCHEME})"
  if [ "$USE_WALL" = "true" ] || [ "$COLOR_SCHEME" = "wallpaper" ]; then
    [ -n "$WALL_SRC" ] && wall_label="$(basename "$WALL_SRC")" || wall_label="Active wallpaper"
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
      launcher: "Launcher",
      workspaces: "Workspaces",
      window: "Window",
      clock: "Clock",
      media: "Media",
      cpu: "CPU",
      memory: "RAM",
      disk: "Disk",
      gpu: "GPU",
      temperature: "Temp",
      network: "Net",
      bluetooth: "BT",
      brightness: "Bright",
      volume: "Vol",
      tray: "Tray",
      notif: "Notif",
      control: "Control",
      power: "Power"
    } as $labels |
    ($s.bar_layout // {
      left: ["launcher","workspaces","window","cpu","memory"],
      center: ["clock"],
      right: ["media","disk","volume","notif","control","power"],
      hidden: ["tray","gpu","temperature","network","bluetooth","brightness"]
    }) as $bl |
    (($bl.left // []) | map($labels[.] // .) | if length > 0 then join(" · ") else "None" end) as $sum_l |
    (($bl.center // []) | map($labels[.] // .) | if length > 0 then join(" · ") else "None" end) as $sum_c |
    (($bl.right // []) | map($labels[.] // .) | if length > 0 then join(" · ") else "None" end) as $sum_r |
    (($bl.hidden // []) | map($labels[.] // .) | if length > 0 then join(" · ") else "None" end) as $sum_h |
    $s + {
      bar_position: ($s.bar_position // "top"),
      module_spacing: ($s.module_spacing // 4),
      rofi_skin: ($s.rofi_skin // "spotlight"),
      bar_layout: $bl,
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
      available_cursors: $cursors
    }'
}

push_eww_state() {
  timeout 2 eww -c "$EWW_CFG" update "settings_data=$(emit_settings_json true)" >/dev/null 2>&1 || true
}

# === Config Generators ===
generate_rofi_colors() {
  load_vars
  local alpha surf_alpha hover_alpha tile_radius inner_radius
  alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { printf "%.2f", o / 100 }')"
  surf_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v=(o/100)-0.06; if(v<0.58) v=0.58; printf "%.2f", v }')"
  hover_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v=(o/100)+0.06; if(v>0.98) v=0.98; printf "%.2f", v }')"
  tile_radius=$(( BORDER_RADIUS > 2 ? BORDER_RADIUS - 2 : BORDER_RADIUS ))
  inner_radius=$(( BORDER_RADIUS > 4 ? BORDER_RADIUS - 4 : BORDER_RADIUS ))

  write_file_atomic "$ROFI_COLORS" <<EOF
/* Auto-generated by eww-wayland/scripts/settings-ctl.sh */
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
    arzon-font: "${FONT_FAMILY} 10";
    arzon-font-bold: "${FONT_FAMILY} Bold 11";
    arzon-font-sm: "${FONT_FAMILY} 9";
}
EOF
  generate_rofi_skin
}

generate_rofi_skin() {
  load_vars
  local skin_path="$ROFI_SKINS_DIR/${ROFI_SKIN}.rasi"
  [ -f "$skin_path" ] || skin_path="$ROFI_SKINS_DIR/spotlight.rasi"
  write_file_atomic "$ROFI_SKIN_FILE" <<EOF
/* Auto-generated by eww-wayland/scripts/settings-ctl.sh — active skin: ${ROFI_SKIN} */
@import "${skin_path}"
EOF
}

generate_waybar_colors() {
  load_vars
  local alpha surf_alpha hover_alpha muted_rgb
  alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { printf "%.2f", o / 100 }')"
  surf_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v=(o/100)-0.08; if(v<0.55) v=0.55; printf "%.2f", v }')"
  hover_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v=(o/100)-0.04; if(v>0.94) v=0.94; if(v<0.65) v=0.65; printf "%.2f", v }')"
  muted_rgb="$(hex_to_rgb_csv "$MUTED_HEX")"

  write_file_atomic "$WAYBAR_COLORS" <<EOF
/* Auto-generated by eww-wayland/scripts/settings-ctl.sh */
@define-color arzon-bg            rgba(${BG_RGB}, ${alpha});
@define-color arzon-surface       rgba(${SURF_RGB}, ${surf_alpha});
@define-color arzon-surface-hover rgba(${SURF_HOV_RGB}, ${hover_alpha});
@define-color arzon-border        rgba(${BORDER_RGB}, 0.24);
@define-color arzon-sep           rgba(${BORDER_RGB}, 0.27);
@define-color arzon-fg            ${FG_HEX};
@define-color arzon-muted         ${MUTED_HEX};
@define-color arzon-ws-empty      rgba(${muted_rgb}, 0.44);
@define-color arzon-accent        ${ACCENT_HEX};
@define-color arzon-launcher      ${ACCENT_HEX};
@define-color arzon-blue          ${BLUE_HEX};
@define-color arzon-cyan          ${CYAN_HEX};
@define-color arzon-green         ${GREEN_HEX};
@define-color arzon-purple        ${PURPLE_HEX};
@define-color arzon-alert         ${ALERT_HEX};
EOF
}

generate_waybar_override_css() {
  load_vars
  local huion_r compact_r docked_edge preset_css="" ws_css="" font_size_css=""
  huion_r=$(( BORDER_RADIUS > 2 ? BORDER_RADIUS - 2 : BORDER_RADIUS ))
  compact_r=$(( BORDER_RADIUS > 10 ? 10 : BORDER_RADIUS ))
  if [ "$BAR_POSITION" = "bottom" ]; then
    docked_edge="border-top: 1px solid @arzon-border;"
  else
    docked_edge="border-bottom: 1px solid @arzon-border;"
  fi

  case "$PRESET" in
    islands)
      preset_css="
window#waybar.main,
window#waybar.huion {
  background-color: transparent;
  border: none;
  border-radius: 0;
}
window#waybar.main .modules-left,
window#waybar.main .modules-center,
window#waybar.main .modules-right {
  background-color: @arzon-bg;
  border: 1px solid @arzon-border;
  border-radius: ${BORDER_RADIUS}px;
  padding: 0 8px;
  margin-left: 0;
  margin-right: 0;
}
window#waybar.huion .modules-left,
window#waybar.huion .modules-center,
window#waybar.huion .modules-right {
  background-color: @arzon-bg;
  border: 1px solid @arzon-border;
  border-radius: ${huion_r}px;
  padding: 0 8px;
  margin-left: 0;
  margin-right: 0;
}"
      ;;
    docked)
      preset_css="
window#waybar.main,
window#waybar.huion {
  background-color: @arzon-bg;
  border: none;
  ${docked_edge}
  border-radius: 0px;
}
window#waybar .modules-left {
  margin-left: 8px;
}
window#waybar .modules-right {
  margin-right: 8px;
}"
      ;;
    compact)
      font_size_css="font-size: 12px;"
      preset_css="
window#waybar.main,
window#waybar.huion {
  background-color: @arzon-bg;
  border: 1px solid @arzon-border;
  border-radius: ${compact_r}px;
}
window#waybar .modules-left {
  margin-left: 6px;
}
window#waybar .modules-right {
  margin-right: 6px;
}
window#waybar #custom-launcher,
window#waybar #window,
window#waybar #cpu,
window#waybar #memory,
window#waybar #disk,
window#waybar #custom-gpu,
window#waybar #temperature,
window#waybar #network,
window#waybar #bluetooth,
window#waybar #custom-brightness,
window#waybar #pulseaudio,
window#waybar #clock,
window#waybar #custom-media,
window#waybar #tray,
window#waybar #custom-notif,
window#waybar #custom-control,
window#waybar #custom-power {
  padding: 0 5px;
  margin: 2px 1px;
  border-radius: 6px;
}
window#waybar #custom-launcher {
  font-size: 15px;
}"
      ;;
    pills)
      preset_css="
window#waybar.main,
window#waybar.huion {
  background-color: transparent;
  border: none;
  border-radius: 0;
}
window#waybar .modules-left,
window#waybar .modules-center,
window#waybar .modules-right {
  background-color: transparent;
  border: none;
  margin-left: 0;
  margin-right: 0;
}
window#waybar #custom-launcher,
window#waybar #workspaces,
window#waybar #window,
window#waybar #clock,
window#waybar #cpu,
window#waybar #memory,
window#waybar #disk,
window#waybar #custom-gpu,
window#waybar #temperature,
window#waybar #network,
window#waybar #bluetooth,
window#waybar #custom-brightness,
window#waybar #pulseaudio,
window#waybar #custom-media,
window#waybar #tray,
window#waybar #custom-notif,
window#waybar #custom-control,
window#waybar #custom-power {
  background-color: @arzon-bg;
  border: 1px solid @arzon-border;
  border-radius: 999px;
  padding: 0 11px;
  margin: 2px 3px;
}
window#waybar #workspaces {
  padding: 0 6px;
}
window#waybar #custom-launcher:hover,
window#waybar #clock:hover,
window#waybar #cpu:hover,
window#waybar #memory:hover,
window#waybar #disk:hover,
window#waybar #custom-gpu:hover,
window#waybar #temperature:hover,
window#waybar #network:hover,
window#waybar #bluetooth:hover,
window#waybar #custom-brightness:hover,
window#waybar #pulseaudio:hover,
window#waybar #custom-media:hover,
window#waybar #custom-notif:hover,
window#waybar #custom-control:hover,
window#waybar #custom-power:hover {
  background-color: @arzon-surface-hover;
}"
      ;;
    *)
      preset_css="
window#waybar.main {
  background-color: @arzon-bg;
  border: 1px solid @arzon-border;
  border-radius: ${BORDER_RADIUS}px;
}
window#waybar.huion {
  background-color: @arzon-bg;
  border: 1px solid @arzon-border;
  border-radius: ${huion_r}px;
}"
      ;;
  esac

  case "$WS_STYLE" in
    dots|pill)
      ws_css="
window#waybar #workspaces button {
  padding: 0 5px;
  border-bottom: 2px solid transparent;
}
window#waybar #workspaces button.active {
  border-bottom: 2px solid transparent;
  color: @arzon-accent;
}"
      ;;
    *)
      ws_css="
window#waybar #workspaces button {
  padding: 0 8px;
}
window#waybar #workspaces button.active {
  border-bottom: 2px solid @arzon-accent;
  color: @arzon-accent;
}"
      ;;
  esac

  local spacer_css="" spacing_css=""
  # Per-instance CSS widths for custom/spacer#N and custom/sep#N (Waybar maps #N -> .N class)
  spacer_css="$(jq -r '
    (.bar_spacers // {}) as $sp |
    ([(.bar_layout.left // []), (.bar_layout.center // []), (.bar_layout.right // [])] | add // [])[] |
    select(test("^(spacer|divider)#[0-9]+$")) |
    . as $k |
    (capture("^(?<kind>spacer|divider)#(?<num>[0-9]+)$")) as $m |
    (($sp[$k].size // "m") | if IN("s","m","l") then . else "m" end) as $sz |
    if $m.kind == "spacer" then
      (if $sz == "s" then 10 elif $sz == "l" then 48 else 24 end) as $w |
      "window#waybar #custom-spacer.\($m.num) {\n  min-width: \($w)px;\n  padding: 0;\n  margin: 0;\n  background-color: transparent;\n  border: none;\n}"
    else
      (if $sz == "s" then 4 elif $sz == "l" then 18 else 10 end) as $p |
      "window#waybar #custom-sep.\($m.num) {\n  color: @arzon-sep;\n  padding: 0 \($p)px;\n  margin: 0;\n  background-color: transparent;\n  border: none;\n}"
    end
  ' "$SETTINGS_FILE" 2>/dev/null || true)"

  # Global inter-module horizontal spacing controlled by Bar Studio slider (2..20px)
  local half_sp=$(( MODULE_SPACING / 2 ))
  local rem_sp=$(( MODULE_SPACING - half_sp ))
  spacing_css="
window#waybar #custom-launcher,
window#waybar #workspaces,
window#waybar #window,
window#waybar #clock,
window#waybar #cpu,
window#waybar #memory,
window#waybar #disk,
window#waybar #custom-gpu,
window#waybar #temperature,
window#waybar #network,
window#waybar #bluetooth,
window#waybar #custom-brightness,
window#waybar #pulseaudio,
window#waybar #custom-media,
window#waybar #tray,
window#waybar #custom-notif,
window#waybar #custom-control,
window#waybar #custom-power {
  margin-left: ${half_sp}px;
  margin-right: ${rem_sp}px;
}"

  write_file_atomic "$WAYBAR_OVR_CSS" <<EOF
/* Auto-generated by eww-wayland/scripts/settings-ctl.sh */
* {
  font-family: "${FONT_FAMILY}", "JetBrainsMono Nerd Font", "Noto Sans CJK JP", monospace;
  ${font_size_css}
}
window#waybar,
window#waybar *,
tooltip,
tooltip * {
  font-family: "${FONT_FAMILY}", "JetBrainsMono Nerd Font", "Noto Sans CJK JP", monospace;
}
window#waybar #custom-launcher {
  font-family: "JetBrainsMono Nerd Font Propo", "JetBrainsMono Nerd Font", monospace;
}
window#waybar #custom-control,
window#waybar #custom-power {
  font-family: "JetBrainsMono Nerd Font", monospace;
}
${preset_css}
${ws_css}
${spacing_css}
${spacer_css}
EOF
}

detect_cpu_hwmon_path() {
  local h hname
  for h in /sys/class/hwmon/hwmon*; do
    [ -r "$h/name" ] || continue
    IFS= read -r hname < "$h/name" || continue
    case "$hname" in
      k10temp|coretemp|zenpower)
        [ -r "$h/temp1_input" ] && { printf '%s' "$h/temp1_input"; return 0; }
        ;;
    esac
  done
  printf '%s' "/sys/class/hwmon/hwmon1/temp1_input"
}

generate_waybar_config() {
  load_vars
  local bar_h huion_h bar_mx bar_mt bar_mb bar_spacing
  case "$PRESET" in
    islands) bar_h=38; huion_h=34; bar_mx=15; bar_mt=8; bar_mb=0 ;;
    docked)  bar_h=36; huion_h=32; bar_mx=0;  bar_mt=0; bar_mb=0 ;;
    compact) bar_h=30; huion_h=28; bar_mx=10; bar_mt=4; bar_mb=0 ;;
    pills)   bar_h=38; huion_h=34; bar_mx=12; bar_mt=8; bar_mb=0 ;;
    *)       bar_h=40; huion_h=34; bar_mx=15; bar_mt=8; bar_mb=0 ;;
  esac
  bar_spacing="$MODULE_SPACING"

  if [ "$BAR_POSITION" = "bottom" ]; then
    bar_mb="$bar_mt"
    bar_mt=0
  fi

  # Build dynamic clock format from Hub Clock settings
  local time_fmt date_part full_date
  if [ "$CLOCK_24H" = "true" ]; then
    [ "$CLOCK_SECONDS" = "true" ] && time_fmt="%H:%M:%S" || time_fmt="%H:%M"
  else
    [ "$CLOCK_SECONDS" = "true" ] && time_fmt="%I:%M:%S %p" || time_fmt="%I:%M %p"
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

  # Map Bar Studio module IDs directly to Waybar module names across Left / Center / Right
  local zones_json
  zones_json="$(jq -c '
    def wb_name($k):
      if $k == "launcher" then "custom/launcher"
      elif $k == "workspaces" then "hyprland/workspaces"
      elif $k == "window" then "hyprland/window"
      elif $k == "clock" then "clock"
      elif $k == "media" then "custom/media"
      elif $k == "cpu" then "cpu"
      elif $k == "memory" then "memory"
      elif $k == "disk" then "disk"
      elif $k == "gpu" then "custom/gpu"
      elif $k == "temperature" then "temperature"
      elif $k == "network" then "network"
      elif $k == "bluetooth" then "bluetooth"
      elif $k == "brightness" then "custom/brightness"
      elif $k == "volume" then "pulseaudio"
      elif $k == "tray" then "tray"
      elif $k == "notif" then "custom/notif"
      elif $k == "control" then "custom/control"
      elif $k == "power" then "custom/power"
      elif ($k | test("^spacer#[0-9]+$")) then "custom/\($k)"
      elif ($k | test("^divider#[0-9]+$")) then "custom/sep#\($k | sub("^divider#"; ""))"
      else empty end;
    (.bar_layout // {
      left: ["launcher","workspaces","window","cpu","memory"],
      center: ["clock"],
      right: ["media","disk","volume","notif","control","power"],
      hidden: ["tray","gpu","temperature","network","bluetooth","brightness"]
    }) as $bl |
    {
      left: [($bl.left // [])[] | wb_name(.)],
      center: [($bl.center // [])[] | wb_name(.)],
      right: [($bl.right // [])[] | wb_name(.)]
    }
  ' "$SETTINGS_FILE" 2>/dev/null || echo '{"left":["custom/launcher","hyprland/workspaces","hyprland/window"],"center":["clock"],"right":["pulseaudio","custom/notif","custom/control","custom/power"]}')"

  local left_arr center_arr right_arr
  left_arr="$(jq -c '.left' <<< "$zones_json")"
  center_arr="$(jq -c '.center' <<< "$zones_json")"
  right_arr="$(jq -c '.right' <<< "$zones_json")"

  # Workspace widget style (tooltips strictly disabled)
  local ws_obj
  case "$WS_STYLE" in
    dots)
      ws_obj='{"format":"{icon}","tooltip":false,"format-icons":{"active":"●","default":"•","empty":"·","urgent":"●"},"all-outputs":false,"active-only":false,"sort-by":"number","on-click":"activate","on-scroll-up":"hyprctl dispatch workspace m+1","on-scroll-down":"hyprctl dispatch workspace m-1"}'
      ;;
    pill)
      ws_obj='{"format":"{icon}","tooltip":false,"format-icons":{"active":"━━","default":"•","empty":"·","urgent":"━━"},"all-outputs":false,"active-only":false,"sort-by":"number","on-click":"activate","on-scroll-up":"hyprctl dispatch workspace m+1","on-scroll-down":"hyprctl dispatch workspace m-1"}'
      ;;
    *)
      ws_obj='{"format":"{name}","tooltip":false,"all-outputs":false,"active-only":false,"sort-by":"number","on-click":"activate","on-scroll-up":"hyprctl dispatch workspace m+1","on-scroll-down":"hyprctl dispatch workspace m-1"}'
      ;;
  esac

  local cpu_hwmon
  cpu_hwmon="$(detect_cpu_hwmon_path)"

  local clock_fmt="<span font='JetBrainsMono Nerd Font 11' foreground='${ACCENT_HEX}'>󰥔</span>  {:${full_date}}"
  local cal_months="<span color='${ACCENT_HEX}'><b>{}</b></span>"
  local cal_days="<span color='${FG_HEX}'>{}</span>"
  local cal_weekdays="<span color='${MUTED_HEX}'><b>{}</b></span>"
  local cal_today="<span color='#${BG_HEX}' background='${ACCENT_HEX}'><b> {} </b></span>"
  local cpu_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${BLUE_HEX}'></span> {usage:2}%"
  local mem_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${GREEN_HEX}'>󰍛</span> {percentage:2}%"
  local disk_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${PURPLE_HEX}'>󰋊</span> {percentage_used:2}%"
  local vol_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${CYAN_HEX}'>{icon}</span> {volume:3}%"
  local mute_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${ALERT_HEX}'>󰝟</span> <span foreground='${ALERT_HEX}'>MUTE</span>"
  local temp_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${ACCENT_HEX}'></span> {temperatureC}°C"
  local temp_crit_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${ALERT_HEX}'></span> {temperatureC}°C"
  local net_wifi_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${BLUE_HEX}'>󰖩</span> {essid}"
  local net_eth_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${BLUE_HEX}'>󰈀</span> Eth"
  local net_disc_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${ALERT_HEX}'>󰖪</span> Off"
  local bt_on_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${CYAN_HEX}'>󰂯</span> {status}"
  local bt_conn_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${CYAN_HEX}'>󰂱</span> {device_alias}"
  local bt_off_fmt="<span font='JetBrainsMono Nerd Font Propo 11' foreground='${MUTED_HEX}'>󰂲</span> Off"

  local shared_modules
  shared_modules="$(jq -cn \
    --argjson ws "$ws_obj" \
    --arg clock_fmt "$clock_fmt" \
    --arg months "$cal_months" \
    --arg days "$cal_days" \
    --arg weekdays "$cal_weekdays" \
    --arg today "$cal_today" \
    --arg cpu_fmt "$cpu_fmt" \
    --arg mem_fmt "$mem_fmt" \
    --arg disk_fmt "$disk_fmt" \
    --arg vol_fmt "$vol_fmt" \
    --arg mute_fmt "$mute_fmt" \
    --arg cpu_hwmon "$cpu_hwmon" \
    --arg temp_fmt "$temp_fmt" \
    --arg temp_crit_fmt "$temp_crit_fmt" \
    --arg net_wifi_fmt "$net_wifi_fmt" \
    --arg net_eth_fmt "$net_eth_fmt" \
    --arg net_disc_fmt "$net_disc_fmt" \
    --arg bt_on_fmt "$bt_on_fmt" \
    --arg bt_conn_fmt "$bt_conn_fmt" \
    --arg bt_off_fmt "$bt_off_fmt" \
    '{
      "custom/launcher": {
        format: "",
        tooltip: false,
        "on-click": "rofi -show drun -theme \"$HOME/.config/rofi/launcher.rasi\"",
        "on-click-right": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-settings"
      },
      "hyprland/workspaces": $ws,
      "hyprland/window": {
        format: "{class}",
        tooltip: false,
        "max-length": 18,
        "separate-outputs": true,
        rewrite: { "": "Desktop" }
      },
      clock: {
        interval: 1,
        locale: "en_US.UTF-8",
        format: $clock_fmt,
        tooltip: false,
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-cal"
      },
      "custom/media": {
        "return-type": "json",
        tooltip: false,
        exec: "$HOME/.config/waybar/scripts/bar-media.sh",
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-media",
        "on-click-right": "$HOME/.config/eww-wayland/scripts/media-ctl.sh play-pause",
        "on-click-middle": "$HOME/.config/eww-wayland/scripts/media-ctl.sh prev",
        "on-scroll-up": "$HOME/.config/eww-wayland/scripts/media-ctl.sh next",
        "on-scroll-down": "$HOME/.config/eww-wayland/scripts/media-ctl.sh prev"
      },
      "custom/replay": {
        interval: 2,
        "return-type": "json",
        tooltip: false,
        exec: "$HOME/.config/eww-wayland/scripts/replay-ctl.sh waybar",
        "on-click": "$HOME/.config/eww-wayland/scripts/replay-ctl.sh waybar-click",
        "on-click-right": "$HOME/.config/eww-wayland/scripts/replay-ctl.sh stop"
      },
      cpu: {
        interval: 2,
        format: $cpu_fmt,
        tooltip: false,
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-sys cpu"
      },
      memory: {
        interval: 2,
        format: $mem_fmt,
        tooltip: false,
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-sys memory"
      },
      disk: {
        interval: 30,
        path: "/",
        format: $disk_fmt,
        tooltip: false,
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-sys disk",
        "on-click-right": "alacritty -e yazi \"$HOME\""
      },
      "custom/gpu": {
        interval: 3,
        "return-type": "json",
        tooltip: false,
        exec: "$HOME/.config/waybar/scripts/bar-gpu.sh",
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-sys"
      },
      temperature: {
        interval: 3,
        "hwmon-path": $cpu_hwmon,
        "critical-threshold": 82,
        format: $temp_fmt,
        "format-critical": $temp_crit_fmt,
        tooltip: false,
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-sys"
      },
      network: {
        interval: 5,
        "format-wifi": $net_wifi_fmt,
        "format-ethernet": $net_eth_fmt,
        "format-disconnected": $net_disc_fmt,
        tooltip: false,
        "on-click": "$HOME/.config/eww-wayland/scripts/control-ctl.sh net-config"
      },
      bluetooth: {
        format: $bt_on_fmt,
        "format-connected": $bt_conn_fmt,
        "format-disabled": $bt_off_fmt,
        "format-off": $bt_off_fmt,
        tooltip: false,
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-control bt"
      },
      "custom/brightness": {
        interval: 2,
        "return-type": "json",
        tooltip: false,
        exec: "$HOME/.config/waybar/scripts/bar-brightness.sh",
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-control",
        "on-scroll-up": "$HOME/.config/eww-wayland/scripts/osd.sh bright-up",
        "on-scroll-down": "$HOME/.config/eww-wayland/scripts/osd.sh bright-down"
      },
      pulseaudio: {
        "scroll-step": 5,
        "max-volume": 150,
        format: $vol_fmt,
        "format-muted": $mute_fmt,
        "format-icons": { default: ["󰕿", "󰖀", "󰕾"] },
        tooltip: false,
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-audio",
        "on-click-middle": "$HOME/.config/eww-wayland/scripts/control-ctl.sh next-sink",
        "on-click-right": "pactl set-sink-mute @DEFAULT_SINK@ toggle",
        "on-scroll-up": "$HOME/.config/eww-wayland/scripts/audio-ctl.sh step-up 5",
        "on-scroll-down": "$HOME/.config/eww-wayland/scripts/audio-ctl.sh step-down 5"
      },
      tray: {
        "icon-size": 16,
        spacing: 8,
        tooltip: false
      },
      "custom/notif": {
        interval: 2,
        "return-type": "json",
        tooltip: false,
        exec: "$HOME/.config/waybar/scripts/bar-notif.sh",
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-notif",
        "on-click-right": "dunstctl set-paused toggle"
      },
      "custom/control": {
        format: "󰕮",
        tooltip: false,
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-control",
        "on-click-right": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-settings"
      },
      "custom/power": {
        format: "⏻",
        tooltip: false,
        "on-click": "$HOME/.config/eww-wayland/scripts/popup-toggle.sh arzon-power"
      }
    }')"

  local dynamic_spacer_defs
  dynamic_spacer_defs="$(jq -c '
    ([(.bar_layout.left // []), (.bar_layout.center // []), (.bar_layout.right // [])] | add // []) |
    reduce .[] as $k ({};
      if ($k | test("^spacer#[0-9]+$")) then
        .["custom/\($k)"] = { format: " ", tooltip: false }
      elif ($k | test("^divider#[0-9]+$")) then
        .["custom/sep#\($k | sub("^divider#"; ""))"] = { format: "│", tooltip: false }
      else . end
    )
  ' "$SETTINGS_FILE" 2>/dev/null || echo '{}')"

  local main_bar huion_bar
  main_bar="$(jq -cn \
    --arg pos "$BAR_POSITION" \
    --argjson h "$bar_h" \
    --argjson mx "$bar_mx" \
    --argjson mt "$bar_mt" \
    --argjson mb "$bar_mb" \
    --argjson sp "$bar_spacing" \
    --argjson ml "$left_arr" \
    --argjson mc "$center_arr" \
    --argjson mr "$right_arr" \
    --argjson mods "$shared_modules" \
    --argjson spdefs "$dynamic_spacer_defs" \
    '{
      name: "main",
      output: "DP-2",
      layer: "top",
      position: $pos,
      height: $h,
      "margin-top": $mt,
      "margin-bottom": $mb,
      "margin-left": $mx,
      "margin-right": $mx,
      spacing: $sp,
      "fixed-center": true,
      "modules-left": $ml,
      "modules-center": $mc,
      "modules-right": (["custom/replay"] + $mr)
    } + $mods + $spdefs')"

  huion_bar="$(jq -cn \
    --arg pos "$BAR_POSITION" \
    --argjson h "$huion_h" \
    --argjson mx "$bar_mx" \
    --argjson mt "$bar_mt" \
    --argjson mb "$bar_mb" \
    --argjson sp "$bar_spacing" \
    --argjson ml "$left_arr" \
    --argjson mc "$center_arr" \
    --argjson mr "$right_arr" \
    --argjson mods "$shared_modules" \
    --argjson spdefs "$dynamic_spacer_defs" \
    '{
      name: "huion",
      output: "HDMI-A-1",
      layer: "top",
      position: $pos,
      height: $h,
      "margin-top": $mt,
      "margin-bottom": $mb,
      "margin-left": $mx,
      "margin-right": $mx,
      spacing: $sp,
      "fixed-center": true,
      "modules-left": $ml,
      "modules-center": $mc,
      "modules-right": (["custom/replay"] + $mr)
    } + $mods + $spdefs')"

  printf '%s\n' "$main_bar" | write_file_atomic "$WAYBAR_MAIN_JSON"
  printf '%s\n' "$huion_bar" | write_file_atomic "$WAYBAR_HUION_JSON"
  jq -cn --argjson m "$main_bar" --argjson h "$huion_bar" '[$m, $h]' | write_file_atomic "$WAYBAR_CONFIG_JSON"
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
ARZON_MEDIA_ZONE='${ZONE_MEDIA}'
EOF
}

generate_hypr_override() {
  load_vars
  local anim_speed anim_out active_hex inactive_hex
  local monitor_block="" tablet_block="" cursor_env_block=""
  local tablet_name
  tablet_name="$(detect_huion_tablet_name)"

  # Map anim_duration (60..300ms) -> Hyprland decisecond speed (1.2..6.0)
  anim_speed="$(awk -v ms="$ANIM_DURATION" 'BEGIN { v = ms / 50.0; if (v < 1.0) v = 1.0; if (v > 6.0) v = 6.0; printf "%.1f", v }')"
  anim_out="$(awk -v ms="$ANIM_DURATION" 'BEGIN { v = (ms / 50.0) * 0.85; if (v < 0.8) v = 0.8; if (v > 5.0) v = 5.0; printf "%.1f", v }')"
  active_hex="${ACCENT_HEX#\#}"
  inactive_hex="${SURF_HOV_HEX#\#}"
  [ "${#active_hex}" -ne 6 ] && active_hex="ded6cc"
  [ "${#inactive_hex}" -ne 6 ] && inactive_hex="262424"

  # Enable hyprcursor ONLY when the selected theme ships hyprcursors/manifest.hl;
  # for XCursor-only themes (Bibata, Adwaita), explicitly disable hyprcursor and clear
  # HYPRCURSOR_THEME so a previously loaded hyprcursor never shadows XCursor live.
  if cursor_has_hyprcursor "$CURSOR_THEME"; then
    cursor_env_block="env = XCURSOR_THEME,${CURSOR_THEME}
env = XCURSOR_SIZE,${CURSOR_SIZE}
env = HYPRCURSOR_THEME,${CURSOR_THEME}
env = HYPRCURSOR_SIZE,${CURSOR_SIZE}
cursor {
    enable_hyprcursor = true
}"
  else
    cursor_env_block="env = XCURSOR_THEME,${CURSOR_THEME}
env = XCURSOR_SIZE,${CURSOR_SIZE}
env = HYPRCURSOR_THEME,
env = HYPRCURSOR_SIZE,${CURSOR_SIZE}
cursor {
    enable_hyprcursor = false
}
exec-once = hyprctl setcursor ${CURSOR_THEME} ${CURSOR_SIZE}"
  fi

  local disp_mode="" hs=""
  [ -r "$HUION_DISPLAY_MODE_FILE" ] && IFS= read -r disp_mode < "$HUION_DISPLAY_MODE_FILE" || disp_mode=""
  [ -r "$HUION_STATE_FILE" ] && IFS= read -r hs < "$HUION_STATE_FILE" || hs=""

  if [ "$hs" = "disabled" ]; then
    monitor_block="monitor = DP-2, 1920x1080@179.96, 0x0, 1
monitor = HDMI-A-1, disable"
  else
    case "$disp_mode" in
      mirror)
        monitor_block="monitor = DP-2, 1920x1080@179.96, 0x0, 1
monitor = HDMI-A-1, 1920x1080@60, auto, 1, mirror, DP-2"
        ;;
      huion-only)
        monitor_block="monitor = HDMI-A-1, 1920x1080@60, 0x0, 1
monitor = DP-2, disable"
        ;;
      extend|"")
        if [ "$hs" = "active" ] || [ "$disp_mode" = "extend" ]; then
          monitor_block="monitor = DP-2, 1920x1080@179.96, 0x0, 1
monitor = HDMI-A-1, 1920x1080@60, 1920x0, 1"
        fi
        ;;
    esac
  fi

  local hto="" hrot="0" tab_transform=0 tab_lh="false"
  if [ -r "$HUION_TABLET_OUT_FILE" ]; then
    IFS= read -r hto < "$HUION_TABLET_OUT_FILE" || hto=""
  elif [ -r "$HUION_MAPPED_FILE" ]; then
    local hm=""
    IFS= read -r hm < "$HUION_MAPPED_FILE" || hm=""
    [ "$hm" = "true" ] && hto="HDMI-A-1"
  fi
  if [ -r "$HUION_ROTATION_FILE" ]; then
    IFS= read -r hrot < "$HUION_ROTATION_FILE" || hrot="0"
  fi
  if [ "$hrot" = "180" ]; then
    tab_transform=2
    tab_lh="true"
  fi

  case "$hto" in
    HDMI-A-1|DP-2)
      tablet_block="input:tablet:output = ${hto}
input:tablet:transform = ${tab_transform}
input:tablet:left_handed = ${tab_lh}
device {
    name = ${tablet_name}
    output = ${hto}
    transform = ${tab_transform}
    left_handed = ${tab_lh}
}"
      ;;
    *)
      tablet_block="input:tablet:transform = ${tab_transform}
input:tablet:left_handed = ${tab_lh}
device {
    name = ${tablet_name}
    transform = ${tab_transform}
    left_handed = ${tab_lh}
}"
      ;;
  esac

  write_file_atomic "$HYPR_OVR" <<EOF
# Auto-generated by eww-wayland/scripts/settings-ctl.sh
# Sourced at the end of hyprland.conf to persist Hub settings across reloads/reboots.

${cursor_env_block}

general {
    col.active_border = rgba(${active_hex}ff)
    col.inactive_border = rgba(${inactive_hex}aa)
}

decoration {
    rounding = ${BORDER_RADIUS}
}

animations {
    animation = windows, 1, ${anim_speed}, arzonEase, popin 94%
    animation = windowsOut, 1, ${anim_out}, arzonEase, popin 94%
    animation = border, 1, ${anim_speed}, arzonEase
    animation = fade, 1, ${anim_speed}, arzonEase
    animation = workspaces, 1, ${anim_speed}, arzonEase, slide
}
${monitor_block:+
${monitor_block}}
${tablet_block:+
${tablet_block}}
EOF
}

generate_alacritty_theme() {
  local surf_hex_now border_hex_now surf_hov_now
  surf_hex_now="$(rgb_csv_to_hex "$SURF_RGB")"
  surf_hov_now="$(rgb_csv_to_hex "$SURF_HOV_RGB")"
  border_hex_now="$(rgb_csv_to_hex "$BORDER_RGB")"

  write_file_atomic "$ALACRITTY_THEME" <<EOF
# Auto-generated by eww-wayland/scripts/settings-ctl.sh
[font]
normal = { family = "${FONT_FAMILY}" }

[colors.primary]
background = "#${BG_HEX#\#}"
foreground = "${FG_HEX}"

[colors.cursor]
text = "${ACCENT_FG}"
cursor = "${ACCENT_HEX}"

[colors.selection]
text = "${FG_HEX}"
background = "#${surf_hov_now#\#}"

[colors.normal]
black = "#${surf_hex_now#\#}"
red = "${ALERT_HEX}"
green = "${GREEN_HEX}"
yellow = "${ACCENT_HEX}"
blue = "${BLUE_HEX}"
magenta = "${PURPLE_HEX}"
cyan = "${CYAN_HEX}"
white = "${FG_HEX}"

[colors.bright]
black = "${MUTED_HEX}"
red = "${ALERT_HEX}"
green = "${GREEN_HEX}"
yellow = "${ACCENT_HEX}"
blue = "${BLUE_HEX}"
magenta = "${PURPLE_HEX}"
cyan = "${CYAN_HEX}"
white = "#${border_hex_now#\#}"
EOF
}

generate_hyprlock_colors() {
  local surf_alpha
  surf_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v=(o/100)-0.08; if(v<0.55) v=0.55; printf "%.2f", v }')"

  write_file_atomic "$HYPRLOCK_COLORS" <<EOF
# Auto-generated by eww-wayland/scripts/settings-ctl.sh
\$arzon_bg = rgb(${BG_HEX#\#})
\$arzon_surface = rgba(${SURF_RGB}, ${surf_alpha})
\$arzon_border = rgba(${BORDER_RGB}, 0.28)
\$arzon_fg = rgb(${FG_HEX#\#})
\$arzon_muted = rgb(${MUTED_HEX#\#})
\$arzon_accent = rgb(${ACCENT_HEX#\#})
\$arzon_blue = rgb(${BLUE_HEX#\#})
\$arzon_alert = rgb(${ALERT_HEX#\#})
\$arzon_font = ${FONT_FAMILY}
\$arzon_radius = ${BORDER_RADIUS}
EOF
}

generate_theme_scss() {
  load_vars
  local alpha surf_alpha hover_alpha tile_radius inner_radius old_hash="" new_hash=""
  local cyan_rgb alert_rgb muted_rgb
  [ -f "$THEME_SCSS" ] && old_hash="$(sha256sum "$THEME_SCSS" 2>/dev/null | cut -d' ' -f1)"
  alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { printf "%.2f", o / 100 }')"
  surf_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v=(o/100)-0.08; if(v<0.55) v=0.55; printf "%.2f", v }')"
  hover_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v=(o/100)+0.06; if(v>0.98) v=0.98; printf "%.2f", v }')"
  tile_radius=$(( BORDER_RADIUS > 2 ? BORDER_RADIUS - 2 : BORDER_RADIUS ))
  inner_radius=$(( BORDER_RADIUS > 4 ? BORDER_RADIUS - 4 : BORDER_RADIUS ))
  cyan_rgb="$(hex_to_rgb_csv "$CYAN_HEX")"
  alert_rgb="$(hex_to_rgb_csv "$ALERT_HEX")"
  muted_rgb="$(hex_to_rgb_csv "$MUTED_HEX")"

  write_file_atomic "$THEME_SCSS" <<EOF
/* Auto-generated by eww-wayland/scripts/settings-ctl.sh */
\$arzon-bg: rgba(${BG_RGB}, ${alpha});
\$arzon-surface: rgba(${SURF_RGB}, ${surf_alpha});
\$arzon-surface-hover: rgba(${SURF_HOV_RGB}, ${hover_alpha});
\$arzon-border: rgba(${BORDER_RGB}, 0.16);
\$arzon-border-soft: rgba(${BORDER_RGB}, 0.09);
\$arzon-track: rgba(${BORDER_RGB}, 0.22);
\$arzon-fg: ${FG_HEX};
\$arzon-muted: ${MUTED_HEX};
\$arzon-cal-other: rgba(${muted_rgb}, 0.58);
\$arzon-accent: ${ACCENT_HEX};
\$arzon-accent-fg: ${ACCENT_FG};
\$arzon-accent-tint: rgba(${ACCENT_RGB}, 0.18);
\$arzon-accent-border: rgba(${ACCENT_RGB}, 0.55);
\$arzon-blue: ${BLUE_HEX};
\$arzon-cyan: ${CYAN_HEX};
\$arzon-cyan-tint: rgba(${cyan_rgb}, 0.16);
\$arzon-green: ${GREEN_HEX};
\$arzon-purple: ${PURPLE_HEX};
\$arzon-alert: ${ALERT_HEX};
\$arzon-alert-tint: rgba(${alert_rgb}, 0.18);
\$arzon-alert-border: rgba(${alert_rgb}, 0.55);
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
  generate_alacritty_theme
  generate_hyprlock_colors
  generate_waybar_colors
  generate_waybar_override_css
  generate_waybar_config
  generate_bar_colors_env
}

generate_dunst_override() {
  load_vars
  local hex_alpha dunst_bg dunst_crit_bg
  hex_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { printf "%02x", int((o * 255 / 100) + 0.5) }')"
  dunst_bg="#${BG_HEX}${hex_alpha}"
  dunst_crit_bg="#${BG_HEX}f2"

  write_file_atomic "$DUNST_THEME" <<EOF
# Auto-generated by eww-wayland/scripts/settings-ctl.sh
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

generate_gtk_theme() {
  load_vars
  local surf_hex_now surf_hov_now bg_hex surf_hex surf_hov_hex
  local gtk_alpha win_bg surf_bg border_col shade_col scroll_out
  surf_hex_now="$(rgb_csv_to_hex "$SURF_RGB")"
  surf_hov_now="$(rgb_csv_to_hex "$SURF_HOV_RGB")"
  bg_hex="#${BG_HEX#\#}"
  surf_hex="#${surf_hex_now#\#}"
  surf_hov_hex="#${surf_hov_now#\#}"

  gtk_alpha="$(awk -v o="$GLASS_OPACITY" 'BEGIN { v = o / 100.0; if (v < 0.78) v = 0.78; printf "%.2f", v }')"
  if [ "$GLASS_OPACITY" -ge 100 ]; then
    win_bg="$bg_hex"
    surf_bg="$surf_hex"
  else
    win_bg="rgba(${BG_RGB}, ${gtk_alpha})"
    surf_bg="rgba(${SURF_RGB}, ${gtk_alpha})"
  fi
  border_col="rgba(${BORDER_RGB}, 0.22)"
  shade_col="rgba(0, 0, 0, 0.36)"
  scroll_out="rgba(${BG_RGB}, 0.50)"

  # GTK3 user CSS (triggers GFileMonitor live reload via gtk-overlay patch).
  # Uses @define-color tokens only (no bare * selectors) so Waybar and Eww remain unaffected.
  write_file_atomic "$GTK3_CSS" <<EOF
/* Auto-generated by eww-wayland/scripts/settings-ctl.sh */
/* Libadwaita / adw-gtk3-dark palette tokens */
@define-color accent_bg_color ${ACCENT_HEX};
@define-color accent_fg_color ${ACCENT_FG};
@define-color accent_color ${ACCENT_HEX};
@define-color destructive_bg_color ${ALERT_HEX};
@define-color destructive_fg_color #f4f1ec;
@define-color destructive_color ${ALERT_HEX};
@define-color success_bg_color ${GREEN_HEX};
@define-color success_fg_color ${bg_hex};
@define-color success_color ${GREEN_HEX};
@define-color warning_bg_color ${BLUE_HEX};
@define-color warning_fg_color ${ACCENT_FG};
@define-color warning_color ${BLUE_HEX};
@define-color error_bg_color ${ALERT_HEX};
@define-color error_fg_color #f4f1ec;
@define-color error_color ${ALERT_HEX};

@define-color window_bg_color ${win_bg};
@define-color window_fg_color ${FG_HEX};
@define-color view_bg_color ${bg_hex};
@define-color view_fg_color ${FG_HEX};
@define-color headerbar_bg_color ${surf_bg};
@define-color headerbar_fg_color ${FG_HEX};
@define-color headerbar_border_color ${border_col};
@define-color headerbar_backdrop_color ${win_bg};
@define-color headerbar_shade_color ${shade_col};
@define-color headerbar_darker_shade_color ${shade_col};
@define-color sidebar_bg_color ${surf_bg};
@define-color sidebar_fg_color ${FG_HEX};
@define-color sidebar_backdrop_color ${win_bg};
@define-color sidebar_border_color ${border_col};
@define-color sidebar_shade_color ${shade_col};
@define-color secondary_sidebar_bg_color ${surf_hov_hex};
@define-color secondary_sidebar_fg_color ${FG_HEX};
@define-color secondary_sidebar_backdrop_color ${surf_hex};
@define-color secondary_sidebar_border_color ${border_col};
@define-color secondary_sidebar_shade_color ${shade_col};
@define-color card_bg_color ${surf_hex};
@define-color card_fg_color ${FG_HEX};
@define-color card_shade_color ${shade_col};
@define-color dialog_bg_color ${surf_hex};
@define-color dialog_fg_color ${FG_HEX};
@define-color popover_bg_color ${surf_hex};
@define-color popover_fg_color ${FG_HEX};
@define-color popover_shade_color ${shade_col};
@define-color thumbnail_bg_color ${surf_hex};
@define-color thumbnail_fg_color ${FG_HEX};
@define-color shade_color ${shade_col};
@define-color scrollbar_outline_color ${scroll_out};
@define-color borders ${border_col};

/* Classic GTK3 fallback color tokens */
@define-color theme_bg_color ${bg_hex};
@define-color theme_fg_color ${FG_HEX};
@define-color theme_base_color ${bg_hex};
@define-color theme_text_color ${FG_HEX};
@define-color theme_selected_bg_color ${ACCENT_HEX};
@define-color theme_selected_fg_color ${ACCENT_FG};
@define-color theme_unfocused_bg_color ${bg_hex};
@define-color theme_unfocused_fg_color ${MUTED_HEX};
@define-color theme_unfocused_base_color ${bg_hex};
@define-color theme_unfocused_text_color ${MUTED_HEX};
@define-color theme_unfocused_selected_bg_color ${surf_hov_hex};
@define-color theme_unfocused_selected_fg_color ${FG_HEX};
@define-color insensitive_bg_color ${surf_hex};
@define-color insensitive_fg_color ${MUTED_HEX};
@define-color insensitive_base_color ${bg_hex};
@define-color unfocused_borders ${border_col};
@define-color content_view_bg ${bg_hex};
EOF

  # GTK4 / Libadwaita 1.6+ user CSS (triggers GFileMonitor live reload via gtk-overlay patch).
  write_file_atomic "$GTK4_CSS" <<EOF
/* Auto-generated by eww-wayland/scripts/settings-ctl.sh */
@define-color accent_bg_color ${ACCENT_HEX};
@define-color accent_fg_color ${ACCENT_FG};
@define-color accent_color ${ACCENT_HEX};
@define-color destructive_bg_color ${ALERT_HEX};
@define-color destructive_fg_color #f4f1ec;
@define-color destructive_color ${ALERT_HEX};
@define-color success_bg_color ${GREEN_HEX};
@define-color success_fg_color ${bg_hex};
@define-color success_color ${GREEN_HEX};
@define-color warning_bg_color ${BLUE_HEX};
@define-color warning_fg_color ${ACCENT_FG};
@define-color warning_color ${BLUE_HEX};
@define-color error_bg_color ${ALERT_HEX};
@define-color error_fg_color #f4f1ec;
@define-color error_color ${ALERT_HEX};

@define-color window_bg_color ${win_bg};
@define-color window_fg_color ${FG_HEX};
@define-color view_bg_color ${bg_hex};
@define-color view_fg_color ${FG_HEX};
@define-color headerbar_bg_color ${surf_bg};
@define-color headerbar_fg_color ${FG_HEX};
@define-color headerbar_border_color ${border_col};
@define-color headerbar_backdrop_color ${win_bg};
@define-color headerbar_shade_color ${shade_col};
@define-color headerbar_darker_shade_color ${shade_col};
@define-color sidebar_bg_color ${surf_bg};
@define-color sidebar_fg_color ${FG_HEX};
@define-color sidebar_backdrop_color ${win_bg};
@define-color sidebar_border_color ${border_col};
@define-color sidebar_shade_color ${shade_col};
@define-color secondary_sidebar_bg_color ${surf_hov_hex};
@define-color secondary_sidebar_fg_color ${FG_HEX};
@define-color secondary_sidebar_backdrop_color ${surf_hex};
@define-color secondary_sidebar_border_color ${border_col};
@define-color secondary_sidebar_shade_color ${shade_col};
@define-color card_bg_color ${surf_hex};
@define-color card_fg_color ${FG_HEX};
@define-color card_shade_color ${shade_col};
@define-color dialog_bg_color ${surf_hex};
@define-color dialog_fg_color ${FG_HEX};
@define-color popover_bg_color ${surf_hex};
@define-color popover_fg_color ${FG_HEX};
@define-color popover_shade_color ${shade_col};
@define-color thumbnail_bg_color ${surf_hex};
@define-color thumbnail_fg_color ${FG_HEX};
@define-color shade_color ${shade_col};
@define-color scrollbar_outline_color ${scroll_out};
@define-color borders ${border_col};

:root {
  --accent-bg-color: ${ACCENT_HEX};
  --accent-fg-color: ${ACCENT_FG};
  --accent-color: ${ACCENT_HEX};
  --destructive-bg-color: ${ALERT_HEX};
  --destructive-fg-color: #f4f1ec;
  --destructive-color: ${ALERT_HEX};
  --success-bg-color: ${GREEN_HEX};
  --success-fg-color: ${bg_hex};
  --success-color: ${GREEN_HEX};
  --warning-bg-color: ${BLUE_HEX};
  --warning-fg-color: ${ACCENT_FG};
  --warning-color: ${BLUE_HEX};
  --error-bg-color: ${ALERT_HEX};
  --error-fg-color: #f4f1ec;
  --error-color: ${ALERT_HEX};

  --window-bg-color: ${win_bg};
  --window-fg-color: ${FG_HEX};
  --view-bg-color: ${bg_hex};
  --view-fg-color: ${FG_HEX};
  --headerbar-bg-color: ${surf_bg};
  --headerbar-fg-color: ${FG_HEX};
  --headerbar-border-color: ${border_col};
  --headerbar-backdrop-color: ${win_bg};
  --headerbar-shade-color: ${shade_col};
  --headerbar-darker-shade-color: ${shade_col};
  --sidebar-bg-color: ${surf_bg};
  --sidebar-fg-color: ${FG_HEX};
  --sidebar-backdrop-color: ${win_bg};
  --sidebar-border-color: ${border_col};
  --sidebar-shade-color: ${shade_col};
  --secondary-sidebar-bg-color: ${surf_hov_hex};
  --secondary-sidebar-fg-color: ${FG_HEX};
  --secondary-sidebar-backdrop-color: ${surf_hex};
  --secondary-sidebar-border-color: ${border_col};
  --secondary-sidebar-shade-color: ${shade_col};
  --card-bg-color: ${surf_hex};
  --card-fg-color: ${FG_HEX};
  --card-shade-color: ${shade_col};
  --dialog-bg-color: ${surf_hex};
  --dialog-fg-color: ${FG_HEX};
  --popover-bg-color: ${surf_hex};
  --popover-fg-color: ${FG_HEX};
  --popover-shade-color: ${shade_col};
  --thumbnail-bg-color: ${surf_hex};
  --thumbnail-fg-color: ${FG_HEX};
  --overview-bg-color: ${surf_hex};
  --overview-fg-color: ${FG_HEX};
  --border-color: ${border_col};
  --shade-color: ${shade_col};
  --scrollbar-outline-color: ${scroll_out};
}

window.csd {
  border-radius: ${BORDER_RADIUS}px;
}
EOF

  # Ensure writable settings.ini (replaces any legacy Nix store symlink atomically)
  update_gtk_ini_cursor "$GTK3_INI" true
  update_gtk_ini_cursor "$GTK4_INI" false

  # Keep GSettings dark mode, theme, and icon theme synced for GTK3/GTK4/portals
  if command -v gsettings >/dev/null 2>&1; then
    local cur_cs cur_th cur_ic
    cur_cs="$(timeout 1.5 gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null || true)"
    cur_th="$(timeout 1.5 gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null || true)"
    cur_ic="$(timeout 1.5 gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null || true)"
    [ "$cur_cs" != "'prefer-dark'" ] && timeout 2 gsettings set org.gnome.desktop.interface color-scheme "prefer-dark" 2>/dev/null || true
    [ "$cur_th" != "'${GTK_THEME_NAME}'" ] && timeout 2 gsettings set org.gnome.desktop.interface gtk-theme "$GTK_THEME_NAME" 2>/dev/null || true
    [ "$cur_ic" != "'${GTK_ICON_THEME}'" ] && timeout 2 gsettings set org.gnome.desktop.interface icon-theme "$GTK_ICON_THEME" 2>/dev/null || true
  fi
}

# === Wayland Service Reloaders ===
reload_dunst() {
  command -v dunstctl >/dev/null 2>&1 && timeout 2 dunstctl reload >/dev/null 2>&1 || true
}

apply_gtk_font() {
  load_vars
  update_gtk_ini_cursor "$GTK3_INI" true
  update_gtk_ini_cursor "$GTK4_INI" false
  if command -v gsettings >/dev/null 2>&1; then
    timeout 2 gsettings set org.gnome.desktop.interface font-name "${FONT_FAMILY} 10" 2>/dev/null || true
    timeout 2 gsettings set org.gnome.desktop.interface monospace-font-name "${FONT_FAMILY} 10" 2>/dev/null || true
  fi
}

reload_waybar() {
  exec 8>"$WAYBAR_LOCK"
  flock -w 4 8 || return 0

  # Ensure dynamically generated unified config exists before spawning
  [ -s "$WAYBAR_CONFIG_JSON" ] || generate_waybar_config

  # Clean fast restart guarantees structural JSON + CSS + module changes always reload
  pkill -TERM -x ".waybar-wrapped" 2>/dev/null || true
  pkill -TERM -x "waybar" 2>/dev/null || true
  pkill -TERM -f "waybar/scripts/bar-media\.sh" 2>/dev/null || true
  for _ in $(seq 1 15); do
    pgrep -x ".waybar-wrapped" >/dev/null 2>&1 || pgrep -x "waybar" >/dev/null 2>&1 || break
    sleep 0.08
  done
  if pgrep -x ".waybar-wrapped" >/dev/null 2>&1 || pgrep -x "waybar" >/dev/null 2>&1; then
    pkill -9 -x ".waybar-wrapped" 2>/dev/null || true
    pkill -9 -x "waybar" 2>/dev/null || true
    sleep 0.05
  fi
  if pgrep -f "waybar/scripts/bar-media\.sh" >/dev/null 2>&1; then
    pkill -9 -f "waybar/scripts/bar-media\.sh" 2>/dev/null || true
  fi
  spawn_detached waybar -c "$WAYBAR_CONFIG_JSON" -s "$WAYBAR_DIR/style.css"
  exec 8>&-
}

apply_hyprland_overrides() {
  generate_hypr_override
  # Respect active Game Mode (do not re-enable animations/rounding mid-game)
  if [ -f "$GAMEMODE_FILE" ]; then
    return 0
  fi
  local anim_speed anim_out active_hex inactive_hex
  anim_speed="$(awk -v ms="$ANIM_DURATION" 'BEGIN { v = ms / 50.0; if (v < 1.0) v = 1.0; if (v > 6.0) v = 6.0; printf "%.1f", v }')"
  anim_out="$(awk -v ms="$ANIM_DURATION" 'BEGIN { v = (ms / 50.0) * 0.85; if (v < 0.8) v = 0.8; if (v > 5.0) v = 5.0; printf "%.1f", v }')"
  active_hex="${ACCENT_HEX#\#}"
  inactive_hex="${SURF_HOV_HEX#\#}"
  [ "${#active_hex}" -ne 6 ] && active_hex="ded6cc"
  [ "${#inactive_hex}" -ne 6 ] && inactive_hex="262424"

  timeout 2 hyprctl --batch "\
    keyword decoration:rounding ${BORDER_RADIUS};\
    keyword general:col.active_border rgba(${active_hex}ff);\
    keyword general:col.inactive_border rgba(${inactive_hex}aa);\
    keyword animation windows,1,${anim_speed},arzonEase,popin 94%;\
    keyword animation windowsOut,1,${anim_out},arzonEase,popin 94%;\
    keyword animation border,1,${anim_speed},arzonEase;\
    keyword animation fade,1,${anim_speed},arzonEase;\
    keyword animation workspaces,1,${anim_speed},arzonEase,slide" >/dev/null 2>&1 || true
}

update_gtk_ini_cursor() {
  local ini="$1" is_gtk3="${2:-false}"
  local tmp_content=""
  if [ -r "$ini" ]; then
    tmp_content="$(awk \
      -v theme="$CURSOR_THEME" \
      -v sz="$CURSOR_SIZE" \
      -v g3="$is_gtk3" \
      -v gtk_theme="$GTK_THEME_NAME" \
      -v icon_theme="$GTK_ICON_THEME" \
      -v font_name="${FONT_FAMILY} 10" '
      BEGIN {
        in_sec=0; saw_sec=0
        saw_dark=0; saw_gtk=0; saw_icon=0; saw_font=0
        saw_t=0; saw_s=0; saw_tt=0
      }
      function flush_missing() {
        if (!saw_dark) { print "gtk-application-prefer-dark-theme=1"; saw_dark=1 }
        if (!saw_gtk)  { print "gtk-theme-name=" gtk_theme; saw_gtk=1 }
        if (!saw_icon) { print "gtk-icon-theme-name=" icon_theme; saw_icon=1 }
        if (!saw_font) { print "gtk-font-name=" font_name; saw_font=1 }
        if (!saw_t)    { print "gtk-cursor-theme-name=" theme; saw_t=1 }
        if (!saw_s)    { print "gtk-cursor-theme-size=" sz; saw_s=1 }
        if (g3 == "true" && !saw_tt) { print "gtk-enable-tooltips=0"; saw_tt=1 }
      }
      /^\[Settings\]/ { in_sec=1; saw_sec=1; print; next }
      /^\[/ {
        if (in_sec) flush_missing()
        in_sec=0; print; next
      }
      in_sec && /^gtk-application-prefer-dark-theme=/ { print "gtk-application-prefer-dark-theme=1"; saw_dark=1; next }
      in_sec && /^gtk-theme-name=/                    { print "gtk-theme-name=" gtk_theme; saw_gtk=1; next }
      in_sec && /^gtk-icon-theme-name=/               { print "gtk-icon-theme-name=" icon_theme; saw_icon=1; next }
      in_sec && /^gtk-font-name=/                     { print "gtk-font-name=" font_name; saw_font=1; next }
      in_sec && /^gtk-cursor-theme-name=/             { print "gtk-cursor-theme-name=" theme; saw_t=1; next }
      in_sec && /^gtk-cursor-theme-size=/             { print "gtk-cursor-theme-size=" sz; saw_s=1; next }
      in_sec && /^gtk-enable-tooltips=/               { if (g3 == "true") { print "gtk-enable-tooltips=0"; saw_tt=1; next } }
      { print }
      END {
        if (!saw_sec) print "[Settings]"
        flush_missing()
      }
    ' "$ini" 2>/dev/null || true)"
  fi
  if [ -n "$tmp_content" ]; then
    printf '%s\n' "$tmp_content" | write_file_atomic "$ini"
  else
    write_file_atomic "$ini" <<EOF
[Settings]
gtk-application-prefer-dark-theme=1
gtk-cursor-theme-name=${CURSOR_THEME}
gtk-cursor-theme-size=${CURSOR_SIZE}
gtk-font-name=${FONT_FAMILY} 10
gtk-icon-theme-name=${GTK_ICON_THEME}
gtk-theme-name=${GTK_THEME_NAME}
$([ "$is_gtk3" = "true" ] && echo "gtk-enable-tooltips=0")
EOF
  fi
}

apply_cursor() {
  load_vars
  generate_hypr_override

  # Update both XCursor default index files atomically (replaces Nix store symlinks cleanly)
  local icons_def
  for icons_def in "$HOME/.icons/default/index.theme" "$HOME/.local/share/icons/default/index.theme"; do
    write_file_atomic "$icons_def" <<EOF
[Icon Theme]
Name=Default
Comment=Default Cursor Theme
Inherits=${CURSOR_THEME}
EOF
  done

  # Update GTK3 & GTK4 settings.ini atomically (preserving gtk-enable-tooltips=0 on GTK3)
  update_gtk_ini_cursor "$HOME/.config/gtk-3.0/settings.ini" true
  update_gtk_ini_cursor "$HOME/.config/gtk-4.0/settings.ini" false

  # Toggle Hyprcursor mode BEFORE setcursor so a previously loaded Hyprcursor theme
  # (e.g. catppuccin) never shadows XCursor-only themes (Bibata / Adwaita)
  if cursor_has_hyprcursor "$CURSOR_THEME"; then
    timeout 2 hyprctl --batch "\
      keyword cursor:enable_hyprcursor 1;\
      keyword env HYPRCURSOR_THEME,${CURSOR_THEME};\
      keyword env HYPRCURSOR_SIZE,${CURSOR_SIZE};\
      keyword env XCURSOR_THEME,${CURSOR_THEME};\
      keyword env XCURSOR_SIZE,${CURSOR_SIZE}" >/dev/null 2>&1 || true
  else
    timeout 2 hyprctl --batch "\
      keyword cursor:enable_hyprcursor 0;\
      keyword env HYPRCURSOR_THEME,;\
      keyword env HYPRCURSOR_SIZE,${CURSOR_SIZE};\
      keyword env XCURSOR_THEME,${CURSOR_THEME};\
      keyword env XCURSOR_SIZE,${CURSOR_SIZE}" >/dev/null 2>&1 || true
  fi
  timeout 2 hyprctl setcursor "$CURSOR_THEME" "$CURSOR_SIZE" >/dev/null 2>&1 || true

  # Apply live for GTK3/GTK4/xdg-desktop-portal clients via GSettings
  if command -v gsettings >/dev/null 2>&1; then
    timeout 2 gsettings set org.gnome.desktop.interface cursor-theme "$CURSOR_THEME" 2>/dev/null || true
    timeout 2 gsettings set org.gnome.desktop.interface cursor-size "$CURSOR_SIZE" 2>/dev/null || true
  fi

  # Apply live for XWayland apps via xrdb when an X display is active
  if command -v xrdb >/dev/null 2>&1 && [ -n "${DISPLAY:-}" ]; then
    printf 'Xcursor.theme: %s\nXcursor.size: %s\n' "$CURSOR_THEME" "$CURSOR_SIZE" | timeout 1.5 xrdb -merge >/dev/null 2>&1 || true
  fi
}

restore_settings_ui_state() {
  local keep_polls="${1:-false}" saved_tab="bar" saved_sb=""
  local upd=()
  [ -r "$TAB_FILE" ] && saved_tab="$(cat "$TAB_FILE" 2>/dev/null || echo bar)"
  case "$saved_tab" in bar|appearance|clock|cursor|hardware) ;; *) saved_tab="bar" ;; esac
  upd+=("settings_tab=${saved_tab}")

  if [ -r "$SIDEBAR_FILE" ]; then
    saved_sb="$(cat "$SIDEBAR_FILE" 2>/dev/null || true)"
    case "$saved_sb" in true|false) upd+=("settings_sidebar_expanded=${saved_sb}") ;; esac
  fi
  if [ "$keep_polls" = "true" ]; then
    upd+=("poll_settings=true" "poll_control=true" "poll_bt=true" "poll_gpu=false" "poll_notif=false")
  fi
  timeout 2 eww -c "$EWW_CFG" update "${upd[@]}" >/dev/null 2>&1 || true
}

reload_eww() {
  local force="${1:-false}"
  local cnt
  cnt="$(pgrep -xc ".eww-wrapped" 2>/dev/null || echo 0)"
  [ "$cnt" -eq 1 ] || return 0
  timeout 2 eww -c "$EWW_CFG" ping </dev/null >/dev/null 2>&1 || return 0
  if [ "$force" != "true" ] && [ "${THEME_SCSS_CHANGED:-false}" != "true" ]; then
    push_eww_state
    return 0
  fi

  local was_settings_open=false
  timeout 2 eww -c "$EWW_CFG" active-windows </dev/null 2>/dev/null | grep -q "^arzon-settings:" && was_settings_open=true

  timeout 2 eww -c "$EWW_CFG" reload </dev/null >/dev/null 2>&1 || true
  restore_settings_ui_state "$was_settings_open"
  push_eww_state
}

# === State Mutation & Apply Routing ===
update_json_key() {
  local key="$1" val="$2" updated=""
  ensure_settings
  case "$key" in
    preset)
      case "$val" in
        minimal|islands|docked|compact|pills) ;;
        hud) val="islands" ;;
        *)   val="minimal" ;;
      esac
      updated="$(jq -c --arg v "$val" '.preset = $v' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
    bar_position)
      case "$val" in top|bottom) ;; *) val="top" ;; esac
      updated="$(jq -c --arg v "$val" '.bar_position = $v' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
    module_spacing)
      val="$(clamp "$val" 2 20)"
      updated="$(jq -c --argjson v "$val" '.module_spacing = $v' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
    rofi_skin)
      case "$val" in spotlight|grid|sidebar|card|compact) ;; *) val="spotlight" ;; esac
      updated="$(jq -c --arg v "$val" '.rofi_skin = $v' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
    color_scheme)
      local uw="false"
      [ "$val" = "wallpaper" ] && uw="true"
      updated="$(jq -c --arg v "$val" --argjson uw "$uw" '.color_scheme = $v | .use_wallpaper_colors = $uw' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
    ws_style)
      case "$val" in numbers|dots|pill) ;; *) val="numbers" ;; esac
      updated="$(jq -c --arg v "$val" '.ws_style = $v' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
    show_tray)
      updated="$(jq -c --arg val "$val" '
        (if $val == "toggle" then ((.show_tray // false) | not) else ($val == "true") end) as $next |
        .show_tray = $next |
        .bar_layout.left   = ((.bar_layout.left   // []) | map(select(. != "tray"))) |
        .bar_layout.center = ((.bar_layout.center // []) | map(select(. != "tray"))) |
        .bar_layout.right  = ((.bar_layout.right  // []) | map(select(. != "tray"))) |
        .bar_layout.hidden = ((.bar_layout.hidden // []) | map(select(. != "tray"))) |
        if $next then
          .bar_layout.right += ["tray"]
        else
          .bar_layout.hidden += ["tray"]
        end
      ' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
    show_cpu|show_memory|show_disk|show_media|clock_24h|clock_seconds|use_wallpaper_colors)
      if [ "$val" = "toggle" ]; then
        updated="$(jq -c --arg k "$key" '.[$k] = ((if .[$k] == null then false else .[$k] end) | not)' "$SETTINGS_FILE" 2>/dev/null || true)"
      else
        local b="false"; [ "$val" = "true" ] && b="true"
        updated="$(jq -c --arg k "$key" --argjson v "$b" '.[$k] = $v' "$SETTINGS_FILE" 2>/dev/null || true)"
      fi ;;
    glass_opacity) val="$(clamp "$val" 60 100)"; updated="$(jq -c --argjson v "$val" '.glass_opacity = $v' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
    border_radius) val="$(clamp "$val" 0 20)"; updated="$(jq -c --argjson v "$val" '.border_radius = $v' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
    anim_duration) val="$(clamp "$val" 60 300)"; updated="$(jq -c --argjson v "$val" '.anim_duration = $v' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
    cursor_size)   val="$(clamp "$val" 16 48)"; updated="$(jq -c --argjson v "$val" '.cursor_size = $v' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
    cursor_theme|font_family|date_format)
      updated="$(jq -c --arg k "$key" --arg v "$val" '.[$k] = $v' "$SETTINGS_FILE" 2>/dev/null || true)" ;;
  esac
  [ -n "$updated" ] && write_settings_atomic "$updated"
}

apply_for_key() {
  local key="$1"
  case "$key" in
    preset|bar_position|module_spacing|ws_style|show_tray|show_cpu|show_memory|show_disk|show_media|bar_layout|telemetry_zones|telemetry_order|clock_24h|clock_seconds|date_format)
      generate_bar_colors_env
      generate_waybar_override_css
      generate_waybar_config
      reload_waybar
      push_eww_state
      ;;
    rofi_skin)
      generate_rofi_skin
      push_eww_state
      ;;
    font_family)
      generate_theme_scss
      generate_dunst_override
      generate_gtk_theme
      apply_gtk_font
      reload_waybar
      reload_dunst
      reload_eww true
      ;;
    color_scheme|glass_opacity|use_wallpaper_colors)
      generate_theme_scss
      generate_dunst_override
      generate_gtk_theme
      apply_hyprland_overrides
      reload_waybar
      reload_dunst
      reload_eww
      ;;
    border_radius)
      generate_theme_scss
      generate_dunst_override
      generate_gtk_theme
      apply_hyprland_overrides
      reload_waybar
      reload_dunst
      reload_eww
      ;;
    anim_duration)
      apply_hyprland_overrides
      push_eww_state
      ;;
    cursor_theme|cursor_size)
      apply_cursor
      push_eww_state
      ;;
    *)
      generate_theme_scss
      generate_dunst_override
      generate_gtk_theme
      apply_gtk_font
      apply_hyprland_overrides
      reload_waybar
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
    case "$tab" in bar|appearance|clock|cursor|hardware) ;; *) tab="bar" ;; esac
    printf '%s\n' "$tab" > "$TAB_FILE"
    timeout 2 eww -c "$EWW_CFG" update "settings_tab=${tab}" >/dev/null 2>&1 || true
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
    generate_dunst_override
    generate_gtk_theme
    apply_gtk_font
    generate_hypr_override
    ;;
  sync-hypr)
    acquire_lock
    ensure_settings
    generate_hypr_override
    ;;
  launch-bar)
    acquire_lock
    ensure_settings
    [ -s "$GTK3_CSS" ] && [ -s "$GTK4_CSS" ] || generate_gtk_theme
    generate_waybar_colors
    generate_waybar_override_css
    generate_waybar_config
    generate_bar_colors_env
    reload_waybar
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
    key="${2:-}"; val="${3:-}"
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
  set-debounced)
    key="${2:-}"; val="${3:-}"
    [ -z "$key" ] && exit 0
    case "$key" in
      glass_opacity) norm_val="$(clamp "$val" 60 100)" ;;
      border_radius) norm_val="$(clamp "$val" 0 20)" ;;
      anim_duration) norm_val="$(clamp "$val" 60 300)" ;;
      *) norm_val="$val" ;;
    esac
    pending_file="/tmp/arzon-wl-slider-${key}.pending"
    slider_lock="/tmp/arzon-wl-slider-${key}.lock"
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
    key="${2:-}"; delta="${3:-0}"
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
      [ "$cur_seq" = "$seq_id" ] && "$0" apply-key "$key" >/dev/null 2>&1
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
        generate_dunst_override
        generate_gtk_theme
        apply_hyprland_overrides
        reload_waybar
        reload_dunst
        reload_eww
        notify-send -u low "Theme Synced" "$(basename "$src") · accent ${acc}" 2>/dev/null || true
      fi
    else
      err="$(printf '%s' "$res" | jq -r '.error // "Failed to read active awww wallpaper"' 2>/dev/null || echo "Failed to read active awww wallpaper")"
      notify-send -u low "Wallpaper Theme" "$err" 2>/dev/null || true
    fi
    ;;
  apply-key)
    acquire_lock
    apply_for_key "${2:-all}"
    ;;
  apply)
    acquire_lock
    case "${2:-all}" in
      eww)    generate_theme_scss; reload_eww true ;;
      bar)    generate_waybar_colors; generate_waybar_override_css; generate_waybar_config; generate_bar_colors_env; reload_waybar ;;
      hypr)   apply_hyprland_overrides ;;
      dunst)  generate_dunst_override; reload_dunst ;;
      gtk)    generate_gtk_theme; apply_gtk_font ;;
      cursor) apply_cursor ;;
      font)   generate_theme_scss; generate_dunst_override; generate_gtk_theme; apply_gtk_font; reload_waybar; reload_dunst; reload_eww true ;;
      *)
        generate_theme_scss
        generate_dunst_override
        generate_gtk_theme
        apply_gtk_font
        apply_hyprland_overrides
        apply_cursor
        reload_waybar
        reload_dunst
        reload_eww true
        ;;
    esac
    ;;
  reset)
    acquire_lock
    write_settings_atomic "$(jq -cn --argjson def "$DEFAULTS_JSON" '$def')"
    generate_theme_scss
    generate_dunst_override
    generate_gtk_theme
    apply_gtk_font
    apply_hyprland_overrides
    apply_cursor
    reload_waybar
    reload_dunst
    reload_eww true
    ;;
esac
