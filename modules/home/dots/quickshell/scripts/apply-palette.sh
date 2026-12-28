#!/usr/bin/env bash
# Unified Material 3 palette engine for Arzon Quickshell:
# 1) Extracts Material 3 palette from the active wallpaper via matugen (writes ~/.cache/arzon/matugen.json)
# 2) Updates GTK3 & GTK4 user CSS (triggering gtk-overlay live reload in Nautilus & GTK3 apps)
# 3) Generates dynamic wallpaper-tinted Nautilus folder icons (~/.local/share/icons/arzon-dynamic/)
# 4) Syncs Hyprlock, Alacritty, Rofi, live Hyprland borders, Vesktop M3 theme/QuickCSS, and live terminal OSC
set -u
export LC_NUMERIC=C
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

if ! command -v jq >/dev/null 2>&1; then
  echo "apply-palette: missing required dependency 'jq'" >&2
  exit 1
fi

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
NVIM_PALETTE="$CACHE_DIR/nvim-palette.lua"
ROFI_STATE_COLORS="$STATE_DIR/rofi-colors.rasi"
LOCK_FILE="/tmp/arzon-apply-palette.lock"
PY_BIN="$(command -v arzon-python-gtk3 2>/dev/null || command -v python3 2>/dev/null || true)"
ICON_THEME_DYNAMIC="arzon-dynamic"
GTK_THEME_NAME="adw-gtk3-dark"

mkdir -p "$CACHE_DIR" "$STATE_DIR" "$GTK3_DIR" "$GTK4_DIR"

WALLPAPER=""
PRESET=""
FORCE_WALLPAPER=false
USE_EXISTING_JSON=false
DO_FOLDERS=true
DRY_RUN=false

while [ $# -gt 0 ]; do
  case "$1" in
    --wallpaper)       WALLPAPER="${2:-}"; shift 2 ;;
    --preset)          PRESET="${2:-}"; shift 2 ;;
    --force-wallpaper) FORCE_WALLPAPER=true; shift ;;
    --json)            USE_EXISTING_JSON=true; shift ;;
    --no-folders)      DO_FOLDERS=false; shift ;;
    --dry-run)         DRY_RUN=true; shift ;;
    -*)                shift ;;
    *)                 [ -z "$WALLPAPER" ] && WALLPAPER="$1"; shift ;;
  esac
done

if [ "$DRY_RUN" != true ] && command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK_FILE"
  flock -w 15 9 || exit 0
fi

# Read typography, rounding, blur & color mode prefs in a single jq pass
PREF_MODE="wallpaper"
PREF_PRESET="tokyo-night"
FONT_FAMILY="JetBrainsMono Nerd Font"
BORDER_RADIUS=14
BLUR_AMOUNT="0.22"
if [ -s "$QS_PREFS" ]; then
  IFS=$'\x1f' read -r p_mode p_preset p_font p_rad p_blur < <(
    jq -r '[
      (.colorMode // "wallpaper"),
      (.colorPreset // "tokyo-night"),
      (.fontFamily // "JetBrainsMono Nerd Font"),
      (.cornerRadius // 14 | tostring),
      (.blurAmount // 0.22 | tostring)
    ] | join("\u001f")' "$QS_PREFS" 2>/dev/null || true
  )
  [ -n "${p_mode:-}" ] && PREF_MODE="$p_mode"
  [ -n "${p_preset:-}" ] && PREF_PRESET="$p_preset"
  [ -n "${p_font:-}" ] && FONT_FAMILY="$p_font"
  case "${p_rad:-}" in ''|*[!0-9]*) ;; *) BORDER_RADIUS="$p_rad" ;; esac
  [ -n "${p_blur:-}" ] && BLUR_AMOUNT="$p_blur"
fi

# Auto-respect Fixed Scheme mode from qs-prefs.json unless explicitly forced to wallpaper mode
if [ -z "$PRESET" ] && [ "$FORCE_WALLPAPER" != true ] && [ "$USE_EXISTING_JSON" != true ] && [ "$PREF_MODE" = "preset" ]; then
  PRESET="$PREF_PRESET"
fi

emit_preset_json() {
  local pid="$1" src_wp="$2"
  local s sl sc sh shh fg sub pri onp pc onpc sec ter err one out outv
  case "$pid" in
    catppuccin-mocha)
      s="#1e1e2e"; sl="#181825"; sc="#242437"; sh="#313244"; shh="#45475a"
      fg="#cdd6f4"; sub="#a6adc8"; pri="#cba6f7"; onp="#11111b"
      pc="#42355e"; onpc="#f2e8ff"; sec="#89b4fa"; ter="#94e2d5"
      err="#f38ba8"; one="#11111b"; out="#6c7086"; outv="#45475a" ;;
    kanagawa)
      s="#1f1f28"; sl="#16161d"; sc="#2a2a37"; sh="#363646"; shh="#434357"
      fg="#dcd7ba"; sub="#a6a69c"; pri="#7e9cd8"; onp="#16161d"
      pc="#2d4f67"; onpc="#e6eefc"; sec="#957fb8"; ter="#7aa89f"
      err="#e82424"; one="#fff4f2"; out="#727169"; outv="#363646" ;;
    rose-pine)
      s="#191724"; sl="#1f1d2e"; sc="#26233a"; sh="#312d47"; shh="#403d52"
      fg="#e0def4"; sub="#908caa"; pri="#c4a7e7"; onp="#191724"
      pc="#463960"; onpc="#f1e8ff"; sec="#9ccfd8"; ter="#ebbcba"
      err="#eb6f92"; one="#191724"; out="#6e6a86"; outv="#403d52" ;;
    gruvbox-dark)
      s="#1d2021"; sl="#282828"; sc="#32302f"; sh="#3c3836"; shh="#504945"
      fg="#ebdbb2"; sub="#bdae93"; pri="#fabd2f"; onp="#1d2021"
      pc="#5c4616"; onpc="#fff2cc"; sec="#83a598"; ter="#8ec07c"
      err="#fb4934"; one="#1d2021"; out="#7c6f64"; outv="#504945" ;;
    nord)
      s="#242933"; sl="#2e3440"; sc="#353c4a"; sh="#3b4252"; shh="#434c5e"
      fg="#eceff4"; sub="#d8dee9"; pri="#88c0d0"; onp="#1d222b"
      pc="#375364"; onpc="#e5f6fb"; sec="#81a1c1"; ter="#a3be8c"
      err="#bf616a"; one="#eceff4"; out="#616e88"; outv="#4c566a" ;;
    oled-mono)
      s="#000000"; sl="#0a0a0a"; sc="#121212"; sh="#1c1c1c"; shh="#282828"
      fg="#f5f5f5"; sub="#a3a3a3"; pri="#ffffff"; onp="#000000"
      pc="#2e2e2e"; onpc="#ffffff"; sec="#d4d4d4"; ter="#9e9e9e"
      err="#ff5c5c"; one="#000000"; out="#525252"; outv="#262626" ;;
    tokyo-night|*)
      pid="tokyo-night"
      s="#1a1b26"; sl="#1f2335"; sc="#24283b"; sh="#2f3549"; shh="#3b4261"
      fg="#c0caf5"; sub="#9aa5ce"; pri="#7aa2f7"; onp="#15161e"
      pc="#2e3c64"; onpc="#dce6ff"; sec="#bb9af7"; ter="#7dcfff"
      err="#f7768e"; one="#1a1b26"; out="#565f89"; outv="#3b4261" ;;
  esac

  jq -n \
    --arg wp "$src_wp" --arg pid "$pid" \
    --arg s "$s" --arg sl "$sl" --arg sc "$sc" --arg sh "$sh" --arg shh "$shh" \
    --arg fg "$fg" --arg sub "$sub" --arg pri "$pri" --arg onp "$onp" \
    --arg pc "$pc" --arg onpc "$onpc" --arg sec "$sec" --arg ter "$ter" \
    --arg err "$err" --arg one "$one" --arg out "$out" --arg outv "$outv" \
    '{
      _source_wallpaper: $wp,
      _preset: $pid,
      colors: {
        dark: {
          surface: $s,
          surface_container_low: $sl,
          surface_container: $sc,
          surface_container_high: $sh,
          surface_container_highest: $shh,
          on_surface: $fg,
          on_surface_variant: $sub,
          primary: $pri,
          on_primary: $onp,
          primary_container: $pc,
          on_primary_container: $onpc,
          secondary: $sec,
          tertiary: $ter,
          error: $err,
          on_error: $one,
          outline: $out,
          outline_variant: $outv
        }
      }
    }'
}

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
    chmod 0644 "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$target"
    return 0
  fi
  rm -f "$tmp"
  return 1
}

hex_to_rgb_csv() {
  local hex="${1#\#}"
  if [[ ! "$hex" =~ ^[0-9a-fA-F]{6}$ ]]; then
    hex="18171a"
  fi
  printf '%d, %d, %d' "$((16#${hex:0:2}))" "$((16#${hex:2:2}))" "$((16#${hex:4:2}))"
}

detect_active_wallpaper() {
  local w=""
  if command -v awww >/dev/null 2>&1; then
    w="$(timeout 2 awww query 2>/dev/null | sed -n 's/.*image:[[:space:]]*//p' | head -n 1 | tr -d '\r' || true)"
  fi
  if [ -z "$w" ] && [ -s "$SETTINGS_JSON" ]; then
    w="$(jq -r '.wallpaper_source // ""' "$SETTINGS_JSON" 2>/dev/null || true)"
  fi
  printf '%s' "$w"
}

# Step 1: Resolve active palette (Fixed Preset OR Wallpaper via matugen)
SOURCE_JSON="$MATUGEN_JSON"
DRY_TMP_JSON=""
if [ -n "$PRESET" ]; then
  existing_wp=""
  if [ -s "$MATUGEN_JSON" ]; then
    existing_wp="$(jq -r '._source_wallpaper // ""' "$MATUGEN_JSON" 2>/dev/null || true)"
  fi
  [ -z "$existing_wp" ] && existing_wp="$(detect_active_wallpaper)"
  if [ "$DRY_RUN" = true ]; then
    DRY_TMP_JSON="$(mktemp "${CACHE_DIR}/.preset-dry.XXXXXX")"
    emit_preset_json "$PRESET" "$existing_wp" > "$DRY_TMP_JSON"
    SOURCE_JSON="$DRY_TMP_JSON"
  else
    emit_preset_json "$PRESET" "$existing_wp" | write_file_atomic "$MATUGEN_JSON" || true
  fi
elif [ "$USE_EXISTING_JSON" != true ] && [ "$DRY_RUN" != true ]; then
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

# Final safety fallback only if SOURCE_JSON still does not exist (never writes MATUGEN_JSON in --dry-run)
if [ ! -s "$SOURCE_JSON" ] || ! jq -e '.colors' "$SOURCE_JSON" >/dev/null 2>&1; then
  fallback_target="$MATUGEN_JSON"
  if [ "$DRY_RUN" = true ]; then
    [ -z "$DRY_TMP_JSON" ] && DRY_TMP_JSON="$(mktemp "${CACHE_DIR}/.preset-dry.XXXXXX")"
    fallback_target="$DRY_TMP_JSON"
    SOURCE_JSON="$DRY_TMP_JSON"
  fi
  write_file_atomic "$fallback_target" <<'EOF'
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
' "$SOURCE_JSON" 2>/dev/null || true)"
[ -n "$DRY_TMP_JSON" ] && rm -f "$DRY_TMP_JSON"
eval "$eval_lines"

BG_RGB="$(hex_to_rgb_csv "$BG_HEX")"
SURF_RGB="$(hex_to_rgb_csv "$SURF_HEX")"
SURF_HIGH_RGB="$(hex_to_rgb_csv "$SURF_HIGH_HEX")"
SURF_HOV_RGB="$(hex_to_rgb_csv "$SURF_HOV_HEX")"
ACCENT_RGB="$(hex_to_rgb_csv "$ACCENT_HEX")"
BORDER_RGB="$(hex_to_rgb_csv "$BORDER_HEX")"

# Read cursor prefs cleanly in a single jq pass
CURSOR_THEME="Bibata-Modern-Classic"
CURSOR_SIZE=24
if [ -s "$SETTINGS_JSON" ]; then
  IFS=$'\x1f' read -r c_theme c_size < <(
    jq -r '[(.cursor_theme // "Bibata-Modern-Classic"), (.cursor_size // 24 | tostring)] | join("\u001f")' "$SETTINGS_JSON" 2>/dev/null || true
  )
  [ -n "${c_theme:-}" ] && CURSOR_THEME="$c_theme"
  case "${c_size:-}" in ''|*[!0-9]*) ;; *) CURSOR_SIZE="$c_size" ;; esac
fi

read -r GTK_ALPHA ROFI_BG_ALPHA ROFI_CARD_ALPHA ROFI_SEL_ALPHA < <(
  awk -v b="$BLUR_AMOUNT" 'BEGIN {
    g = 1.0 - (b * 0.14); if (g < 0.86) g = 0.86; if (g > 1.0) g = 1.0
    rb = 0.96 - (b * 0.14); if (rb < 0.84) rb = 0.84; if (rb > 0.96) rb = 0.96
    rc = 0.92 - (b * 0.14); if (rc < 0.80) rc = 0.80; if (rc > 0.94) rc = 0.94
    rs = 0.96 - (b * 0.06); if (rs < 0.88) rs = 0.88; if (rs > 0.98) rs = 0.98
    printf "%.2f %.2f %.2f %.2f", g, rb, rc, rs
  }'
)
WIN_BG="rgba(${BG_RGB}, ${GTK_ALPHA})"
SURF_BG="rgba(${SURF_RGB}, ${GTK_ALPHA})"
BORDER_COL="rgba(${BORDER_RGB}, 0.22)"
SHADE_COL="rgba(0, 0, 0, 0.36)"
SCROLL_OUT="rgba(${BG_RGB}, 0.50)"
ICON_THEME="Papirus-Dark"
[ "$DO_FOLDERS" = true ] && ICON_THEME="$ICON_THEME_DYNAMIC"

VESKTOP_DIR=""
if [ -d "$HOME/.config/vesktop" ]; then
  VESKTOP_DIR="$HOME/.config/vesktop"
elif [ -d "$HOME/.var/app/dev.vencord.Vesktop/config/vesktop" ]; then
  VESKTOP_DIR="$HOME/.var/app/dev.vencord.Vesktop/config/vesktop"
fi

if [ "$DRY_RUN" = true ]; then
  vesktop_status="disabled"
  [ -n "$VESKTOP_DIR" ] && vesktop_status="enabled"
  hyprspace_status="disabled"
  if command -v hyprctl >/dev/null 2>&1 && timeout 2 hyprctl plugins list 2>/dev/null | grep -qi 'Hyprspace'; then
    hyprspace_status="enabled"
  fi
  mode_lbl="wallpaper"
  [ -n "$PRESET" ] && mode_lbl="preset:${PRESET}"
  printf 'DRY_RUN ok: mode=%s bg=%s surf=%s accent=%s fg=%s icon_theme=%s vesktop=%s hyprspace=%s osc=enabled\n' \
    "$mode_lbl" "$BG_HEX" "$SURF_HEX" "$ACCENT_HEX" "$FG_HEX" "$ICON_THEME" "$vesktop_status" "$hyprspace_status"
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
  if [ -n "$PY_BIN" ] && [ -r "$SCRIPT_DIR/gen-folder-icons.py" ]; then
    "$PY_BIN" "$SCRIPT_DIR/gen-folder-icons.py" --accent "$ACCENT_HEX" --glyph "$ACCENT_FG" --apply >/dev/null 2>&1 || true
  fi
fi

# Step 5: Sync Hyprlock, Alacritty & Hyprland border colors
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

# Step 5b: Sync Neovim Material 3 live palette (~/.cache/arzon/nvim-palette.lua)
write_file_atomic "$NVIM_PALETTE" <<EOF
-- Auto-generated by quickshell/scripts/apply-palette.sh
return {
  bg = "${BG_HEX}",
  surface = "${SURF_HEX}",
  surface_high = "${SURF_HIGH_HEX}",
  surface_highest = "${SURF_HOV_HEX}",
  fg = "${FG_HEX}",
  fg_muted = "${MUTED_HEX}",
  primary = "${ACCENT_HEX}",
  on_primary = "${ACCENT_FG}",
  secondary = "${BLUE_HEX}",
  tertiary = "${CYAN_HEX}",
  error = "${ALERT_HEX}",
  on_error = "${ALERT_FG}",
  border = "${BORDER_HEX}",
}
EOF

# Step 6: Sync Rofi Material 3 colors (~/.local/state/arzon/rofi-colors.rasi — avoids dirtying tracked repo files)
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

if command -v hyprctl >/dev/null 2>&1; then
  timeout 2 hyprctl --batch "\
    keyword decoration:rounding ${BORDER_RADIUS};\
    keyword general:col.active_border rgba(${ACCENT_HEX#\#}ff);\
    keyword general:col.inactive_border rgba(${SURF_HOV_HEX#\#}aa)" >/dev/null 2>&1 || true

  # Sync Hyprspace overview palette only when the Hyprspace plugin is loaded (0 errors if disabled)
  if timeout 2 hyprctl plugins list 2>/dev/null | grep -qi 'Hyprspace'; then
    timeout 2 hyprctl --batch "\
      keyword plugin:overview:panelColor rgba(${BG_HEX#\#}e8);\
      keyword plugin:overview:panelBorderColor rgba(${BORDER_HEX#\#}55);\
      keyword plugin:overview:workspaceActiveBackground rgba(${SURF_HIGH_HEX#\#}cc);\
      keyword plugin:overview:workspaceActiveBorder rgba(${ACCENT_HEX#\#}ff);\
      keyword plugin:overview:workspaceInactiveBackground rgba(${SURF_HEX#\#}99);\
      keyword plugin:overview:workspaceInactiveBorder rgba(${SURF_HOV_HEX#\#}99)" >/dev/null 2>&1 || true
  fi
fi

if command -v gsettings >/dev/null 2>&1; then
  timeout 2 gsettings set org.gnome.desktop.interface color-scheme "prefer-dark" 2>/dev/null || true
  timeout 2 gsettings set org.gnome.desktop.interface gtk-theme "$GTK_THEME_NAME" 2>/dev/null || true
  if [ "$DO_FOLDERS" != true ]; then
    timeout 2 gsettings set org.gnome.desktop.interface icon-theme "$ICON_THEME" 2>/dev/null || true
  fi
fi

# Step 7: Live Vesktop Material 3 Theme Sync (dedicated theme file + delimited QuickCSS block)
sync_vesktop_theme() {
  [ -n "$VESKTOP_DIR" ] && [ -d "$VESKTOP_DIR" ] || return 0

  local theme_file="$VESKTOP_DIR/themes/arzon-m3.theme.css"
  local quick_css="$VESKTOP_DIR/settings/quickCss.css"
  local css_block

  css_block="/* ARZON-THEME-START */
/* Auto-generated Material 3 palette by quickshell/scripts/apply-palette.sh */
:root,
.theme-dark {
  --bg-base-primary: ${BG_HEX};
  --bg-base-secondary: ${SURF_HEX};
  --bg-base-tertiary: ${BG_HEX};
  --background-primary: ${BG_HEX};
  --background-secondary: ${SURF_HEX};
  --background-secondary-alt: ${SURF_HIGH_HEX};
  --background-tertiary: ${BG_HEX};
  --background-floating: ${SURF_HIGH_HEX};
  --background-accent: ${ACCENT_HEX};
  --background-modifier-hover: rgba(${SURF_HOV_RGB}, 0.55);
  --background-modifier-active: rgba(${SURF_HOV_RGB}, 0.78);
  --background-modifier-selected: rgba(${ACCENT_RGB}, 0.22);
  --background-modifier-accent: rgba(${BORDER_RGB}, 0.24);
  --channeltextarea-background: ${SURF_HIGH_HEX};
  --input-background: ${SURF_HIGH_HEX};
  --modal-background: ${SURF_HEX};
  --modal-footer-background: ${BG_HEX};
  --text-normal: ${FG_HEX};
  --text-muted: ${MUTED_HEX};
  --text-link: ${ACCENT_HEX};
  --header-primary: ${FG_HEX};
  --header-secondary: ${MUTED_HEX};
  --channels-default: ${MUTED_HEX};
  --interactive-normal: ${FG_HEX};
  --interactive-hover: ${ACCENT_HEX};
  --interactive-active: ${ACCENT_HEX};
  --interactive-muted: rgba(${BORDER_RGB}, 0.55);
  --brand-experiment: ${ACCENT_HEX};
  --brand-experiment-500: ${ACCENT_HEX};
  --brand-experiment-560: ${BLUE_HEX};
  --brand-experiment-600: ${BLUE_HEX};
  --brand-500: ${ACCENT_HEX};
  --brand-560: ${BLUE_HEX};
  --control-brand-foreground: ${ACCENT_HEX};
  --status-danger: ${ALERT_HEX};
  --status-positive: ${CYAN_HEX};
  --status-warning: ${BLUE_HEX};
  --bg-1: ${SURF_HOV_HEX};
  --bg-2: ${SURF_HIGH_HEX};
  --bg-3: ${SURF_HEX};
  --bg-4: ${BG_HEX};
  --hover: rgba(${SURF_HOV_RGB}, 0.65);
  --active: rgba(${ACCENT_RGB}, 0.22);
  --text-0: ${BG_HEX};
  --text-1: ${FG_HEX};
  --text-2: ${FG_HEX};
  --text-3: ${MUTED_HEX};
  --text-4: ${MUTED_HEX};
  --text-5: ${BORDER_HEX};
  --accent-1: ${CYAN_HEX};
  --accent-2: ${ACCENT_HEX};
  --accent-3: ${ACCENT_HEX};
  --accent-4: ${BLUE_HEX};
  --accent-5: ${ACCENT_HEX};
  --dnd-indicator: ${ALERT_HEX};
  --online-indicator: ${CYAN_HEX};
  --idle-indicator: ${BLUE_HEX};
}
/* ARZON-THEME-END */"

  if [ -d "$VESKTOP_DIR/themes" ]; then
    {
      printf '/**\n * @name Arzon Material 3\n * @description Live wallpaper-synced Material 3 palette generated by Arzon Quickshell.\n * @author Arzon\n * @version 1.0.0\n */\n\n'
      printf '%s\n' "$css_block"
    } | write_file_atomic "$theme_file" || true
  fi

  if [ -d "$VESKTOP_DIR/settings" ]; then
    local tmp_custom tmp_merged
    tmp_custom="$(mktemp "${STATE_DIR}/.vesktop-custom.XXXXXX")" || return 0
    tmp_merged="$(mktemp "${STATE_DIR}/.vesktop-merged.XXXXXX")" || { rm -f "$tmp_custom"; return 0; }

    if [ -f "$quick_css" ]; then
      awk '
        $0 == "/* ARZON-THEME-START */" { inside = 1; next }
        $0 == "/* ARZON-THEME-END */"   { inside = 0; next }
        !inside { print }
      ' "$quick_css" > "$tmp_custom" 2>/dev/null || : > "$tmp_custom"
    else
      : > "$tmp_custom"
    fi

    if [ -s "$tmp_custom" ]; then
      cat "$tmp_custom" > "$tmp_merged"
      printf '\n%s\n' "$css_block" >> "$tmp_merged"
    else
      printf '%s\n' "$css_block" > "$tmp_merged"
    fi

    # Write in-place when quickCss.css already exists so Vesktop/Vencord's inode watcher reloads live
    if [ -f "$quick_css" ]; then
      cat "$tmp_merged" > "$quick_css" 2>/dev/null || true
    else
      mv -f "$tmp_merged" "$quick_css" 2>/dev/null || true
    fi
    rm -f "$tmp_custom" "$tmp_merged"
  fi
}
sync_vesktop_theme

# Step 8: Emit live OSC palette sequences to active, writable user PTYs (non-blocking)
emit_live_terminal_osc() {
  local osc_payload
  osc_payload="$(printf '\033]10;%s\007\033]11;%s\007\033]12;%s\007\033]4;0;%s\007\033]4;1;%s\007\033]4;2;%s\007\033]4;3;%s\007\033]4;4;%s\007\033]4;5;%s\007\033]4;6;%s\007\033]4;7;%s\007\033]4;8;%s\007\033]4;9;%s\007\033]4;10;%s\007\033]4;11;%s\007\033]4;12;%s\007\033]4;13;%s\007\033]4;14;%s\007\033]4;15;%s\007' \
    "$FG_HEX" "$BG_HEX" "$ACCENT_HEX" \
    "$SURF_HEX" "$ALERT_HEX" "$CYAN_HEX" "$ACCENT_HEX" "$BLUE_HEX" "$ACCENT_HEX" "$CYAN_HEX" "$FG_HEX" \
    "$SURF_HOV_HEX" "$ALERT_HEX" "$CYAN_HEX" "$ACCENT_HEX" "$BLUE_HEX" "$ACCENT_HEX" "$CYAN_HEX" "$FG_HEX")"

  if [ -n "$PY_BIN" ]; then
    "$PY_BIN" -c '
import glob, os, sys
payload = sys.argv[1].encode("utf-8")
uid = os.getuid()
for pts in sorted(glob.glob("/dev/pts/[0-9]*")):
    try:
        st = os.stat(pts)
        if st.st_uid != uid:
            continue
        fd = os.open(pts, os.O_WRONLY | os.O_NONBLOCK | getattr(os, "O_NOCTTY", 0))
        try:
            os.write(fd, payload)
        finally:
            os.close(fd)
    except OSError:
        pass
' "$osc_payload" 2>/dev/null || true
  else
    local pts
    for pts in /dev/pts/[0-9]*; do
      [ -c "$pts" ] && [ -w "$pts" ] && [ -O "$pts" ] || continue
      timeout 0.15 sh -c 'printf "%s" "$1" > "$2"' _ "$osc_payload" "$pts" 2>/dev/null || true
    done
  fi
}
emit_live_terminal_osc
