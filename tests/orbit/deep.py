"""Independent OpenEXR check of ungraded RGB shutter + thin-lens samples."""
import json
import sys
import OpenEXR
import numpy as np


def read(name, storage):
    file = OpenEXR.File(name, separate_channels=True)
    assert file.header()["type"] == storage
    return file.header(), {k: v.pixels for k, v in file.channels().items()}


def flatten(path, deep, samples):
    header, flat = read(path, OpenEXR.scanlineimage)
    dh, points = read(deep, OpenEXR.deepscanline)
    assert dh["colorInteropID"] == header["colorInteropID"]
    assert header["compression"] == OpenEXR.RLE_COMPRESSION
    assert set(points) == {"A", "B", "G", "R", "Z", "ObjectID"}
    assert json.loads(header["cryptomatte/3ae39a5/manifest"])
    assert all(v.shape == flat["R"].shape for v in points.values())
    assert np.count_nonzero(flat["Motion.X"]) > flat["R"].size // 2
    assert all(np.isfinite(v).all() for v in flat.values())
    assert flat["ObjectID"].dtype == np.uint32
    assert points["ObjectID"].flat[0].dtype == np.uint32
    for ch in "RGBAZ":
        assert points[ch].flat[0].dtype == np.float32
    layers = np.array([len(z) for z in points["Z"].flat])
    assert layers.min() == 1 and layers.max() == samples
    assert np.count_nonzero(layers > 1) > len(layers) // 10
    result = np.empty((len(layers), 3))
    common = 0
    for i, (z, alpha, red, green, blue, ids) in enumerate(
        zip(*(points[k].flat for k in ("Z", "A", "R", "G", "B", "ObjectID")))
    ):
        assert 0 < z[0] <= z[-1] <= 8192 and (z[1:] >= z[:-1]).all()
        assert 0 < min(alpha) and max(alpha) == 1 and alpha[-1] == 1
        left = np.r_[1.0, np.cumprod(1.0 - alpha[:-1], dtype=np.float64)]
        result[i] = np.array([red, green, blue]) @ left
        if len(set(ids)) <= 4:
            coverage = {}
            for obj, weight in zip(ids, left * alpha):
                if obj:
                    coverage[obj] = coverage.get(obj, 0) + weight
            first, second = sorted([*coverage.values(), 0, 0], reverse=True)[:2]
            assert abs(first - flat["CryptoObject00.G"].flat[i]) < 0.001
            assert abs(second - flat["CryptoObject00.A"].flat[i]) < 0.001
            winner = flat["ObjectID"].flat[i]
            assert abs(coverage.get(winner, 0) - first) < 0.001
            common += 1
    assert common > 0.95 * len(layers)
    reference = np.stack([flat[k] for k in "RGB"], -1).reshape(-1, 3)
    error = abs(np.minimum(result, 65535 / 4096) - reference) * 4096
    if dh["colorInteropID"] == "lin_ap1_scene":
        # The flat buffer clips each Rec.709 channel *before* AP1 conversion.
        # Deep radiance retains an extra stop. Omit near-clip highlights.
        safe = (np.maximum(result, reference) < 7).all(axis=1)
        assert np.mean(safe) > 0.98
        error = error[safe]
    print(dh["colorInteropID"], len(layers), "pixels,", np.sum(layers > 1),
          "multilayer, Q12 mean/max difference", error.mean(), error.max())
    assert error.mean() < 0.5 and np.percentile(error, 99.9) < 4 and error.max() < 12


if __name__ == "__main__":
    flatten(sys.argv[1], sys.argv[2], int(sys.argv[3]))
