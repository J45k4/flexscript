"""Read back the software presenter on a private compositor at three scales."""
from contextlib import contextmanager
import io
import os
from pathlib import Path
import select
import subprocess as sp
import sys
import tempfile
import time

from PIL import Image


@contextmanager
def process(args, **kw):
    child = sp.Popen(args, **kw)
    try:
        yield child
    finally:
        if child.poll() is None:
            child.terminate()
            try:
                child.wait(timeout=3)
            except sp.TimeoutExpired:
                child.kill()
                child.wait()


def check_frame(env, client, size, red):
    assert select.select([client.stdout], [], [], 10)[0], "no frame submitted"
    assert client.stdout.readline().strip() == b"ready"
    until = time.monotonic() + 5
    while time.monotonic() < until:
        png = sp.check_output(["grim", "-s", str(size[0] / 640), "-o", "HEADLESS-1", "-"],
                              env=env, timeout=3)
        with Image.open(io.BytesIO(png)) as image:
            frame = image.convert("RGB")
        if frame.size == size and all(
            frame.getpixel((size[0] * x // 4, size[1] * y // 4)) == (red, green, blue)
            for x, green in [(1, 47), (3, 147)] for y, blue in [(1, 80), (3, 209)]
        ):
            client.stdin.write(b"1")
            client.stdin.flush()
            return
        time.sleep(0.02)
    raise RuntimeError(("compositor readback failed", size, red, frame.size, frame.getpixel((100, 100))))


def check(binary, scale):
    with tempfile.TemporaryDirectory(prefix="fs-present-") as name:
        runtime = Path(name)
        # No inherited session environment, Xwayland, user config or real inputs.
        env = dict(PATH=os.environ["PATH"], HOME=name, XDG_RUNTIME_DIR=name,
                   WLR_BACKENDS="headless", WLR_HEADLESS_OUTPUTS="1", WLR_RENDERER="pixman",
                   SDL_VIDEO_DRIVER="wayland")
        size = int(640 * scale), int(360 * scale)
        conf = runtime / "config"
        conf.write_text("xwayland disable\ndefault_border none\nswaybg_command -\n"
                        f"output HEADLESS-1 mode {size[0]}x{size[1]} scale {scale}\n")
        with process(["sway", "-c", conf], env=env, cwd=runtime) as server:
            until = time.monotonic() + 5
            while time.monotonic() < until and server.poll() is None:
                sockets = [s for s in runtime.glob("wayland-*") if s.is_socket()]
                if len(sockets) == 1:
                    break
                time.sleep(0.025)
            else:
                raise RuntimeError("private Sway startup failed")
            env["WAYLAND_DISPLAY"] = str(sockets[0])
            with process([binary, "wayland"], env=env, cwd=runtime,
                         stdin=sp.PIPE, stdout=sp.PIPE) as client:
                for red in (32, 64):
                    check_frame(env, client, size, red)
                assert client.wait(timeout=5) == 0
            print(f"Wayland shared-memory readback passed at scale {scale}")


if __name__ == "__main__":
    for density in [1, 1.5, 2]:
        check(Path(sys.argv[1]).resolve(), density)
