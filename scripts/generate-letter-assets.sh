#!/bin/bash
# Regenerate the shared WOFF2 fonts and the smaller images for HTML exports.
set -euo pipefail
SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPTS/../Sources/Inkrail/Resources"

# Match the rows and columns in LetterSealView and the web editor.
shapes=(round oval scalloped)
colors=(oxblood forest navy plum)
if [[ "$(magick identify -format '%wx%h' letter-seal-wax.png)" != 1440x864 ]]; then
    echo "Expected a 4 by 3 sheet of 360 by 288 seals." >&2
    exit 1
fi
for row in "${!shapes[@]}"; do
    for column in "${!colors[@]}"; do
        # Each wax has just one pigment. Use its own palette, including soft
        # shadow opacity, to leave room for the gold inscription font offline.
        magick letter-seal-wax.png -crop "360x288+$((column * 360))+$((row * 288))" \
            +repage +dither -colors 160 -strip -define png:compression-level=9 \
            "letter-seal-${shapes[row]}-${colors[column]}.png"
    done
done

# Keep the entire grain, including the RGB values of fully transparent pixels.
cwebp -quiet -lossless -exact -m 6 paper-grain.png -o paper-grain.webp

# Keep all glyphs, shaping tables and variable axes for editors and readers.
# Only the compressed files belong in the shipped resource directory.
for font in "$SCRIPTS"/fonts/*.ttf; do
    name="$(basename "$font" .ttf)"
    fonttools ttLib.woff2 compress -q -o "$name.woff2" "$font"
done
