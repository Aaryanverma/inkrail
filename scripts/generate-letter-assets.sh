#!/bin/bash
# Regenerate the checked-in HTML export assets from the desktop originals.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../Sources/Inkrail/Resources"

# Match the rows and columns in LetterSealView and the web editor.
shapes=(round oval scalloped)
colors=(oxblood forest navy plum)
if [[ "$(magick identify -format '%wx%h' letter-seal-wax.png)" != 1440x864 ]]; then
    echo "Expected a 4 by 3 sheet of 360 by 288 seals." >&2
    exit 1
fi
for row in "${!shapes[@]}"; do
    for column in "${!colors[@]}"; do
        magick letter-seal-wax.png -crop "360x288+$((column * 360))+$((row * 288))" \
            +repage -strip -define png:compression-level=9 \
            "letter-seal-${shapes[row]}-${colors[column]}.png"
    done
done

# Keep the entire grain, including the RGB values of fully transparent pixels.
cwebp -quiet -lossless -exact -m 6 paper-grain.png -o paper-grain.webp

# Keep all glyphs, shaping tables and variable axes for offline readers.
for font in *.ttf; do
    fonttools ttLib.woff2 compress -q -o "${font%.ttf}.woff2" "$font"
done
