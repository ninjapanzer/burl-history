#!/usr/bin/env bash
# Plan 318 slice 10: every render fixture's display list (read back from
# its SVG, `tools/svg_list.cr`) drawn by the shard's own rasteriser at
# 8x, against the same SVG rasterised at 8x, cropped to the PNG's canvas
# (the SVG's minus one each way, as the oracle draws it). Both are
# blurred 1 px and compared with a 25% fuzz: slice 9's instrument, with
# its references. A page with bold or italic is compared with
# rsvg-convert, which draws the variable font's bold and the pinned
# italic face (Paul, 2026-10-06: bold "rsvg only"), and any other page
# with resvg. On long regular strings rsvg's placement drifts from
# resvg's: rsvg against resvg is 0.077% on en-dash and 0.136% on
# spacing-delay-trim, where the PNG against resvg is 0.0006% and 0
# (measured 2026-10-11). The limits are the ones Paul ruled for the PDF:
# 0.1% of pixels, and 0.35% for a page with bold (2026-10-05:
# "0.1% / 0.35%").
#
# Each compared page also gets its control: the PNG moved one canvas
# pixel (8 here) right, against the same reference, must FAIL the page's
# limit. A page where it does not is one this instrument cannot see a
# 1 px error on, and fails as blind.
#
# A fixture the PNG refuses fails, unless its reason is listed in
# PENDING: what slice 10a leaves to 10b, which slice 10b empties.
#
#     png-raster-check.sh FIXTURE_DIR NOTO_DIR WORK_DIR
set -euo pipefail
fixtures=$1 noto=$2 work=$3
PENDING=("not drawn in PNG yet: bold text" "not drawn in PNG yet: italic text")
mkdir -p "$work/fc"
cat > "$work/fc/fonts.conf" <<CONF
<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "fonts.dtd"><fontconfig><dir>$noto</dir><cachedir>$work/fc/cache</cachedir><alias binding="same"><family>sans-serif</family><prefer><family>Noto Sans</family></prefer></alias></fontconfig>
CONF
cp "$fixtures"/*.svg "$work"/
crystal run tools/svg_to_png.cr -- 8 "$work"/*.svg

# The fraction of pixels differing between two blurred images, or a
# word when compare gives no count.
fraction() {
  local differ total
  differ=$(magick compare -metric AE -fuzz 25% "$1" "$2" null: 2>&1 | cut -d' ' -f1 || true)
  if ! [[ "$differ" =~ ^[0-9.]+(e[+-]?[0-9]+)?$ ]]; then echo "none"; return; fi
  total=$(magick identify -format '%[fx:w*h]' "$1")
  awk -v d="$differ" -v t="$total" 'BEGIN { printf "%.5f", d / t }'
}

expected=0 compared=0 failed=0 pending=0
for svg in "$work"/*.svg; do
  base=${svg%.svg} name=$(basename "$base")
  expected=$((expected + 1))
  if [ -e "$base.refused" ]; then
    reason=$(cat "$base.refused") known=no
    for p in "${PENDING[@]}"; do [ "$reason" = "$p" ] && known=yes; done
    if [ "$known" = yes ]; then
      echo "PENDING $name: $reason"; pending=$((pending + 1))
    else
      echo "FAIL $name: refused: $reason"; failed=$((failed + 1))
    fi
    continue
  fi
  limit=0.001
  grep -q 'font-weight="700"' "$svg" && limit=0.0035
  # The canvas the PNG must have, from the SVG alone.
  geometry=$(sed -n 's/.*viewBox="0 0 \([0-9.]*\) \([0-9.]*\)".*/\1 \2/p' "$svg" | head -1 | awk '{ printf "%dx%d", ($1 - 1) * 8, ($2 - 1) * 8 }')
  if [ "$(magick identify -format '%wx%h' "$base.png")" != "$geometry" ]; then
    echo "FAIL $name: the PNG is not the SVG's canvas minus one"; failed=$((failed + 1)); continue
  fi
  if grep -q 'font-weight="700"\|font-style="italic"' "$svg"; then
    ref=rsvg
    FONTCONFIG_FILE="$work/fc/fonts.conf" rsvg-convert -z 8 "$svg" -o "$base.s8full.png"
  else
    ref=resvg
    resvg --skip-system-fonts --use-font-file "$noto/NotoSans.ttf" --sans-serif-family "Noto Sans" --zoom 8 "$svg" "$base.s8full.png"
  fi
  magick "$base.s8full.png" -crop "$geometry+0+0" +repage -background white -flatten -alpha off -colorspace gray -blur 0x1 "$base.s8b.png"
  magick "$base.png" -background white -flatten -alpha off -colorspace gray -blur 0x1 "$base.p8b.png"
  magick "$base.png" -background white -splice 8x0 -crop "$geometry+0+0" +repage -flatten -alpha off -colorspace gray -blur 0x1 "$base.shiftb.png"
  ratio=$(fraction "$base.s8b.png" "$base.p8b.png")
  control=$(fraction "$base.s8b.png" "$base.shiftb.png")
  if [ "$ratio" = none ] || [ "$control" = none ]; then
    echo "FAIL $name: compare gave no count"; failed=$((failed + 1)); continue
  fi
  verdict=$(awk -v r="$ratio" -v c="$control" -v l="$limit" 'BEGIN { print (c <= l) ? "BLIND" : (r <= l) ? "ok" : "FAIL" }')
  echo "$verdict $name: $ratio of pixels against $ref (limit $limit; 1 px shift $control)"
  compared=$((compared + 1))
  [ "$verdict" = ok ] || failed=$((failed + 1))
done
echo "png-raster: $compared compared of $expected, $pending pending, $failed failed"
[ "$compared" -gt 0 ] && [ "$((compared + pending))" -eq "$expected" ] && [ "$failed" -eq 0 ]
