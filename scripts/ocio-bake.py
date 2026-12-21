#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["opencolorio==2.6.0", "numpy>=1.26"]
# ///
"""Bake a configured OCIO display/view transform for Flexscript previews."""
import argparse
import os
from pathlib import Path
import tempfile

import numpy as np
import PyOpenColorIO as ocio


def display_processor(config, source, display, view):
    if config.startswith("ocio://"):
        cfg = ocio.Config.CreateFromBuiltinConfig(config)
    else:
        cfg = ocio.Config.CreateFromFile(config)
    if display not in cfg.getDisplays():
        raise ValueError(f"Unknown display. Available displays are {list(cfg.getDisplays())}")
    if view not in cfg.getViews(display):
        raise ValueError(f"Unknown view. Available views are {list(cfg.getViews(display))}")
    transform = ocio.DisplayViewTransform(src=source, display=display, view=view)
    return cfg.getProcessor(transform).getDefaultCPUProcessor()


def bake(out, cpu, edge):
    # The native compositor stores radiance in [0,16) with 12 fractional
    # bits. A log shaper gives the grid more resolution in dark regions.
    # The output table is red-fastest, as expected by Resolve .cube files.
    shape = np.log1p(64 * np.linspace(0, 16, 16385)) / np.log1p(64 * 16)
    axis = np.expm1(np.linspace(0, 1, edge) * np.log1p(64 * 16)) / 64
    out.write(f"LUT_1D_SIZE {len(shape)}\nLUT_1D_INPUT_RANGE 0 16\n")
    out.write(f"LUT_3D_SIZE {edge}\nLUT_3D_INPUT_RANGE 0 1\n")
    np.savetxt(out, np.repeat(shape[:, None], 3, axis=1), fmt="%.8f")
    plane = np.empty((edge, edge, 3), dtype=np.float32)
    for blue in axis:
        plane[:, :, 0] = axis[None, :]
        plane[:, :, 1] = axis[:, None]
        plane[:, :, 2] = blue
        cpu.applyRGB(plane)
        if not np.isfinite(plane).all():
            raise ValueError("The chosen transform returned a non-finite value")
        # Keep undershoot and overshoot through tetrahedral interpolation.
        np.savetxt(out, plane.reshape(-1, 3), fmt="%.8f")
    if out.tell() > 64 * 1024**2:
        raise ValueError("LUT exceeds 64 MiB. Use a smaller edge")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("output", type=Path)
    p.add_argument("--config", default="ocio://cg-config-v5.0.0_aces-v2.1_ocio-v2.6")
    p.add_argument("--source", default="lin_rec709_scene",
                   help="name of scene-linear Rec.709 in this configuration")
    p.add_argument("--display", default="sRGB - Display")
    p.add_argument("--view", default="ACES 2.0 - SDR 100 nits (Rec.709)")
    p.add_argument("--edge", type=int, default=65, help="3D grid edge length (17 to 113)")
    args = p.parse_args()
    if not 17 <= args.edge <= 113:
        p.error("edge must be between 17 and 113")
    temporary = None
    try:
        cpu = display_processor(args.config, args.source, args.display, args.view)
        with tempfile.NamedTemporaryFile(mode="w", dir=args.output.parent, delete=False) as out:
            temporary = Path(out.name)
            for label in (args.config, args.source, args.display, args.view):
                out.write("# " + " ".join(label.splitlines()) + "\n")
            bake(out, cpu, args.edge)
        os.replace(temporary, args.output)
    except (ocio.Exception, OSError, ValueError) as error:
        p.error(str(error))
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
