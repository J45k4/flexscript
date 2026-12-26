"""Independent verification for the complete, default native-film.sh cut.

This is an optional test. FFmpeg and ffprobe are not part of the exporter.
Usage: python3 tests/orbit/native-film.py FLEXVIDEO FILE.mp4 [FILE.mp4 ...]
"""
from array import array
import json
from pathlib import Path
import subprocess as sp
import sys


def output(*args):
    return sp.check_output(args, timeout=180)


def inspect(path):
    report = json.loads(output(
        "ffprobe", "-v", "error", "-show_entries",
        "stream=codec_name,profile,time_base,channels,start_time,duration_ts,width,height,"
        "color_range,color_space,color_transfer,color_primaries:packet=stream_index,pts,dts,duration,flags",
        "-of", "json", path,
    ))
    v, a = report["streams"]
    assert v["time_base"] == "1/24" and v["duration_ts"] == 600
    assert a["time_base"] == "1/48000" and a["duration_ts"] == 1_200_000
    assert v["start_time"] == a["start_time"] == "0.000000"
    assert v["color_range"] == "tv"
    color = (v["color_space"], v["color_transfer"], v["color_primaries"])
    assert color == (("bt2020nc", "smpte2084", "bt2020") if v["profile"] == "Main 10" else ("bt709",) * 3)
    assert (v["codec_name"], v["profile"]) in {
        ("h264", "Constrained Baseline"), ("h264", "High"), ("hevc", "Main"),
        ("hevc", "Main 10"), ("av1", "Main")
    }
    assert (a["codec_name"], a["profile"], a["channels"]) == ("aac", "LC", 2)
    video = [p for p in report["packets"] if p["stream_index"] == 0]
    audio = [p for p in report["packets"] if p["stream_index"] == 1]
    assert sorted(p["pts"] for p in video) == list(range(600))
    assert [p["pts"] for p in video if "K" in p["flags"]] == list(range(0, 600, 48))
    lead = int(video[0]["dts"] == -1)
    if lead:
        assert v["profile"] == "High"
    assert [p["dts"] for p in video] == list(range(-lead, 600-lead))
    assert all(p["duration"] == 1 for p in video)
    assert any(p["pts"] != i for i, p in enumerate(video)) == bool(lead)
    assert [p["pts"] for p in audio] == list(range(-1024, 1_200_000, 1024))
    assert all(p["duration"] == 1024 for p in audio[:-1])
    assert audio[-1]["pts"] + audio[-1]["duration"] == 1_200_000
    return v


def compare_video(app, path, v):
    pixels = v["width"] * v["height"]
    hdr = v["profile"] == "Main 10"
    size = pixels * 3 // (1 if hdr else 2)
    oracle = ["ffmpeg", "-v", "error", "-xerror", "-nostdin", "-i", path, "-map", "0:v:0",
              "-fps_mode", "passthrough", "-pix_fmt", "yuv420p10le" if hdr else "yuv420p", "-f", "rawvideo", "-"]
    # Bound memory to two pictures even for the full 1920 x 804 cut.
    with sp.Popen([app, "yuv", path], stdout=sp.PIPE) as native, sp.Popen(oracle, stdout=sp.PIPE) as other:
        for i in range(600):
            frame = native.stdout.read(size)
            assert len(frame) == size and frame == other.stdout.read(size), (path, "decode", i)
            if i in (0, 47, 48, 147, 527, 528, 562, 599):
                assert frame == output(app, "yuv", path, str(i)), (path, "seek", i)
            if i in (0, 147, 527, 528, 562, 599):
                luma = memoryview(frame).cast("H" if hdr else "B")[:pixels]
            if i in (0, 527, 528, 599):
                assert abs(sum(luma) / pixels - (64 if hdr else 16)) < (12 if hdr else 3), (path, "fade", i)
            if i in (147, 562):
                assert max(luma) > (380 if hdr else 120), (path, "camera or titles missing", i)
        assert not native.stdout.read(1) and not other.stdout.read(1)
        assert native.wait() == other.wait() == 0


def compare_audio(app, path):
    pcm = output(app, "pcm", path)
    oracle = output("ffmpeg", "-v", "error", "-xerror", "-nostdin", "-i", path,
                    "-map", "0:a:0", "-f", "s16le", "-")
    assert len(oracle) == len(pcm) == 4_800_000
    assert max(abs(a - b) for a, b in zip(array("h", pcm), array("h", oracle))) <= 1
    assert any(pcm) and pcm[::4] != pcm[2::4]
    for sample in (1023, 1_056_000, 1_199_999):
        assert output(app, "pcm", path, str(sample)) == pcm[4 * sample:]
    return pcm


def main():
    app = Path(sys.argv[1]).resolve()
    assert len(sys.argv) > 2
    expected = None
    for name in sys.argv[2:]:
        path = Path(name)
        v = inspect(path)
        pcm = compare_audio(app, path)
        if expected is not None:
            assert pcm == expected, "the native movie encoders changed the soundtrack"
        expected = pcm
        compare_video(app, path, v)
        print(f"{path.name} passed {v['width']}x{v['height']} {v['profile']}, 600 frames, "
              "1,200,000 stereo samples, IDRs, random access, fades and titles", flush=True)


if __name__ == "__main__":
    main()
