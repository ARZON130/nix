#!/usr/bin/env bash
# Extracts a harmonious dark-glass color palette from the active wallpaper.
# Priority: explicit arg -> nitrogen bg-saved.cfg -> ~/.fehbg -> nitrogen dirs.
set -u
export LC_NUMERIC=C

# === Wallpaper Resolution ===
find_wallpaper() {
  if [ -n "${1:-}" ] && [ -f "$1" ]; then
    printf '%s' "$1"
    return 0
  fi

  local bg_cfg="$HOME/.config/nitrogen/bg-saved.cfg"
  if [ -f "$bg_cfg" ]; then
    local candidate=""
    # Prefer primary display [xin_0] or [xin_-1], fallback to first file=
    candidate="$(awk '
      /^\[xin_0\]|^\[xin_-1\]/ { in_pref=1; next }
      /^\[/ { in_pref=0; next }
      /^file=/ {
        sub(/^file=/, "")
        if (first == "") first = $0
        if (in_pref && pref == "") pref = $0
      }
      END { print (pref != "" ? pref : first) }
    ' "$bg_cfg")"
    if [ -n "$candidate" ] && [ -f "$candidate" ]; then
      printf '%s' "$candidate"
      return 0
    fi
  fi

  if [ -f "$HOME/.fehbg" ]; then
    local feh_img
    feh_img="$(sed -n "s/.*'\([^']*\)'.*/\1/p" "$HOME/.fehbg" | head -n 1)"
    if [ -n "$feh_img" ] && [ -f "$feh_img" ]; then
      printf '%s' "$feh_img"
      return 0
    fi
  fi

  local nitro_cfg="$HOME/.config/nitrogen/nitrogen.cfg"
  if [ -f "$nitro_cfg" ]; then
    local dirs dir img
    dirs="$(sed -n 's/^dirs=//p' "$nitro_cfg" | head -n 1)"
    IFS=';' read -r -a dir_arr <<< "$dirs"
    for dir in "${dir_arr[@]}"; do
      [ -d "$dir" ] || continue
      img="$(find "$dir" -maxdepth 2 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) 2>/dev/null | head -n 1)"
      if [ -n "$img" ] && [ -f "$img" ]; then
        printf '%s' "$img"
        return 0
      fi
    done
  fi

  return 1
}

# === Image Decoding ===
find_tool() {
  local name="$1" glob_pat="$2"
  if command -v "$name" >/dev/null 2>&1; then
    command -v "$name"
    return 0
  fi
  local p
  for p in $glob_pat; do
    if [ -x "$p" ]; then
      printf '%s' "$p"
      return 0
    fi
  done
  return 1
}

decode_to_rgb24() {
  local img="$1"
  local bin

  if bin="$(find_tool magick '/nix/store/*-imagemagick-*/bin/magick')"; then
    "$bin" "$img" -resize 64x64! -colorspace sRGB -depth 8 rgb:- 2>/dev/null && return 0
  fi

  if bin="$(find_tool convert '/nix/store/*-imagemagick-*/bin/convert')"; then
    "$bin" "$img" -resize 64x64! -colorspace sRGB -depth 8 rgb:- 2>/dev/null && return 0
  fi

  if bin="$(find_tool ffmpeg '/nix/store/*-ffmpeg-*/bin/ffmpeg')"; then
    "$bin" -v error -i "$img" -vf "scale=64:64:flags=bilinear" -frames:v 1 -f rawvideo -pix_fmt rgb24 - 2>/dev/null && return 0
  fi

  # Pure Perl fallback for PNG files (zero external dependencies)
  perl -MCompress::Zlib -e '
    use strict; use warnings;
    my $file = shift @ARGV;
    open my $fh, "<:raw", $file or exit 1;
    read($fh, my $sig, 8) == 8 && $sig eq "\x89PNG\r\n\x1a\n" or exit 1;
    my ($w, $h, $bd, $ct, $idat) = (0, 0, 0, 0, "");
    while (read($fh, my $hdr, 8) == 8) {
      my ($len, $type) = unpack("Na4", $hdr);
      read($fh, my $data, $len) == $len or last;
      read($fh, my $crc, 4);
      if ($type eq "IHDR") {
        ($w, $h, $bd, $ct) = unpack("NNCC", $data);
      } elsif ($type eq "IDAT") {
        $idat .= $data;
      } elsif ($type eq "IEND") {
        last;
      }
    }
    exit 1 unless $w > 0 && $h > 0 && $bd == 8 && ($ct == 2 || $ct == 6);
    my $bpp = ($ct == 6) ? 4 : 3;
    my $raw = uncompress($idat) or exit 1;
    my $stride = $w * $bpp;
    my $prev = "\0" x $stride;
    my $sy = int($h / 64) || 1;
    my $sx = int($w / 64) || 1;
    my $off = 0;
    binmode STDOUT;
    for (my $y = 0; $y < $h; $y++) {
      my $ftype = ord(substr($raw, $off, 1));
      my @row = unpack("C*", substr($raw, $off + 1, $stride));
      my @p = unpack("C*", $prev);
      $off += 1 + $stride;
      if ($ftype == 1) {
        for (my $i = $bpp; $i < $stride; $i++) { $row[$i] = ($row[$i] + $row[$i-$bpp]) & 255; }
      } elsif ($ftype == 2) {
        for (my $i = 0; $i < $stride; $i++) { $row[$i] = ($row[$i] + $p[$i]) & 255; }
      } elsif ($ftype == 3) {
        for (my $i = 0; $i < $stride; $i++) {
          my $a = $i >= $bpp ? $row[$i-$bpp] : 0;
          $row[$i] = ($row[$i] + int(($a + $p[$i]) / 2)) & 255;
        }
      } elsif ($ftype == 4) {
        for (my $i = 0; $i < $stride; $i++) {
          my $a = $i >= $bpp ? $row[$i-$bpp] : 0;
          my $b = $p[$i];
          my $c = $i >= $bpp ? $p[$i-$bpp] : 0;
          my $pa = abs($b - $c);
          my $pb = abs($a - $c);
          my $pc = abs($a + $b - 2 * $c);
          my $pr = ($pa <= $pb && $pa <= $pc) ? $a : ($pb <= $pc ? $b : $c);
          $row[$i] = ($row[$i] + $pr) & 255;
        }
      }
      $prev = pack("C*", @row);
      if ($y % $sy == 0) {
        for (my $x = 0; $x < $w; $x += $sx) {
          my $idx = $x * $bpp;
          print pack("CCC", $row[$idx], $row[$idx+1], $row[$idx+2]);
        }
      }
    }
  ' "$img" 2>/dev/null && return 0

  return 1
}

# === HSL Palette Analysis ===
IMG_PATH="$(find_wallpaper "${1:-}" || true)"
if [ -z "$IMG_PATH" ] || [ ! -f "$IMG_PATH" ]; then
  echo '{"ok":false,"error":"No wallpaper found (configure one in Nitrogen)"}'
  exit 1
fi

decode_to_rgb24 "$IMG_PATH" | perl -e '
  use strict; use warnings;
  binmode STDIN;
  local $/;
  my $buf = <STDIN> // "";
  my $npix = int(length($buf) / 3);
  if ($npix < 16) {
    print "{\"ok\":false,\"error\":\"Failed to decode image\"}\n";
    exit 1;
  }

  sub rgb2hsl {
    my ($r, $g, $b) = map { $_ / 255.0 } @_;
    my $max = $r; $max = $g if $g > $max; $max = $b if $b > $max;
    my $min = $r; $min = $g if $g < $min; $min = $b if $b < $min;
    my $l = ($max + $min) / 2.0;
    my ($h, $s) = (0.0, 0.0);
    if ($max != $min) {
      my $d = $max - $min;
      $s = ($l > 0.5) ? ($d / (2.0 - $max - $min)) : ($d / ($max + $min));
      if ($max == $r) {
        $h = ($g - $b) / $d + ($g < $b ? 6.0 : 0.0);
      } elsif ($max == $g) {
        $h = ($b - $r) / $d + 2.0;
      } else {
        $h = ($r - $g) / $d + 4.0;
      }
      $h /= 6.0;
    }
    return ($h, $s, $l);
  }

  sub hue2rgb {
    my ($p, $q, $t) = @_;
    $t += 1.0 if $t < 0.0;
    $t -= 1.0 if $t > 1.0;
    return $p + ($q - $p) * 6.0 * $t if $t < 1.0 / 6.0;
    return $q if $t < 0.5;
    return $p + ($q - $p) * (2.0 / 3.0 - $t) * 6.0 if $t < 2.0 / 3.0;
    return $p;
  }

  sub hsl2rgb {
    my ($h, $s, $l) = @_;
    $h = $h - int($h);
    $h += 1.0 if $h < 0.0;
    $s = 0.0 if $s < 0.0; $s = 1.0 if $s > 1.0;
    $l = 0.0 if $l < 0.0; $l = 1.0 if $l > 1.0;
    my ($r, $g, $b);
    if ($s == 0.0) {
      $r = $g = $b = $l;
    } else {
      my $q = ($l < 0.5) ? ($l * (1.0 + $s)) : ($l + $s - $l * $s);
      my $p = 2.0 * $l - $q;
      $r = hue2rgb($p, $q, $h + 1.0 / 3.0);
      $g = hue2rgb($p, $q, $h);
      $b = hue2rgb($p, $q, $h - 1.0 / 3.0);
    }
    return (int($r * 255 + 0.5), int($g * 255 + 0.5), int($b * 255 + 0.5));
  }

  sub hex6 { sprintf("%02x%02x%02x", @_) }
  sub hexh { sprintf("#%02x%02x%02x", @_) }
  sub rgbstr { sprintf("%d, %d, %d", @_) }

  # 24 hue bins for accent and background tint analysis
  my (@acc_w, @acc_s, @acc_l, @acc_n);
  my ($tot_cos, $tot_sin, $tot_w) = (0.0, 0.0, 0.0);

  for (my $i = 0; $i < $npix; $i++) {
    my ($r, $g, $b) = unpack("CCC", substr($buf, $i * 3, 3));
    my ($h, $s, $l) = rgb2hsl($r, $g, $b);
    my $bin = int($h * 24) % 24;

    # Accent candidates: prefer vibrant mid-to-bright tones
    my $l_score = 1.0 - abs($l - 0.55) * 1.65;
    $l_score = 0.05 if $l_score < 0.05;
    my $w = ($s ** 1.45) * $l_score;
    $acc_w[$bin] += $w;
    $acc_s[$bin] += $s * $w;
    $acc_l[$bin] += $l * $w;
    $acc_n[$bin] += 1;

    # Overall atmosphere hue (weighted slightly toward darker/mid tones)
    my $bw = (0.15 + $s) * (1.0 - abs($l - 0.32));
    $bw = 0.05 if $bw < 0.05;
    my $ang = $h * 6.283185307;
    $tot_cos += cos($ang) * $bw;
    $tot_sin += sin($ang) * $bw;
    $tot_w   += $bw;
  }

  my $best_bin = 0;
  my $best_w = -1;
  for my $b (0..23) {
    my $w = $acc_w[$b] // 0;
    if ($w > $best_w) {
      $best_w = $w;
      $best_bin = $b;
    }
  }

  my $acc_h = ($best_bin + 0.5) / 24.0;
  my $acc_s = ($best_w > 0.001) ? ($acc_s[$best_bin] / $best_w) : 0.14;
  my $acc_l = ($best_w > 0.001) ? ($acc_l[$best_bin] / $best_w) : 0.72;

  # Keep accent crisp and readable on dark glass
  if ($acc_s < 0.10) {
    # Monochrome / grayscale wallpaper -> clean editorial bone/silver accent
    $acc_s = 0.12;
    $acc_l = 0.78;
  } else {
    $acc_s = 0.38 if $acc_s < 0.38;
    $acc_s = 0.76 if $acc_s > 0.76;
    $acc_l = 0.65 if $acc_l < 0.65;
    $acc_l = 0.78 if $acc_l > 0.78;
  }

  my $bg_h = $acc_h;
  if ($tot_w > 0.001 && ($tot_cos * $tot_cos + $tot_sin * $tot_sin) > 0.0001) {
    $bg_h = atan2($tot_sin, $tot_cos) / 6.283185307;
    $bg_h += 1.0 if $bg_h < 0.0;
  }

  my $bg_sat = ($acc_s > 0.18) ? 0.18 : 0.06;
  my @bg       = hsl2rgb($bg_h, $bg_sat, 0.065);
  my @surf     = hsl2rgb($bg_h, $bg_sat * 0.95, 0.115);
  my @surf_hov = hsl2rgb($bg_h, $bg_sat * 0.90, 0.180);
  my @border   = hsl2rgb($acc_h, $bg_sat * 0.80, 0.80);
  my @fg       = hsl2rgb($bg_h, $bg_sat * 0.60, 0.86);
  my @muted    = hsl2rgb($bg_h, $bg_sat * 0.55, 0.62);
  my @accent   = hsl2rgb($acc_h, $acc_s, $acc_l);

  # WCAG relative luminance for accent foreground contrast
  my $lum = (0.2126 * $accent[0] + 0.7152 * $accent[1] + 0.0722 * $accent[2]) / 255.0;
  my $accent_fg = ($lum > 0.36) ? "#111111" : "#f4f1ec";

  # Harmonized semantic colors
  my @blue   = hsl2rgb(0.59, 0.48, 0.69);
  my @cyan   = hsl2rgb(0.51, 0.44, 0.67);
  my @green  = hsl2rgb(0.30, 0.36, 0.64);
  my @purple = hsl2rgb(0.75, 0.42, 0.72);
  my @alert  = hsl2rgb(0.01, 0.72, 0.58);

  my $src = $ARGV[0] // "";
  $src =~ s/\\/\\\\/g;
  $src =~ s/"/\\"/g;

  printf(
    "{\"ok\":true,\"wallpaper_source\":\"%s\",\"palette\":{"
    . "\"bg_hex\":\"%s\",\"bg_rgb\":\"%s\","
    . "\"surf_rgb\":\"%s\",\"surf_hov_rgb\":\"%s\","
    . "\"border_rgb\":\"%s\",\"border_hex\":\"30%s\",\"sep_hex\":\"38%s\","
    . "\"fg_hex\":\"%s\",\"muted_hex\":\"%s\","
    . "\"accent_hex\":\"%s\",\"accent_rgb\":\"%s\",\"accent_fg\":\"%s\","
    . "\"pill_hex\":\"2c%s\","
    . "\"focused_fg\":\"%s\",\"focused_bg\":\"%s\",\"focused_ul\":\"%s\","
    . "\"blue_hex\":\"%s\",\"cyan_hex\":\"%s\",\"green_hex\":\"%s\","
    . "\"purple_hex\":\"%s\",\"alert_hex\":\"%s\""
    . "}}\n",
    $src,
    hex6(@bg), rgbstr(@bg),
    rgbstr(@surf), rgbstr(@surf_hov),
    rgbstr(@border), hex6(@border), hex6(@border),
    hexh(@fg), hexh(@muted),
    hexh(@accent), rgbstr(@accent), $accent_fg,
    hex6(@accent),
    $accent_fg, hexh(@accent), hexh(@accent),
    hexh(@blue), hexh(@cyan), hexh(@green),
    hexh(@purple), hexh(@alert)
  );
' "$IMG_PATH"
