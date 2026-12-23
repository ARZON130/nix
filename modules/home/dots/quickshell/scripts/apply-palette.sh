#!/usr/bin/env bash
# Unified Material 3 palette engine for Arzon Quickshell:
# 1) Extracts Material 3 palette from the active wallpaper via matugen (writes ~/.cache/arzon/matugen.json)
# 2) Updates GTK3 & GTK4 user CSS (triggering gtk-overlay live reload in Nautilus & GTK3 apps)
# 3) Generates dynamic wallpaper-tinted Nautilus folder icons (~/.local/share/icons/arzon-dynamic/)
# 4) Syncs Hyprlock, Alacritty, Dunst, and live Hyprland border colors
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arzon"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
MATUGEN_JSON="$CACHE_DIR/matugen.json"
QS_PREFS="$STATE_DIR/qs-prefs.json"
SETTINGS_JSON="$STATE_DIR/settings.json"
GTK3_DIR="$HOME/.config/gtk-3.0"
GTK4_DIR="$HOME/.config/gtk-4.0"
HYPRLOCK_COLORS="$STATE_DIR/hyprlock-colors.conf"
ALACRITTY_THEME="$STATE_DIR/alacritty-theme.toml"
DUNST_THEME="$STATE_DIR/dunst-theme.conf"
DUNST_DROPIN_DIR="$HOME/.config/dunst/dunstrc.d"
ROFI_COLORS="$HOME/.config/rofi/colors.rasi"
ROFI_STATE_COLORS="$STATE_DIR/rofi-colors.rasi"
ICON_THEME_DYNAMIC="arzon-dynamic"
GTK_THEME_NAME="adw-gtk3-dark"

mkdir -p "$CACHE_DIR" "$STATE_DIR" "$GTK3_DIR" "$GTK4_DIR"

WALLPAPER=""
USE_EXISTING_JSON=false
DO_FOLDERS=true
DRY_RUN=false

while [ $# -gt 0 ]; do
  case "$1" in
    --wallpaper) WALLPAPER="${2:-}"; shift 2 ;;
    --json)      USE_EXISTING_JSON=true; shift ;;
    --no-folders) DO_FOLDERS=false; shift ;;
    --dry-run)   DRY_RUN=true; shift ;;
    -*)          shift ;;
    *)           [ -z "$WALLPAPER" ] && WALLPAPER="$1"; shift ;;
  esac
done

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

hex_to_rgb_csv() {
  local hex="${1#\#}"
  awk -v h="$hex" 'BEGIN {
    if (length(h) != 6) h = "18171a"
    printf "%d, %d, %d", strtonum("0x" substr(h,1,2)), strtonum("0x" substr(h,3,2)), strtonum("0x" substr(h,5,2))
  }'
}

ensure_dark_bg() {
  local hex="${1#\#}" fallback="${2:-#141316}"
  awk -v h="$hex" -v fb="$fallback" '
    function srgb(c) { c /= 255.0; return (c <= 0.03928) ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
    BEGIN {
      if (length(h) != 6 || h ~ /[^0-9a-fA-F]/) { print fb; exit }
      l = 0.2126 * srgb(strtonum("0x" substr(h,1,2))) + 0.7152 * srgb(strtonum("0x" substr(h,3,2))) + 0.0722 * srgb(strtonum("0x" substr(h,5,2)))
      print (l <= 0.16) ? ("#" h) : fb
    }'
}

ensure_contrast_hex() {
  local fg="${1#\#}" bg="${2#\#}" min_ratio="${3:-7.0}" fallback="${4:-#f0ecf2}"
  awk -v f="$fg" -v b="$bg" -v mr="$min_ratio" -v fb="$fallback" '
    function srgb(c) { c /= 255.0; return (c <= 0.03928) ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
    function luma(h) {
      return 0.2126 * srgb(strtonum("0x" substr(h,1,2))) + 0.7152 * srgb(strtonum("0x" substr(h,3,2))) + 0.0722 * srgb(strtonum("0x" substr(h,5,2)))
    }
    BEGIN {
      if (length(f) != 6 || f ~ /[^0-9a-fA-F]/ || length(b) != 6 || b ~ /[^0-9a-fA-F]/) { print fb; exit }
      lf = luma(f); lb = luma(b)
      hi = (lf > lb) ? lf : lb; lo = (lf > lb) ? lb : lf
      ratio = (hi + 0.05) / (lo + 0.05)
      print (ratio >= mr && lf > lb) ? ("#" f) : fb
    }'
}

detect_active_wallpaper() {
  local w=""
  if command -v awww >/dev/null 2>&1; then
    w="$(timeout 2 awww query 2>/dev/null | sed -n 's/.*image:[[:space:]]*//p' | head -n 1 | tr -d '\r' || true)"
  fi
  if [ -z "$w" ] && command -v swww >/dev/null 2>&1; then
    w="$(timeout 2 swww query 2>/dev/null | sed -n 's/.*image:[[:space:]]*//p' | head -n 1 | tr -d '\r' || true)"
  fi
  if [ -z "$w" ] && [ -s "$SETTINGS_JSON" ]; then
    w="$(jq -r '.wallpaper_source // ""' "$SETTINGS_JSON" 2>/dev/null || true)"
  fi
  printf '%s' "$w"
}

# Step 1: Resolve wallpaper & generate ~/.cache/arzon/matugen.json
if [ "$USE_EXISTING_JSON" != true ]; then
  [ -z "$WALLPAPER" ] && WALLPAPER="$(detect_active_wallpaper)"
  if [ -n "$WALLPAPER" ] && [ -f "$WALLPAPER" ] && command -v matugen >/dev/null 2>&1; then
    tmp_json="$(mktemp "${MATUGEN_JSON}.tmp.XXXXXX")"
    tmp_tagged="$(mktemp "${MATUGEN_JSON}.tagged.XXXXXX")"
    if timeout 12 matugen image "$WALLPAPER" --source-color-index 0 -m dark -t scheme-vibrant -j hex </dev/null > "$tmp_json" 2>/dev/null \
       && jq -e '.colors' "$tmp_json" >/dev/null 2>&1; then
      if jq --arg wp "$WALLPAPER" '. + {_source_wallpaper: $wp}' "$tmp_json" > "$tmp_tagged" 2>/dev/null && [ -s "$tmp_tagged" ]; then
        mv -f "$tmp_tagged" "$MATUGEN_JSON"
      else
        mv -f "$tmp_json" "$MATUGEN_JSON"
      fi
    fi
    rm -f "$tmp_json" "$tmp_tagged"
  elif [ -s "$SETTINGS_JSON" ] && jq -e '.wallpaper_palette.accent_hex' "$SETTINGS_JSON" >/dev/null 2>&1; then
    # Fallback when matugen is not on PATH: mirror the real active wallpaper_palette from settings.json
    tmp_json="$(mktemp "${MATUGEN_JSON}.tmp.XXXXXX")"
    if jq --arg wp "$WALLPAPER" '
      .wallpaper_palette as $p |
      def h($v; $d):
        (($v // $d) | tostring) as $s |
        if ($s | startswith("#")) then $s
        elif ($s | test("^[0-9a-fA-F]{6}$")) then ("#" + $s)
        else $d end;
      {
        _source_wallpaper: ($wp | if length > 0 then . else (.wallpaper_source // "") end),
        colors: {
          dark: {
            surface: h($p.bg_hex; "#12131c"),
            surface_container_low: h($p.bg_hex; "#161722"),
            surface_container: "#1c1d28",
            surface_container_high: "#252635",
            surface_container_highest: "#303144",
            on_surface: h($p.fg_hex; "#e2e1ef"),
            on_surface_variant: h($p.muted_hex; "#a8a7bc"),
            primary: h($p.accent_hex; "#8074d8"),
            on_primary: h($p.accent_fg; "#111111"),
            primary_container: h($p.accent_hex; "#453d7a"),
            on_primary_container: h($p.fg_hex; "#ecebf7"),
            secondary: h($p.blue_hex; "#8aadd6"),
            tertiary: h($p.cyan_hex; "#86cbd0"),
            error: h($p.alert_hex; "#e15047"),
            on_error: "#fff4f2",
            outline: h($p.muted_hex; "#8e8da2"),
            outline_variant: "#434257"
          }
        }
      }
    ' "$SETTINGS_JSON" > "$tmp_json" 2>/dev/null && [ -s "$tmp_json" ]; then
      mv -f "$tmp_json" "$MATUGEN_JSON"
    else
      rm -f "$tmp_json"
    fi
  fi
fi

# Final safety fallback only if matugen.json still does not exist
if [ ! -s "$MATUGEN_JSON" ] || ! jq -e '.colors' "$MATUGEN_JSON" >/dev/null 2>&1; then
  write_file_atomic "$MATUGEN_JSON" <<'EOF'
{
  "_source_wallpaper": "",
  "colors": {
    "dark": {
      "surface": "#12131c",
      "surface_container_low": "#171824",
      "surface_container": "#1d1e2b",
      "surface_container_high": "#262838",
      "surface_container_highest": "#313347",
      "on_surface": "#e2e1ef",
      "on_surface_variant": "#a8a7bc",
      "primary": "#9fa8ff",
      "on_primary": "#14162b",
      "primary_container": "#363e75",
      "on_primary_container": "#e4e6ff",
      "secondary": "#8aadd6",
      "tertiary": "#86cbd0",
      "error": "#e2574c",
      "on_error": "#fff4f2",
      "outline": "#8d8fa3",
      "outline_variant": "#444659"
    }
  }
}
EOF
fi

# Read Material 3 roles out of matugen.json (supports matugen v3 flat strings AND matugen v4 {color:"#..."} objects)
eval_lines="$(jq -r '
  def unwrap:
    if type == "object" then (.color // .hex // "")
    elif type == "string" then .
    else "" end;
  def pick($k; $def):
    ((.colors.dark[$k] // .colors[$k].dark // .colors[$k].default // .colors[$k]) | unwrap) as $v |
    if ($v | type == "string" and test("^#[0-9a-fA-F]{6}$")) then $v else $def end;
  "BG_HEX=" + (pick("surface"; "#121113") | @sh),
  "SURF_HEX=" + (pick("surface_container"; "#1d1b1f") | @sh),
  "SURF_HIGH_HEX=" + (pick("surface_container_high"; "#27252a") | @sh),
  "SURF_HOV_HEX=" + (pick("surface_container_highest"; "#322f36") | @sh),
  "FG_HEX=" + (pick("on_surface"; "#e6e1e5") | @sh),
  "MUTED_HEX=" + (pick("on_surface_variant"; "#b8b1bc") | @sh),
  "ACCENT_HEX=" + (pick("primary"; "#d7c3d5") | @sh),
  "ACCENT_FG=" + (pick("on_primary"; "#1d181d") | @sh),
  "BLUE_HEX=" + (pick("secondary"; "#88a9d4") | @sh),
  "CYAN_HEX=" + (pick("tertiary"; "#8dc4c7") | @sh),
  "ALERT_HEX=" + (pick("error"; "#e2574c") | @sh),
  "ALERT_FG=" + (pick("on_error"; "#fff4f2") | @sh),
  "BORDER_HEX=" + (pick("outline"; "#908a94") | @sh)
' "$MATUGEN_JSON" 2>/dev/null || true)"
eval "$eval_lines"

# Enforce guaranteed WCAG readability for Dunst on dark/monochrome wallpapers
DUNST_BG="$(ensure_dark_bg "$BG_HEX" "#141316")"
DUNST_FG="$(ensure_contrast_hex "$FG_HEX" "$DUNST_BG" "9.0" "#f0ecf2")"
DUNST_MUTED="$(ensure_contrast_hex "$MUTED_HEX" "$DUNST_BG" "5.5" "#cbc4cf")"
DUNST_ACCENT="$(ensure_contrast_hex "$ACCENT_HEX" "$DUNST_BG" "4.0" "#d7c3d5")"
DUNST_BLUE="$(ensure_contrast_hex "$BLUE_HEX" "$DUNST_BG" "4.0" "#9bb8dc")"
DUNST_ALERT="$(ensure_contrast_hex "$ALERT_HEX" "$DUNST_BG" "4.0" "#f07167")"

BG_RGB="$(hex_to_rgb_csv "$BG_HEX")"
SURF_RGB="$(hex_to_rgb_csv "$SURF_HEX")"
SURF_HIGH_RGB="$(hex_to_rgb_csv "$SURF_HIGH_HEX")"
SURF_HOV_RGB="$(hex_to_rgb_csv "$SURF_HOV_HEX")"
ACCENT_RGB="$(hex_to_rgb_csv "$ACCENT_HEX")"
BORDER_RGB="$(hex_to_rgb_csv "$BORDER_HEX")"

# Read typography, rounding, opacity & cursor prefs cleanly
FONT_FAMILY="Iosevka Nerd Font"
BORDER_RADIUS=14
BLUR_AMOUNT="0.22"
CURSOR_THEME="Bibata-Modern-Classic"
CURSOR_SIZE=24
if [ -s "$QS_PREFS" ]; then
  FONT_FAMILY="$(jq -r '.fontFamily // "Iosevka Nerd Font"' "$QS_PREFS" 2>/dev/null || echo "Iosevka Nerd Font")"
  BORDER_RADIUS="$(jq -r '.cornerRadius // 14' "$QS_PREFS" 2>/dev/null || echo 14)"
  BLUR_AMOUNT="$(jq -r '.blurAmount // 0.22' "$QS_PREFS" 2>/dev/null || echo 0.22)"
fi
if [ -s "$SETTINGS_JSON" ]; then
  CURSOR_THEME="$(jq -r '.cursor_theme // "Bibata-Modern-Classic"' "$SETTINGS_JSON" 2>/dev/null || echo "Bibata-Modern-Classic")"
  CURSOR_SIZE="$(jq -r '.cursor_size // 24' "$SETTINGS_JSON" 2>/dev/null || echo 24)"
fi

GTK_ALPHA="$(awk -v b="$BLUR_AMOUNT" 'BEGIN { v = 1.0 - (b * 0.14); if (v < 0.86) v = 0.86; if (v > 1.0) v = 1.0; printf "%.2f", v }')"
WIN_BG="rgba(${BG_RGB}, ${GTK_ALPHA})"
SURF_BG="rgba(${SURF_RGB}, ${GTK_ALPHA})"
BORDER_COL="rgba(${BORDER_RGB}, 0.22)"
SHADE_COL="rgba(0, 0, 0, 0.36)"
SCROLL_OUT="rgba(${BG_RGB}, 0.50)"
ICON_THEME="Papirus-Dark"
[ "$DO_FOLDERS" = true ] && ICON_THEME="$ICON_THEME_DYNAMIC"

if [ "$DRY_RUN" = true ]; then
  printf 'DRY_RUN ok: bg=%s surf=%s accent=%s fg=%s dunst_bg=%s dunst_fg=%s dunst_muted=%s icon_theme=%s\n' \
    "$BG_HEX" "$SURF_HEX" "$ACCENT_HEX" "$FG_HEX" "$DUNST_BG" "$DUNST_FG" "$DUNST_MUTED" "$ICON_THEME"
  exit 0
fi

# Step 2: Write GTK3 & GTK4 user CSS (triggers gtk-overlay GFileMonitor live reload!)
write_file_atomic "$GTK3_DIR/gtk.css" <<EOF
/* Auto-generated by quickshell/scripts/apply-palette.sh */
@define-color accent_bg_color ${ACCENT_HEX};
@define-color accent_fg_color ${ACCENT_FG};
@define-color accent_color ${ACCENT_HEX};
@define-color destructive_bg_color ${ALERT_HEX};
@define-color destructive_fg_color ${ALERT_FG};
@define-color destructive_color ${ALERT_HEX};
@define-color success_bg_color ${CYAN_HEX};
@define-color success_fg_color ${BG_HEX};
@define-color success_color ${CYAN_HEX};
@define-color warning_bg_color ${BLUE_HEX};
@define-color warning_fg_color ${ACCENT_FG};
@define-color warning_color ${BLUE_HEX};
@define-color error_bg_color ${ALERT_HEX};
@define-color error_fg_color ${ALERT_FG};
@define-color error_color ${ALERT_HEX};

@define-color window_bg_color ${WIN_BG};
@define-color window_fg_color ${FG_HEX};
@define-color view_bg_color ${BG_HEX};
@define-color view_fg_color ${FG_HEX};
@define-color headerbar_bg_color ${SURF_BG};
@define-color headerbar_fg_color ${FG_HEX};
@define-color headerbar_border_color ${BORDER_COL};
@define-color headerbar_backdrop_color ${WIN_BG};
@define-color headerbar_shade_color ${SHADE_COL};
@define-color headerbar_darker_shade_color ${SHADE_COL};
@define-color sidebar_bg_color ${SURF_BG};
@define-color sidebar_fg_color ${FG_HEX};
@define-color sidebar_backdrop_color ${WIN_BG};
@define-color sidebar_border_color ${BORDER_COL};
@define-color sidebar_shade_color ${SHADE_COL};
@define-color secondary_sidebar_bg_color ${SURF_HIGH_HEX};
@define-color secondary_sidebar_fg_color ${FG_HEX};
@define-color secondary_sidebar_backdrop_color ${SURF_HEX};
@define-color secondary_sidebar_border_color ${BORDER_COL};
@define-color secondary_sidebar_shade_color ${SHADE_COL};
@define-color card_bg_color ${SURF_HEX};
@define-color card_fg_color ${FG_HEX};
@define-color card_shade_color ${SHADE_COL};
@define-color dialog_bg_color ${SURF_HEX};
@define-color dialog_fg_color ${FG_HEX};
@define-color popover_bg_color ${SURF_HEX};
@define-color popover_fg_color ${FG_HEX};
@define-color popover_shade_color ${SHADE_COL};
@define-color thumbnail_bg_color ${SURF_HEX};
@define-color thumbnail_fg_color ${FG_HEX};
@define-color shade_color ${SHADE_COL};
@define-color scrollbar_outline_color ${SCROLL_OUT};
@define-color borders ${BORDER_COL};
@define-color theme_bg_color ${BG_HEX};
@define-color theme_fg_color ${FG_HEX};
@define-color theme_base_color ${BG_HEX};
@define-color theme_text_color ${FG_HEX};
@define-color theme_selected_bg_color ${ACCENT_HEX};
@define-color theme_selected_fg_color ${ACCENT_FG};
EOF

write_file_atomic "$GTK4_DIR/gtk.css" <<EOF
/* Auto-generated by quickshell/scripts/apply-palette.sh */
@define-color accent_bg_color ${ACCENT_HEX};
@define-color accent_fg_color ${ACCENT_FG};
@define-color accent_color ${ACCENT_HEX};
@define-color destructive_bg_color ${ALERT_HEX};
@define-color destructive_fg_color ${ALERT_FG};
@define-color destructive_color ${ALERT_HEX};
@define-color success_bg_color ${CYAN_HEX};
@define-color success_fg_color ${BG_HEX};
@define-color success_color ${CYAN_HEX};
@define-color warning_bg_color ${BLUE_HEX};
@define-color warning_fg_color ${ACCENT_FG};
@define-color warning_color ${BLUE_HEX};
@define-color error_bg_color ${ALERT_HEX};
@define-color error_fg_color ${ALERT_FG};
@define-color error_color ${ALERT_HEX};

@define-color window_bg_color ${WIN_BG};
@define-color window_fg_color ${FG_HEX};
@define-color view_bg_color ${BG_HEX};
@define-color view_fg_color ${FG_HEX};
@define-color headerbar_bg_color ${SURF_BG};
@define-color headerbar_fg_color ${FG_HEX};
@define-color headerbar_border_color ${BORDER_COL};
@define-color headerbar_backdrop_color ${WIN_BG};
@define-color headerbar_shade_color ${SHADE_COL};
@define-color headerbar_darker_shade_color ${SHADE_COL};
@define-color sidebar_bg_color ${SURF_BG};
@define-color sidebar_fg_color ${FG_HEX};
@define-color sidebar_backdrop_color ${WIN_BG};
@define-color sidebar_border_color ${BORDER_COL};
@define-color sidebar_shade_color ${SHADE_COL};
@define-color secondary_sidebar_bg_color ${SURF_HIGH_HEX};
@define-color secondary_sidebar_fg_color ${FG_HEX};
@define-color secondary_sidebar_backdrop_color ${SURF_HEX};
@define-color secondary_sidebar_border_color ${BORDER_COL};
@define-color secondary_sidebar_shade_color ${SHADE_COL};
@define-color card_bg_color ${SURF_HEX};
@define-color card_fg_color ${FG_HEX};
@define-color card_shade_color ${SHADE_COL};
@define-color dialog_bg_color ${SURF_HEX};
@define-color dialog_fg_color ${FG_HEX};
@define-color popover_bg_color ${SURF_HEX};
@define-color popover_fg_color ${FG_HEX};
@define-color popover_shade_color ${SHADE_COL};
@define-color thumbnail_bg_color ${SURF_HEX};
@define-color thumbnail_fg_color ${FG_HEX};
@define-color shade_color ${SHADE_COL};
@define-color scrollbar_outline_color ${SCROLL_OUT};
@define-color borders ${BORDER_COL};

:root {
  --accent-bg-color: ${ACCENT_HEX};
  --accent-fg-color: ${ACCENT_FG};
  --accent-color: ${ACCENT_HEX};
  --destructive-bg-color: ${ALERT_HEX};
  --destructive-fg-color: ${ALERT_FG};
  --destructive-color: ${ALERT_HEX};
  --window-bg-color: ${WIN_BG};
  --window-fg-color: ${FG_HEX};
  --view-bg-color: ${BG_HEX};
  --view-fg-color: ${FG_HEX};
  --headerbar-bg-color: ${SURF_BG};
  --headerbar-fg-color: ${FG_HEX};
  --headerbar-border-color: ${BORDER_COL};
  --headerbar-backdrop-color: ${WIN_BG};
  --sidebar-bg-color: ${SURF_BG};
  --sidebar-fg-color: ${FG_HEX};
  --sidebar-backdrop-color: ${WIN_BG};
  --sidebar-border-color: ${BORDER_COL};
  --secondary-sidebar-bg-color: ${SURF_HIGH_HEX};
  --secondary-sidebar-fg-color: ${FG_HEX};
  --card-bg-color: ${SURF_HEX};
  --card-fg-color: ${FG_HEX};
  --dialog-bg-color: ${SURF_HEX};
  --dialog-fg-color: ${FG_HEX};
  --popover-bg-color: ${SURF_HEX};
  --popover-fg-color: ${FG_HEX};
  --thumbnail-bg-color: ${SURF_HEX};
  --thumbnail-fg-color: ${FG_HEX};
  --border-color: ${BORDER_COL};
  --shade-color: ${SHADE_COL};
  --scrollbar-outline-color: ${SCROLL_OUT};
}

window.csd {
  border-radius: ${BORDER_RADIUS}px;
}
EOF

# Step 3: Keep writable GTK settings.ini aligned with adw-gtk3-dark + dynamic folder theme + tooltips=0
write_file_atomic "$GTK3_DIR/settings.ini" <<EOF
[Settings]
gtk-application-prefer-dark-theme=1
gtk-cursor-theme-name=${CURSOR_THEME}
gtk-cursor-theme-size=${CURSOR_SIZE}
gtk-enable-tooltips=0
gtk-font-name=${FONT_FAMILY} 10
gtk-icon-theme-name=${ICON_THEME}
gtk-theme-name=${GTK_THEME_NAME}
EOF

write_file_atomic "$GTK4_DIR/settings.ini" <<EOF
[Settings]
gtk-application-prefer-dark-theme=1
gtk-cursor-theme-name=${CURSOR_THEME}
gtk-cursor-theme-size=${CURSOR_SIZE}
gtk-font-name=${FONT_FAMILY} 10
gtk-icon-theme-name=${ICON_THEME}
gtk-theme-name=${GTK_THEME_NAME}
EOF

# Step 4: Generate dynamic wallpaper-colored Nautilus folder icons inheriting Papirus-Dark
if [ "$DO_FOLDERS" = true ]; then
  PY_BIN="$(command -v arzon-python-gtk3 2>/dev/null || command -v python3 2>/dev/null || true)"
  if [ -n "$PY_BIN" ] && [ -r "$SCRIPT_DIR/gen-folder-icons.py" ]; then
    "$PY_BIN" "$SCRIPT_DIR/gen-folder-icons.py" --accent "$ACCENT_HEX" --glyph "$ACCENT_FG" --apply >/dev/null 2>&1 || true
  fi
fi

# Step 5: Sync Hyprlock, Alacritty, Dunst & Hyprland border colors
write_file_atomic "$HYPRLOCK_COLORS" <<EOF
# Auto-generated by quickshell/scripts/apply-palette.sh
\$arzon_bg = rgb(${BG_HEX#\#})
\$arzon_surface = rgba(${SURF_RGB}, 0.88)
\$arzon_border = rgba(${BORDER_RGB}, 0.28)
\$arzon_fg = rgb(${FG_HEX#\#})
\$arzon_muted = rgb(${MUTED_HEX#\#})
\$arzon_accent = rgb(${ACCENT_HEX#\#})
\$arzon_blue = rgb(${BLUE_HEX#\#})
\$arzon_alert = rgb(${ALERT_HEX#\#})
\$arzon_font = ${FONT_FAMILY}
\$arzon_radius = ${BORDER_RADIUS}
EOF

write_file_atomic "$ALACRITTY_THEME" <<EOF
# Auto-generated by quickshell/scripts/apply-palette.sh
[font]
normal = { family = "${FONT_FAMILY}" }

[colors.primary]
background = "${BG_HEX}"
foreground = "${FG_HEX}"

[colors.cursor]
text = "${ACCENT_FG}"
cursor = "${ACCENT_HEX}"

[colors.selection]
text = "${FG_HEX}"
background = "${SURF_HOV_HEX}"

[colors.normal]
black = "${SURF_HEX}"
red = "${ALERT_HEX}"
green = "${CYAN_HEX}"
yellow = "${ACCENT_HEX}"
blue = "${BLUE_HEX}"
magenta = "${ACCENT_HEX}"
cyan = "${CYAN_HEX}"
white = "${FG_HEX}"
EOF

write_file_atomic "$DUNST_THEME" <<EOF
# Auto-generated by quickshell/scripts/apply-palette.sh
[global]
    font = ${FONT_FAMILY} 9.5
    corner_radius = ${BORDER_RADIUS}
    frame_color = "${DUNST_ACCENT}"
    highlight = "${DUNST_ACCENT}"
    format = "<span size='85%' foreground='${DUNST_MUTED}'>%a</span>\n<span foreground='${DUNST_FG}'><b>%s</b></span>\n<span foreground='${DUNST_FG}'>%b</span>"

[urgency_low]
    background = "${DUNST_BG}f0"
    foreground = "${DUNST_FG}"
    frame_color = "${DUNST_BLUE}"
    highlight = "${DUNST_BLUE}"
    timeout = 5

[urgency_normal]
    background = "${DUNST_BG}f4"
    foreground = "${DUNST_FG}"
    frame_color = "${DUNST_ACCENT}"
    highlight = "${DUNST_ACCENT}"
    timeout = 7

[urgency_critical]
    background = "${DUNST_BG}f8"
    foreground = "${DUNST_FG}"
    frame_color = "${DUNST_ALERT}"
    highlight = "${DUNST_ALERT}"
    timeout = 0
EOF
mkdir -p "$DUNST_DROPIN_DIR"
ln -sfn "$DUNST_THEME" "$DUNST_DROPIN_DIR/99-arzon-theme.conf"
command -v dunstctl >/dev/null 2>&1 && timeout 2 dunstctl reload >/dev/null 2>&1 || true

# Step 6: Sync Rofi Material 3 colors (~/.config/rofi/colors.rasi + state mirror)
ROFI_BG_ALPHA="$(awk -v b="$BLUR_AMOUNT" 'BEGIN { v = 0.96 - (b * 0.14); if (v < 0.84) v = 0.84; if (v > 0.96) v = 0.96; printf "%.2f", v }')"
ROFI_CARD_ALPHA="$(awk -v b="$BLUR_AMOUNT" 'BEGIN { v = 0.92 - (b * 0.14); if (v < 0.80) v = 0.80; if (v > 0.94) v = 0.94; printf "%.2f", v }')"
ROFI_SEL_ALPHA="$(awk -v b="$BLUR_AMOUNT" 'BEGIN { v = 0.96 - (b * 0.06); if (v < 0.88) v = 0.88; if (v > 0.98) v = 0.98; printf "%.2f", v }')"
TILE_RADIUS=$(( BORDER_RADIUS > 2 ? BORDER_RADIUS - 2 : BORDER_RADIUS ))
INNER_RADIUS=$(( BORDER_RADIUS > 4 ? BORDER_RADIUS - 4 : BORDER_RADIUS ))

ROFI_CONTENT="/* Auto-generated by quickshell/scripts/apply-palette.sh */
* {
    bg: rgba(${BG_RGB}, ${ROFI_BG_ALPHA});
    bg-input: rgba(${SURF_RGB}, ${ROFI_CARD_ALPHA});
    bg-card: rgba(${SURF_HIGH_RGB}, ${ROFI_CARD_ALPHA});
    bg-selected: rgba(${SURF_HOV_RGB}, ${ROFI_SEL_ALPHA});
    border-col: rgba(${BORDER_RGB}, 0.28);
    border-soft: rgba(${BORDER_RGB}, 0.14);
    fg: ${FG_HEX};
    muted: ${MUTED_HEX};
    accent: ${ACCENT_HEX};
    accent-fg: ${ACCENT_FG};
    accent-tint: rgba(${ACCENT_RGB}, 0.18);
    blue: ${BLUE_HEX};
    cyan: ${CYAN_HEX};
    green: ${CYAN_HEX};
    purple: ${ACCENT_HEX};
    alert: ${ALERT_HEX};

    arzon-radius: ${BORDER_RADIUS}px;
    arzon-tile-radius: ${TILE_RADIUS}px;
    arzon-inner-radius: ${INNER_RADIUS}px;
    arzon-font: \"${FONT_FAMILY} 10\";
    arzon-font-bold: \"${FONT_FAMILY} Bold 11\";
    arzon-font-sm: \"${FONT_FAMILY} 9\";
}
"
printf '%s' "$ROFI_CONTENT" | write_file_atomic "$ROFI_STATE_COLORS" || true
if [ -d "$HOME/.config/rofi" ] || [ -L "$HOME/.config/rofi" ]; then
  printf '%s' "$ROFI_CONTENT" | write_file_atomic "$ROFI_COLORS" || true
fi

if command -v hyprctl >/dev/null 2>&1; then
  timeout 2 hyprctl --batch "\
    keyword decoration:rounding ${BORDER_RADIUS};\
    keyword general:col.active_border rgba(${ACCENT_HEX#\#}ff);\
    keyword general:col.inactive_border rgba(${SURF_HOV_HEX#\#}aa)" >/dev/null 2>&1 || true
fi

if command -v gsettings >/dev/null 2>&1; then
  timeout 2 gsettings set org.gnome.desktop.interface color-scheme "prefer-dark" 2>/dev/null || true
  timeout 2 gsettings set org.gnome.desktop.interface gtk-theme "$GTK_THEME_NAME" 2>/dev/null || true
  if [ "$DO_FOLDERS" != true ]; then
    timeout 2 gsettings set org.gnome.desktop.interface icon-theme "$ICON_THEME" 2>/dev/null || true
  fi
fi
