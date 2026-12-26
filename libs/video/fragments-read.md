# Reading fragmented MP4

Use the [ordinary video and audio APIs](README.md#opening-an-mp4).
`video_open(path)` indexes the first picture track and
`video_audio_open(path)` indexes the first sound track. Each handle owns its
index and reads compressed packets on demand. The decoder, display order,
seeking and close calls are the same as for a flat MP4.

For playback over a pipe or a socket, use the separate
[forward-only reader](streaming.md#incremental-playback).
The file APIs here need a complete, seekable file. For a DASH representation,
concatenate its initialization segment and its media segments in decode
order. A video representation and a separate audio representation can
each be opened from their own file. The reader does not fetch manifests,
follow a growing file or read directly from a socket.

## Layout

- One `moov` supplies the track IDs, `mvex/trex` defaults, codec configuration
  and empty sample tables. The selected track has one AVC, HEVC, AV1 or AAC
  sample description. The [codec restrictions](README.md#opening-an-mp4)
  still apply.
- Each `moof` has an `mfhd` and one or more `traf` boxes, followed by one
  `mdat`. Each track can occur once per `moof`. Separate track fragments,
  interleaved runs and an audio-only tail are supported. Top-level `styp`,
  `sidx` and `mfra` boxes are skipped.
- A `traf` has a `tfhd`, a version 0 or 1 `tfdt` and one or more `trun`
  boxes. The base data offset can be the start of the `moof`, an absolute
  64-bit value or the end of the preceding track's data. Each run can give
  a signed offset from that base or continue after the previous run. Every
  sample must fit inside its fragment's media payload.
- Sample durations, sizes and sync flags come from the run, track fragment
  or track defaults, in that order. Each selected sample needs a positive
  duration and size. The first sample can override the default flags.
  Composition offsets are unsigned in version 0 runs and signed in version 1.

## Timing

`video_dts` and `video_pts` expose the original media timestamps before
movie edits. The first decode time may be nonzero. Later fragments of
the selected track must continue its decode timeline without gaps or
overlaps. `video_duration` is the elapsed decode time, excluding the initial
timestamp. For B pictures, use `video_frame_pts` in display order and
`video_seek` with display indices. Video edit lists are ignored.

AAC supports one normal-speed edit. Its media start skips encoder priming
and its movie duration trims padding. A zero edit duration in a fragmented
initialization movie means through the last packet. The last packet may
declare fewer than 1,024 samples. For example, an edit starting at 1,024
and packets lasting 1,024, 1,024, 1,024 and 37 ticks yield 2,085 PCM samples
per channel. With no edit, FFmpeg may extend the first AAC packet to align
it with delayed video. The compressed timing remains available and the PCM
reader emits only the 1,024 decoded samples from that packet.

## Limits and tests

The reader accepts up to 64 tracks, one million samples in the selected
track, 32 MiB for `moov` and 32 MiB per `moof`. It reuses one fragment
buffer during indexing. AVC, HEVC and AV1 packets are limited to 64 MiB and
AAC packets to 1 MiB. Media data can use an extended 64-bit box length.
Decode times and presentation times must fit signed 64-bit integers.
Mixed flat and fragmented sample tables, encrypted tracks and changing
sample descriptions are unsupported.

Run the standalone checks from the repository root. The first executable
builds and exercises a small two-track file without any external codecs.
The Python checks also need FFmpeg with libx264, libx265 and AAC, and
ffprobe.

```sh
dir=build/video/fragment-reader-dev
mkdir -p "$dir"
compiler=build/video/rdna/flexscript
"$compiler" tests/video/fragments_read.flex -o "$dir/fragments_read"
"$dir/fragments_read" "$dir/fragments.mp4"
"$compiler" scripts/flexvideo.flex -o "$dir/flexvideo"
python3 tests/video/fragments_read.py "$dir"
```
