# /// script
# requires-python = ">=3.10"
# dependencies = ["opencolorio==2.6.0", "numpy>=1.26", "openexr>=3.3", "pillow>=10"]
# ///
"""Compare Flexscript's display result with a direct OCIO transform."""
import sys

import numpy as np
import OpenEXR
import PyOpenColorIO as ocio
from PIL import Image


def check(exr, png):
    with OpenEXR.File(exr, separate_channels=True) as frame:
        rgb = np.stack([frame.channels()[c].pixels for c in "RGB"], axis=-1).copy()
    cfg = ocio.Config.CreateFromBuiltinConfig("ocio://cg-config-v5.0.0_aces-v2.1_ocio-v2.6")
    transform = ocio.DisplayViewTransform(src="lin_rec709_scene", display="sRGB - Display",
                                          view="ACES 2.0 - SDR 100 nits (Rec.709)")
    cfg.getProcessor(transform).getDefaultCPUProcessor().applyRGB(rgb)
    with Image.open(png) as result:
        out = np.asarray(result.convert("RGB"))
    assert rgb.shape == out.shape
    error = np.abs(np.rint(rgb.clip(0, 1) * 255) - out)
    print(f"OCIO display error in code values, mean {error.mean():.4f}, max {error.max():.0f}")
    assert error.mean() < 0.1 and error.max() <= 2


if __name__ == "__main__":
    check(*sys.argv[1:])
