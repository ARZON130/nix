pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Scans ~/Pictures/Wallpapers (with cached ffprobe dimensions for List view)
// and applies wallpapers cleanly via awww + ThemeBridge.applyWallpaper().
Singleton {
    id: root

    property var wallpapers: []
    property bool scanning: false
    property string activePath: Theme.sourceWallpaper

    Connections {
        target: Theme
        function onRecoloured() {
            if (Theme.sourceWallpaper !== "")
                root.activePath = Theme.sourceWallpaper;
        }
    }

    function refresh() {
        if (scanProc.running)
            return;
        root.scanning = true;
        scanProc.command = [
            "sh", "-c",
            "dir=\"$1\"; cache='/tmp/arzon-qs-wp-dims.tsv'; " +
            "[ -d \"$dir\" ] || { printf '[]\\n'; exit 0; }; " +
            "touch \"$cache\" 2>/dev/null || true; " +
            "has_ffp=0; command -v ffprobe >/dev/null 2>&1 && has_ffp=1; " +
            "tmp_new=\"${cache}.tmp.$$\"; : > \"$tmp_new\"; " +
            "find \"$dir\" -maxdepth 2 -type f \\( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' -o -iname '*.avif' -o -iname '*.bmp' \\) | LC_ALL=C sort | " +
            "while IFS= read -r p; do " +
            "  dims=''; " +
            "  dims=$(awk -F'\\t' -v k=\"$p\" '$1==k {print $2; exit}' \"$cache\" 2>/dev/null || true); " +
            "  if [ -z \"$dims\" ] && [ \"$has_ffp\" = '1' ]; then " +
            "    dims=$(timeout 1 ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 \"$p\" 2>/dev/null | head -n 1 || true); " +
            "    case \"$dims\" in [0-9]*x[0-9]*) ;; *) dims='' ;; esac; " +
            "  fi; " +
            "  [ -n \"$dims\" ] && printf '%s\\t%s\\n' \"$p\" \"$dims\" >> \"$tmp_new\"; " +
            "  printf '%s\\t%s\\n' \"$p\" \"$dims\"; " +
            "done | jq -R -s 'split(\"\\n\") | map(select(length > 0)) | map(split(\"\\t\") | {path: .[0], name: (.[0] | split(\"/\") | last | sub(\"\\\\.[^.]+$\"; \"\")), ext: (.[0] | split(\".\") | last | ascii_upcase), dims: ((.[1] // \"\") | gsub(\"x\"; \"×\"))})'; " +
            "mv -f \"$tmp_new\" \"$cache\" 2>/dev/null || rm -f \"$tmp_new\"",
            "arzon-wp-scan", Prefs.wallpaperDir
        ];
        scanProc.running = true;
    }

    function apply(imgPath) {
        const clean = (imgPath || "").trim();
        if (!clean)
            return;
        const tr = (Prefs.wallpaperTransition === "wipe" || Prefs.wallpaperTransition === "grow"
                 || Prefs.wallpaperTransition === "fade" || Prefs.wallpaperTransition === "center")
                 ? Prefs.wallpaperTransition : "grow";
        root.activePath = clean;
        Quickshell.execDetached([
            "sh", "-c",
            "if command -v awww >/dev/null 2>&1; then awww img \"$1\" --transition-type \"$2\" --transition-duration 0.6; " +
            "elif command -v swww >/dev/null 2>&1; then swww img \"$1\" --transition-type \"$2\" --transition-duration 0.6; fi",
            "arzon-wp-apply", clean, tr
        ]);
        ThemeBridge.applyWallpaper(clean);
    }

    Process {
        id: scanProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.scanning = false;
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    const arr = JSON.parse(raw);
                    if (Array.isArray(arr))
                        root.wallpapers = arr;
                } catch (e) {
                }
            }
        }
    }

    Component.onCompleted: root.refresh()
}
