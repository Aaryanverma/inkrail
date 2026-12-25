"""Render the wax crack and bundled paper recording as one gesture. Requires FFmpeg."""

from array import array
import math
from pathlib import Path
import random
import subprocess
import sys

RESOURCES = Path(__file__).resolve().parents[1] / "Sources/Inkrail/Resources"
RATE = 44100
# Match the insert animation's --unfold-delay in InteractiveLetter.html.
DELAY_MS = 480
PCM = ["-f", "f32le", "-ar", str(RATE), "-ac", "2"]


def main():
    # The original desktop seal sound is filtered noise with a short, softer second crack.
    rng = random.Random(571)
    opening = array("f")
    previous = 0
    for i in range(RATE * DELAY_MS // 1000):
        time = i / RATE
        previous += (rng.uniform(-1, 1) - previous) * .44
        attack = min(1, time * 1800)
        echo = 0 if time < .027 else .4 * math.exp(-(time - .027) * 115)
        snap = .77 * previous * attack * (math.exp(-time * 106) + echo)
        opening.extend((snap, snap))

    # Lift the quiet paper sound for phone speakers and soften only its sharp peaks.
    data = subprocess.check_output(["ffmpeg", "-v", "error", "-i", RESOURCES / "paper-unfold.mp3", *PCM, "-"])
    paper = array("f", data)
    if sys.byteorder != "little":
        paper.byteswap()
    opening.extend(.83 * math.tanh(sample * 15) for sample in paper)
    if sys.byteorder != "little":
        opening.byteswap()
    subprocess.run(["ffmpeg", "-v", "error", "-y", *PCM, "-i", "-", "-c:a", "libmp3lame", "-b:a", "160k",
                    RESOURCES / "letter-opening.mp3"], input=opening.tobytes(), check=True)


if __name__ == "__main__":
    main()
