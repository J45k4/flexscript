"""Verify an object-specific edit against both crossing ranks and deep samples."""
import json
import sys
from pathlib import Path

import numpy as np
from deep import read, OpenEXR


def check(directory):
    p = Path(directory)
    flat, source = read(str(p / "day.exr"), OpenEXR.scanlineimage)
    graded, result = read(str(p / "copper.exr"), OpenEXR.scanlineimage)
    assert source.keys() == result.keys()
    tag = "cryptomatte/3ae39a5/manifest"
    assert flat[tag] == graded[tag]
    hero = int(json.loads(flat[tag])["Peregrine"], 16)
    if (hero >> 23) & 255 in (0, 255):
        hero ^= 1 << 23
    primary = source["CryptoObject00.R"].view("uint32") == hero
    secondary = source["CryptoObject00.B"].view("uint32") == hero
    coverage = source["CryptoObject00.G"] * primary + source["CryptoObject00.A"] * secondary
    assert np.array_equal(primary, source["ObjectID"] == 65536)
    assert primary.any() and secondary.any()
    assert np.count_nonzero((coverage > 0) & (coverage < 1)) > 30
    for name in source.keys() - set("RGB"):
        assert source[name].tobytes() == result[name].tobytes(), name
    for name, gain in zip("RGB", (6800, 1850, 460)):
        x = source[name].astype("float64") * 4096
        adjusted = np.minimum(65535, np.floor(x * gain / 4096 + 0.5))
        expected = np.floor((1 - coverage) * x + coverage * adjusted + 0.5)
        np.testing.assert_array_equal(result[name] * 4096, expected)
        assert np.any(source[name] != result[name])
    _, points = read(str(p / "deep.exr"), OpenEXR.deepscanline)
    _, tinted = read(str(p / "copper-deep.exr"), OpenEXR.deepscanline)
    _, resolved = read(str(p / "resolved.exr"), OpenEXR.scanlineimage)
    mixed = 0
    for i, ids in enumerate(points["ObjectID"].flat):
        mask = ids == 65536
        if mask.any() and not mask.all():
            mixed += 1
        for key in ("ObjectID", "A", "Z"):
            assert np.array_equal(points[key].flat[i], tinted[key].flat[i])
        alpha = points["A"].flat[i].astype("float64")
        trans = np.r_[1.0, np.cumprod(1.0 - alpha[:-1])]
        for c, gain in zip("RGB", (6800, 1850, 460)):
            expected = points[c].flat[i].astype("float64") * 4096
            expected[mask] = np.minimum(131071, np.floor(expected[mask] * gain / 4096 + 0.5))
            assert np.array_equal(tinted[c].flat[i] * 4096, expected)
            assert abs(float(resolved[c].flat[i]) * 4096 - min(65535, trans @ expected)) < 0.55
    assert mixed > 30
    print(f"Selective grade kept all {len(source)-3} guides and {mixed} mixed-object edges")


if __name__ == "__main__":
    check(sys.argv[1])
