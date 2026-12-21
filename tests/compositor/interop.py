"""Cross-check Flexscript scanline input and output with Python OpenEXR 3."""
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
import OpenEXR as exr


def grade(src, dest, *args, fail=False):
    run = subprocess.run(
        [sys.argv[1], "--input", src, "--save-exr", dest, *args],
        capture_output=True, check=False,
    )
    if fail:
        assert run.returncode > 0, (src, run.returncode)
    else:
        run.check_returncode()


def read(path):
    f = exr.File(str(path), separate_channels=True)
    return f.header(), {name: v.pixels for name, v in f.channels().items()}


def same_window(a, b):
    for key in ["dataWindow", "displayWindow"]:
        assert np.array_equal(a[key], b[key]), (key, a[key], b[key])


def flat(tmp):
    y, x = np.indices((35, 83))
    src, dest = tmp / "flat.exr", tmp / "out.exr"
    ids = ((x * 29 + y) % 13 + 1).astype("uint32")
    data = {
        "R": (x / 32).astype("float16"),
        "G": (y / 32).astype("float32"),
        "B": ((x + y) / 128).astype("float32"),
        "Z": (x / 15 + y / 11).astype("float32"),
        "Motion.X": (x - 3 * y).astype("float16"),
        "ObjectID": ids,
        "high": (ids * np.uint32(0x10800189)).astype("uint32"),
    }
    # Values outside the selection cannot survive a fixed-point roundtrip
    # unless the rewrite really preserves those source bytes.
    data["B"][ids != 9] -= np.float32(0.25374)
    for codec in ("NO", "RLE", "ZIPS", "ZIP"):
        for order in (exr.INCREASING_Y, exr.DECREASING_Y):
            header = dict(
                dataWindow=((-45, 93), (37, 127)), displayWindow=((-47, 91), (47, 133)),
                type=exr.scanlineimage, lineOrder=order,
                compression=getattr(exr, codec + "_COMPRESSION"), custom="Peregrine",
            )
            exr.File(dict(header), dict(data)).write(str(src))
            grade(src, dest, "--object", "9", "--gain", "8192")
            h, out = read(dest)
            same_window(header, h)
            for key in ("lineOrder", "compression", "type", "custom"):
                assert header[key] == h[key]
            assert set(out) == set(data)
            for name, original in data.items():
                expected = original.copy()
                if name in ("R", "G", "B"):
                    expected[ids == 9] *= 2
                assert out[name].dtype == original.dtype
                assert out[name].tobytes() == expected.tobytes(), (codec, order, name)
    # Flip a byte inside a compressed stream. A failed read must leave the
    # old destination in place even when an output path is supplied.
    before = dest.read_bytes()
    damaged = bytearray(src.read_bytes())
    damaged[-6] ^= 0x7f
    src.write_bytes(damaged)
    grade(src, dest, fail=True)
    assert dest.read_bytes() == before
    for codec in ("PIZ", "PXR24"):
        header["compression"] = getattr(exr, codec + "_COMPRESSION")
        exr.File(dict(header), dict(data)).write(str(src))
        grade(src, dest, fail=True)
        assert dest.read_bytes() == before
    print("Flat scanlines passed for four codecs, both directions, mixed types and shifted windows")


def deep(tmp):
    shape = 9, 113
    data = {k: np.empty(shape, object) for k in ("A", "R", "G", "B", "Z", "ObjectID")}
    for y, x in np.ndindex(shape):
        n = 0 if y == 3 else (x + 3 * y) % 6
        if n:
            for k, v in data.items():
                if k == "ObjectID":
                    v[y, x] = np.arange(1, n + 1, dtype="uint32")
                elif k == "Z":
                    v[y, x] = np.arange(1, n + 1, dtype="float32")
                else:
                    v[y, x] = np.full(n, 0.25, dtype="float16")
    src, dest, merged = tmp / "deep.exr", tmp / "resolved.exr", tmp / "merged.exr"
    for codec in ("NO", "RLE", "ZIPS"):
        header = dict(
            type=exr.deepscanline, compression=getattr(exr, codec + "_COMPRESSION"),
            dataWindow=((-4, 15), (108, 23)), displayWindow=((-4, 15), (108, 23)),
        )
        exr.File(dict(header), dict(data)).write(str(src))
        grade(src, dest, "--merge", src, "--object", "2", "--red", "8192", "--save-deep", merged)
        dh, result = read(merged)
        fh, flat_result = read(dest)
        same_window(header, dh)
        same_window(header, fh)
        for pos in np.ndindex(shape):
            if data["A"][pos] is None:
                assert result["A"][pos] is None and flat_result["A"][pos] == 0
                continue
            for key, plane in data.items():
                expected = np.repeat(plane[pos], 2)
                if key == "R":
                    expected[2:4] *= 2
                np.testing.assert_array_equal(result[key][pos], expected)
            a = result["A"][pos]
            trans = np.r_[1.0, np.cumprod(1.0 - a[:-1], dtype="float64")]
            for k in "RGBA":
                assert abs(float(flat_result[k][pos]) - trans @ result[k][pos]) < 0.51 / 4096
    print("Sorted deep merges, grading and flattening passed for three codecs including empty scanlines")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as work:
        flat(Path(work))
        deep(Path(work))
