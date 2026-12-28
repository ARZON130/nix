#!/usr/bin/env arzon-python-gtk3
"""
Generate a lightweight dynamic folder icon overlay (~/.local/share/icons/arzon-dynamic/)
inheriting Papirus-Dark so Nautilus folders track the active wallpaper/theme accent color
without shipping a custom file manager.
"""
import argparse
import colorsys
import glob
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

PAPIRUS_FRONT = "#5294e2"
PAPIRUS_BACK = "#4877b1"
PAPIRUS_GLYPH = "#1d344f"
SIZES = ("16x16", "22x22", "24x24", "32x32", "48x48", "64x64")

COLOR_VARIANT_PREFIXES = (
    "folder-adwaita",
    "folder-black",
    "folder-bluegrey",
    "folder-breeze",
    "folder-brown",
    "folder-carmine",
    "folder-cyan",
    "folder-darkcyan",
    "folder-deeporange",
    "folder-green",
    "folder-grey",
    "folder-indigo",
    "folder-magenta",
    "folder-nordic",
    "folder-orange",
    "folder-palebrown",
    "folder-paleorange",
    "folder-pink",
    "folder-red",
    "folder-teal",
    "folder-violet",
    "folder-white",
    "folder-yaru",
    "folder-yellow",
)


def norm_hex(h: str, fallback: str) -> str:
    h = (h or "").strip().lstrip("#")
    if not re.fullmatch(r"[0-9a-fA-F]{6}", h):
        return fallback
    return "#" + h.lower()


def hex_to_rgb(h: str):
    h = h.lstrip("#")
    return tuple(int(h[i : i + 2], 16) / 255.0 for i in (0, 2, 4))


def rgb_to_hex(r: float, g: float, b: float) -> str:
    ri = max(0, min(255, int(round(r * 255))))
    gi = max(0, min(255, int(round(g * 255))))
    bi = max(0, min(255, int(round(b * 255))))
    return f"#{ri:02x}{gi:02x}{bi:02x}"


def derive_back_color(front_hex: str) -> str:
    r, g, b = hex_to_rgb(front_hex)
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    l_back = max(0.08, l * 0.78)
    s_back = min(1.0, s * 1.05)
    return rgb_to_hex(*colorsys.hls_to_rgb(h, l_back, s_back))


def derive_glyph_color(front_hex: str) -> str:
    r, g, b = hex_to_rgb(front_hex)
    lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    if lum > 0.32:
        return rgb_to_hex(*colorsys.hls_to_rgb(h, max(0.10, l * 0.34), min(0.85, s * 0.9)))
    return rgb_to_hex(*colorsys.hls_to_rgb(h, min(0.94, max(0.82, l + 0.55)), min(0.45, s * 0.7)))


def find_papirus_dark() -> Path | None:
    user = os.environ.get("USER", "")
    candidates = [
        f"/etc/profiles/per-user/{user}/share/icons/Papirus-Dark",
        "/run/current-system/sw/share/icons/Papirus-Dark",
        os.path.expanduser("~/.local/share/icons/Papirus-Dark"),
    ]
    candidates.extend(sorted(glob.glob("/nix/store/*-papirus-icon-theme-*/share/icons/Papirus-Dark")))
    for c in candidates:
        p = Path(c)
        if (p / "48x48" / "places" / "folder.svg").exists():
            return p
    return None


def is_default_folder_entry(name: str) -> bool:
    if not name.endswith(".svg"):
        return False
    if name in ("folder.svg", "inode-directory.svg", "user-home.svg", "user-desktop.svg"):
        return True
    if name.startswith("folder-blue"):
        return False
    if name.startswith("user-blue"):
        return False
    if any(name.startswith(pref + "-") or name == pref + ".svg" for pref in COLOR_VARIANT_PREFIXES):
        return False
    return name.startswith("folder-") or name.startswith("user-")


def write_index_theme(out_dir: Path, sizes_present: list[str]) -> None:
    dirs_str = ",".join(f"{sz}/places" for sz in sizes_present)
    lines = [
        "[Icon Theme]",
        "Name=Arzon Dynamic",
        "Comment=Dynamic wallpaper-colored folders inheriting Papirus-Dark",
        "Inherits=Papirus-Dark,Papirus,Adwaita,hicolor",
        f"Directories={dirs_str}",
        "",
    ]
    for sz in sizes_present:
        px = sz.split("x")[0]
        lines.extend([
            f"[{sz}/places]",
            "Context=Places",
            f"Size={px}",
            "MinSize=16",
            "MaxSize=256",
            "Type=Scalable",
            "",
        ])
    tmp = out_dir / f"index.theme.tmp.{os.getpid()}"
    tmp.write_text("\n".join(lines), encoding="utf-8")
    tmp.replace(out_dir / "index.theme")


def recolor_svg(svg_text: str, front: str, back: str, glyph: str) -> str:
    out = re.sub(PAPIRUS_FRONT, front, svg_text, flags=re.IGNORECASE)
    out = re.sub(PAPIRUS_BACK, back, out, flags=re.IGNORECASE)
    out = re.sub(PAPIRUS_GLYPH, glyph, out, flags=re.IGNORECASE)
    return out


def refresh_icon_theme_live(theme_name: str) -> None:
    gsettings = shutil.which("gsettings")
    if not gsettings:
        return
    try:
        cur = subprocess.run(
            [gsettings, "get", "org.gnome.desktop.interface", "icon-theme"],
            capture_output=True, text=True, timeout=2, check=False,
        ).stdout.strip().strip("'")
        if cur == theme_name:
            subprocess.run(
                [gsettings, "set", "org.gnome.desktop.interface", "icon-theme", "Papirus-Dark"],
                timeout=2, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
        subprocess.run(
            [gsettings, "set", "org.gnome.desktop.interface", "icon-theme", theme_name],
            timeout=2, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
    except Exception:
        pass


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--accent", required=True, help="Primary/accent hex color for folder front")
    ap.add_argument("--back", default="", help="Optional darker hex for folder back tab")
    ap.add_argument("--glyph", default="", help="Optional contrast hex for folder emblems")
    ap.add_argument("--out", default=os.path.expanduser("~/.local/share/icons/arzon-dynamic"))
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--apply", action="store_true", help="Refresh gsettings icon-theme live for Nautilus")
    args = ap.parse_args()

    front = norm_hex(args.accent, "#88a9d4")
    back = norm_hex(args.back, derive_back_color(front)) if args.back else derive_back_color(front)
    glyph = norm_hex(args.glyph, derive_glyph_color(front)) if args.glyph else derive_glyph_color(front)

    papirus = find_papirus_dark()
    if not papirus:
        print("Papirus-Dark not found; skipping dynamic folder icons.", file=sys.stderr)
        return 1

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    stamp_file = out_dir / ".color-stamp"
    stamp = f"{front}|{back}|{glyph}\n"
    if not args.force and stamp_file.exists() and stamp_file.read_text(encoding="utf-8") == stamp:
        if args.apply:
            refresh_icon_theme_live(out_dir.name)
        return 0

    sizes_present: list[str] = []
    written = 0
    for sz in SIZES:
        src_places = papirus / sz / "places"
        if not src_places.is_dir():
            continue
        dst_places = out_dir / sz / "places"
        dst_places.mkdir(parents=True, exist_ok=True)
        sizes_present.append(sz)

        for entry in src_places.iterdir():
            name = entry.name
            if not is_default_folder_entry(name):
                continue
            try:
                real = entry.resolve(strict=True)
                svg = real.read_text(encoding="utf-8")
            except Exception:
                continue
            if PAPIRUS_FRONT not in svg.lower() and PAPIRUS_BACK not in svg.lower():
                continue
            recolored = recolor_svg(svg, front, back, glyph)
            dst_file = dst_places / name
            tmp_file = dst_places / f".{name}.tmp.{os.getpid()}"
            tmp_file.write_text(recolored, encoding="utf-8")
            tmp_file.replace(dst_file)
            written += 1

    write_index_theme(out_dir, sizes_present)
    tmp_stamp = out_dir / f".color-stamp.tmp.{os.getpid()}"
    tmp_stamp.write_text(stamp, encoding="utf-8")
    tmp_stamp.replace(stamp_file)

    upd_cache = shutil.which("gtk-update-icon-cache") or shutil.which("gtk4-update-icon-cache")
    if upd_cache:
        subprocess.run(
            [upd_cache, "-f", "-t", str(out_dir)],
            timeout=5, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )

    if args.apply:
        refresh_icon_theme_live(out_dir.name)

    print(f"arzon-dynamic: wrote {written} folder SVGs (front={front}, back={back}, glyph={glyph})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
