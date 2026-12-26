#!/usr/bin/env python3
"""Exercise the Flexscript JPEG codec against Pillow, cjpeg and FFmpeg."""

import argparse
import io
import os
from pathlib import Path
import random
import shutil
import struct
import subprocess
import tempfile

from PIL import Image, JpegImagePlugin


ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "build/image-jpeg"


def jpeg(image, **options):
    dest = io.BytesIO()
    image.save(dest, format="JPEG", **options)
    return dest.getvalue()


def segment(marker, data):
    return bytes([255, marker]) + struct.pack(">H", len(data) + 2) + data


def gray_stream(length=1, ac=0, entropy=None, width=1, restart=0, table=0):
    """A neutral grayscale block with deliberately sparse canonical trees."""
    counts = bytes(length - 1) + b"\x01" + bytes(16 - length)
    dht = bytes([table]) + counts + bytes([0, 16+table]) + counts + bytes([ac])
    frame = struct.pack(">BHHBBBB", 8, 1, width, 1, 0, 17, table)
    if entropy is None:
        pad = (-2 * length) % 8
        entropy = ((1 << pad) - 1).to_bytes((2 * length + pad) // 8, "big")
    return (b"\xff\xd8" + segment(0xdb, bytes([table]) + bytes([1]) * 64)
            + segment(0xc1 if table else 0xc0, frame) + segment(0xc4, dht)
            + (segment(0xdd, struct.pack(">H", restart)) if restart else b"")
            + segment(0xda, bytes([1, 0, table*17, 0, 63, 0])) + entropy + b"\xff\xd9")


def progressive_run(width):
    """Two DC codes followed by a single AC symbol covering two blocks."""
    header = gray_stream(ac=0x10, width=width).split(b"\xff\xda")[0]
    return (header.replace(b"\xff\xc0", b"\xff\xc2")
            + segment(0xda, bytes([1, 0, 0, 0, 0, 0])) + b"\x3f"
            + segment(0xda, bytes([1, 0, 0, 1, 63, 0])) + b"\x3f\xff\xd9")


class Driver:
    def __init__(self, work, compiler, pipeline):
        self.exe = work / pipeline
        self.path = work / "input"
        self.checked = 0
        self.rng = random.Random(1729)
        subprocess.run([compiler, "--native-pipeline", pipeline,
                        ROOT / "tests/image/jpeg-driver.flex", "-o", self.exe], check=True)

    def run(self, data, encode=False, reject=False):
        self.path.write_bytes(data)
        with self.path.open("rb") as source:
            result = subprocess.run([self.exe] + (["encode"] if encode else []),
                                    stdin=source, capture_output=True, timeout=15)
        self.checked += 1
        assert result.returncode == (2 if reject else 0), (
            self.checked, len(data), result.returncode, result.stderr)
        if reject:
            assert result.stderr and result.stderr != b"stale error" and not result.stdout
        return result.stdout

    def noise(self, size):
        w, h = size
        return Image.frombytes("RGBA", size, self.rng.randbytes(4 * w * h))

    def decode(self, data):
        expected = Image.open(io.BytesIO(data)).convert("RGBA")
        raw = self.run(data)
        assert struct.unpack_from("<qq", raw) == expected.size
        assert raw[16:] == expected.tobytes(), (self.checked, expected.size)

    def encode(self, image, quality):
        raw = struct.pack("<qqq", *image.size, quality) + image.tobytes()
        data = self.run(raw, encode=True)
        saved = Image.open(io.BytesIO(data))
        assert saved.size == image.size and saved.mode == "RGB"
        assert JpegImagePlugin.get_sampling(saved) == 2 and "progressive" not in saved.info
        expected = jpeg(image.convert("RGB"), quality=quality, subsampling=2)
        oracle = Image.open(io.BytesIO(expected))
        assert saved.quantization == oracle.quantization and saved.tobytes() == oracle.tobytes()
        # Compare entropy as well as decoded pixels. Metadata can vary by build.
        assert data[data.index(b"\xff\xda"):] == expected[expected.index(b"\xff\xda"):], (
            self.checked, image.size, quality)
        return data

    def color_and_scans(self):
        for size in [(1, 1), (2, 17), (3, 4), (4, 7), (5, 5), (15, 16),
                     (16, 16), (19, 12), (21, 31), (73, 57), (108, 91)]:
            image = self.noise(size).convert("RGB")
            for progressive in [False, True]:
                for sampling in range(3):
                    self.decode(jpeg(image, quality=self.rng.choice([1, 51, 90, 100]),
                                     progressive=progressive, optimize=True,
                                     subsampling=sampling, restart_marker_blocks=3))
        image = self.noise((93, 79)).convert("RGB")
        for progressive in [False, True]:
            options = dict(progressive=progressive, quality=91, restart_marker_rows=1)
            self.decode(jpeg(image.convert("L"), **options))
            cmyk = jpeg(image.convert("CMYK"), **options)
            self.decode(cmyk)
            # Reinterpret the same four compressed channels as YCCK. Pillow
            # independently applies the Adobe transform and black channel.
            transform = cmyk.index(b"Adobe") + 11
            assert cmyk[transform] == 0
            self.decode(cmyk[:transform] + b"\x02" + cmyk[transform+1:])
        for length in (1, 8, 9, 15, 16):
            self.decode(gray_stream(length))
        self.decode(gray_stream(16, table=3))
        self.decode(progressive_run(9))
        self.decode(gray_stream(width=9, restart=1, entropy=b"\x3f\xff\xd0\x3f"))
        # Long progressive runs can span rows. A single detailed block in a
        # smooth plane also exercises correction bits within a later run.
        flat = Image.new("RGB", (269, 133), (91, 187, 245))
        self.decode(jpeg(flat, quality=80))
        self.decode(jpeg(flat, quality=80, progressive=True))
        flat.putpixel((136, 66), (0, 0, 0))
        self.decode(jpeg(flat, quality=99, progressive=True, restart_marker_blocks=73))
        tagged = jpeg(image, quality=92)
        self.decode(tagged[:2] + segment(0xfe, b"comment \xff\x00") + b"\xff" + tagged[2:])
        # Abbreviated camera frames often rely on the standard Huffman tables.
        motion = tagged
        while b"\xff\xc4" in motion:
            at = motion.index(b"\xff\xc4")
            n = int.from_bytes(motion[at+2:at+4], "big")
            motion = motion[:at] + motion[at+2+n:]
        assert self.run(motion) == self.run(tagged)

    def cjpeg_cases(self):
        cjpeg = shutil.which("cjpeg")
        if not cjpeg:
            print("SKIP extra cjpeg fixtures (cjpeg unavailable)")
            return
        source = io.BytesIO()
        self.noise((103, 67)).convert("RGB").save(source, "PPM")
        scans = self.path.parent / "scans"
        scans.write_text("0; 1; 2;\n")
        for flags in [["-quality", "3"], ["-scans", scans], ["-rgb"],
                      ["-rgb", "-progressive"], ["-sample", "4x1"],
                      ["-sample", "1x2"], ["-sample", "2x2", "-progressive"]]:
            result = subprocess.run([cjpeg, "-restart", "2B", *flags],
                                    input=source.getvalue(), capture_output=True, check=True)
            assert b"\xff\xdd" in result.stdout and b"\xff\xd0" in result.stdout
            self.decode(result.stdout)

    def ffmpeg_cases(self):
        ffmpeg = shutil.which("ffmpeg")
        if not ffmpeg:
            print("SKIP extra FFmpeg interoperability checks (ffmpeg unavailable)")
            return
        image = self.noise((97, 79))
        command = [ffmpeg, "-v", "error", "-xerror", "-threads", "1"]
        for sampling in ["yuvj420p", "yuvj422p", "yuvj444p"]:
            encoded = subprocess.run(
                command + ["-f", "rawvideo", "-pix_fmt", "rgba", "-s", "97x79", "-i", "-",
                           "-frames:v", "1", "-threads", "1", "-c:v", "mjpeg", "-pix_fmt",
                           sampling, "-q:v", "3", "-f", "mjpeg", "-"],
                input=image.tobytes(), capture_output=True, check=True, timeout=15)
            self.decode(encoded.stdout)
        native = self.encode(image, 89)
        decoded = subprocess.run(
            command + ["-f", "mjpeg", "-i", "-", "-frames:v", "1", "-threads", "1",
                       "-pix_fmt", "rgb24", "-f", "rawvideo", "-"],
            input=native, capture_output=True, check=True, timeout=15)
        assert len(decoded.stdout) == 97 * 79 * 3

    def encoder_cases(self):
        image = self.noise((41, 38))
        for quality in range(1, 101):
            self.encode(image, quality)
        for size in [(1, 1), (1, 16), (2, 2), (7, 9), (8, 8), (9, 7),
                     (15, 16), (16, 16), (17, 17), (128, 113), (313, 210)]:
            self.decode(self.encode(self.noise(size), 100))
        alpha = image.copy()
        alpha.putalpha(0)
        assert self.encode(alpha, 85) == self.encode(image, 85)
        for q in (-1, 0, 101):
            self.run(struct.pack("<qqq", *image.size, q) + image.tobytes(), True, True)
        self.run(struct.pack("<qqq", 65536, 1, 85) + bytes(65536 * 4), True, True)

    def malformed(self):
        short = gray_stream(16)
        for k in range(len(short)):
            self.run(short[:k], reject=True)
        image = self.noise((51, 33)).convert("RGB")
        baseline = jpeg(image, quality=85)
        progressive = jpeg(image, progressive=True)
        for data in [baseline, progressive]:
            for k in [3, 5, 11, 140, len(data)//2, len(data)-9, len(data)-2, len(data)-1]:
                self.run(data[:k], reject=True)
        invalid = [
            b"not a JPEG", b"\xff\xd8\xff\xd9", b"\xff\xd8\xff\xe1\xff\xff",
            gray_stream(entropy=b""), gray_stream(entropy=b"\xff\x00"),
            gray_stream(entropy=b"\x3f\x3f"), gray_stream(ac=0xf0, entropy=b"\x07"),
            gray_stream(ac=0x1b), gray_stream(width=9, restart=1, entropy=b"\x3f\xff\xd1\x3f"),
            gray_stream(width=9, restart=1, entropy=b"\x3f\x3f"),
            progressive_run(1),  # AC run past the end of the scan
        ]
        for data, marker, offset, replacement in [
                (baseline, 0xc0, 5, b"\xff" * 4),  # dimensions
                (baseline, 0xc0, 11, b"\x01"),     # zero sampling factor
                (baseline, 0xc0, 13, b"\x01"),     # duplicate component id
                (baseline, 0xdb, 5, b"\x00"),     # zero quantizer
                (baseline, 0xc4, 5, b"\x02"),     # all-ones Huffman code
                (baseline, 0xda, 6, b"\x44"),     # undefined selectors
                (progressive, 0xda, 11, b"\x01"), # interleaved AC
                (progressive, 0xda, 13, b"\x10")]: # missing initial DC
            at = data.index(bytes([255, marker])) + offset
            invalid.append(data[:at] + replacement + data[at+len(replacement):])
        for data in invalid:
            self.run(data, reject=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pipeline", choices=["ir", "direct", "both"], default="both")
    args = parser.parse_args()
    compiler = os.environ.get("FLEX_COMPILER", ROOT / "build/orbit/flexscript")
    BUILD.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=BUILD) as directory:
        for pipeline in (["ir", "direct"] if args.pipeline == "both" else [args.pipeline]):
            driver = Driver(Path(directory), compiler, pipeline)
            driver.color_and_scans()
            driver.cjpeg_cases()
            driver.ffmpeg_cases()
            driver.encoder_cases()
            driver.malformed()
            print(f"PASS JPEG {pipeline}, {driver.checked} checks", flush=True)


if __name__ == "__main__":
    main()
