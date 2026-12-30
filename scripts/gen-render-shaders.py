#!/usr/bin/env python3
import json
import os
import pathlib
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
COMPILER = os.environ.get("FLEXSCRIPT", ROOT / "flexscript" if (ROOT / "flexscript").is_file() else "flexscript")
SHADERS_DIR = ROOT / "libs" / "render" / "shaders"
OUT_FILE = ROOT / "libs" / "render" / "shaders-compiled.flex"

NAMES = [
    "studio-vertex",
    "studio-fragment",
    "ui-quad-vertex",
    "ui-quad-fragment",
    "atlas-quad-vertex",
    "atlas-quad-fragment",
    "sketch-vertex",
    "sketch-fragment",
    "engine-vertex",
    "engine-fragment",
    "engine-post",
    "engine-bright",
    "engine-blur",
    "engine-sky",
    "engine-depth",
]


def compile_shader(name: str, target: str) -> str:
    src = SHADERS_DIR / f"{name}.seta"
    with tempfile.NamedTemporaryFile(suffix=f".{target}", delete=False) as tf:
        out_path = pathlib.Path(tf.name)
    try:
        res = subprocess.run(
            [str(COMPILER), "--target", target, str(src), "-o", str(out_path)],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            raise RuntimeError(f"Failed {name} ({target}): {res.stderr or res.stdout}")
        return out_path.read_text(encoding="utf-8")
    finally:
        out_path.unlink(missing_ok=True)


def flex_str(s: str) -> str:
    return json.dumps(s)


def emit_lookup(fn_name: str, items: list[str]) -> str:
    lines = [f"fn {fn_name}(id) {{"]
    for i, text in enumerate(items):
        lines.append(f"    if id=={i} {{return {flex_str(text)};}}")
    lines.append('    return "";')
    lines.append("}")
    return "\n".join(lines)


def main():
    glsl = [compile_shader(n, "glsl") for n in NAMES]
    gles = [compile_shader(n, "glsl-es") for n in NAMES]
    wgsl = [compile_shader(n, "wgsl") for n in NAMES]

    out = [
        "// Generated from libs/render/shaders/*.seta by scripts/gen-render-shaders.py.",
        "// IDs: 0..1 studio, 2..3 ui-quad, 4..5 atlas-quad, 6..7 sketch, 8..14 retained engine.",
        emit_lookup("render_shader_glsl", glsl),
        emit_lookup("render_shader_gles", gles),
        emit_lookup("render_shader_wgsl", wgsl),
        "",
    ]
    OUT_FILE.write_text("\n".join(out), encoding="utf-8")
    print(f"Generated {OUT_FILE} ({OUT_FILE.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
