# Native AVC High Profile packets

Import [avc_high.flex](avc_high.flex) for an opt-in progressive H.264 High
Profile encoder. The existing `video_h264_*` interface continues to emit
Constrained Baseline. Both paths use native Flexscript for the codec.

## Submitting and draining frames

`video_high_open(w,h,rate,scale,keyint,qp,bframes)` returns a handle, or
zero on failure. Use even dimensions of at least two pixels. Each axis is
limited to 16,384 pixels and the padded picture to 65,536 macroblocks.
AVC level limits on shape and macroblocks per second also apply.

- `rate/scale` is the frame rate, for example `24000/1001`. Both values
  must be positive. The numerator fits 31 bits and the denominator 32.
- `keyint` is the IDR interval in display frames, from 1 to 1,000,000.
- `qp` is the picture quantizer from 0 to 51. Lower values retain more
  detail. Transform quantization can lose information even at QP 0.
- `bframes` is the maximum consecutive B count, from 0 to 8. Set it to
  zero for High Profile I/P with no lookahead. A closed GOP needs both a
  preceding and a following anchor, so intervals of 1 or 2 have no Bs.

Submit in **display order**. Each successful submission returns 1 and
releases the input buffer for immediate reuse.

- `video_high_frame(e,rgba)` accepts tightly packed top-down RGBA8 and
  ignores alpha. It converts to limited-range BT.709 with centred chroma.
- `video_high_yuv(e,yuv)` accepts the same colour space as 8-bit 4:2:0
  with tightly packed Y, Cb and Cr planes in that order.
- `video_high_qp(e,qp)` changes the QP captured by subsequent submissions.
  Queued pictures keep their original QP.
- `video_high_set_threads(e,limit)` caps row workers including the caller.
  Zero selects automatically from CPU affinity, 1 forces serial encoding
  and 2 through 12 set a ceiling. Call between submissions.

Drain `video_high_next(e)` to zero **after each submission** and again
after `video_high_finish(e)`. Finish returns 1 on success, encodes the
remaining pictures and ends input. Each nonzero result from next is a
borrowed packet in **decode order**. Read or copy the packet and its
metadata before calling next again. An input submitted with unread packets
is rejected without consuming the input or dropping the packets.
After a null input or an internal encoding failure the handle rejects
further frames. Close it and open a fresh encoder to start over.

- `video_high_size(e)` counts the whole packet including its four-byte
  big-endian NAL length. `video_high_is_key(e)` identifies an IDR.
- `video_high_pts(e)` and `video_high_dts(e)` are zero-based frame indices.
  Multiply by `scale` for timestamps in a `rate` timescale. For two B
  pictures per group, the first packet PTS values are 0, 3, 1, 2, 6, 4, 5
  with consecutive DTS values starting at zero. PTS minus DTS ranges from
  −1 to `bframes`. A muxer using unsigned composition offsets can add one
  frame to PTS and compensate for it in the presentation timeline.
- `video_high_config(e)` and `video_high_config_size(e)` expose the avcC
  record from open until close. Use a muxer that supports reordered AVC
  samples when B pictures are enabled.
- `video_high_write_annexb(e,fd)` writes the current packet with a start
  code to an open file descriptor and repeats SPS/PPS before every IDR.
  It preserves the borrowed length-prefixed packet and leaves the fd open.

Close the handle once with `video_high_close(e)`, including on failure.
Closing discards any undrained packets and always returns zero. This
example writes a complete Annex B stream from a contiguous array of
RGBA frames.

```flex
import "libs/video/avc_high.flex";

fn drain_high(e,fd) {
    while video_high_next(e) {
        if !video_high_write_annexb(e,fd) {return 0;}
    }
    return 1;
}
fn save_high(fd,rgba,w,h,count) {
    let e=video_high_open(w,h,24000,1001,48,21,2);
    if !e {return 0;}
    let i=0;
    while i<count {
        if !video_high_frame(e,rgba+4*w*h*i) || !drain_high(e,fd) {
            return video_high_close(e);
        }
        i=i+1;
    }
    let ok=video_high_finish(e) && drain_high(e,fd);
    video_high_close(e);
    return ok;
}
```

## Coding choices and limits

The encoder emits one CABAC slice per picture, 4×4 and 8×8 luma transforms,
directional intra prediction, P-skip and temporal B-direct/B-skip. P and B
pictures can use 16×16, 16×8, 8×16 or 8×8 motion partitions. B partitions
can select the past anchor, the future anchor or a distance-weighted blend
of independently searched quarter-pixel predictions. In-loop filtering
precedes reference storage. Dense regions can switch to I_PCM.

The first input yields an IDR immediately. Each later group buffers up to
`bframes` pictures while waiting for the next anchor. At EOF or before an
IDR, a short group promotes its last real input to a P anchor. B pictures
are disposable and never cross an IDR. One reference is active per list.
The schedule is fixed and has no scene-cut detection.

Mode decisions use a separate adaptive CABAC cost model per row so workers
can run concurrently. Final arithmetic coding is serial with continuous
slice contexts. Extra motion searches and buffered pictures cost CPU and
memory. B pictures can improve compression, particularly for predictable
motion and fades. Gains depend on the material. The packet interface picks
an initial level from dimensions and rate and has no VBV guarantee.

The [native tests](../../tests/video/avc_high.flex) cover arithmetic coding,
filtered references, interpolation, buffering, QP changes, wrapping counters
and deterministic output across thread counts. The [interop tests](../../tests/video/avc_high.py)
compare the entire decoded YUV sequence with FFmpeg and inspect the headers
and display order independently.
