"""Decode the native scores independently and measure the release levels."""
from pathlib import Path
import re
import subprocess
import sys
import wave

directory = Path(sys.argv[1])
for name, samples in (("Return-Vector", 1_200_000), ("Escapement", 250_000)):
    path = directory / (name + ".wav")
    with wave.open(str(path)) as f:
        assert (f.getframerate(), f.getnchannels(), f.getsampwidth(), f.getnframes()) == (48000, 2, 3, samples)
        pcm = f.readframes(samples)
        assert len(pcm) == samples * 6 and not any(pcm[:6] + pcm[-6:])
        assert pcm[2::6] != pcm[5::6]
    log = subprocess.run(
        ["ffmpeg", "-nostdin", "-hide_banner", "-i", str(path), "-af", "ebur128=peak=true", "-f", "null", "-"],
        stderr=subprocess.PIPE, text=True, check=True,
    ).stderr
    level = float(re.findall(r"\bI:\s+(-?[0-9.]+) LUFS", log)[-1])
    peak = float(re.findall(r"Peak:\s+(-?[0-9.]+) dBFS", log)[-1])
    assert -16.8 <= level <= -15.2 and -3.0 <= peak <= -1.0, (name, level, peak)
    print(f"{name} · {samples} stereo frames · {level} LUFS · {peak} dBTP")
