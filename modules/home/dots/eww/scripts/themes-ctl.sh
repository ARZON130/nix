#!/usr/bin/env bash
# Theme catalog, live search filter, and applier for arzon-themes (Eww).
# Palettes curated from Colorschemes.js + dynamic Wallpaper extraction + Arzon classics.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
SETTINGS_FILE="$STATE_DIR/settings.json"
EWW_CFG="$HOME/.config/eww"

CATALOG_JSON='[
  {"id":"wallpaper","name":"Wallpaper","icon":"󰸉","bg":"#1a1d24","c1":"#2a303c","c2":"#d7cfc5","c3":"#7cb7ff","c4":"#8dc4c7","c5":"#98b88a","c6":"#e2342a"},
  {"id":"gruvbox","name":"Gruvbox","icon":"󰏘","bg":"#282828","c1":"#3c3836","c2":"#ebdbb2","c3":"#fabd2f","c4":"#8ec07c","c5":"#83a598","c6":"#fb4934"},
  {"id":"nord","name":"Nord","icon":"󰜗","bg":"#2e3440","c1":"#3b4252","c2":"#d8dee9","c3":"#88c0d0","c4":"#81a1c1","c5":"#a3be8c","c6":"#bf616a"},
  {"id":"tokyonight","name":"Tokyo Night","icon":"󰖔","bg":"#1a1b26","c1":"#24283b","c2":"#c0caf5","c3":"#7aa2f7","c4":"#7dcfff","c5":"#9ece6a","c6":"#f7768e"},
  {"id":"everforest","name":"Everforest","icon":"󰌪","bg":"#2d353b","c1":"#343f44","c2":"#d3c6aa","c3":"#a7c080","c4":"#83c092","c5":"#7fbbb3","c6":"#e67e80"},
  {"id":"catppuccin","name":"Catppuccin","icon":"󰄛","bg":"#1e1e2e","c1":"#313244","c2":"#cdd6f4","c3":"#89b4fa","c4":"#fab387","c5":"#a6e3a1","c6":"#f38ba8"},
  {"id":"solarized","name":"Solarized","icon":"󰖨","bg":"#002b36","c1":"#073642","c2":"#93a1a1","c3":"#268bd2","c4":"#2aa198","c5":"#859900","c6":"#dc322f"},
  {"id":"rose-pine","name":"Rose Pine","icon":"󰣐","bg":"#191724","c1":"#26233a","c2":"#e0def4","c3":"#9ccfd8","c4":"#f6c177","c5":"#c4a7e7","c6":"#eb6f92"},
  {"id":"monochrome","name":"Monochrome","icon":"󰌁","bg":"#121212","c1":"#262626","c2":"#e0e0e0","c3":"#ffffff","c4":"#b0b0b0","c5":"#888888","c6":"#666666"},
  {"id":"ayu","name":"Ayu","icon":"󰔎","bg":"#0b0e14","c1":"#131721","c2":"#bfbdb6","c3":"#e6b450","c4":"#73b8ff","c5":"#73d066","c6":"#f07171"},
  {"id":"moonfly","name":"Moonfly","icon":"󰽥","bg":"#080808","c1":"#1c1c1c","c2":"#bdbdbd","c3":"#80a0ff","c4":"#e3c78a","c5":"#8cc85f","c6":"#ff5d5d"},
  {"id":"editorial","name":"Editorial","icon":"󰂺","bg":"#0a0a0b","c1":"#161516","c2":"#d7cfc5","c3":"#ded6cc","c4":"#88a9d4","c5":"#98b88a","c6":"#e2342a"},
  {"id":"warm","name":"Warm Ember","icon":"󰈸","bg":"#1a1614","c1":"#2a231f","c2":"#e6dfd5","c3":"#dfa65a","c4":"#7ab3a8","c5":"#95ab7b","c6":"#d96b52"},
  {"id":"islands","name":"Glacier","icon":"󰐾","bg":"#0d1017","c1":"#181d29","c2":"#e2e8f5","c3":"#7cb7ff","c4":"#6fd4db","c5":"#8fd19a","c6":"#eb6363"}
]'

emit_list() {
  local query="${1:-}"
  local current="editorial"
  local use_wall="false"
  local wp_c1="#2a303c" wp_c2="#d7cfc5" wp_c3="#7cb7ff" wp_c4="#8dc4c7" wp_c5="#98b88a" wp_c6="#e2342a"

  if [ -s "$SETTINGS_FILE" ]; then
    current="$(jq -r '.color_scheme // .preset // "editorial"' "$SETTINGS_FILE" 2>/dev/null || echo editorial)"
    use_wall="$(jq -r 'if .use_wallpaper_colors == true then "true" else "false" end' "$SETTINGS_FILE" 2>/dev/null || echo false)"
    [ "$use_wall" = "true" ] && current="wallpaper"
    if jq -e '.wallpaper_palette.accent_hex' "$SETTINGS_FILE" >/dev/null 2>&1; then
      wp_c1="#$(jq -r '.wallpaper_palette.bg_hex // "1a1d24"' "$SETTINGS_FILE")"
      wp_c2="$(jq -r '.wallpaper_palette.fg_hex // "#d7cfc5"' "$SETTINGS_FILE")"
      wp_c3="$(jq -r '.wallpaper_palette.accent_hex // "#7cb7ff"' "$SETTINGS_FILE")"
      wp_c4="$(jq -r '.wallpaper_palette.blue_hex // "#8dc4c7"' "$SETTINGS_FILE")"
      wp_c5="$(jq -r '.wallpaper_palette.green_hex // "#98b88a"' "$SETTINGS_FILE")"
      wp_c6="$(jq -r '.wallpaper_palette.alert_hex // "#e2342a"' "$SETTINGS_FILE")"
    fi
  fi

  jq -cn \
    --argjson cat "$CATALOG_JSON" \
    --arg q "$query" \
    --arg cur "$current" \
    --arg wp1 "$wp_c1" --arg wp2 "$wp_c2" --arg wp3 "$wp_c3" \
    --arg wp4 "$wp_c4" --arg wp5 "$wp_c5" --arg wp6 "$wp_c6" \
    '
    ($cat | map(
      if .id == "wallpaper" then
        . + {c1:$wp1, c2:$wp2, c3:$wp3, c4:$wp4, c5:$wp5, c6:$wp6}
      else . end
      | . + {active: (.id == $cur)}
    )) as $all |
    ($q | ascii_downcase | gsub("^[[:space:]]+|[[:space:]]+$"; "")) as $ql |
    (if $ql == "" then $all else [$all[] | select((.name | ascii_downcase | contains($ql)) or (.id | ascii_downcase | contains($ql)))] end) as $shown |
    {
      total_count: ($all | length),
      shown_count: ($shown | length),
      current: $cur,
      items: $shown
    }'
}

case "${1:-list}" in
  list)
    emit_list "${2:-}"
    ;;
  filter)
    q="${2:-}"
    pending="/tmp/arzon-themes-filter.pending"
    lock="/tmp/arzon-themes-filter.lock"
    tmp_p="${pending}.tmp.$$"
    printf '%s\n' "$q" > "$tmp_p" && mv -f "$tmp_p" "$pending"
    if command -v flock >/dev/null 2>&1; then
      exec 9>"$lock"
      flock -n 9 || exit 0
    fi
    first=true
    last=""
    sleep 0.085
    while true; do
      cur=""
      [ -r "$pending" ] && IFS= read -r cur < "$pending"
      if [ "$first" = true ] || [ "$cur" != "$last" ]; then
        json="$(emit_list "$cur")"
        timeout 2 eww -c "$EWW_CFG" update "themes_data=${json}" >/dev/null 2>&1 || true
        last="$cur"
        first=false
      fi
      sleep 0.08
      cur=""
      [ -r "$pending" ] && IFS= read -r cur < "$pending"
      [ "$cur" = "$last" ] && break
    done
    exec 9>&- 2>/dev/null || true
    ;;
  apply)
    tid="${2:-}"
    [ -z "$tid" ] && exit 0
    "$EWW_CFG/scripts/settings-ctl.sh" set-theme "$tid" >/dev/null 2>&1 || true
    json="$(emit_list "")"
    timeout 2 eww -c "$EWW_CFG" update "theme_query=" "themes_data=${json}" >/dev/null 2>&1 || true
    ;;
esac
