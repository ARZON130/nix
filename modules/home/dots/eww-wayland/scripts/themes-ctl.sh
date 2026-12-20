#!/usr/bin/env bash
# Theme catalog, live search filter, and applier for Wayland arzon-themes (Eww).
# Reuses the catalog list output from ~/.config/eww/scripts/themes-ctl.sh.
set -u
export PATH="/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EWW_CFG="${ARZON_EWW_WL_CFG:-$HOME/.config/eww-wayland}"
[ -d "$EWW_CFG" ] || EWW_CFG="$(cd "$SCRIPT_DIR/.." && pwd)"
X11_THEMES="$HOME/.config/eww/scripts/themes-ctl.sh"

case "${1:-list}" in
  list)
    exec "$X11_THEMES" list "${2:-}"
    ;;
  filter)
    q="${2:-}"
    pending="/tmp/arzon-wl-themes-filter.pending"
    lock="/tmp/arzon-wl-themes-filter.lock"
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
        json="$("$X11_THEMES" list "$cur" 2>/dev/null || echo '{"total_count":0,"shown_count":0,"current":"","items":[]}')"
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
    json="$("$X11_THEMES" list "" 2>/dev/null || echo '{"total_count":0,"shown_count":0,"current":"","items":[]}')"
    timeout 2 eww -c "$EWW_CFG" update "theme_query=" "themes_data=${json}" >/dev/null 2>&1 || true
    ;;
esac
